#!/usr/bin/env python3
"""Two-tier comment and slop gate for source files."""

from __future__ import annotations

import argparse, io, os, re, subprocess, sys, tokenize
from pathlib import Path
from typing import NamedTuple

CODE_EXTS = frozenset({".py", ".sh", ".bash", ".swift", ".kt", ".kts", ".rs", ".js", ".jsx", ".ts", ".tsx", ".go", ".c", ".cc", ".cpp", ".h", ".hpp", ".css"})
NESTED_BLOCK_EXTS = frozenset({".swift", ".kt", ".kts", ".rs"})
JS_EXTS = frozenset({".js", ".jsx", ".ts", ".tsx"})
EXCLUDED_PARTS = frozenset({".git", "archive", "generated", "fixtures", "snapshot-fixtures", "node_modules", ".venv", "venv", "dist", "build", ".build", "target", "__pycache__"})
EXCLUDED_SUFFIXES = ("_uniffi.kt", "_uniffi.swift")
_PY_TRIVIA = frozenset({tokenize.COMMENT, tokenize.NL, tokenize.NEWLINE, tokenize.ENCODING, tokenize.INDENT, tokenize.DEDENT, tokenize.ENDMARKER})

_BANNER_RE = re.compile(r"^[-=*#~_]{4,}")
_STEP_RE = re.compile(r"^(?:Step\s+\d+\b|\d+\.\s+\S)", re.IGNORECASE)
_CODE_DECL_RE = re.compile(r"^(?:public|private|fileprivate|internal|open|final|override|static|async|mutating|let|var|func|struct|class|enum|actor|import|return|guard|if|else|for|while|switch|case|def|val|fun|const|fn|pub)\b.*[({=:]")
_CODE_ASSIGN_RE = re.compile(r"""^[A-Za-z_][\w.)\]"']*\s*=\s*[^=]""")
_CODE_CALL_RE = re.compile(r"^[A-Za-z_][\w.]*\([^)]*\)\s*;?\s*$")
_BARE_SUPPRESS_RE = re.compile(r"(?:swiftlint:disable(?::(?:next|this|previous))?(?:\s+all)?\s*$|^noqa\s*$|^type:\s*ignore\s*$|^shellcheck\s+disable=\s*$|^eslint-disable(?:-next-line|-line)?\s*$|^@ts-(?:ignore|nocheck)\b)", re.IGNORECASE)
_KT_EMPTY_SUPPRESS_RE = re.compile(r'@Suppress\(\s*""\s*\)')
_ENCODING_RE = re.compile(r"^-\*-\s*coding[:=]|^coding[:=]", re.IGNORECASE)
_SLASH_NEXT_RE = re.compile(r'//|/\*|"|\'|`|#+"|\b(?:br|r)#*"')
_LICENSE_RE = re.compile(r"\b(?:SPDX-License-Identifier|Copyright|Licensed under|Apache License|MIT License)\b", re.IGNORECASE)
_DIRECTIVE_RE = re.compile(r"^(?:noqa:\s*[A-Za-z0-9_,-]+|ruff:\s*noqa:\s*[A-Za-z0-9_,-]+|type:\s*ignore\[[^\]]+\]|pyright:\s*ignore\[[^\]]+\]|pylint:\s*disable=[A-Za-z0-9_,-]+|pragma:\s*no cover|fmt:\s*(?:off|on)|shellcheck\s+(?:disable=SC\d+(?:,SC\d+)*|source=\S+)|swiftlint:(?:disable|enable)(?::(?:next|this|previous))?\s+(?!all\b)\S+|prettier-ignore|clang-format\s+(?:on|off)|rustfmt::skip|eslint-disable(?:-next-line|-line)?\s+\S+|nolint:\S+|go:\S+|@ts-expect-error\s+\S+)", re.IGNORECASE)
_LINK_RE = re.compile(r"https?://\S+|\bRFC\s*\d+\b|\bCVE-\d{4}-\d+\b|\b(?:issue|pr|bug|ref|see)\s*#\d+\b|[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#\d+", re.IGNORECASE)
_MARKER_RE = re.compile(r"^(?:(?:WHY|SAFETY|INVARIANT|WORKAROUND):\s+\S+|(?:TODO|FIXME)\(#\d+\):\s+\S+|HACK\([^)]+\):\s+\S+)")
_HEREDOC_RE = re.compile(r"<<(-?)\s*(?:'([^']+)'|\"([^\"]+)\"|\\([A-Za-z_]\w*)|([A-Za-z_]\w*))")
_HUNK_RE = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@")
_HEX40_RE = re.compile(r"^[0-9a-f]{40}$")
_FIXES = {
    "slop-banner": "delete banner/divider comment; use structure or blank lines instead.",
    "slop-step": "delete numbered step narration comment; make the code self-explanatory or extract a named helper.",
    "slop-commented-code": "delete commented-out dead code; git history keeps old code.",
    "slop-bare-suppression": "fix the underlying issue or name the exact style-only lint rule instead of a bare suppression.",
    "diff-comment": "remove narration comment, reshape code so it is self-explanatory, or prefix an unavoidable external constraint with 'WHY:' / 'SAFETY:' or an issue/URL.",
}


class CommentInfo(NamedTuple):
    line: int; body: str; raw: str; full_line: bool; is_doc: bool
    is_directive: bool; in_header: bool; kind: str; indent: int; block_id: int = 0


class Finding(NamedTuple):
    path: str; line: int; rule: str; token: str

    def render(self) -> str:
        return f"{self.path}:{self.line}: [{self.rule}] {self.token!r} — {_FIXES[self.rule]}"


def _is_excluded(rel: str) -> bool:
    p = Path(rel)
    return any(part in EXCLUDED_PARTS for part in p.parts) or p.name.endswith(EXCLUDED_SUFFIXES)


def _list_code_files(repo: Path) -> list[str]:
    proc = subprocess.run(["git", "-C", str(repo), "ls-files", "-z", "--cached", "--others", "--exclude-standard"], capture_output=True)
    items = [p for p in proc.stdout.decode("utf-8", errors="replace").split("\0") if p] if proc.returncode == 0 else [p.relative_to(repo).as_posix() for p in repo.rglob("*") if p.is_file()]
    return [rel for rel in sorted(set(items)) if not _is_excluded(rel) and Path(rel).suffix in CODE_EXTS and (repo / rel).is_file() and not (repo / rel).is_symlink()]


def _scan_python_lines(text: str) -> list[CommentInfo]:
    comments, seen_code = [], False
    try:
        for tok in tokenize.generate_tokens(io.StringIO(text).readline):
            if tok.type == tokenize.COMMENT:
                num, col = tok.start
                raw, body, full = tok.string, tok.string[1:].strip(), not tok.line[:col].strip()
                is_dir = (num == 1 and raw.startswith("#!")) or bool(_ENCODING_RE.match(body))
                comments.append(CommentInfo(num, body, raw, full, False, is_dir, not seen_code, "hash", col))
                seen_code = seen_code or not full
            elif tok.type not in _PY_TRIVIA:
                seen_code = True
    except tokenize.TokenError:
        return comments
    return comments


def _scan_shell_code(line: str) -> tuple[int | None, tuple[str, bool] | None]:
    i, quote, arith, heredoc = 0, None, 0, None
    while i < len(line):
        ch = line[i]
        if quote == "'":
            quote, i = (None if ch == "'" else "'"), i + 1
        elif quote in ('"', "$'"):
            if ch == "\\" and i + 1 < len(line):
                i += 2
            else:
                quote, i = (None if (ch == '"' if quote == '"' else ch == "'") else quote), i + 1
        elif ch == "\\" and i + 1 < len(line):
            i += 2
        elif line.startswith("$((", i):
            arith, i = arith + 2, i + 3
        elif arith > 0 and ch in "()":
            arith, i = arith + (1 if ch == "(" else -1), i + 1
        elif line.startswith("$'", i):
            quote, i = "$'", i + 2
        elif ch in ('"', "'"):
            quote, i = ch, i + 1
        elif arith == 0 and line.startswith("<<", i) and not line.startswith("<<<", i) and (m := _HEREDOC_RE.match(line, i)):
            heredoc, i = (m.group(2) or m.group(3) or m.group(4) or m.group(5), m.group(1) == "-"), m.end()
        elif ch == "#" and (i == 0 or line[i - 1] in " \t;&|()"):
            return i, heredoc
        else:
            i += 1
    return None, heredoc


def _scan_shell_lines(text: str) -> list[CommentInfo]:
    heredoc, seen_code, comments = None, False, []
    for num, line in enumerate(text.splitlines(), 1):
        if heredoc is not None:
            delim, strip_tabs = heredoc
            if (line.lstrip("\t") if strip_tabs else line) == delim:
                heredoc = None
            continue
        idx, found_hd = _scan_shell_code(line)
        if found_hd is not None:
            heredoc = found_hd
        code = line if idx is None else line[:idx]
        if idx is not None:
            raw, body, full = line[idx:], line[idx + 1 :].strip(), not code.strip()
            is_dir = num == 1 and raw.startswith("#!")
            comments.append(CommentInfo(num, body, raw, full, False, is_dir, not seen_code, "hash", idx))
            seen_code = seen_code or not full
        elif code.strip():
            seen_code = True
    return comments


def _scan_block_run(line: str, start: int, suffix: str, depth: int) -> tuple[int, int]:
    j, nest = start, suffix in NESTED_BLOCK_EXTS
    while depth > 0:
        close = line.find("*/", j)
        if close == -1:
            return len(line), depth + (line.count("/*", j) if nest else 0)
        if nest and (open_i := line.find("/*", j, close)) != -1:
            depth, j = depth + 1, open_i + 2
            continue
        depth, j = depth - 1, close + 2
    return j, depth


def _open_string(line: str, i: int, suffix: str) -> tuple[int, tuple[str, bool, str | None, bool]] | None:
    ch = line[i]
    if suffix == ".swift" and ch in ("#", '"'):
        j = i
        while j < len(line) and line[j] == "#":
            j += 1
        hashes = j - i
        if line.startswith('"""', j):
            return j + 3, ('"""' + "#" * hashes, True, "\\" + "#" * hashes, False)
        if j < len(line) and line[j] == '"':
            return j + 1, ('"' + "#" * hashes, False, "\\" + "#" * hashes, False)
    if suffix in {".kt", ".kts"} and line.startswith('"""', i):
        return i + 3, ('"""', True, None, True)
    if suffix == ".rs" and (i == 0 or not (line[i - 1].isalnum() or line[i - 1] == "_")):
        prefix = 2 if line.startswith("br", i) else 1 if ch == "r" else 0
        if prefix:
            j = i + prefix
            while j < len(line) and line[j] == "#":
                j += 1
            if j < len(line) and line[j] == '"':
                return j + 1, ('"' + "#" * (j - i - prefix), True, None, False)
    if ch == '"':
        return i + 1, ('"', False, "\\", False)
    if ch == "`" and suffix in JS_EXTS:
        return i + 1, ("`", True, "\\", False)
    if ch == "'" and (suffix != ".rs" or re.match(r"^'([^'\\]|\\.)'", line[i:])):
        return i + 1, ("'", False, "\\", False)
    return None


def _open_slash_comment(line: str, i: int, suffix: str, state: dict[str, object]) -> tuple[int, CommentInfo] | None:
    if suffix != ".css" and line.startswith("//", i):
        raw = line[i:]
        is_doc = raw.startswith(("///", "//!"))
        return len(line), CommentInfo(0, (raw[3:] if is_doc else raw[2:]).strip(), raw, not line[:i].strip(), is_doc, False, False, "slash", i)
    if line.startswith("/*", i):
        is_doc = line.startswith("/**", i) and not line.startswith("/***", i) and not line.startswith("/**/", i)
        end, depth = _scan_block_run(line, i + 2, suffix, 1)
        raw = line[i:end]
        inner = raw[3:] if is_doc else raw[2:]
        if depth == 0:
            inner = inner[:-2]
        bid = int(state["next_id"]) + 1
        state.update(block=depth, block_doc=is_doc, block_id=bid, next_id=bid)
        full = not line[:i].strip() and not line[end:].strip()
        return end, CommentInfo(0, inner.strip().lstrip("*").strip(), raw, full, is_doc, False, False, "block", i, bid)
    return None


def _advance_string(line: str, i: int, active: tuple[str, bool, str | None, bool]) -> tuple[int, bool]:
    end_delim, _, esc, kt_raw = active
    while i < len(line):
        end_i = line.find(end_delim, i)
        esc_i = line.find(esc, i) if esc is not None else -1
        if esc_i != -1 and (end_i == -1 or esc_i < end_i):
            i = esc_i + len(esc) + 1
            continue
        if end_i == -1:
            return len(line), True
        end = end_i + len(end_delim)
        if kt_raw:
            while end < len(line) and line[end] == '"':
                end += 1
        return end, False
    return len(line), True


def scan_slash_lines(text: str, suffix: str) -> list[CommentInfo]:
    if "//" not in text and "/*" not in text:
        return []
    state: dict[str, object] = {"block": 0, "block_doc": False, "block_id": 0, "next_id": 0, "str": None}
    comments: list[CommentInfo] = []
    for num, line in enumerate(text.splitlines(), 1):
        i = 0
        if int(state["block"]) > 0:
            end, depth = _scan_block_run(line, 0, suffix, int(state["block"]))
            raw = line[:end]
            body = (raw[:-2] if depth == 0 else raw).strip().lstrip("*").strip()
            comments.append(CommentInfo(num, body, raw.strip(), not line[end:].strip(), bool(state["block_doc"]), False, False, "block", len(line) - len(line.lstrip()), int(state["block_id"])))
            i, state["block"] = end, depth
        while i < len(line):
            if state["str"] is not None:
                i, still_open = _advance_string(line, i, state["str"])
                if not still_open:
                    state["str"] = None
                continue
            if (m := _SLASH_NEXT_RE.search(line, i)) is None:
                break
            i = m.start()
            if opened := _open_string(line, i, suffix):
                i, state["str"] = opened
            elif info := _open_slash_comment(line, i, suffix, state):
                i, ci = info
                comments.append(ci._replace(line=num))
            else:
                i += 1
        if state["str"] is not None and not state["str"][1]:
            state["str"] = None
    return comments


def _looks_like_code(body: str) -> bool:
    return bool(body and not body.startswith("Usage:") and (_CODE_DECL_RE.match(body) or _CODE_ASSIGN_RE.match(body) or _CODE_CALL_RE.match(body)))


def _tier1_findings(rel: str, text: str, comments: list[CommentInfo]) -> tuple[list[Finding], set[int]]:
    findings, flagged, run, prev = [], set(), [], -10

    def flush() -> None:
        if len(run) >= 2:
            findings.append(Finding(rel, run[0].line, "slop-commented-code", run[0].raw[:60]))
            flagged.update(item.line for item in run)
        run.clear()

    for c in comments:
        if c.is_doc or c.is_directive:
            flush(); prev = c.line; continue
        if c.full_line and _BANNER_RE.match(c.body):
            findings.append(Finding(rel, c.line, "slop-banner", c.raw[:60])); flagged.add(c.line)
        if c.full_line and _STEP_RE.match(c.body):
            findings.append(Finding(rel, c.line, "slop-step", c.raw[:60])); flagged.add(c.line)
        if _BARE_SUPPRESS_RE.search(c.body):
            findings.append(Finding(rel, c.line, "slop-bare-suppression", c.raw[:60])); flagged.add(c.line)
        if c.full_line and not c.in_header and _looks_like_code(c.body):
            if c.line != prev + 1: flush()
            run.append(c)
        else:
            flush()
        prev = c.line
    flush()
    if Path(rel).suffix in {".kt", ".kts"}:
        for num, line in enumerate(text.splitlines(), 1):
            if _KT_EMPTY_SUPPRESS_RE.search(line):
                findings.append(Finding(rel, num, "slop-bare-suppression", '@Suppress("")')); flagged.add(num)
    return findings, flagged


def _allowlist_kind(c: CommentInfo) -> str | None:
    if c.is_doc: return "doc"
    if c.is_directive or _DIRECTIVE_RE.match(c.body): return "directive"
    if _LICENSE_RE.search(c.body): return "license"
    if _LINK_RE.search(c.body): return "link"
    if _MARKER_RE.match(c.body): return "marker"
    return None


def _tier2_findings(rel: str, comments: list[CommentInfo], added: set[int], tier1: set[int]) -> list[Finding]:
    allowed_blocks = {c.block_id for c in comments if c.block_id > 0 and _allowlist_kind(c) is not None}
    findings, prev_cont = [], None
    for c in comments:
        kind = _allowlist_kind(c)
        in_ok_block = c.block_id > 0 and c.block_id in allowed_blocks
        is_cont = kind is None and not in_ok_block and c.full_line and bool(c.body) and prev_cont is not None and c.line == prev_cont.line + 1 and c.kind == prev_cont.kind and c.indent == prev_cont.indent
        prev_cont = c if (kind in {"license", "link", "marker"} and c.full_line) or is_cont else None
        if c.line in added and c.line not in tier1 and kind is None and not in_ok_block and not is_cont:
            findings.append(Finding(rel, c.line, "diff-comment", c.raw[:60]))
    return findings


def _git_ok(repo: Path, *args: str) -> str | None:
    proc = subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True)
    return proc.stdout.strip() if proc.returncode == 0 else None


def _is_ci_repo(repo: Path) -> bool:
    ws = os.environ.get("GITHUB_WORKSPACE", "").strip()
    return not ws or repo.resolve() == Path(ws).resolve()


def _resolve_diff_base(repo: Path, explicit: str | None) -> tuple[str | None, str | None]:
    if explicit is not None:
        return (explicit, None) if _git_ok(repo, "rev-parse", "--verify", explicit) else (None, f"invalid --diff-base ref: {explicit}")
    if (val := os.environ.get("COMMENT_LINT_BASE", "").strip()) and _git_ok(repo, "rev-parse", "--verify", val):
        return _git_ok(repo, "merge-base", val, "HEAD") or val, None
    if _is_ci_repo(repo):
        if (val := os.environ.get("PR_BASE_SHA", "").strip()) and _git_ok(repo, "rev-parse", "--verify", val):
            return _git_ok(repo, "merge-base", val, "HEAD") or val, None
        if base_ref := os.environ.get("GITHUB_BASE_REF", "").strip():
            for cand in (f"origin/{base_ref}", base_ref):
                if _git_ok(repo, "rev-parse", "--verify", cand):
                    return _git_ok(repo, "merge-base", cand, "HEAD") or cand, None
            return ("HEAD^1", None) if _git_ok(repo, "rev-parse", "--verify", "HEAD^1") else (None, None)
        if os.environ.get("GITHUB_EVENT_NAME") == "push":
            before = os.environ.get("GITHUB_EVENT_BEFORE", "").strip()
            return (before, None) if _HEX40_RE.match(before) and before != "0" * 40 and _git_ok(repo, "rev-parse", "--verify", before) else (None, None)
    if _git_ok(repo, "rev-parse", "--verify", "HEAD") is None:
        return None, None
    branch = _git_ok(repo, "symbolic-ref", "--short", "-q", "HEAD") or ""
    if branch and branch not in {"main", "master"}:
        for cand in ("origin/main", "main", "origin/master", "master"):
            if _git_ok(repo, "rev-parse", "--verify", cand):
                return _git_ok(repo, "merge-base", cand, "HEAD") or cand, None
        return "HEAD", None
    remote = f"origin/{branch}" if branch else ""
    if remote and _git_ok(repo, "rev-parse", "--verify", remote) and _git_ok(repo, "merge-base", "--is-ancestor", remote, "HEAD") is not None:
        if _git_ok(repo, "rev-parse", remote) != _git_ok(repo, "rev-parse", "HEAD"):
            return remote, None
    return "HEAD", None


def _collect_added_lines(repo: Path, base: str) -> dict[str, set[int]]:
    added: dict[str, set[int]] = {}
    diff = subprocess.run(["git", "-C", str(repo), "-c", "core.quotepath=false", "-c", "diff.noprefix=false", "-c", "diff.mnemonicPrefix=false", "diff", "-U0", "--no-color", "--diff-filter=AMR", base], capture_output=True, text=True)
    current, in_header = None, False
    for line in diff.stdout.splitlines():
        if line.startswith("diff --git "):
            current, in_header = None, True
        elif in_header and line.startswith("+++ b/"):
            current = line[6:]
        elif line.startswith("@@ ") and current is not None and (match := _HUNK_RE.match(line)):
            in_header = False
            start, count = int(match.group(1)), int(match.group(2)) if match.group(2) is not None else 1
            if count > 0:
                added.setdefault(current, set()).update(range(start, start + count))
    untracked = subprocess.run(["git", "-C", str(repo), "ls-files", "-z", "--others", "--exclude-standard"], capture_output=True)
    for rel in untracked.stdout.decode("utf-8", errors="replace").split("\0"):
        if rel and not _is_excluded(rel) and Path(rel).suffix in CODE_EXTS and (repo / rel).is_file():
            total = len((repo / rel).read_text(encoding="utf-8", errors="replace").splitlines())
            added.setdefault(rel, set()).update(range(1, total + 1))
    return added


def evaluate(repo: Path, diff_base: str | None = None, no_diff: bool = False) -> tuple[list[Finding], str | None]:
    resolved_base, added_map = None, {}
    if not no_diff:
        resolved_base, error = _resolve_diff_base(repo, diff_base)
        if error: return [], error
        if resolved_base is not None: added_map = _collect_added_lines(repo, resolved_base)
    findings: list[Finding] = []
    for rel in _list_code_files(repo):
        suffix = Path(rel).suffix
        text = (repo / rel).read_text(encoding="utf-8", errors="replace")
        comments = _scan_python_lines(text) if suffix == ".py" else _scan_shell_lines(text) if suffix in {".sh", ".bash"} else scan_slash_lines(text, suffix)
        tier1, tier1_lines = _tier1_findings(rel, text, comments)
        findings.extend(tier1)
        if resolved_base is not None and rel in added_map:
            findings.extend(_tier2_findings(rel, comments, added_map[rel], tier1_lines))
    return findings, None


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="check-slop", description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--diff-base", default=None)
    parser.add_argument("--no-diff", action="store_true")
    args = parser.parse_args(argv)
    findings, error = evaluate(args.repo, args.diff_base, args.no_diff)
    if error: print(f"check-slop: ERROR: {error}", file=sys.stderr); return 2
    if findings:
        print("check-slop: FAIL\n" + "\n".join(f.render() for f in findings), file=sys.stderr)
        return 1
    print("check-slop: PASS"); return 0


if __name__ == "__main__":
    raise SystemExit(main())
