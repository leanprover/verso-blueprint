from __future__ import annotations

import json
from pathlib import Path
import tempfile
import unittest

from scripts.emit_reference_release_matrix import (
    load_catalog,
    maybe_skip_for_newer_checkout_release,
    maybe_skip_unbootstrapped_release,
    pull_request_release,
)
from scripts.blueprint_harness_projects import reference_release_payload


class ControllerReleasePolicyTests(unittest.TestCase):
    def test_feature_base_uses_the_checkout_release_family(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "lean-toolchain").write_text("leanprover/lean4:v4.37.0-rc2\n")
            self.assertEqual(pull_request_release("feat/widget-dark-graph", root), "v4.37.0")
            self.assertEqual(pull_request_release('feat/quoted-"name"', root), "v4.37.0")

            # A stack can also target a maintenance line whose patch differs from its branch.
            (root / "lean-toolchain").write_text("leanprover/lean4:v4.35.1\n")
            policy = {
                "version": 2, "default_dev_branch": "v4.37.0", "required_backport_branches": [],
                "release_targets": [
                    {"id": release, "toolchain": release, "verso_ref": release, "branch": release}
                    for release in ("v4.35.0", "v4.37.0")
                ],
            }
            (root / "branch-policy.json").write_text(json.dumps(policy))
            self.assertEqual(pull_request_release("fix/first-in-stack", root), "v4.35.0")

    def test_release_base_preserves_bootstrap_and_retirement_checks(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "lean-toolchain").write_text("leanprover/lean4:v4.37.0-rc2\n")
            for base in ("v4.34.0", "v4.36.0", "v4.37.0", "v4.38.0"):
                with self.subTest(base=base):
                    self.assertEqual(pull_request_release(base, root), base)
            self.assertEqual(pull_request_release("v4.38.0-rc1", root), "v4.38.0")

    def test_new_controller_catalog_uses_its_release_policy_on_an_older_checkout(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            target34 = {"id": "v4.34.0", "toolchain": "v4.34.1", "verso_ref": "v4.34.0",
                        "branch": "v4.34.0", "deploy_pages": True}
            target35 = {"id": "v4.35.0", "toolchain": "v4.35.0", "verso_ref": "v4.35.0",
                        "branch": "v4.35.0", "deploy_pages": True}
            local_policy = {"version": 2, "default_dev_branch": "v4.34.0",
                            "required_backport_branches": [], "release_targets": [target34]}
            (root / "branch-policy.json").write_text(json.dumps(local_policy))
            manifest = root / "controller-projects.json"
            manifest.write_text(json.dumps({"version": 2, "projects": [{
                "id": "template", "source": {"kind": "in_repo_project", "project_root": "project_template"},
                "targets": [{"release": "v4.34.0"}, {"release": "v4.35.0"}],
                "generate_command": ["lake", "exe", "vbp", "build"],
            }]}))
            with self.assertRaisesRegex(ValueError, "unknown release target `v4.35.0`"):
                load_catalog(manifest)
            policy = root / "controller-policy.json"
            policy.write_text(json.dumps({**local_policy, "default_dev_branch": "v4.35.0",
                                         "required_backport_branches": ["v4.34.0"],
                                         "release_targets": [target34, target35]}))
            catalog = load_catalog(manifest, policy)
            self.assertEqual([target.release_id for target in catalog.release_targets],
                             ["v4.34.0", "v4.35.0"])
            self.assertEqual(catalog.projects[0].project_root, "project_template")
            resolved = reference_release_payload(manifest, catalog, "v4.34.0", root)
            self.assertEqual(resolved["toolchain"], "v4.34.1")
            self.assertEqual(resolved["branch"], "v4.34.0")
            # Controller policy is authoritative; a truly undeclared release still fails.
            policy.write_text(json.dumps({**local_policy, "release_targets": [target35]}))
            with self.assertRaisesRegex(ValueError, "unknown release target `v4.34.0`"):
                load_catalog(manifest, policy)

    def test_newer_checkout_release_skips_incompatible_reference_builds(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "lean-toolchain").write_text("leanprover/lean4:v4.36.0\n", encoding="utf-8")
            base_payload = {
                "manifest_path": "tests/harness/projects.json",
                "release_id": "v4.35.0",
                "rc": "",
                "toolchain": "v4.35.0",
                "verso_ref": "v4.35.0-patch1",
                "branch": "v4.35.0",
                "deploy_pages": True,
                "reference_project_count": 2,
                "reference_matrix": {"include": [{"project_id": "verso-flt"}]},
            }
            skipped = maybe_skip_for_newer_checkout_release(base_payload, root)
            self.assertEqual(skipped["reference_project_count"], 0)
            self.assertEqual(skipped["reference_matrix"], {"include": []})
            self.assertFalse(skipped["deploy_pages"])

            same_payload = {**base_payload, "release_id": "v4.36.0", "toolchain": "v4.36.0"}
            unchanged = maybe_skip_for_newer_checkout_release(same_payload, root)
            self.assertEqual(unchanged["reference_project_count"], 2)
            self.assertTrue(unchanged["deploy_pages"])

    def test_unbootstrapped_newer_release_branch_skips_while_unknown_older_release_does_not(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            target35 = {
                "id": "v4.35.0",
                "toolchain": "v4.35.0",
                "verso_ref": "v4.35.0",
                "branch": "v4.35.0",
                "deploy_pages": True,
            }
            (root / "lean-toolchain").write_text("leanprover/lean4:v4.35.0\n", encoding="utf-8")
            policy = root / "controller-policy.json"
            policy.write_text(
                json.dumps(
                    {
                        "version": 2,
                        "default_dev_branch": "v4.35.0",
                        "required_backport_branches": [],
                        "release_targets": [target35],
                    }
                ),
                encoding="utf-8",
            )
            manifest = root / "controller-projects.json"
            manifest.write_text(
                json.dumps(
                    {
                        "version": 2,
                        "projects": [
                            {
                                "id": "project-template",
                                "source": {"kind": "in_repo_project", "project_root": "project_template"},
                                "targets": [{"release": "v4.35.0"}],
                                "generate_command": ["lake", "exe", "vbp", "build"],
                            }
                        ],
                    }
                ),
                encoding="utf-8",
            )
            catalog = load_catalog(manifest, policy)
            skipped = maybe_skip_unbootstrapped_release(manifest, catalog, "v4.36.0", root)
            self.assertIsNotNone(skipped)
            assert skipped is not None
            self.assertEqual(skipped["release_id"], "v4.36.0")
            self.assertEqual(skipped["reference_project_count"], 0)
            self.assertEqual(skipped["reference_matrix"], {"include": []})
            self.assertFalse(skipped["deploy_pages"])

            # Known releases and older/retired unknown releases must not be skipped.
            self.assertIsNone(maybe_skip_unbootstrapped_release(manifest, catalog, "v4.35.0", root))
            self.assertIsNone(maybe_skip_unbootstrapped_release(manifest, catalog, "v4.34.0", root))


if __name__ == "__main__":
    unittest.main()
