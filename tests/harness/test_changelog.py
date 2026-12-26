from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from scripts.blueprint_harness_changelog import (
    assemble_changelog,
    collect_changelog_fragments,
    validate_all_changelog_fragments,
)
from scripts.check_docs import check_repo


PACKAGE_ROOT = Path(__file__).resolve().parents[2]


class ChangelogTests(unittest.TestCase):
    def make_repo(self, root: Path, *, changes_text: str | None = None) -> None:
        (root / "doc" / "changelog").mkdir(parents=True, exist_ok=True)
        (root / "doc" / "changelog" / "README.md").write_text("# Changelog Staging\n", encoding="utf-8")
        (root / "doc" / "README.md").write_text(
            "# Docs\n\n- [Changelog](../CHANGES.md)\n- [Staged](changelog/README.md)\n",
            encoding="utf-8",
        )
        default_changes = (
            "# Changelog\n\n"
            "Unreleased entries are staged under [`doc/changelog/`](doc/changelog/README.md).\n"
        )
        (root / "CHANGES.md").write_text(
            default_changes if changes_text is None else changes_text,
            encoding="utf-8",
        )

    def test_validate_and_assemble_changelog(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.make_repo(root)
            (root / "doc" / "changelog" / "00-base.md").write_text(
                "- [lean] Support Lean `v4.37.1`.\n\n"
                "- [cli] Add canonical `href` output\n"
                "  across list queries (#719).\n",
                encoding="utf-8",
            )
            (root / "doc" / "changelog" / "graph-options.md").write_text(
                "- [graph] Add cluster and transitive-reduction toggles (#702).\n",
                encoding="utf-8",
            )

            fragments, errors = validate_all_changelog_fragments(root)
            self.assertEqual(errors, [])
            self.assertEqual([p.name for p in fragments], ["00-base.md", "graph-options.md"])

            # Dry run leaves CHANGES.md and fragments untouched.
            preview, _ = assemble_changelog(root, "v4.37.1", dry_run=True)
            self.assertIn("# v4.37.1\n------------------------------\n", preview)
            self.assertIn(" - [lean] Support Lean `v4.37.1`.", preview)
            self.assertIn(" - [cli] Add canonical `href` output\n   across list queries (#719).", preview)
            self.assertIn(" - [graph] Add cluster and transitive-reduction toggles (#702).", preview)
            self.assertEqual(len(collect_changelog_fragments(root)), 2)

            # Real run writes CHANGES.md and removes consumed fragments.
            assemble_changelog(root, "v4.37.1")
            self.assertEqual(collect_changelog_fragments(root), [])
            assembled = (root / "CHANGES.md").read_text(encoding="utf-8")
            self.assertIn("# Changelog", assembled)
            self.assertIn("# v4.37.1", assembled)
            self.assertIn(" - [graph] Add cluster and transitive-reduction toggles (#702).", assembled)

            # A subsequent release prepends above the previous release section.
            (root / "doc" / "changelog" / "ui-polish.md").write_text(
                "- [ui] Polish block heading titles.\n",
                encoding="utf-8",
            )
            assemble_changelog(root, "v4.37.1-bp.1")
            updated = (root / "CHANGES.md").read_text(encoding="utf-8")
            self.assertLess(updated.index("# v4.37.1-bp.1\n"), updated.index("# v4.37.1\n"))

            # Duplicate release heading is rejected.
            (root / "doc" / "changelog" / "dup.md").write_text(
                "- [docs] Duplicate version probe.\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(ValueError, "already contains a section"):
                assemble_changelog(root, "v4.37.1")

    def test_invalid_fragments_rejected_by_validator_and_check_docs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.make_repo(root)
            (root / "doc" / "changelog" / "good.md").write_text(
                "- [cli] Valid staged entry.\n",
                encoding="utf-8",
            )
            errors, _ = check_repo(root)
            self.assertEqual(errors, [])

            (root / "doc" / "changelog" / "bad.md").write_text(
                "Missing bullet and area tag.\n",
                encoding="utf-8",
            )
            errors, _ = check_repo(root)
            self.assertTrue(any("[invalid-changelog-fragment]" in err for err in errors), errors)

            (root / "doc" / "changelog" / "bad.md").unlink()
            (root / "doc" / "changelog" / "empty.md").write_text("   \n\n", encoding="utf-8")
            _, val_errors = validate_all_changelog_fragments(root)
            self.assertTrue(any("empty" in err for err in val_errors), val_errors)

    def test_cli_assemble_changelog_check_and_dry_run(self) -> None:
        check_res = subprocess.run(
            [sys.executable, "-m", "scripts.blueprint_harness", "assemble-changelog", "--check"],
            cwd=PACKAGE_ROOT,
            check=False,
            text=True,
            capture_output=True,
        )
        self.assertEqual(check_res.returncode, 0, msg=check_res.stderr)
        self.assertIn("changelog fragments ok", check_res.stdout)

        dry_res = subprocess.run(
            [sys.executable, "-m", "scripts.blueprint_harness", "assemble-changelog", "v4.37.1", "--dry-run"],
            cwd=PACKAGE_ROOT,
            check=False,
            text=True,
            capture_output=True,
        )
        self.assertEqual(dry_res.returncode, 0, msg=dry_res.stderr)
        self.assertIn("# v4.37.1", dry_res.stdout)
        self.assertIn(" - [lean]", dry_res.stdout)


if __name__ == "__main__":
    unittest.main()
