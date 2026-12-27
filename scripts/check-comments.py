#!/usr/bin/env python3
import argparse
import re
import subprocess
import sys
from pathlib import Path

SOURCE_EXTS, TEST_SUFFIXES = {".swift", ".kt", ".py", ".sh", ".m", ".h"}, ("Tests.swift", "Test.kt")
ALLOW_PREFIX_RE = re.compile(r"^(?:WHY|SAFETY|INVARIANT|WORKAROUND):\s*\S")
ALLOW_META_RE = re.compile(
    r"(?:https?://\S+|\b(?:RFC|CVE)[ -]?\d+|\b(?:issue|pr|gh|fixes|see)\s*#\d+|SPDX-License-Identifier:\s*\S+|\bCopyright\b)",
    re.IGNORECASE,
)
ALLOW_LINT_RE = re.compile(
    r"^(?:swiftlint:disable(?::(?:next|this|previous))?\s+[a-z0-9_]+|noinspection\s+\S+"
    r"|noqa:\s*[A-Za-z0-9_,-]+|ruff:\s*noqa:\s*[A-Za-z0-9_,-]+|type:\s*ignore\[[^\]]+\]"
    r"|pylint:\s*disable=[a-z0-9_,-]+|shellcheck\s+disable=SC\d+(?:,SC\d+)*|NOLINT\([^)]+\))",
    re.IGNORECASE,
)
PRIVATE_DECL_RE = re.compile(r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:private|fileprivate)\b")
INTERNAL_PRIV_CTOR_RE = re.compile(r"^internal\s+class\b.*\bprivate\s+constructor\b")
DECL_KW_RE = re.compile(r"\b(?:func|var|let|struct|class|enum|actor|protocol|typealias|init|fun|val|object|interface|sealed|data|private|fileprivate|internal|public|open)\b")


def is_excluded(path: str) -> bool:
    return path.startswith("fixtures/") or path.endswith(("_uniffi.swift", "_uniffi.kt")) or Path(path).suffix not in SOURCE_EXTS


def is_allowed_body(body: str) -> bool:
    text = body.strip()
    return bool(ALLOW_PREFIX_RE.match(text) or ALLOW_LINT_RE.match(text) or ALLOW_META_RE.search(text))


def continues_allowed(lines: list[str], line_no: int, prefix: str) -> bool:
    idx = line_no - 2
    while idx >= 0:
        s = lines[idx].strip()
        if not s.startswith(prefix) or (prefix == "//" and s.startswith("///")):
            return False
        if is_allowed_body(s[len(prefix):]):
            return True
        idx -= 1
    return False


def next_declaration(lines: list[str], start_line_no: int) -> str:
    idx, in_block = start_line_no - 1, False
    while idx < len(lines):
        s = lines[idx].strip()
        idx += 1
        if in_block:
            in_block = "*/" not in s
        elif not s or s.startswith(("///", "//")):
            continue
        elif s.startswith("/**"):
            in_block = "*/" not in s[3:]
        elif s.startswith("@") and not DECL_KW_RE.search(s):
            continue
        else:
            return s
    return ""


def parse_added_lines(diff_text: str) -> dict[str, list[tuple[int, str]]]:
    added: dict[str, list[tuple[int, str]]] = {}
    current_file, new_line = None, 0
    for raw in diff_text.splitlines():
        if raw.startswith("+++ b/"):
            current_file = raw[6:]
        elif raw.startswith("+++ /dev/null"):
            current_file = None
        elif raw.startswith("@@ "):
            m = re.search(r"\+(\d+)", raw)
            new_line = int(m.group(1)) if m else 0
        elif current_file is None:
            continue
        elif raw.startswith("+") and not raw.startswith("+++"):
            added.setdefault(current_file, []).append((new_line, raw[1:]))
            new_line += 1
        elif not raw.startswith("-"):
            new_line += 1
    return added


def check_diff(diff_text: str, load_file) -> list[str]:
    violations: list[str] = []
    for path, entries in parse_added_lines(diff_text).items():
        if is_excluded(path):
            continue
        ext, lines, is_test = Path(path).suffix, load_file(path), path.endswith(TEST_SUFFIXES)
        for line_no, raw in entries:
            s = raw.strip()
            if ext in {".py", ".sh"}:
                if s.startswith("#") and not s.startswith("#!") and not is_allowed_body(s[1:]) and not continues_allowed(lines, line_no, "#"):
                    violations.append(f"{path}:{line_no}: unallowlisted comment: {s}")
            elif s.startswith(("///", "/**")):
                if is_test:
                    violations.append(f"{path}:{line_no}: doc comment in test file: {s}")
                else:
                    decl = next_declaration(lines, line_no)
                    if PRIVATE_DECL_RE.match(decl) and not INTERNAL_PRIV_CTOR_RE.match(decl):
                        violations.append(f"{path}:{line_no}: doc comment on private/fileprivate declaration: {s}")
            elif s.startswith("//"):
                if not is_allowed_body(s[2:]) and not continues_allowed(lines, line_no, "//"):
                    violations.append(f"{path}:{line_no}: unallowlisted comment: {s}")
            elif s.startswith("/*") and not is_allowed_body(s[2:].removesuffix("*/")):
                violations.append(f"{path}:{line_no}: unallowlisted block comment: {s}")
    return violations


def git_output(*args: str) -> str:
    return subprocess.check_output(["git", *args], text=True)


def resolve_base() -> str:
    for ref in ("origin/main", "main"):
        proc = subprocess.run(["git", "merge-base", ref, "HEAD"], capture_output=True, text=True)
        if proc.returncode == 0 and proc.stdout.strip():
            return proc.stdout.strip()
    return "HEAD"


def main() -> int:
    parser = argparse.ArgumentParser(description="Check added comments in git diff.")
    parser.add_argument("--base", help="Base git ref/SHA to diff from.")
    parser.add_argument("--head", help="Head git ref/SHA to diff to (defaults to working tree).")
    args = parser.parse_args()
    diff_cmd = ["diff", "-U0", "--no-renames", args.base or resolve_base()] + ([args.head] if args.head else [])
    cache: dict[str, list[str]] = {}

    def load_file(path: str) -> list[str]:
        if path not in cache:
            p = Path(path)
            cache[path] = git_output("show", f"{args.head}:{path}").splitlines() if args.head else (p.read_text(encoding="utf-8").splitlines() if p.exists() else [])
        return cache[path]

    violations = check_diff(git_output(*diff_cmd), load_file)
    for v in violations:
        print(v, file=sys.stderr)
    return 1 if violations else 0


if __name__ == "__main__":
    raise SystemExit(main())
