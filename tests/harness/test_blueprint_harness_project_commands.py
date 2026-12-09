from __future__ import annotations

from pathlib import Path
import subprocess
import tempfile
import unittest

from scripts.blueprint_harness_project_commands import (
    discard_untracked_project_manifest,
    project_lake_update_command,
    rewrite_local_blueprint_dependency,
    rewrite_pinned_blueprint_dependency,
    run_project_update_build_generate,
    tracked_project_manifest_path,
)
from tests.harness.project_fixtures import TEST_OFFICIAL_BLUEPRINT_REQUIRE


PACKAGE_ROOT = Path(__file__).resolve().parents[2]
VBP_BUILD_COMMAND = ("lake", "exe", "vbp", "build")


class BlueprintHarnessProjectCommandTests(unittest.TestCase):
    def init_git_repo(self, root: Path) -> None:
        subprocess.run(["git", "init"], cwd=root, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(
            ["git", "config", "commit.gpgsign", "false"],
            cwd=root,
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

    def test_rewrite_local_blueprint_dependency_replaces_official_git_require(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            lakefile = project_dir / "lakefile.lean"
            lakefile.write_text(
                "\n".join(
                    [
                        "import Lake",
                        "open Lake DSL",
                        TEST_OFFICIAL_BLUEPRINT_REQUIRE,
                        "",
                    ]
                ),
                encoding="utf-8",
            )

            result = rewrite_local_blueprint_dependency(project_dir, PACKAGE_ROOT)

            self.assertEqual(result, lakefile)
            text = lakefile.read_text(encoding="utf-8")
            self.assertNotIn(TEST_OFFICIAL_BLUEPRINT_REQUIRE, text)
            self.assertIn(f'require VersoBlueprint from "{PACKAGE_ROOT.resolve()}"', text)

    def test_rewrite_local_blueprint_dependency_accepts_official_repo_with_non_main_ref(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            lakefile = project_dir / "lakefile.lean"
            lakefile.write_text(
                'require VersoBlueprint from git "https://github.com/leanprover/verso-blueprint.git"@"v1.2.3"\n',
                encoding="utf-8",
            )

            rewrite_local_blueprint_dependency(project_dir, PACKAGE_ROOT)

            text = lakefile.read_text(encoding="utf-8")
            self.assertIn('require VersoBlueprint from "', text)
            self.assertNotIn('from git "https://github.com/leanprover/verso-blueprint.git"', text)

    def test_rewrite_local_blueprint_dependency_can_emit_a_portable_relative_path(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            package_root = Path(tmp) / "package"
            project_dir = package_root / "project_template"
            project_dir.mkdir(parents=True)
            lakefile = project_dir / "lakefile.lean"
            lakefile.write_text(f"{TEST_OFFICIAL_BLUEPRINT_REQUIRE}\n", encoding="utf-8")

            rewrite_local_blueprint_dependency(project_dir, package_root, relative=True)

            self.assertEqual(
                lakefile.read_text(encoding="utf-8"),
                'require VersoBlueprint from ".."\n',
            )

    def test_rewrite_local_blueprint_dependency_accepts_relative_checkout(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            lakefile = project_dir / "lakefile.lean"
            lakefile.write_text(
                'import Lake\n\nrequire VersoBlueprint from "../../verso-blueprint"\n\npackage Demo\n',
                encoding="utf-8",
            )

            rewrite_local_blueprint_dependency(project_dir, PACKAGE_ROOT)

            self.assertEqual(
                lakefile.read_text(encoding="utf-8"),
                f'import Lake\n\nrequire VersoBlueprint from "{PACKAGE_ROOT.resolve()}"\n\npackage Demo\n',
            )

    def test_rewrite_local_blueprint_dependency_rejects_absolute_checkout(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            lakefile = project_dir / "lakefile.lean"
            lakefile.write_text(
                'require VersoBlueprint from "/tmp/verso-blueprint"\n',
                encoding="utf-8",
            )

            with self.assertRaisesRegex(SystemExit, "relative `verso-blueprint` checkout"):
                rewrite_local_blueprint_dependency(project_dir, PACKAGE_ROOT)

    def test_rewrite_local_blueprint_dependency_disables_mathlib_header_linter(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            lakefile = project_dir / "lakefile.lean"
            lakefile.write_text(
                "\n".join(
                    [
                        "import Lake",
                        "open Lake DSL",
                        TEST_OFFICIAL_BLUEPRINT_REQUIRE,
                        "",
                        "package Blueprint where",
                        "  leanOptions := #[",
                        "    ⟨`autoImplicit, false⟩,",
                        "    ⟨`weak.linter.mathlibStandardSet, true⟩",
                        "  ]",
                        "",
                    ]
                ),
                encoding="utf-8",
            )

            rewrite_local_blueprint_dependency(project_dir, PACKAGE_ROOT)

            text = lakefile.read_text(encoding="utf-8")
            self.assertIn("    ⟨`weak.linter.style.header, false⟩,\n", text)
            self.assertIn("    ⟨`weak.linter.mathlibStandardSet, true⟩\n", text)

    def test_rewrite_local_blueprint_dependency_does_not_duplicate_header_linter_option(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            lakefile = project_dir / "lakefile.lean"
            lakefile.write_text(
                "\n".join(
                    [
                        TEST_OFFICIAL_BLUEPRINT_REQUIRE,
                        "package Blueprint where",
                        "  leanOptions := #[",
                        "    ⟨`weak.linter.style.header, false⟩,",
                        "    ⟨`weak.linter.mathlibStandardSet, true⟩",
                        "  ]",
                        "",
                    ]
                ),
                encoding="utf-8",
            )

            rewrite_local_blueprint_dependency(project_dir, PACKAGE_ROOT)

            text = lakefile.read_text(encoding="utf-8")
            self.assertEqual(text.count("`weak.linter.style.header"), 1)

    def test_rewrite_local_blueprint_dependency_rejects_unofficial_source(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            lakefile = project_dir / "lakefile.lean"
            lakefile.write_text(
                'require VersoBlueprint from git "https://github.com/example/verso-blueprint.git"@"v1.2.3"\n',
                encoding="utf-8",
            )

            with self.assertRaisesRegex(SystemExit, "approved `VersoBlueprint` Git source"):
                rewrite_local_blueprint_dependency(project_dir, PACKAGE_ROOT)

    def test_rewrite_local_blueprint_dependency_rejects_unexpected_require_shape(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            lakefile = project_dir / "lakefile.lean"
            lakefile.write_text(
                'require VersoBlueprint from git "https://github.com/example/fork"@"main"\n',
                encoding="utf-8",
            )

            with self.assertRaisesRegex(SystemExit, "approved `VersoBlueprint` Git source"):
                rewrite_local_blueprint_dependency(project_dir, PACKAGE_ROOT)

    def test_rewrite_pinned_blueprint_dependency_updates_ref_and_preserves_repo_url(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            lakefile = project_dir / "lakefile.lean"
            lakefile.write_text(
                'require VersoBlueprint from git "https://github.com/leanprover/verso-blueprint.git"@"old-ref"\n',
                encoding="utf-8",
            )

            result_path, previous_ref = rewrite_pinned_blueprint_dependency(project_dir, "v1.2.3")

            self.assertEqual(result_path, lakefile)
            self.assertEqual(previous_ref, "old-ref")
            self.assertEqual(
                lakefile.read_text(encoding="utf-8").strip(),
                'require VersoBlueprint from git "https://github.com/leanprover/verso-blueprint.git"@"v1.2.3"',
            )

    def test_tracked_project_manifest_path_accepts_git_tracked_manifest(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            self.init_git_repo(project_dir)
            manifest = project_dir / "lake-manifest.json"
            manifest.write_text("{}\n", encoding="utf-8")
            subprocess.run(
                ["git", "add", "lake-manifest.json"],
                cwd=project_dir,
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

            self.assertEqual(tracked_project_manifest_path(project_dir), manifest)

    def test_tracked_project_manifest_path_ignores_untracked_manifest(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            self.init_git_repo(project_dir)
            manifest = project_dir / "lake-manifest.json"
            manifest.write_text("{}\n", encoding="utf-8")

            self.assertIsNone(tracked_project_manifest_path(project_dir))

    def test_discard_untracked_project_manifest_removes_generated_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            self.init_git_repo(project_dir)
            manifest = project_dir / "lake-manifest.json"
            manifest.write_text("{}\n", encoding="utf-8")

            discard_untracked_project_manifest(project_dir)

            self.assertFalse(manifest.exists())

    def test_discard_untracked_project_manifest_preserves_tracked_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            self.init_git_repo(project_dir)
            manifest = project_dir / "lake-manifest.json"
            manifest.write_text("{}\n", encoding="utf-8")
            subprocess.run(
                ["git", "add", "lake-manifest.json"],
                cwd=project_dir,
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

            discard_untracked_project_manifest(project_dir)

            self.assertTrue(manifest.exists())

    def test_project_lake_update_command_uses_full_update_when_manifest_is_committed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            self.init_git_repo(project_dir)
            manifest = project_dir / "lake-manifest.json"
            manifest.write_text("{}\n", encoding="utf-8")
            subprocess.run(
                ["git", "add", "lake-manifest.json"],
                cwd=project_dir,
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

            command = project_lake_update_command(PACKAGE_ROOT, project_dir)

            self.assertEqual(command[-2:], ["lake", "update"])

    def test_project_lake_update_command_falls_back_to_full_update_without_tracked_manifest(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            self.init_git_repo(project_dir)

            command = project_lake_update_command(PACKAGE_ROOT, project_dir)

            self.assertEqual(command[-2:], ["lake", "update"])

    def test_run_project_update_build_generate_updates_builds_then_generates(self) -> None:
        import scripts.blueprint_harness_project_commands as commands_mod

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            package_root = root / "pkg"
            project_dir = root / "project"
            package_root.mkdir()
            project_dir.mkdir()
            original_run = commands_mod.run
            original_run_with_heartbeat = commands_mod.run_with_heartbeat
            commands: list[list[str]] = []
            try:
                commands_mod.run = lambda command, *, cwd: commands.append(command)
                commands_mod.run_with_heartbeat = lambda command, *, cwd, label: commands.append(command)
                run_project_update_build_generate(
                    package_root,
                    project_dir,
                    update_project=lambda: commands.append(["lake", "update"]),
                    build_command=("lake", "build"),
                    generate_command=VBP_BUILD_COMMAND,
                    format_command=lambda command: [*command, "--formatted"],
                    skip_build=False,
                )
            finally:
                commands_mod.run = original_run
                commands_mod.run_with_heartbeat = original_run_with_heartbeat

        self.assertEqual(
            commands,
            [
                ["lake", "update"],
                [str(package_root / "scripts" / "lean-low-priority"), "lake", "build", "--formatted"],
                [str(package_root / "scripts" / "lean-low-priority"), *VBP_BUILD_COMMAND, "--formatted"],
            ],
        )

    def test_run_project_update_build_generate_can_skip_build(self) -> None:
        import scripts.blueprint_harness_project_commands as commands_mod

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            package_root = root / "pkg"
            project_dir = root / "project"
            package_root.mkdir()
            project_dir.mkdir()
            original_run = commands_mod.run
            original_run_with_heartbeat = commands_mod.run_with_heartbeat
            commands: list[list[str]] = []
            try:
                commands_mod.run = lambda command, *, cwd: commands.append(command)
                commands_mod.run_with_heartbeat = lambda command, *, cwd, label: commands.append(command)
                run_project_update_build_generate(
                    package_root,
                    project_dir,
                    update_project=lambda: commands.append(["lake", "update"]),
                    build_command=("lake", "build"),
                    generate_command=VBP_BUILD_COMMAND,
                    format_command=list,
                    skip_build=True,
                )
            finally:
                commands_mod.run = original_run
                commands_mod.run_with_heartbeat = original_run_with_heartbeat

        self.assertEqual(
            commands,
            [
                ["lake", "update"],
                [str(package_root / "scripts" / "lean-low-priority"), *VBP_BUILD_COMMAND],
            ],
        )

    def test_seed_lake_packages_from_root_clones_only_committed_objects(self) -> None:
        from scripts.blueprint_harness_project_commands import seed_lake_packages_from_root

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            package_root = root / "pkg"
            project_dir = root / "project"
            verso_src = package_root / ".lake" / "packages" / "verso"
            verso_src.mkdir(parents=True)
            self.init_git_repo(verso_src)
            subprocess.run(["git", "config", "user.name", "Test User"], cwd=verso_src, check=True)
            subprocess.run(["git", "config", "user.email", "test@example.com"], cwd=verso_src, check=True)
            (verso_src / "Value.lean").write_text("def x := 1\n", encoding="utf-8")
            subprocess.run(
                ["git", "add", "Value.lean"],
                cwd=verso_src,
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            subprocess.run(
                ["git", "commit", "-m", "init"],
                cwd=verso_src,
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            subprocess.run(
                ["git", "remote", "add", "origin", "https://example.invalid/verso.git"],
                cwd=verso_src,
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            # Dirty tracked edit, untracked file, and nested .lake must NOT leak into the seed.
            (verso_src / "Value.lean").write_text("def x := 99\n", encoding="utf-8")
            (verso_src / "Untracked.lean").write_text("def bad := 0\n", encoding="utf-8")
            (verso_src / ".lake" / "build").mkdir(parents=True)
            (verso_src / ".lake" / "build" / "dummy").write_text("x", encoding="utf-8")

            # Existing package in project_dir must be preserved untouched; non-git dir skipped.
            (package_root / ".lake" / "packages" / "non_git").mkdir(parents=True)
            (package_root / ".lake" / "packages" / "existing").mkdir(parents=True)
            self.init_git_repo(package_root / ".lake" / "packages" / "existing")
            (project_dir / ".lake" / "packages" / "existing").mkdir(parents=True)
            (project_dir / ".lake" / "packages" / "existing" / "src.lean").write_text("keep\n", encoding="utf-8")

            import os
            from scripts import blueprint_harness_project_commands as project_cmds

            clone_commands: list[list[str]] = []
            original_run = project_cmds.subprocess.run

            def recording_run(cmd, *args, **kwargs):
                if isinstance(cmd, (list, tuple)) and len(cmd) >= 2 and cmd[0] == "git" and cmd[1] == "clone":
                    clone_commands.append(list(cmd))
                return original_run(cmd, *args, **kwargs)

            project_cmds.subprocess.run = recording_run
            try:
                seeded = seed_lake_packages_from_root(package_root, project_dir)
            finally:
                project_cmds.subprocess.run = original_run

            self.assertEqual(seeded, ["verso"])
            self.assertEqual(len(clone_commands), 1)
            self.assertNotIn("--local", clone_commands[0])
            self.assertNotIn("-l", clone_commands[0])
            seeded_verso = project_dir / ".lake" / "packages" / "verso"
            self.assertEqual((seeded_verso / "Value.lean").read_text(encoding="utf-8"), "def x := 1\n")
            self.assertFalse((seeded_verso / "Untracked.lean").exists())
            self.assertFalse((seeded_verso / ".lake").exists())
            self.assertFalse((project_dir / ".lake" / "packages" / "non_git").exists())
            remote_url = subprocess.check_output(
                ["git", "-C", str(seeded_verso), "config", "--get", "remote.origin.url"],
                text=True,
            ).strip()
            self.assertEqual(remote_url, "https://example.invalid/verso.git")
            self.assertEqual(
                (project_dir / ".lake" / "packages" / "existing" / "src.lean").read_text(encoding="utf-8"),
                "keep\n",
            )
            self.assertEqual(seed_lake_packages_from_root(package_root, package_root), [])

            shm = Path("/dev/shm")
            if shm.is_dir() and os.access(shm, os.W_OK) and os.stat(shm).st_dev != os.stat(package_root).st_dev:
                with tempfile.TemporaryDirectory(dir=shm) as cross_tmp:
                    cross_project = Path(cross_tmp) / "project"
                    cross_seeded = seed_lake_packages_from_root(package_root, cross_project)
                    self.assertEqual(cross_seeded, ["existing", "verso"])
                    self.assertEqual(
                        (cross_project / ".lake" / "packages" / "verso" / "Value.lean").read_text(encoding="utf-8"),
                        "def x := 1\n",
                    )

    def test_seed_lake_packages_from_root_preserves_partial_clone_promisor_for_older_pin(self) -> None:
        from scripts.blueprint_harness_project_commands import seed_lake_packages_from_root

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            remote = root / "remote.git"
            work = root / "work"
            package_root = root / "pkg"
            project_dir = root / "project"
            work.mkdir()
            self.init_git_repo(work)
            subprocess.run(["git", "config", "user.name", "Test User"], cwd=work, check=True)
            subprocess.run(["git", "config", "user.email", "test@example.com"], cwd=work, check=True)
            (work / "Value.lean").write_text("def v := 1\n", encoding="utf-8")
            subprocess.run(["git", "add", "Value.lean"], cwd=work, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            subprocess.run(["git", "commit", "-m", "v1"], cwd=work, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            first_commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=work, text=True).strip()
            (work / "Value.lean").write_text("def v := 2\n", encoding="utf-8")
            subprocess.run(["git", "add", "Value.lean"], cwd=work, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            subprocess.run(["git", "commit", "-m", "v2"], cwd=work, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

            subprocess.run(
                ["git", "clone", "--bare", "--quiet", str(work), str(remote)],
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            subprocess.run(["git", "-C", str(remote), "config", "uploadpack.allowFilter", "true"], check=True)

            donor = package_root / ".lake" / "packages" / "dep"
            donor.parent.mkdir(parents=True)
            subprocess.run(
                ["git", "clone", "--filter=tree:0", "--quiet", f"file://{remote}", str(donor)],
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

            seeded = seed_lake_packages_from_root(package_root, project_dir)
            self.assertEqual(seeded, ["dep"])
            seeded_dep = project_dir / ".lake" / "packages" / "dep"
            # Checking out the older commit requires fetching the missing tree from the promisor remote.
            subprocess.run(
                ["git", "-C", str(seeded_dep), "checkout", "--quiet", first_commit],
                check=True,
            )
            self.assertEqual((seeded_dep / "Value.lean").read_text(encoding="utf-8"), "def v := 1\n")
