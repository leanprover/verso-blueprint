from __future__ import annotations

import json
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

from scripts.blueprint_harness_branches import active_release_branch
from scripts.blueprint_harness_project_commands import OFFICIAL_BLUEPRINT_REQUIRE_PATTERN
from scripts.blueprint_harness_releases import lean_release_family, lean_release_subversion
import scripts.blueprint_harness_toolchains as toolchains_mod
from tests.harness.release_fixtures import (
    SAMPLE_DEFAULT_RC_REF,
    SAMPLE_DEFAULT_RELEASE,
    SAMPLE_NEXT_RC,
    SAMPLE_NEXT_RC_REF,
    SAMPLE_NEXT_RELEASE,
    SAMPLE_PREVIOUS_RELEASE,
    lean_toolchain,
    official_blueprint_require,
    official_verso_slides_require,
    official_verso_require,
)


PACKAGE_ROOT = Path(__file__).resolve().parents[2]


class BlueprintHarnessToolchainTests(unittest.TestCase):
    def write(self, path: Path, text: str) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def test_normalize_lean_release_ref_accepts_short_numeric_version(self) -> None:
        self.assertEqual(
            toolchains_mod.normalize_lean_release_ref(SAMPLE_DEFAULT_RELEASE.removeprefix("v")),
            SAMPLE_DEFAULT_RELEASE,
        )
        self.assertEqual(
            toolchains_mod.normalize_lean_release_ref(lean_toolchain(SAMPLE_DEFAULT_RELEASE)),
            SAMPLE_DEFAULT_RELEASE,
        )

    def test_rewrite_pinned_verso_dependency_replaces_official_git_require(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            lakefile = project_dir / "lakefile.lean"
            lakefile.write_text(
                '\n'.join(
                    [
                        "import Lake",
                        "open Lake DSL",
                        'require verso from git "https://github.com/leanprover/verso"@"main"',
                        "",
                    ]
                ),
                encoding="utf-8",
            )

            result, previous_ref = toolchains_mod.rewrite_pinned_verso_dependency(project_dir, SAMPLE_DEFAULT_RELEASE)

            self.assertEqual(result, lakefile)
            self.assertEqual(previous_ref, "main")
            self.assertIn(official_verso_require(SAMPLE_DEFAULT_RELEASE), lakefile.read_text(encoding="utf-8"))

    def test_rewrite_pinned_verso_slides_dependency_replaces_official_git_require(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project_dir = Path(tmp)
            lakefile = project_dir / "lakefile.lean"
            lakefile.write_text(
                '\n'.join(
                    [
                        "import Lake",
                        "open Lake DSL",
                        (
                            'require «verso-slides» from git "https://github.com/leanprover/verso-slides"'
                            '@"main"'
                        ),
                        "",
                    ]
                ),
                encoding="utf-8",
            )

            result, previous_ref = toolchains_mod.rewrite_pinned_verso_slides_dependency(
                project_dir, SAMPLE_NEXT_RELEASE
            )

            self.assertEqual(result, lakefile)
            self.assertEqual(previous_ref, "main")
            self.assertIn(official_verso_slides_require(SAMPLE_NEXT_RELEASE), lakefile.read_text(encoding="utf-8"))

    def test_bump_toolchain_checkout_updates_managed_files_and_preserves_inherited_dependencies(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            package_root = Path(tmp)
            root_lakefile = "\n".join(
                [
                    "import Lake",
                    "open Lake DSL",
                    'require verso from git "https://github.com/leanprover/verso"@"main"',
                    'require «verso-slides» from git "https://github.com/leanprover/verso-slides"@"main"',
                    'require proofwidgets from git "https://github.com/leanprover-community/ProofWidgets4"@"v0.0.92"',
                    "",
                ]
            )
            template_lakefile = "\n".join(
                [
                    "import Lake",
                    "open Lake DSL",
                    official_blueprint_require(SAMPLE_PREVIOUS_RELEASE),
                    "",
                ]
            )
            preview_lakefile = "\n".join(
                [
                    "import Lake",
                    "open Lake DSL",
                    'require VersoBlueprint from "../../../"',
                    "",
                ]
            )

            self.write(package_root / "lean-toolchain", lean_toolchain(SAMPLE_DEFAULT_RC_REF))
            self.write(package_root / "lakefile.lean", root_lakefile)
            self.write(package_root / "project_template" / "lean-toolchain", f"{lean_toolchain(SAMPLE_DEFAULT_RC_REF)}\n")
            self.write(package_root / "project_template" / "lakefile.lean", template_lakefile)
            self.write(
                package_root / "tests" / "test_blueprints" / "preview_runtime_showcase" / "lean-toolchain",
                f"{lean_toolchain(SAMPLE_DEFAULT_RC_REF)}\n",
            )
            self.write(
                package_root / "tests" / "test_blueprints" / "preview_runtime_showcase" / "lakefile.lean",
                preview_lakefile,
            )

            originals = {
                "resolve_remote_verso_tag_oid": toolchains_mod.resolve_remote_verso_tag_oid,
                "resolve_remote_verso_slides_tag_oid": toolchains_mod.resolve_remote_verso_slides_tag_oid,
                "run": toolchains_mod.run,
            }
            commands: list[tuple[list[str], Path]] = []
            try:
                toolchains_mod.resolve_remote_verso_tag_oid = lambda _package_root, _ref: "deadbeef"
                toolchains_mod.resolve_remote_verso_slides_tag_oid = lambda _package_root, _ref: "feedface"
                toolchains_mod.run = lambda command, *, cwd: commands.append((command, cwd))

                result = toolchains_mod.bump_toolchain_checkout(
                    package_root,
                    SAMPLE_DEFAULT_RELEASE.removeprefix("v"),
                    validate=False,
                )
            finally:
                for name, value in originals.items():
                    setattr(toolchains_mod, name, value)

            self.assertEqual(result.lean_ref, SAMPLE_DEFAULT_RELEASE)
            self.assertEqual(result.verso_ref, SAMPLE_DEFAULT_RELEASE)
            self.assertEqual(result.verso_slides_ref, SAMPLE_DEFAULT_RELEASE)
            self.assertEqual(
                (package_root / "lean-toolchain").read_text(encoding="utf-8"),
                lean_toolchain(SAMPLE_DEFAULT_RELEASE),
            )
            self.assertEqual(
                (package_root / "project_template" / "lean-toolchain").read_text(encoding="utf-8"),
                f"{lean_toolchain(SAMPLE_DEFAULT_RELEASE)}\n",
            )
            self.assertEqual(
                (package_root / "tests" / "test_blueprints" / "preview_runtime_showcase" / "lean-toolchain").read_text(
                    encoding="utf-8"
                ),
                f"{lean_toolchain(SAMPLE_DEFAULT_RELEASE)}\n",
            )
            self.assertIn(
                official_verso_require(SAMPLE_DEFAULT_RELEASE),
                (package_root / "lakefile.lean").read_text(encoding="utf-8"),
            )
            self.assertIn(
                official_verso_slides_require(SAMPLE_DEFAULT_RELEASE),
                (package_root / "lakefile.lean").read_text(encoding="utf-8"),
            )
            template_text = (package_root / "project_template" / "lakefile.lean").read_text(encoding="utf-8")
            self.assertNotIn("require verso", template_text)
            self.assertIn(official_blueprint_require(SAMPLE_DEFAULT_RELEASE), template_text)
            preview_text = (
                package_root / "tests" / "test_blueprints" / "preview_runtime_showcase" / "lakefile.lean"
            ).read_text(encoding="utf-8")
            self.assertIn(
                'require VersoBlueprint from "../../../"',
                preview_text,
            )
            self.assertNotIn(
                "require verso",
                preview_text,
            )
            expected_script = str(package_root / "scripts" / "lean-low-priority")
            self.assertEqual(
                commands,
                [
                    ([expected_script, "lake", "update"], package_root),
                    ([expected_script, "lake", "update"], package_root / "project_template"),
                    (
                        [expected_script, "lake", "update"],
                        package_root / "tests" / "test_blueprints" / "preview_runtime_showcase",
                    ),
                ],
            )

    def test_bump_toolchain_checkout_accepts_release_candidate_name(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            package_root = Path(tmp)
            root_lakefile = (
                f"{official_verso_require(SAMPLE_DEFAULT_RELEASE)}\n"
                f"{official_verso_slides_require(SAMPLE_DEFAULT_RELEASE)}\n"
            )
            template_lakefile = f"{official_blueprint_require(SAMPLE_DEFAULT_RELEASE)}\n"
            preview_lakefile = 'require VersoBlueprint from "../../../"\n'

            self.write(package_root / "lean-toolchain", lean_toolchain(SAMPLE_DEFAULT_RELEASE))
            self.write(package_root / "lakefile.lean", root_lakefile)
            self.write(package_root / "project_template" / "lean-toolchain", f"{lean_toolchain(SAMPLE_DEFAULT_RELEASE)}\n")
            self.write(package_root / "project_template" / "lakefile.lean", template_lakefile)
            self.write(
                package_root / "tests" / "test_blueprints" / "preview_runtime_showcase" / "lean-toolchain",
                f"{lean_toolchain(SAMPLE_DEFAULT_RELEASE)}\n",
            )
            self.write(
                package_root / "tests" / "test_blueprints" / "preview_runtime_showcase" / "lakefile.lean",
                preview_lakefile,
            )

            originals = {
                "resolve_remote_verso_tag_oid": toolchains_mod.resolve_remote_verso_tag_oid,
                "resolve_remote_verso_slides_tag_oid": toolchains_mod.resolve_remote_verso_slides_tag_oid,
                "run": toolchains_mod.run,
            }
            commands: list[tuple[list[str], Path]] = []
            try:
                toolchains_mod.resolve_remote_verso_tag_oid = lambda _package_root, _ref: "deadbeef"
                toolchains_mod.resolve_remote_verso_slides_tag_oid = lambda _package_root, _ref: "feedface"
                toolchains_mod.run = lambda command, *, cwd: commands.append((command, cwd))

                result = toolchains_mod.bump_toolchain_checkout(
                    package_root,
                    SAMPLE_NEXT_RC,
                    validate=False,
                )
            finally:
                for name, value in originals.items():
                    setattr(toolchains_mod, name, value)

            self.assertEqual(result.lean_ref, SAMPLE_NEXT_RC_REF)
            self.assertEqual(result.toolchain_spec, lean_toolchain(SAMPLE_NEXT_RC_REF))
            self.assertEqual(result.verso_ref, SAMPLE_NEXT_RC_REF)
            self.assertEqual(result.verso_tag_oid, "deadbeef")
            self.assertEqual(result.verso_slides_ref, SAMPLE_NEXT_RC_REF)
            self.assertEqual(result.verso_slides_tag_oid, "feedface")
            self.assertEqual(
                (package_root / "lean-toolchain").read_text(encoding="utf-8"),
                lean_toolchain(SAMPLE_NEXT_RC_REF),
            )
            self.assertIn(
                official_verso_require(SAMPLE_NEXT_RC_REF),
                (package_root / "lakefile.lean").read_text(encoding="utf-8"),
            )
            self.assertIn(
                official_verso_slides_require(SAMPLE_NEXT_RC_REF),
                (package_root / "lakefile.lean").read_text(encoding="utf-8"),
            )
            self.assertIn(
                official_blueprint_require(SAMPLE_NEXT_RELEASE),
                (package_root / "project_template" / "lakefile.lean").read_text(encoding="utf-8"),
            )
            self.assertEqual(len(commands), 3)

    def test_bump_toolchain_checkout_rejects_missing_matching_verso_tag(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            package_root = Path(tmp)
            self.write(package_root / "lean-toolchain", lean_toolchain(SAMPLE_DEFAULT_RC_REF))
            self.write(
                package_root / "lakefile.lean",
                'require verso from git "https://github.com/leanprover/verso"@"main"\n',
                # The matching tag check happens before either managed dependency is rewritten.
            )
            self.write(package_root / "project_template" / "lean-toolchain", f"{lean_toolchain(SAMPLE_DEFAULT_RC_REF)}\n")
            self.write(
                package_root / "project_template" / "lakefile.lean",
                f"{official_blueprint_require(SAMPLE_PREVIOUS_RELEASE)}\n",
            )
            self.write(
                package_root / "tests" / "test_blueprints" / "preview_runtime_showcase" / "lean-toolchain",
                f"{lean_toolchain(SAMPLE_DEFAULT_RC_REF)}\n",
            )
            self.write(
                package_root / "tests" / "test_blueprints" / "preview_runtime_showcase" / "lakefile.lean",
                'require VersoBlueprint from "../../../"\n',
            )

            original = toolchains_mod.resolve_remote_verso_tag_oid
            try:
                toolchains_mod.resolve_remote_verso_tag_oid = lambda _package_root, _ref: None
                with self.assertRaisesRegex(SystemExit, "no matching `verso` tag"):
                    toolchains_mod.bump_toolchain_checkout(package_root, SAMPLE_DEFAULT_RELEASE, validate=False)
            finally:
                toolchains_mod.resolve_remote_verso_tag_oid = original

    def test_bump_toolchain_checkout_rejects_missing_matching_verso_slides_tag(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            package_root = Path(tmp)
            original_verso = toolchains_mod.resolve_remote_verso_tag_oid
            original_slides = toolchains_mod.resolve_remote_verso_slides_tag_oid
            try:
                toolchains_mod.resolve_remote_verso_tag_oid = lambda _package_root, _ref: "deadbeef"
                toolchains_mod.resolve_remote_verso_slides_tag_oid = lambda _package_root, _ref: None
                with self.assertRaisesRegex(SystemExit, "no matching `verso-slides` tag"):
                    toolchains_mod.bump_toolchain_checkout(package_root, SAMPLE_DEFAULT_RELEASE, validate=False)
            finally:
                toolchains_mod.resolve_remote_verso_tag_oid = original_verso
                toolchains_mod.resolve_remote_verso_slides_tag_oid = original_slides

    def test_project_template_blueprint_dependency_tracks_active_release_branch(self) -> None:
        text = (PACKAGE_ROOT / "project_template" / "lakefile.lean").read_text(encoding="utf-8")
        match = next(OFFICIAL_BLUEPRINT_REQUIRE_PATTERN.finditer(text), None)

        self.assertIsNotNone(match)
        assert match is not None
        self.assertEqual(match.group("ref"), active_release_branch(PACKAGE_ROOT))

    def test_bump_toolchain_checkout_manages_all_direct_dependencies(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            package_root = Path(tmp)
            initial_cast_sha = "a" * 40
            initial_rosetta_sha = "b" * 40
            updated_cast_sha = "c" * 40
            updated_rosetta_sha = "d" * 40
            root_lakefile = "\n".join(
                [
                    "import Lake",
                    "open Lake DSL",
                    'require verso from git "https://github.com/leanprover/verso"@"main"',
                    'require «verso-slides» from git "https://github.com/leanprover/verso-slides"@"main"',
                    'require subverso from git "https://github.com/leanprover/subverso"@"verso-v4.28.0"',
                    'require proofwidgets from git "https://github.com/leanprover-community/ProofWidgets4"@"v0.0.119"',
                    'require lean_vir from git "https://github.com/ejgallego/lean-vir"@"v4.28.0"',
                    f'require «verso-cast» from git "https://github.com/ejgallego/verso-cast"@"{initial_cast_sha}"',
                    f'require rosetta from git "https://github.com/ejgallego/rosetta"@"{initial_rosetta_sha}"',
                    f'require «verso-rosetta» from git "https://github.com/ejgallego/rosetta"@"{initial_rosetta_sha}" / "verso"',
                    "",
                    "package VersoBlueprint where",
                    "",
                ]
            )
            self.write(package_root / "lean-toolchain", lean_toolchain(SAMPLE_DEFAULT_RC_REF))
            self.write(package_root / "lakefile.lean", root_lakefile)
            self.write(package_root / "project_template" / "lean-toolchain", f"{lean_toolchain(SAMPLE_DEFAULT_RC_REF)}\n")
            self.write(
                package_root / "project_template" / "lakefile.lean",
                f"{official_blueprint_require(SAMPLE_PREVIOUS_RELEASE)}\n",
            )
            for fixture in ("preview_runtime_showcase", "visual_inspection"):
                self.write(
                    package_root / "tests" / "test_blueprints" / fixture / "lean-toolchain",
                    f"{lean_toolchain(SAMPLE_DEFAULT_RC_REF)}\n",
                )
                self.write(
                    package_root / "tests" / "test_blueprints" / fixture / "lakefile.lean",
                    'require VersoBlueprint from "../../../"\n',
                )

            originals = {
                "resolve_remote_verso_tag_oid": toolchains_mod.resolve_remote_verso_tag_oid,
                "resolve_remote_verso_slides_tag_oid": toolchains_mod.resolve_remote_verso_slides_tag_oid,
                "resolve_remote_subverso_tag_oid": toolchains_mod.resolve_remote_subverso_tag_oid,
                "resolve_remote_proofwidgets_tag_oid": toolchains_mod.resolve_remote_proofwidgets_tag_oid,
                "resolve_remote_lean_vir_tag_oid": toolchains_mod.resolve_remote_lean_vir_tag_oid,
                "resolve_remote_verso_cast_tag_oid": toolchains_mod.resolve_remote_verso_cast_tag_oid,
                "resolve_remote_rosetta_tag_oid": toolchains_mod.resolve_remote_rosetta_tag_oid,
                "run": toolchains_mod.run,
            }
            commands: list[tuple[list[str], Path]] = []
            try:
                toolchains_mod.resolve_remote_verso_tag_oid = lambda _root, _ref: "1111"
                toolchains_mod.resolve_remote_verso_slides_tag_oid = lambda _root, _ref: "2222"
                toolchains_mod.resolve_remote_subverso_tag_oid = lambda _root, _ref: "3333"
                toolchains_mod.resolve_remote_proofwidgets_tag_oid = lambda _root, _ref: "4444"
                toolchains_mod.resolve_remote_lean_vir_tag_oid = lambda _root, _ref: "5555"
                toolchains_mod.resolve_remote_verso_cast_tag_oid = lambda _root, ref: ref
                toolchains_mod.resolve_remote_rosetta_tag_oid = lambda _root, ref: ref
                toolchains_mod.run = lambda command, *, cwd: commands.append((command, cwd))

                # Omitting --verso-cast-ref and --rosetta-ref preserves existing pins.
                preserved = toolchains_mod.bump_toolchain_checkout(
                    package_root,
                    SAMPLE_DEFAULT_RELEASE,
                    proofwidgets_ref="v0.0.120",
                    validate=False,
                )
                self.assertEqual(preserved.subverso_ref, f"verso-{SAMPLE_DEFAULT_RELEASE}")
                self.assertEqual(preserved.proofwidgets_ref, "v0.0.120")
                self.assertEqual(preserved.lean_vir_ref, SAMPLE_DEFAULT_RELEASE)
                self.assertEqual(preserved.verso_cast_ref, initial_cast_sha)
                self.assertIsNone(preserved.verso_cast_tag_oid)
                self.assertEqual(preserved.rosetta_ref, initial_rosetta_sha)
                self.assertIsNone(preserved.rosetta_tag_oid)
                lakefile_text = (package_root / "lakefile.lean").read_text(encoding="utf-8")
                self.assertIn(
                    f'require subverso from git "https://github.com/leanprover/subverso"@"verso-{SAMPLE_DEFAULT_RELEASE}"',
                    lakefile_text,
                )
                self.assertIn(
                    'require proofwidgets from git "https://github.com/leanprover-community/ProofWidgets4"@"v0.0.120"',
                    lakefile_text,
                )
                self.assertIn(
                    f'require lean_vir from git "https://github.com/leanprover/lean-vir"@"{SAMPLE_DEFAULT_RELEASE}"',
                    lakefile_text,
                )
                self.assertIn(
                    f'require «verso-cast» from git "https://github.com/ejgallego/verso-cast"@"{initial_cast_sha}"',
                    lakefile_text,
                )
                self.assertIn(
                    f'require rosetta from git "https://github.com/ejgallego/rosetta"@"{initial_rosetta_sha}"',
                    lakefile_text,
                )
                self.assertIn(
                    f'require «verso-rosetta» from git "https://github.com/ejgallego/rosetta"@"{initial_rosetta_sha}" / "verso"',
                    lakefile_text,
                )

                # Explicit --verso-cast-ref and --rosetta-ref rewrite verso-cast, rosetta,
                # and «verso-rosetta» (keeping / "verso") and refresh all managed manifests.
                commands.clear()
                updated = toolchains_mod.bump_toolchain_checkout(
                    package_root,
                    SAMPLE_DEFAULT_RELEASE,
                    verso_cast_ref=updated_cast_sha,
                    rosetta_ref=updated_rosetta_sha,
                    validate=False,
                )
            finally:
                for name, value in originals.items():
                    setattr(toolchains_mod, name, value)

            self.assertEqual(updated.verso_cast_ref, updated_cast_sha)
            self.assertEqual(updated.verso_cast_tag_oid, updated_cast_sha)
            self.assertEqual(updated.rosetta_ref, updated_rosetta_sha)
            self.assertEqual(updated.rosetta_tag_oid, updated_rosetta_sha)
            updated_lakefile = (package_root / "lakefile.lean").read_text(encoding="utf-8")
            self.assertIn(
                f'require «verso-cast» from git "https://github.com/ejgallego/verso-cast"@"{updated_cast_sha}"',
                updated_lakefile,
            )
            self.assertIn(
                f'require rosetta from git "https://github.com/ejgallego/rosetta"@"{updated_rosetta_sha}"',
                updated_lakefile,
            )
            self.assertIn(
                f'require «verso-rosetta» from git "https://github.com/ejgallego/rosetta"@"{updated_rosetta_sha}" / "verso"\n\npackage VersoBlueprint where\n',
                updated_lakefile,
            )
            expected_script = str(package_root / "scripts" / "lean-low-priority")
            self.assertEqual(
                commands,
                [
                    ([expected_script, "lake", "update"], package_root),
                    ([expected_script, "lake", "update"], package_root / "project_template"),
                    (
                        [expected_script, "lake", "update"],
                        package_root / "tests" / "test_blueprints" / "preview_runtime_showcase",
                    ),
                    (
                        [expected_script, "lake", "update"],
                        package_root / "tests" / "test_blueprints" / "visual_inspection",
                    ),
                ],
            )

    def test_bump_toolchain_checkout_rejects_missing_verso_cast_and_rosetta_refs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            package_root = Path(tmp)
            original_lakefile = "\n".join(
                [
                    f"{official_verso_require(SAMPLE_DEFAULT_RELEASE)}",
                    f"{official_verso_slides_require(SAMPLE_DEFAULT_RELEASE)}",
                    'require «verso-cast» from git "https://github.com/ejgallego/verso-cast"@"v4.37.0"',
                    'require rosetta from git "https://github.com/ejgallego/rosetta"@"v4.37.0"',
                    'require «verso-rosetta» from git "https://github.com/ejgallego/rosetta"@"v4.37.0" / "verso"',
                    "",
                ]
            )
            self.write(package_root / "lean-toolchain", lean_toolchain(SAMPLE_DEFAULT_RELEASE))
            self.write(package_root / "lakefile.lean", original_lakefile)

            originals = {
                "resolve_remote_verso_tag_oid": toolchains_mod.resolve_remote_verso_tag_oid,
                "resolve_remote_verso_slides_tag_oid": toolchains_mod.resolve_remote_verso_slides_tag_oid,
                "resolve_remote_verso_cast_tag_oid": toolchains_mod.resolve_remote_verso_cast_tag_oid,
                "resolve_remote_rosetta_tag_oid": toolchains_mod.resolve_remote_rosetta_tag_oid,
            }
            try:
                toolchains_mod.resolve_remote_verso_tag_oid = lambda _root, _ref: "1111"
                toolchains_mod.resolve_remote_verso_slides_tag_oid = lambda _root, _ref: "2222"
                toolchains_mod.resolve_remote_verso_cast_tag_oid = lambda _root, _ref: None
                toolchains_mod.resolve_remote_rosetta_tag_oid = lambda _root, _ref: None

                with self.assertRaisesRegex(SystemExit, "no matching `verso-cast` tag or commit.*commit SHA"):
                    toolchains_mod.bump_toolchain_checkout(
                        package_root,
                        SAMPLE_DEFAULT_RELEASE,
                        verso_cast_ref="v9.99.0",
                        validate=False,
                    )
                with self.assertRaisesRegex(SystemExit, "no matching `rosetta` tag or commit.*commit SHA"):
                    toolchains_mod.bump_toolchain_checkout(
                        package_root,
                        SAMPLE_DEFAULT_RELEASE,
                        rosetta_ref="v9.99.0",
                        validate=False,
                    )
            finally:
                for name, value in originals.items():
                    setattr(toolchains_mod, name, value)

            self.assertEqual((package_root / "lakefile.lean").read_text(encoding="utf-8"), original_lakefile)

            # Reject a mismatched «verso-rosetta» source instead of leaving rosetta and «verso-rosetta» out of sync.
            self.write(
                package_root / "lakefile.lean",
                "\n".join(
                    [
                        'require rosetta from git "https://github.com/ejgallego/rosetta"@"v4.37.0"',
                        'require «verso-rosetta» from git "https://github.com/example/fork"@"v4.37.0" / "verso"',
                        "",
                    ]
                ),
            )
            with self.assertRaisesRegex(SystemExit, "verso-rosetta"):
                toolchains_mod.rewrite_pinned_rosetta_dependency(package_root, "v4.38.0-rc2")

    def test_bump_toolchain_checkout_preserves_lean_vir_commit_sha_unless_overridden(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            package_root = Path(tmp)
            existing_vir_sha = "7d3e04ca4797ccbe4f8e8b8f7163cdb0847593a3"
            updated_vir_sha = "e" * 40
            root_lakefile = "\n".join(
                [
                    "import Lake",
                    "open Lake DSL",
                    'require verso from git "https://github.com/leanprover/verso"@"main"',
                    'require «verso-slides» from git "https://github.com/leanprover/verso-slides"@"main"',
                    f'require lean_vir from git "https://github.com/leanprover/lean-vir"@"{existing_vir_sha}"',
                    "",
                    "package VersoBlueprint where",
                    "",
                ]
            )
            self.write(package_root / "lean-toolchain", lean_toolchain(SAMPLE_DEFAULT_RC_REF))
            self.write(package_root / "lakefile.lean", root_lakefile)
            self.write(package_root / "project_template" / "lean-toolchain", f"{lean_toolchain(SAMPLE_DEFAULT_RC_REF)}\n")
            self.write(
                package_root / "project_template" / "lakefile.lean",
                f"{official_blueprint_require(SAMPLE_PREVIOUS_RELEASE)}\n",
            )

            originals = {
                "resolve_remote_verso_tag_oid": toolchains_mod.resolve_remote_verso_tag_oid,
                "resolve_remote_verso_slides_tag_oid": toolchains_mod.resolve_remote_verso_slides_tag_oid,
                "resolve_remote_lean_vir_tag_oid": toolchains_mod.resolve_remote_lean_vir_tag_oid,
                "run": toolchains_mod.run,
            }
            vir_lookups: list[str] = []
            try:
                toolchains_mod.resolve_remote_verso_tag_oid = lambda _root, _ref: "1111"
                toolchains_mod.resolve_remote_verso_slides_tag_oid = lambda _root, _ref: "2222"

                def fake_vir_lookup(_root: Path, ref: str) -> str:
                    vir_lookups.append(ref)
                    return ref

                toolchains_mod.resolve_remote_lean_vir_tag_oid = fake_vir_lookup
                toolchains_mod.run = lambda _command, *, cwd: None

                # Omitting --lean-vir-ref preserves an existing commit-SHA pin even if
                # upstream has a matching toolchain tag (never downgrades a SHA pin).
                preserved = toolchains_mod.bump_toolchain_checkout(
                    package_root,
                    SAMPLE_DEFAULT_RELEASE,
                    validate=False,
                )
                self.assertEqual(preserved.lean_vir_ref, existing_vir_sha)
                self.assertIsNone(preserved.lean_vir_tag_oid)
                self.assertEqual(vir_lookups, [])
                self.assertIn(
                    f'require lean_vir from git "https://github.com/leanprover/lean-vir"@"{existing_vir_sha}"\n\npackage VersoBlueprint where\n',
                    (package_root / "lakefile.lean").read_text(encoding="utf-8"),
                )

                # Explicit --lean-vir-ref overrides the SHA pin cleanly.
                overridden = toolchains_mod.bump_toolchain_checkout(
                    package_root,
                    SAMPLE_DEFAULT_RELEASE,
                    lean_vir_ref=updated_vir_sha,
                    validate=False,
                )
                self.assertEqual(overridden.lean_vir_ref, updated_vir_sha)
                self.assertEqual(overridden.lean_vir_tag_oid, updated_vir_sha)
                self.assertEqual(vir_lookups, [updated_vir_sha])
                self.assertIn(
                    f'require lean_vir from git "https://github.com/leanprover/lean-vir"@"{updated_vir_sha}"\n\npackage VersoBlueprint where\n',
                    (package_root / "lakefile.lean").read_text(encoding="utf-8"),
                )
            finally:
                for name, value in originals.items():
                    setattr(toolchains_mod, name, value)

    def test_root_release_dependencies_track_managed_release_pins(self) -> None:
        manifest = json.loads((PACKAGE_ROOT / "lake-manifest.json").read_text(encoding="utf-8"))
        manifest_refs = {
            package["name"]: package["inputRev"]
            for package in manifest["packages"]
            if package["type"] == "git"
        }
        lean_ref = toolchains_mod.normalize_lean_release_ref(
            (PACKAGE_ROOT / "lean-toolchain").read_text(encoding="utf-8")
        )

        verso_ref = toolchains_mod.current_pinned_release_dependency_ref(PACKAGE_ROOT, toolchains_mod.VERSO_DEPENDENCY)
        slides_ref = toolchains_mod.current_pinned_release_dependency_ref(
            PACKAGE_ROOT, toolchains_mod.VERSO_SLIDES_DEPENDENCY
        )
        subverso_ref = toolchains_mod.current_pinned_release_dependency_ref(
            PACKAGE_ROOT, toolchains_mod.SUBVERSO_DEPENDENCY
        )
        proofwidgets_ref = toolchains_mod.current_pinned_release_dependency_ref(
            PACKAGE_ROOT, toolchains_mod.PROOFWIDGETS_DEPENDENCY
        )
        lean_vir_ref = toolchains_mod.current_pinned_release_dependency_ref(
            PACKAGE_ROOT, toolchains_mod.LEAN_VIR_DEPENDENCY
        )
        verso_cast_ref = toolchains_mod.current_pinned_release_dependency_ref(
            PACKAGE_ROOT, toolchains_mod.VERSO_CAST_DEPENDENCY
        )
        rosetta_ref = toolchains_mod.current_pinned_release_dependency_ref(
            PACKAGE_ROOT, toolchains_mod.ROSETTA_DEPENDENCY
        )
        verso_rosetta_ref = toolchains_mod.current_pinned_release_dependency_ref(
            PACKAGE_ROOT, toolchains_mod.VERSO_ROSETTA_DEPENDENCY
        )

        for dep_name, ref in (
            ("verso", verso_ref),
            ("«verso-slides»", slides_ref),
            ("subverso", subverso_ref),
            ("proofwidgets", proofwidgets_ref),
            ("lean_vir", lean_vir_ref),
            ("«verso-cast»", verso_cast_ref),
            ("rosetta", rosetta_ref),
            ("«verso-rosetta»", verso_rosetta_ref),
        ):
            self.assertIsNotNone(ref, f"missing managed official git pin for {dep_name}")
        assert verso_ref is not None
        assert slides_ref is not None
        assert subverso_ref is not None
        assert proofwidgets_ref is not None
        assert lean_vir_ref is not None
        assert verso_cast_ref is not None
        assert rosetta_ref is not None
        assert verso_rosetta_ref is not None

        def assert_compatible_release_pin(ref: str) -> None:
            if re.fullmatch(r"[0-9a-f]{40}", ref):
                return
            self.assertEqual(lean_release_family(ref), lean_release_family(lean_ref))
            self.assertLessEqual(lean_release_subversion(ref), lean_release_subversion(lean_ref))

        assert_compatible_release_pin(verso_ref)
        self.assertEqual(verso_ref, manifest_refs["verso"])
        assert_compatible_release_pin(slides_ref)
        self.assertEqual(slides_ref, manifest_refs["«verso-slides»"])
        assert_compatible_release_pin(subverso_ref.removeprefix("verso-"))
        self.assertEqual(subverso_ref, manifest_refs["subverso"])
        self.assertEqual(proofwidgets_ref, manifest_refs["proofwidgets"])
        self.assertEqual(lean_vir_ref, manifest_refs["lean_vir"])
        self.assertEqual(verso_cast_ref, manifest_refs["«verso-cast»"])
        self.assertEqual(rosetta_ref, manifest_refs["rosetta"])
        self.assertEqual(verso_rosetta_ref, manifest_refs["«verso-rosetta»"])
        self.assertEqual(rosetta_ref, verso_rosetta_ref)

    def test_resolve_remote_tag_oid_preflights_commit_sha_and_requires_exact_tag_match(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            remote_dir = Path(tmp) / "remote"
            remote_dir.mkdir()
            git = lambda *args: subprocess.run(
                ["git", "-c", "commit.gpgsign=false", *args],
                cwd=remote_dir,
                check=True,
                text=True,
                capture_output=True,
            )
            git("init", "-b", "main")
            git("config", "user.name", "Test User")
            git("config", "user.email", "test@example.com")
            (remote_dir / "README.md").write_text("demo\n", encoding="utf-8")
            git("add", "README.md")
            git("commit", "-m", "initial")
            commit_sha = git("rev-parse", "HEAD").stdout.strip()
            tree_sha = git("rev-parse", "HEAD^{tree}").stdout.strip()
            git("tag", "v4.36.0")
            git("tag", "v4.36.0-extra")

            dependency = toolchains_mod.ManagedReleaseDependency(
                package_name="demo",
                require_name="demo",
                repository_url=str(remote_dir),
                official_url_patterns=(),
                require_pattern=toolchains_mod.VERSO_REQUIRE_PATTERN,
            )
            self.assertEqual(
                toolchains_mod.resolve_remote_tag_oid(remote_dir, dependency, commit_sha),
                commit_sha,
            )
            self.assertIsNone(
                toolchains_mod.resolve_remote_tag_oid(remote_dir, dependency, "0" * 40),
            )
            self.assertIsNone(
                toolchains_mod.resolve_remote_tag_oid(remote_dir, dependency, tree_sha),
            )
            self.assertEqual(
                toolchains_mod.resolve_remote_tag_oid(remote_dir, dependency, "v4.36.0"),
                commit_sha,
            )
            self.assertIsNone(
                toolchains_mod.resolve_remote_tag_oid(remote_dir, dependency, "v4.36.0*"),
            )


if __name__ == "__main__":
    unittest.main()
