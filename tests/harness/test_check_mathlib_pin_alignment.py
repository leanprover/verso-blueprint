from __future__ import annotations

import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

PACKAGE_ROOT = Path(__file__).resolve().parents[2]
if str(PACKAGE_ROOT) not in sys.path:
    sys.path.insert(0, str(PACKAGE_ROOT))

from scripts.blueprint_harness import suggest_release_tag, validate_release_tag
from scripts.check_mathlib_pin_alignment import (
    MathlibManifestFetchError,
    MathlibManifestNotFoundError,
    check_pin_alignment,
    fetch_mathlib_manifest,
    format_report,
    main as check_main,
)


def write_manifest(path: Path, packages: list[dict[str, object]]) -> None:
    payload = {
        "version": "1.3.0",
        "packagesDir": ".lake/packages",
        "packages": packages,
        "name": "TestPkg",
        "lakeDir": ".lake",
    }
    path.write_text(json.dumps(payload, indent=2), encoding="utf-8")


class MathlibPinAlignmentTests(unittest.TestCase):
    def test_aligned_direct_and_advisory_inherited_passes_by_default(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "lean-toolchain").write_text("leanprover/lean4:v4.37.1\n", encoding="utf-8")
            vbp_manifest = root / "lake-manifest.json"
            mathlib_manifest = root / "mathlib-manifest.json"

            write_manifest(
                vbp_manifest,
                [
                    {
                        "name": "proofwidgets",
                        "type": "git",
                        "url": "https://github.com/leanprover-community/ProofWidgets4",
                        "rev": "b73b2425e20b658d63cd5ae2ed30be6348834470",
                        "inputRev": "v0.0.123",
                        "inherited": False,
                        "subDir": None,
                    },
                    {
                        "name": "plausible",
                        "type": "git",
                        "url": "https://github.com/leanprover-community/plausible",
                        "rev": "10a034bc597af9a00d9a375e525ec4a2cc927a07",
                        "inputRev": "main",
                        "inherited": True,
                        "subDir": None,
                    },
                    {
                        "name": "verso",
                        "type": "git",
                        "url": "https://github.com/leanprover/verso",
                        "rev": "df1f1b371ac1dddb9f817ac91e54f4745ab6e0df",
                        "inputRev": "v4.37.0",
                        "inherited": False,
                        "subDir": None,
                    },
                ],
            )
            write_manifest(
                mathlib_manifest,
                [
                    {
                        "name": "proofwidgets",
                        "type": "git",
                        "url": "https://github.com/leanprover-community/ProofWidgets4.git",
                        "rev": "b73b2425e20b658d63cd5ae2ed30be6348834470",
                        "inputRev": "main",
                        "inherited": False,
                        "subDir": None,
                    },
                    {
                        "name": "plausible",
                        "type": "git",
                        "url": "https://github.com/leanprover-community/plausible",
                        "rev": "a8bf4891aaf66ddc65658bd750547a9bf92d24e9",
                        "inputRev": "main",
                        "inherited": False,
                        "subDir": None,
                    },
                ],
            )

            report = check_pin_alignment(
                package_root=root,
                mathlib_manifest_path=mathlib_manifest,
            )
            self.assertTrue(report.ok())
            self.assertFalse(report.ok(strict_inherited=True))
            self.assertEqual(len(report.aligned), 1)
            self.assertEqual(report.aligned[0].package, "proofwidgets")
            self.assertEqual(len(report.direct_skews), 0)
            self.assertEqual(len(report.inherited_skews), 1)
            self.assertEqual(report.inherited_skews[0].package, "plausible")

            rendered = format_report(report)
            self.assertIn("OK      proofwidgets (direct)", rendered)
            self.assertIn("WARNING plausible (inherited)", rendered)
            self.assertIn("PASS with advisory warnings", rendered)

            rc_default = check_main(
                [
                    "--manifest",
                    str(vbp_manifest),
                    "--toolchain",
                    str(root / "lean-toolchain"),
                    "--mathlib-manifest",
                    str(mathlib_manifest),
                ]
            )
            self.assertEqual(rc_default, 0)

            rc_strict = check_main(
                [
                    "--manifest",
                    str(vbp_manifest),
                    "--toolchain",
                    str(root / "lean-toolchain"),
                    "--mathlib-manifest",
                    str(mathlib_manifest),
                    "--strict-inherited",
                ]
            )
            self.assertEqual(rc_strict, 1)

    def test_direct_pin_skew_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "lean-toolchain").write_text("leanprover/lean4:v4.37.1\n", encoding="utf-8")
            vbp_manifest = root / "lake-manifest.json"
            mathlib_manifest = root / "mathlib-manifest.json"

            write_manifest(
                vbp_manifest,
                [
                    {
                        "name": "proofwidgets",
                        "type": "git",
                        "url": "https://github.com/leanprover-community/ProofWidgets4",
                        "rev": "1111111111111111111111111111111111111111",
                        "inputRev": "v0.0.122",
                        "inherited": False,
                        "subDir": None,
                    }
                ],
            )
            write_manifest(
                mathlib_manifest,
                [
                    {
                        "name": "ProofWidgets",
                        "type": "git",
                        "url": "https://github.com/leanprover-community/ProofWidgets4",
                        "rev": "2222222222222222222222222222222222222222",
                        "inputRev": "v0.0.123",
                        "inherited": False,
                        "subDir": None,
                    }
                ],
            )

            report = check_pin_alignment(
                package_root=root,
                mathlib_manifest_path=mathlib_manifest,
            )
            self.assertFalse(report.ok())
            self.assertEqual(len(report.direct_skews), 1)
            rendered = format_report(report)
            self.assertIn("ERROR   proofwidgets (direct)", rendered)
            self.assertIn("FAIL: direct dependency pin skew", rendered)

            rc = check_main(
                [
                    "--manifest",
                    str(vbp_manifest),
                    "--toolchain",
                    str(root / "lean-toolchain"),
                    "--mathlib-manifest",
                    str(mathlib_manifest),
                ]
            )
            self.assertEqual(rc, 1)

    def test_missing_mathlib_ref_skip_flag(self) -> None:
        with patch(
            "scripts.check_mathlib_pin_alignment.check_pin_alignment",
            side_effect=MathlibManifestNotFoundError("not published yet"),
        ):
            self.assertEqual(check_main(["--allow-missing-mathlib-ref"]), 0)
            self.assertEqual(check_main([]), 1)

    def test_network_error_skip_flag(self) -> None:
        with patch(
            "scripts.check_mathlib_pin_alignment.check_pin_alignment",
            side_effect=MathlibManifestFetchError("transient network failure"),
        ):
            self.assertEqual(check_main(["--allow-network-error"]), 0)
            self.assertEqual(check_main([]), 1)

    def test_fetch_mathlib_manifest_retries_transient_error(self) -> None:
        from urllib.error import URLError

        class FakeResponse:
            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def read(self) -> bytes:
                return json.dumps({"version": "1.1.0", "packages": []}).encode("utf-8")

        with patch(
            "scripts.check_mathlib_pin_alignment.urlopen",
            side_effect=[URLError("temporary dns error"), FakeResponse()],
        ) as mock_urlopen:
            url, packages = fetch_mathlib_manifest("v4.37.1", attempts=2, retry_delay=0.0)
            self.assertIn("v4.37.1/lake-manifest.json", url)
            self.assertEqual(packages, [])
            self.assertEqual(mock_urlopen.call_count, 2)

    def test_cli_json_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "lean-toolchain").write_text("leanprover/lean4:v4.37.1\n", encoding="utf-8")
            vbp_manifest = root / "lake-manifest.json"
            mathlib_manifest = root / "mathlib-manifest.json"
            pkg = {
                "name": "proofwidgets",
                "type": "git",
                "url": "https://github.com/leanprover-community/ProofWidgets4",
                "rev": "b73b2425e20b658d63cd5ae2ed30be6348834470",
                "inputRev": "v0.0.123",
                "inherited": False,
                "subDir": None,
            }
            write_manifest(vbp_manifest, [pkg])
            write_manifest(mathlib_manifest, [pkg])
            proc = subprocess.run(
                [
                    sys.executable,
                    str(PACKAGE_ROOT / "scripts" / "check_mathlib_pin_alignment.py"),
                    "--manifest",
                    str(vbp_manifest),
                    "--toolchain",
                    str(root / "lean-toolchain"),
                    "--mathlib-manifest",
                    str(mathlib_manifest),
                    "--json",
                ],
                cwd=PACKAGE_ROOT,
                check=False,
                text=True,
                capture_output=True,
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            payload = json.loads(proc.stdout)
            self.assertTrue(payload["ok"])
            self.assertEqual(payload["aligned_count"], 1)
            self.assertEqual(payload["direct_skew_count"], 0)


class ReleaseTagHelperTests(unittest.TestCase):
    def test_suggest_release_tag_first_and_incremented_bp_cuts(self) -> None:
        self.assertEqual(suggest_release_tag("v4.37.1", ()), "v4.37.1")
        self.assertEqual(suggest_release_tag("v4.37.1", ("v4.37.1",)), "v4.37.1-bp.1")
        self.assertEqual(
            suggest_release_tag("v4.37.1", ("v4.37.1", "v4.37.1-bp.1", "v4.37.1-bp.2")),
            "v4.37.1-bp.3",
        )
        self.assertEqual(
            suggest_release_tag("leanprover/lean4:v4.38.0-rc1", ("v4.38.0-rc1",)),
            "v4.38.0-rc1-bp.1",
        )

    def test_validate_release_tag_enforces_toolchain_match(self) -> None:
        self.assertEqual(validate_release_tag("v4.37.1", toolchain_ref="v4.37.1"), "v4.37.1")
        self.assertEqual(
            validate_release_tag("v4.37.1-bp.2", toolchain_ref="v4.37.1"),
            "v4.37.1-bp.2",
        )
        with self.assertRaises(SystemExit):
            validate_release_tag("v4.36.0", toolchain_ref="v4.37.1")
        with self.assertRaises(SystemExit):
            validate_release_tag("not-a-tag", toolchain_ref="v4.37.1")


if __name__ == "__main__":
    unittest.main()
