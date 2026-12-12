from __future__ import annotations

import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from scripts.blueprint_harness_branches import active_release_branch
from scripts.blueprint_harness_paths import HarnessLayout
from scripts.blueprint_harness_projects import default_project_manifest, reference_release_payload
from scripts.emit_reference_release_matrix import (
    github_payload,
    load_catalog,
    maybe_skip_for_newer_checkout_release,
    maybe_skip_unbootstrapped_release,
    pull_request_release,
)


class ReferenceWorkflowTests(unittest.TestCase):
    def test_stacked_pr_cli_matches_checkout_matrix(self):
        root = Path(__file__).resolve().parents[2]
        command = [sys.executable, str(root / "scripts/emit_reference_release_matrix.py")]
        event = {
            "repository": {"default_branch": active_release_branch(root)},
            "pull_request": {"base": {"ref": "feat/widget-dark-graph", "sha": "unused"}},
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "event.json"
            path.write_text(json.dumps(event), encoding="utf-8")
            output = subprocess.check_output(
                [*command, "--github-event", "pull_request", str(path), "--github-output"], cwd=root
            )
        self.assertEqual(output, subprocess.check_output([*command, "--github-output"], cwd=root))


class MaintenanceWorkflowTests(unittest.TestCase):
    """A full checkout with different controller and maintenance catalogs."""

    def git(self, *args: str) -> str:
        return subprocess.check_output(["git", *args], cwd=self.root, text=True).strip()

    def commit_catalog(self, project: str, releases: list[str]) -> str:
        policy = {
            "version": 2, "default_dev_branch": releases[-1],
            "release_targets": [
                {"id": release, "toolchain": release, "verso_ref": release, "branch": release}
                for release in releases
            ],
        }
        catalog = {"version": 2, "projects": [{
            "id": project,
            "source": {"kind": "in_repo_project", "project_root": "project_template"},
            "targets": [{"release": release, "publish_reference": True} for release in releases],
            "generate_command": ["lake", "exe", "vbp", "build"],
        }]}
        (self.root / "branch-policy.json").write_text(json.dumps(policy), encoding="utf-8")
        manifest = default_project_manifest(self.root)
        manifest.parent.mkdir(parents=True, exist_ok=True)
        manifest.write_text(json.dumps(catalog), encoding="utf-8")
        self.git("add", "branch-policy.json", str(manifest.relative_to(self.root)))
        self.git("commit", "--no-gpg-sign", "-qm", project)
        return self.git("rev-parse", "HEAD")

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.layout = HarnessLayout(self.root, self.root, self.root / "_out", None)
        self.git("init", "-q")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "test@example.com")
        controller = self.commit_catalog("controller", ["v4.35.0", "v4.37.0"])
        self.git("update-ref", "refs/remotes/origin/v4.37.0", controller)
        self.base = self.commit_catalog("maintenance", ["v4.35.0"])
        (self.root / "lean-toolchain").write_text("leanprover/lean4:v4.35.1\n", encoding="utf-8")

    def resolve(self, name: str, **details):
        event = {"repository": {"default_branch": "v4.37.0"}, **details}
        return github_payload(self.layout, name, event)

    def pull_request(self, ref: str, sha: str):
        return self.resolve("pull_request", pull_request={"base": {"ref": ref, "sha": sha}})

    def assert_project(self, data, expected):
        self.assertEqual(data["release_id"], "v4.35.0")
        self.assertEqual([p["project_id"] for p in data["reference_matrix"]["include"]], [expected])

    def test_stack_uses_event_base_for_catalog_changes(self):
        self.assert_project(self.pull_request("feat/parent", self.base), "controller")
        head = self.commit_catalog("candidate", ["v4.35.0"])
        self.git("update-ref", "refs/remotes/origin/feat/parent", head)
        self.assert_project(self.pull_request("feat/parent", self.base), "candidate")
        self.assert_project(self.pull_request("v4.35.0", self.base), "candidate")
        with self.assertRaisesRegex(ValueError, "cannot compare"):
            self.pull_request("feat/parent", "f" * 40)

    def test_pushes_and_dispatch_use_the_triggering_release(self):
        ref = "refs/heads/v4.35.0"
        self.assert_project(self.resolve("push", ref=ref, before=self.base), "controller")
        self.commit_catalog("candidate", ["v4.35.0"])
        self.assert_project(self.resolve("push", ref=ref, before=self.base), "candidate")
        self.assert_project(self.resolve("push", ref=ref, before="0" * 40), "controller")
        self.assert_project(self.resolve("workflow_dispatch", ref=ref), "controller")

    def test_bootstrap_skips_only_apply_to_the_expected_events(self):
        newer = "refs/heads/v4.38.0"
        self.assertEqual(self.resolve("push", ref=newer, before="0" * 40)["reference_project_count"], 0)
        with self.assertRaisesRegex(ValueError, "unknown release target"):
            self.resolve("workflow_dispatch", ref=newer)
        with self.assertRaisesRegex(ValueError, "unknown release target"):
            self.pull_request("v4.34.0", self.base)
        (self.root / "lean-toolchain").write_text("leanprover/lean4:v4.38.0-rc1\n", encoding="utf-8")
        self.assertEqual(self.pull_request("v4.35.0", self.base)["reference_project_count"], 0)
        self.assert_project(self.resolve("workflow_dispatch", ref="v4.35.0"), "controller")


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
