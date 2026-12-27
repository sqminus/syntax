#!/usr/bin/env python3
import importlib.util
import unittest
from pathlib import Path

SCRIPT_PATH = Path(__file__).with_name("check-comments.py")
SPEC = importlib.util.spec_from_file_location("check_comments", SCRIPT_PATH)
assert SPEC and SPEC.loader
MOD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)


def make_diff(path: str, lines: list[str], start: int = 1) -> str:
    body = "\n".join(f"+{line}" for line in lines)
    return f"diff --git a/{path} b/{path}\n--- a/{path}\n+++ b/{path}\n@@ -0,0 +{start},{len(lines)} @@\n{body}\n"


class CheckCommentsTests(unittest.TestCase):
    def run_check(self, path: str, file_lines: list[str], added_lines: list[str], start: int = 1) -> list[str]:
        diff = make_diff(path, added_lines, start=start)
        return MOD.check_diff(diff, lambda p: file_lines if p == path else [])

    def test_allows_prefixed_and_metadata_comments(self) -> None:
        swift_lines = [
            "// WHY: NSFileCoordinator requires a coordinated URL.",
            "// continued explanation on second line.",
            "// SAFETY: Do not roll back after replaceItemAt starts.",
            "// INVARIANT: Digest matches before commit.",
            "// WORKAROUND: UIKit caret timing bug.",
            "// swiftlint:disable:next line_length",
            "// https://example.com/issue/42",
            "// SPDX-License-Identifier: MIT",
            "/// Public/internal domain contract.",
            "struct VaultStore {}",
        ]
        self.assertEqual(self.run_check("ios/Syntax/VaultStore.swift", swift_lines, swift_lines), [])

        py_lines = [
            "#!/usr/bin/env python3",
            "# WHY: Pin format for exporter.",
            "# noqa: E501",
            "# shellcheck disable=SC2086",
            "# RFC 9110",
            "x = 1",
        ]
        self.assertEqual(self.run_check("scripts/tool.py", py_lines, py_lines), [])

    def test_rejects_unallowlisted_comments(self) -> None:
        swift_lines = ["// Case 1: increments counter", "func testFoo() {}"]
        violations = self.run_check("ios/SyntaxTests/FooTests.swift", swift_lines, swift_lines)
        self.assertEqual(len(violations), 1)

        py_lines = ["# Increment counter", "x += 1"]
        self.assertEqual(len(self.run_check("scripts/tool.py", py_lines, py_lines)), 1)

        bad_lint = ["// swiftlint:disable", "let x = 1"]
        self.assertEqual(len(self.run_check("ios/Syntax/Foo.swift", bad_lint, bad_lint)), 1)

    def test_rejects_private_and_test_doc_comments(self) -> None:
        swift_priv = ["/// Helper narration.", "private func helper() {}"]
        self.assertEqual(len(self.run_check("ios/Syntax/Foo.swift", swift_priv, swift_priv)), 1)

        swift_filepriv = ["/// File helper.", "@MainActor", "fileprivate struct Helper {}"]
        self.assertEqual(len(self.run_check("ios/Syntax/Foo.swift", swift_filepriv, swift_filepriv)), 1)

        kt_priv = ["/** Draws plates. */", "private fun drawPlates() {}"]
        self.assertEqual(len(self.run_check("android/app/src/main/java/Foo.kt", kt_priv, kt_priv)), 1)

        swift_test_doc = ["/// Test doc.", "final class FooTests {}"]
        self.assertEqual(len(self.run_check("ios/SyntaxTests/FooTests.swift", swift_test_doc, swift_test_doc)), 1)

        kt_test_doc = ["/** Test doc. */", "class FooTest {}"]
        self.assertEqual(len(self.run_check("android/app/src/test/java/FooTest.kt", kt_test_doc, kt_test_doc)), 1)

    def test_skips_generated_and_fixture_paths(self) -> None:
        narration = ["// Generated narration"]
        self.assertEqual(self.run_check("sdk/generated/syntax_workout_uniffi.swift", narration, narration), [])
        self.assertEqual(self.run_check("android/sdk/kotlin/syntax_workout_uniffi.kt", narration, narration), [])
        self.assertEqual(self.run_check("fixtures/sample.swift", narration, narration), [])


if __name__ == "__main__":
    unittest.main()
