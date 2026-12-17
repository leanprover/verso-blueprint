from __future__ import annotations

import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from scripts import blueprint_harness
from scripts.blueprint_harness_worktrees import WorktreeRecord


class PreferredWorktreeBaseRefTests(unittest.TestCase):
    def test_nightly_toolchain_falls_back_to_repo_root_release_ref(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "repo"
            nightly_wt = root / ".worktrees" / "verso-parser-nightly"
            root.mkdir(parents=True)
            nightly_wt.mkdir(parents=True)

            def fake_preferred(path: Path) -> str:
                if path == nightly_wt:
                    raise SystemExit(
                        "[blueprint-harness] expected a numeric Lean release branch, got `nightly-2026-09-21`"
                    )
                if path == root:
                    return "origin/v4.37.0"
                raise AssertionError(f"unexpected path: {path}")

            with mock.patch.object(blueprint_harness, "preferred_release_ref", side_effect=fake_preferred):
                self.assertEqual(
                    blueprint_harness.resolve_worktree_base_ref(root, nightly_wt),
                    "origin/v4.37.0",
                )
                with self.assertRaises(SystemExit):
                    blueprint_harness.preferred_worktree_base_ref(nightly_wt)

    def test_merged_clean_worktree_candidates_handles_nightly_worktree(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "repo"
            nightly_wt = root / ".worktrees" / "verso-parser-nightly"
            merged_wt = root / ".worktrees" / "clean-merged"
            root.mkdir(parents=True)
            nightly_wt.mkdir(parents=True)
            merged_wt.mkdir(parents=True)

            records = {
                "_root": WorktreeRecord(
                    version=1,
                    name="_root",
                    path=str(root),
                    branch="v4.37.0",
                    root_checkout=True,
                    status="active",
                    owner=None,
                    locked=False,
                    priority=None,
                    summary="",
                    write_scope=[],
                    created_at="",
                    updated_at="",
                    dirty=False,
                    tracked_changes=0,
                    untracked_changes=0,
                    base_ref="origin/v4.37.0",
                    merged_into_main=True,
                    main_ahead=0,
                    main_behind=0,
                    upstream=None,
                    upstream_ahead=None,
                    upstream_behind=None,
                    last_commit=None,
                    last_commit_at=None,
                    last_commit_subject=None,
                ),
                "verso-parser-nightly": WorktreeRecord(
                    version=1,
                    name="verso-parser-nightly",
                    path=str(nightly_wt),
                    branch="feat/verso-parser-nightly",
                    root_checkout=False,
                    status="active",
                    owner=None,
                    locked=False,
                    priority=None,
                    summary="",
                    write_scope=[],
                    created_at="",
                    updated_at="",
                    dirty=False,
                    tracked_changes=0,
                    untracked_changes=0,
                    base_ref="origin/v4.37.0",
                    merged_into_main=False,
                    main_ahead=1,
                    main_behind=0,
                    upstream=None,
                    upstream_ahead=None,
                    upstream_behind=None,
                    last_commit=None,
                    last_commit_at=None,
                    last_commit_subject=None,
                ),
                "clean-merged": WorktreeRecord(
                    version=1,
                    name="clean-merged",
                    path=str(merged_wt),
                    branch="feat/clean-merged",
                    root_checkout=False,
                    status="active",
                    owner=None,
                    locked=False,
                    priority=None,
                    summary="",
                    write_scope=[],
                    created_at="",
                    updated_at="",
                    dirty=False,
                    tracked_changes=0,
                    untracked_changes=0,
                    base_ref="origin/v4.37.0",
                    merged_into_main=True,
                    main_ahead=0,
                    main_behind=0,
                    upstream=None,
                    upstream_ahead=None,
                    upstream_behind=None,
                    last_commit=None,
                    last_commit_at=None,
                    last_commit_subject=None,
                ),
            }

            def fake_preferred(path: Path) -> str:
                if path == nightly_wt:
                    raise SystemExit(
                        "[blueprint-harness] expected a numeric Lean release branch, got `nightly-2026-09-21`"
                    )
                return "origin/v4.37.0"

            with (
                mock.patch.object(blueprint_harness, "worktree_record_map", return_value=(records, root / "reg.json")),
                mock.patch.object(blueprint_harness, "local_release_ref", return_value="v4.37.0"),
                mock.patch.object(blueprint_harness, "preferred_release_ref", side_effect=fake_preferred),
            ):
                candidates = blueprint_harness.merged_clean_worktree_candidates(root, root)
            self.assertEqual(candidates, [("clean-merged", merged_wt, "feat/clean-merged")])


class LakeCacheGcTests(unittest.TestCase):
    def _write_with_age(self, path: Path, content: bytes, now: float, age_hours: float) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        ts = now - age_hours * 3600.0
        os.utime(path, (ts, ts))

    def test_gc_preserves_referenced_and_grace_artifacts_and_sweeps_stale(self) -> None:
        now = 1_800_000_000.0
        with tempfile.TemporaryDirectory() as tmp:
            cache_root = Path(tmp) / "_lake-artifact-cache"
            tc = cache_root / "leanprover--lean4---v4.37.0-rc2"
            outputs = tc / "outputs" / "pkg"
            artifacts = tc / "artifacts"

            recent_out = outputs / "1111111111111111.json"
            stale_out = outputs / "2222222222222222.json"
            self._write_with_age(
                recent_out,
                b'{"data":{"o":["aaaaaaaaaaaaaaaa.olean"],"exe":"bbbbbbbbbbbbbbbb"}}',
                now,
                age_hours=2.0,
            )
            self._write_with_age(
                stale_out,
                b'{"data":{"o":["cccccccccccccccc.olean"]}}',
                now,
                age_hours=48.0,
            )

            ref_old_olean = artifacts / "aaaaaaaaaaaaaaaa.olean"
            ref_old_blob = artifacts / "bbbbbbbbbbbbbbbb"
            stale_unreferenced = artifacts / "cccccccccccccccc.olean"
            recent_unreferenced = artifacts / "dddddddddddddddd.c"

            self._write_with_age(ref_old_olean, b"A" * 100, now, age_hours=72.0)
            self._write_with_age(ref_old_blob, b"B" * 200, now, age_hours=72.0)
            self._write_with_age(stale_unreferenced, b"C" * 300, now, age_hours=48.0)
            self._write_with_age(recent_unreferenced, b"D" * 400, now, age_hours=1.0)

            dry = blueprint_harness.gc_lake_artifact_cache(
                cache_root,
                max_age_hours=24.0,
                artifact_grace_hours=6.0,
                dry_run=True,
                now=now,
            )
            self.assertEqual(dry.toolchains_scanned, 1)
            self.assertEqual(dry.kept_outputs, 1)
            self.assertEqual(dry.removed_outputs, 1)
            self.assertEqual(dry.kept_artifacts, 3)
            self.assertEqual(dry.kept_bytes, 700)
            self.assertEqual(dry.removed_artifacts, 1)
            self.assertEqual(dry.removed_bytes, 300)
            self.assertTrue(stale_out.exists())
            self.assertTrue(stale_unreferenced.exists())

            live = blueprint_harness.gc_lake_artifact_cache(
                cache_root,
                max_age_hours=24.0,
                artifact_grace_hours=6.0,
                dry_run=False,
                now=now,
            )
            self.assertEqual(live.removed_outputs, 1)
            self.assertEqual(live.removed_artifacts, 1)
            self.assertEqual(live.removed_bytes, 300)
            self.assertTrue(recent_out.exists())
            self.assertTrue(ref_old_olean.exists())
            self.assertTrue(ref_old_blob.exists())
            self.assertTrue(recent_unreferenced.exists())
            self.assertFalse(stale_out.exists())
            self.assertFalse(stale_unreferenced.exists())

    def test_gc_handles_missing_cache_and_rejects_negative_hours(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            missing = Path(tmp) / "does-not-exist"
            stats = blueprint_harness.gc_lake_artifact_cache(missing)
            self.assertEqual(stats.toolchains_scanned, 0)
            self.assertEqual(stats.removed_artifacts, 0)

            with self.assertRaises(SystemExit):
                blueprint_harness.gc_lake_artifact_cache(missing, max_age_hours=-1.0)
            with self.assertRaises(SystemExit):
                blueprint_harness.gc_lake_artifact_cache(missing, artifact_grace_hours=-0.5)

    def test_cli_parses_lake_cache_gc_arguments(self) -> None:
        parser = blueprint_harness.build_parser()
        args = parser.parse_args(
            ["lake-cache-gc", "--max-age-hours", "12", "--artifact-grace-hours", "2", "--dry-run"]
        )
        self.assertEqual(args.command, "lake-cache-gc")
        self.assertEqual(args.max_age_hours, 12.0)
        self.assertEqual(args.artifact_grace_hours, 2.0)
        self.assertTrue(args.dry_run)


if __name__ == "__main__":
    unittest.main()
