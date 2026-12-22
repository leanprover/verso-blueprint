from __future__ import annotations

import json
from pathlib import Path
import tempfile
import unittest

from scripts import check_docs


def _write(root: Path, rel: str, content: str) -> None:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def _minimal_repo(root: Path) -> None:
    _write(root, "package.json", json.dumps({"scripts": {"typecheck": "tsc"}}))
    _write(root, "scripts/ok.sh", "#!/usr/bin/env bash\n")
    _write(root, "README.md", "# Demo\n\nSee [docs](doc/README.md).\n")
    _write(root, "doc/README.md", "# Docs\n\n- [Guide](GUIDE.md)\n")
    _write(root, "doc/GUIDE.md", "# Guide\n\n## Alpha Beta\n\nRun `npm run typecheck` and `./scripts/ok.sh`.\n")


class CheckDocsTests(unittest.TestCase):
    def test_slugify_heading_matches_gfm_including_underscores(self) -> None:
        self.assertEqual(check_docs.slugify_heading("Agent-Facing `vbp` Helper"), "agent-facing-vbp-helper")
        self.assertEqual(check_docs.slugify_heading("External Reference Cache Ownership"), "external-reference-cache-ownership")
        self.assertEqual(check_docs.slugify_heading("[Link](a.md) & *More*"), "link--more")
        self.assertEqual(check_docs.slugify_heading("Reference Case: `toggle_twice`"), "reference-case-toggle_twice")
        self.assertEqual(check_docs.slugify_heading("Add _emphasized_ `O_NOFOLLOW`"), "add-emphasized-o_nofollow")

    def test_clean_repo_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _minimal_repo(root)
            errors, count = check_docs.check_repo(root)
            self.assertEqual(errors, [])
            self.assertEqual(count, 3)

    def test_detects_broken_link_multiline_angle_brackets_and_repo_escape(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _minimal_repo(root)
            _write(
                root,
                "doc/GUIDE.md",
                "# Guide\n\n"
                "See [multi\nline](MISSING.md), [angle](<MISSING2.md>), [nested [x]](MISSING3.md), "
                "and [outside](../../etc/passwd).\n",
            )
            errors, _ = check_docs.check_repo(root)
            self.assertTrue(any("[broken-link] doc/GUIDE.md:3 -> MISSING.md" in e for e in errors), errors)
            self.assertTrue(any("MISSING2.md" in e for e in errors), errors)
            self.assertTrue(any("MISSING3.md" in e for e in errors), errors)
            self.assertTrue(any("escapes repo root" in e for e in errors), errors)

    def test_detects_broken_anchor_and_allows_line_ranges_and_html_ids(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _minimal_repo(root)
            _write(
                root,
                "doc/GUIDE.md",
                "# Guide\n\n"
                '<a id="custom-anchor"></a>\n'
                '<span data-id="not-an-anchor"></span>\n'
                "## Section\n\n"
                "## Section\n\n"
                "[ok1](#section) [ok2](#section-1) [ok3](#custom-anchor) [ok4](#L1-L5) "
                "[bad1](#nope) [bad2](#not-an-anchor)\n",
            )
            errors, _ = check_docs.check_repo(root)
            self.assertEqual(len(errors), 2, errors)
            self.assertTrue(any("missing #nope" in e for e in errors), errors)
            self.assertTrue(any("missing #not-an-anchor" in e for e in errors), errors)

    def test_ignores_links_in_fenced_multiline_code_and_html_comments(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _minimal_repo(root)
            _write(
                root,
                "doc/GUIDE.md",
                "# Guide\n\n"
                "Inline `[fake](NOPE.md)` and ``multi\nline [fake2](NOPE2.md)`` are ignored.\n\n"
                "<!-- [commented](NOPE3.md) -->\n\n"
                "```md\n[fenced](NOPE4.md)\n```\n",
            )
            errors, _ = check_docs.check_repo(root)
            self.assertEqual(errors, [])

    def test_inline_triple_backticks_do_not_hide_subsequent_broken_links(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _minimal_repo(root)
            _write(
                root,
                "doc/GUIDE.md",
                "# Guide\n\n"
                "```inline``` text\n\n"
                "See [real-broken](MISSING.md).\n",
            )
            errors, _ = check_docs.check_repo(root)
            self.assertEqual(len(errors), 1, errors)
            self.assertIn("MISSING.md", errors[0])

    def test_detects_unindexed_doc_and_unindexed_upc_and_bpc_cards(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _minimal_repo(root)
            _write(root, "doc/ORPHAN.md", "# Orphan\n")
            _write(root, "doc/roadmap/README.md", "# Roadmap\n")
            _write(root, "doc/roadmap/cards/UPC-0001-demo/README.md", "# Card\n")
            _write(root, "doc/roadmap/cards/BPC-0001-demo/README.md", "# Local Card\n")
            _write(root, "doc/README.md", "# Docs\n\n- [Guide](GUIDE.md)\n- [Roadmap](roadmap/README.md)\n")
            errors, _ = check_docs.check_repo(root)
            self.assertTrue(any("[unindexed-doc] doc/ORPHAN.md" in e for e in errors), errors)
            self.assertTrue(any("[unindexed-card] doc/roadmap/cards/UPC-0001-demo/README.md" in e for e in errors), errors)
            self.assertTrue(any("[unindexed-card] doc/roadmap/cards/BPC-0001-demo/README.md" in e for e in errors), errors)

    def test_detects_missing_npm_and_bare_or_relative_scripts_and_skips_wildcards(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _minimal_repo(root)
            _write(root, "project_template/scripts/ci-pages.sh", "#!/usr/bin/env bash\n")
            _write(
                root,
                "doc/GUIDE.md",
                "# Guide\n\n"
                "`npm run typecheck` `npm run test:*` `npm run missing-cmd`\n"
                "`./scripts/ok.sh` `scripts/ok.sh` `./scripts/ci-pages.sh` "
                "`./scripts/foo-<bar>.sh` `./scripts/foo*.sh` `./scripts/missing.sh` `scripts/missing2.sh`\n",
            )
            errors, _ = check_docs.check_repo(root)
            self.assertEqual(len(errors), 3, errors)
            self.assertTrue(any("[missing-npm-script] doc/GUIDE.md:3 -> npm run missing-cmd" in e for e in errors), errors)
            self.assertTrue(any("[missing-script] doc/GUIDE.md:4 -> scripts/missing.sh" in e for e in errors), errors)
            self.assertTrue(any("[missing-script] doc/GUIDE.md:4 -> scripts/missing2.sh" in e for e in errors), errors)

    def test_reference_style_link_checked(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _minimal_repo(root)
            _write(
                root,
                "doc/GUIDE.md",
                "# Guide\n\nSee [ref][r].\n\n[r]: DOES_NOT_EXIST.md\n",
            )
            errors, _ = check_docs.check_repo(root)
            self.assertEqual(len(errors), 1, errors)
            self.assertIn("[broken-link] doc/GUIDE.md:5 -> DOES_NOT_EXIST.md", errors[0])

    def test_balanced_parens_html_comment_commands_and_slug_collisions(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _minimal_repo(root)
            _write(root, "doc/Topic_(old).md", "# Old Topic\n")
            _write(
                root,
                "doc/README.md",
                "# Docs\n\n- [Guide](GUIDE.md)\n- [Old](Topic_(old).md)\n",
            )
            _write(
                root,
                "doc/GUIDE.md",
                "# Guide\n\n"
                "## A\n\n## A\n\n## A-1\n\n"
                "See [old](Topic_(old).md), [h1](#a), [h2](#a-1), [h3](#a-1-1).\n"
                "<!-- npm run obsolete and ./scripts/obsolete.sh -->\n\n"
                "```bash\nnpm run typecheck\n```\n",
            )
            errors, _ = check_docs.check_repo(root)
            self.assertEqual(errors, [])


if __name__ == "__main__":
    unittest.main()
