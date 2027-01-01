from __future__ import annotations

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest


PACKAGE_ROOT = Path(__file__).resolve().parents[2]


class HarnessEntrypointSmokeTests(unittest.TestCase):
    def assert_process_exits(self, pid: int, timeout: float = 5.0) -> None:
        """A killed process may still be tearing down when its launcher returns."""
        deadline = time.monotonic() + timeout
        while True:
            try:
                stat = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8")
            except (FileNotFoundError, ProcessLookupError):
                return
            if stat[stat.rfind(")") + 2 :].split(" ", 1)[0] in {"Z", "X"}:
                return
            if time.monotonic() >= deadline:
                self.fail(f"Owned descendant still running: {stat}")
            time.sleep(0.02)

    def run_command(
        self,
        command: list[str],
        *,
        cwd: Path = PACKAGE_ROOT,
        env: dict[str, str] | None = None,
    ) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            command,
            cwd=cwd,
            check=False,
            text=True,
            capture_output=True,
            env=env,
        )

    def cache_environment(self, **overrides: str) -> dict[str, str]:
        env = {
            key: value
            for key, value in os.environ.items()
            if key not in {"LAKE_CACHE_DIR", "LAKE_ARTIFACT_CACHE", "LAKE_RESTORE_ARTIFACTS"}
        }
        env.update(overrides)
        return env

    def parse_config(self, output: str) -> dict[str, str]:
        return dict(line.split("=", 1) for line in output.splitlines())

    def test_blueprint_harness_help(self) -> None:
        result = self.run_command([sys.executable, "-m", "scripts.blueprint_harness", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("create-worktree", result.stdout)
        self.assertIn("prepare-backports", result.stdout)
        self.assertIn("prepare-pr", result.stdout)
        self.assertIn("prepare-backport-pr", result.stdout)
        self.assertIn("bump-toolchain", result.stdout)
        self.assertIn("start-release-line", result.stdout)
        self.assertIn("set-default-dev-branch", result.stdout)
        self.assertIn("release-tag", result.stdout)
        self.assertIn("assemble-changelog", result.stdout)
        self.assertIn("land-release", result.stdout)

    def test_blueprint_reference_harness_help(self) -> None:
        result = self.run_command([sys.executable, "-m", "scripts.blueprint_reference_harness", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("generate", result.stdout)
        self.assertIn("sync", result.stdout)
        self.assertIn("edit", result.stdout)
        self.assertIn("bump-verso-blueprint", result.stdout)

    def test_blueprint_test_blueprints_help(self) -> None:
        result = self.run_command([sys.executable, "-m", "scripts.blueprint_test_blueprints", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("list-json", result.stdout)
        self.assertIn("generate", result.stdout)
        self.assertIn("generate-all", result.stdout)
        self.assertIn("validate", result.stdout)

    def test_blueprint_test_blueprints_list_json(self) -> None:
        result = self.run_command([sys.executable, "-m", "scripts.blueprint_test_blueprints", "list-json"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("preview_runtime_showcase", result.stdout)
        self.assertIn("standalone_project", result.stdout)
        self.assertIn('"category":"Runtime"', result.stdout)
        self.assertIn('"tags":["preview","runtime","browser"', result.stdout)

    def test_blueprint_test_blueprints_list(self) -> None:
        result = self.run_command([sys.executable, "-m", "scripts.blueprint_test_blueprints", "list"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertEqual(result.stdout.strip().splitlines(), ["preview_runtime_showcase", "visual_inspection"])

    def test_generate_reference_wrapper_help(self) -> None:
        result = self.run_command(["bash", "scripts/generate-reference-blueprints.sh", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("python3 -m scripts.blueprint_reference_harness", result.stdout)

    def test_generate_review_artifacts_wrapper_help(self) -> None:
        result = self.run_command(["bash", "scripts/generate-review-artifacts.sh", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("reference blueprints", result.stdout)
        self.assertIn("test blueprints", result.stdout)

    def test_report_ci_disk_usage_help(self) -> None:
        result = self.run_command(["bash", "scripts/report-ci-disk-usage.sh", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("Print a compact disk-usage report", result.stdout)
        self.assertIn("BP_REFERENCE_SOURCE_IDENTITY", result.stdout)
        self.assertIn("BP_REFERENCE_DEPENDENCY_PACKAGES_PATH", result.stdout)
        self.assertIn("BP_REFERENCE_DEPENDENCY_PATH_BUILDS_PATH", result.stdout)
        self.assertIn("BP_REFERENCE_ARTIFACT_PATH", result.stdout)
        self.assertNotIn("--reference-source-identity", result.stdout)

    def test_report_ci_disk_usage_includes_reference_paths_from_environment(self) -> None:
        identity = "external-main-123456789abc"
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            reference_root = root / ".worktrees" / "_reference-blueprints"
            source_cache = reference_root / "cache" / identity
            local_checkout = reference_root / "by-worktree" / "demo" / identity
            dependency_root = reference_root / "deps" / identity
            packages = dependency_root / "packages" / "mathlib"
            path_build = dependency_root / "path-builds" / "Formalization"
            artifact = root / "_out" / "reference-blueprints" / "external-blueprint"
            source_cache.mkdir(parents=True)
            local_checkout.mkdir(parents=True)
            packages.mkdir(parents=True)
            path_build.mkdir(parents=True)
            artifact.mkdir(parents=True)
            result = subprocess.run(
                [
                    "bash",
                    str(PACKAGE_ROOT / "scripts" / "report-ci-disk-usage.sh"),
                    "test",
                ],
                cwd=root,
                check=False,
                text=True,
                capture_output=True,
                env={
                    **os.environ,
                    "BP_REFERENCE_SOURCE_IDENTITY": identity,
                    "BP_REFERENCE_DEPENDENCY_PACKAGES_PATH": str(packages.parent.relative_to(root)),
                    "BP_REFERENCE_DEPENDENCY_PATH_BUILDS_PATH": str(path_build.parent.relative_to(root)),
                    "BP_REFERENCE_ARTIFACT_PATH": str(artifact.relative_to(root)),
                },
            )

        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn(f"cache/{identity}", result.stdout)
        self.assertIn(f"by-worktree/demo/{identity}", result.stdout)
        self.assertIn(f"[ci-disk] packages for {identity}", result.stdout)
        self.assertIn("packages/mathlib", result.stdout)
        self.assertIn(f"[ci-disk] path builds for {identity}", result.stdout)
        self.assertIn("path-builds/Formalization", result.stdout)
        self.assertIn("artifact_path=_out/reference-blueprints/external-blueprint", result.stdout)

    def test_validate_reference_wrapper_help(self) -> None:
        result = self.run_command(["bash", "scripts/validate-reference-blueprints.sh", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("python3 -m scripts.blueprint_reference_harness", result.stdout)

    def test_validate_test_blueprints_wrapper_help(self) -> None:
        result = self.run_command(["bash", "scripts/validate-test-blueprints.sh", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("standalone", result.stdout)
        self.assertIn("--skip-browser-tests", result.stdout)
        self.assertIn("--pytest-arg", result.stdout)

    def test_validate_branch_wrapper_help(self) -> None:
        result = self.run_command(["bash", "scripts/validate-branch.sh", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("branch-validation workflow", result.stdout)

    def test_blueprint_lake_cache_uses_nearest_toolchain_and_cache_in_place_defaults(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            project = root / "nested" / "project"
            cache_root = root / "cache"
            project.mkdir(parents=True)
            (root / "lean-toolchain").write_text("leanprover/lean4:v9.99.0-test\n", encoding="utf-8")

            result = self.run_command(
                [str(PACKAGE_ROOT / "scripts" / "with-blueprint-lake-cache"), "--print-config"],
                cwd=project,
                env=self.cache_environment(BP_LAKE_ARTIFACT_CACHE_ROOT=str(cache_root)),
            )

            expected_cache = cache_root / "leanprover--lean4---v9.99.0-test"
            self.assertEqual(result.returncode, 0, msg=result.stderr)
            self.assertEqual(
                self.parse_config(result.stdout),
                {
                    "LAKE_CACHE_DIR": str(expected_cache),
                    "LAKE_ARTIFACT_CACHE": "true",
                    "LAKE_RESTORE_ARTIFACTS": "false",
                },
            )
            self.assertEqual(expected_cache.stat().st_mode & 0o777, 0o700)

    @unittest.skipUnless(os.name == "posix", "umask is POSIX-specific")
    def test_blueprint_lake_cache_preserves_child_umask(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            cache_root = Path(tmp) / "cache"
            wrapper = PACKAGE_ROOT / "scripts" / "with-blueprint-lake-cache"
            result = self.run_command(
                [
                    "/bin/bash",
                    "-c",
                    'umask 0027; exec "$1" /bin/sh -c umask',
                    "blueprint-cache-umask-test",
                    str(wrapper),
                ],
                env=self.cache_environment(BP_LAKE_ARTIFACT_CACHE_ROOT=str(cache_root)),
            )

            self.assertEqual(result.returncode, 0, msg=result.stderr)
            self.assertEqual(result.stdout.strip(), "0027")

    def test_blueprint_lake_cache_help_does_not_create_cache(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            cache_root = Path(tmp) / "cache"
            result = self.run_command(
                [str(PACKAGE_ROOT / "scripts" / "with-blueprint-lake-cache"), "--help"],
                env=self.cache_environment(BP_LAKE_ARTIFACT_CACHE_ROOT=str(cache_root)),
            )

            self.assertEqual(result.returncode, 0, msg=result.stderr)
            self.assertIn("Run a command with Blueprint's shared", result.stdout)
            self.assertFalse(cache_root.exists())

    def test_blueprint_lake_cache_preserves_explicit_lake_overrides(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            cache_dir = Path(tmp) / "explicit-cache"
            result = self.run_command(
                [str(PACKAGE_ROOT / "scripts" / "with-blueprint-lake-cache"), "--print-config"],
                env=self.cache_environment(
                    LAKE_CACHE_DIR=str(cache_dir),
                    LAKE_ARTIFACT_CACHE="false",
                    LAKE_RESTORE_ARTIFACTS="true",
                ),
            )

            self.assertEqual(result.returncode, 0, msg=result.stderr)
            self.assertEqual(
                self.parse_config(result.stdout),
                {
                    "LAKE_CACHE_DIR": str(cache_dir),
                    "LAKE_ARTIFACT_CACHE": "false",
                    "LAKE_RESTORE_ARTIFACTS": "true",
                },
            )

    def test_lean_low_priority_exports_blueprint_lake_cache_defaults(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            cache_root = Path(tmp) / "cache"
            result = self.run_command(
                [str(PACKAGE_ROOT / "scripts" / "lean-low-priority"), "/usr/bin/env"],
                env=self.cache_environment(BP_LAKE_ARTIFACT_CACHE_ROOT=str(cache_root)),
            )

            config = self.parse_config(
                "\n".join(
                    line
                    for line in result.stdout.splitlines()
                    if line.startswith(("LAKE_CACHE_DIR=", "LAKE_ARTIFACT_CACHE=", "LAKE_RESTORE_ARTIFACTS="))
                )
            )
            self.assertEqual(result.returncode, 0, msg=result.stderr)
            self.assertEqual(config["LAKE_ARTIFACT_CACHE"], "true")
            self.assertEqual(config["LAKE_RESTORE_ARTIFACTS"], "false")
            self.assertTrue(config["LAKE_CACHE_DIR"].startswith(str(cache_root)))

    def test_project_template_fresh_repo_smoke_help(self) -> None:
        result = self.run_command([sys.executable, "scripts/check_project_template_fresh_repo.py", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("--site-output", result.stdout)

    def test_math_lint_fresh_repo_smoke_help(self) -> None:
        result = self.run_command([sys.executable, "scripts/check_math_lint_fresh_repo.py", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("fresh consumer Blueprint projects", result.stdout)

    def test_backport_pr_check_help(self) -> None:
        result = self.run_command([sys.executable, "scripts/check_backport_pr.py", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("paired backport", result.stdout)

    def test_mathlib_pin_alignment_help(self) -> None:
        result = self.run_command([sys.executable, "scripts/check_mathlib_pin_alignment.py", "--help"])
        self.assertEqual(result.returncode, 0, msg=result.stderr)
        self.assertIn("--mathlib-manifest", result.stdout)
        self.assertIn("--allow-missing-mathlib-ref", result.stdout)

    def test_check_widget_vscode_wrapper_help(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            cache_root = Path(tmp) / "cache"
            result = self.run_command(
                ["bash", "scripts/check-widget-vscode.sh", "--help"],
                env=self.cache_environment(BP_LAKE_ARTIFACT_CACHE_ROOT=str(cache_root)),
            )
            self.assertEqual(result.returncode, 0, msg=result.stderr)
            self.assertIn("--workspace", result.stdout)
            self.assertIn("--interactive", result.stdout)
            self.assertIn("--screenshot", result.stdout)
            self.assertIn("--expect-node", result.stdout)
            self.assertIn("--theme", result.stdout)
            self.assertIn("--infoview-width", result.stdout)
            self.assertFalse(cache_root.exists())

    def test_check_widget_vscode_rejects_invalid_arguments(self) -> None:
        cases = [
            (["--no-such-flag"], "Unknown argument"),
            (["--line", "0"], "positive integer"),
            (["--line", "99999999999999999999"], "out of safe range"),
            (["--expect-node", "--allow-warnings"], "Missing or invalid value"),
            (["--interactive", "--allow-warnings"], "Headless-only or invalid option"),
            (["--interactive", "--screenshot", "/tmp/x.png"], "Headless-only or invalid option"),
            (["--interactive", "--infoview-width", "400"], "Headless-only or invalid option"),
            (["--theme", "solarized"], "expects light, dark, hc or hc-light"),
            (["--infoview-width", "100"], "between 200 and 1600"),
            (["--infoview-width", "3000"], "between 200 and 1600"),
            (["--interactive", "--line", "5"], "--line (without --file)"),
            (["--interactive", "--workspace", str(PACKAGE_ROOT), "--line", "5"], "--line (without --file)"),
            (["--workspace", str(PACKAGE_ROOT)], "--file is required"),
            (["--file", "tests/VersoBlueprintTests/BlueprintWidget.lean", "--expect-jump-line", "37"], "require --click-node"),
            (["--click-node", "foo", "--expect-jump-line", "40-30"], "must be <="),
        ]
        for args, expected_stderr in cases:
            with self.subTest(args=args):
                result = self.run_command(["bash", "scripts/check-widget-vscode.sh", *args])
                self.assertEqual(result.returncode, 2, msg=result.stderr)
                self.assertIn(expected_stderr, result.stderr)

    def test_check_widget_vscode_preflight_and_launcher_failures(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            missing_code = self.run_command(
                [
                    "bash",
                    "scripts/check-widget-vscode.sh",
                    "--code-bin",
                    str(tmp_path / "missing-code"),
                ]
            )
            self.assertEqual(missing_code.returncode, 1, msg=missing_code.stderr)
            self.assertIn("not found or not executable", missing_code.stderr)

            non_exec = tmp_path / "not-executable-code"
            non_exec.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            non_exec.chmod(0o644)
            non_exec_res = self.run_command(
                [
                    "bash",
                    "scripts/check-widget-vscode.sh",
                    "--code-bin",
                    str(non_exec),
                ],
                env={**os.environ, "TMPDIR": str(tmp_path)},
            )
            self.assertEqual(non_exec_res.returncode, 1, msg=non_exec_res.stderr)
            self.assertIn("not found or not executable", non_exec_res.stderr)
            self.assertEqual(list(tmp_path.glob("vbp-widget-vscode-*")), [])

            missing_ext = self.run_command(
                [
                    "bash",
                    "scripts/check-widget-vscode.sh",
                    "--code-bin",
                    "/bin/sh",
                    "--extensions-dir",
                    str(tmp_path),
                ]
            )
            self.assertEqual(missing_ext.returncode, 1, msg=missing_ext.stderr)
            self.assertIn("leanprover.lean4-", missing_ext.stderr)

            # Interactive mode must propagate exact non-zero launcher exit codes and clean up
            # SIGTERM-ignoring same-process-group descendants and temp profiles.
            ext_root = tmp_path / "exts"
            ext_dir = ext_root / "leanprover.lean4-0.0.100"
            ext_dir.mkdir(parents=True)
            (ext_dir / "package.json").write_text(
                '{"publisher":"leanprover","name":"lean4","version":"0.0.100"}\n',
                encoding="utf-8",
            )
            stubborn_pid_file = tmp_path / "stubborn.pid"
            launcher_script = tmp_path / "fake-code-exit37.sh"
            launcher_script.write_text(
                f"""#!/bin/sh
python3 -c 'import os, signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); open("{stubborn_pid_file}", "w").write(str(os.getpid())); time.sleep(60)' &
sleep 0.2
exit 37
""",
                encoding="utf-8",
            )
            launcher_script.chmod(0o755)
            fail_interactive = self.run_command(
                [
                    "bash",
                    "scripts/check-widget-vscode.sh",
                    "--interactive",
                    "--no-lake-cache",
                    "--code-bin",
                    str(launcher_script),
                    "--extensions-dir",
                    str(ext_root),
                ],
                env={**os.environ, "DISPLAY": ":0", "TMPDIR": str(tmp_path)},
            )
            self.assertEqual(fail_interactive.returncode, 37, msg=fail_interactive.stdout + fail_interactive.stderr)
            self.assertIn("exited with status 37", fail_interactive.stderr)
            self.assertEqual(list(tmp_path.glob("vbp-widget-vscode-*")), [])
            if stubborn_pid_file.exists():
                stubborn_pid = int(stubborn_pid_file.read_text(encoding="utf-8").strip())
                self.assert_process_exits(stubborn_pid)

            # SIGINT during the SIGTERM grace period must still kill descendants and remove profiles.
            sigint_tmp = tmp_path / "sigint-run"
            sigint_tmp.mkdir()
            term_flag = sigint_tmp / "term"
            sigint_pid_file = sigint_tmp / "pid"
            sigint_launcher = sigint_tmp / "launcher.sh"
            sigint_launcher.write_text(
                f"""#!/bin/sh
python3 -c 'import os, signal, time; from pathlib import Path; signal.signal(signal.SIGTERM, lambda *_: Path("{term_flag}").write_text("1")); Path("{sigint_pid_file}").write_text(str(os.getpid())); time.sleep(60)' &
while [ ! -f "{sigint_pid_file}" ]; do sleep 0.02; done
exit 37
""",
                encoding="utf-8",
            )
            sigint_launcher.chmod(0o755)
            import signal as sigmod
            import time as timemod
            proc = subprocess.Popen(
                [
                    "bash",
                    "scripts/check-widget-vscode.sh",
                    "--interactive",
                    "--no-lake-cache",
                    "--code-bin",
                    str(sigint_launcher),
                    "--extensions-dir",
                    str(ext_root),
                ],
                cwd=PACKAGE_ROOT,
                env={**os.environ, "DISPLAY": ":0", "TMPDIR": str(sigint_tmp)},
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            try:
                deadline = timemod.monotonic() + 10.0
                while not term_flag.exists() and timemod.monotonic() < deadline:
                    timemod.sleep(0.02)
                self.assertTrue(term_flag.exists(), "Expected descendant to receive SIGTERM")
                proc.send_signal(sigmod.SIGINT)
                rc = proc.wait(timeout=5)
                self.assertEqual(rc, 130)
                self.assertEqual(list(sigint_tmp.glob("vbp-widget-vscode-*")), [])
                child_pid = int(sigint_pid_file.read_text(encoding="utf-8").strip())
                self.assert_process_exits(child_pid)
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait(timeout=5)

            # A launcher exiting during failure-screenshot capture must still propagate its exit code.
            shot_tmp = tmp_path / "shot-exit37"
            shot_tmp.mkdir()
            fake_cdp_code = shot_tmp / "fake-cdp-code.py"
            fake_cdp_code.write_text(
                """#!/usr/bin/env python3
import base64, hashlib, json, os, struct, sys
from pathlib import Path
from http.server import BaseHTTPRequestHandler, HTTPServer
class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_GET(self):
        if self.path == '/json/list':
            data = json.dumps([dict(type='page', url='workbench', webSocketDebuggerUrl=f'ws://127.0.0.1:{self.server.server_port}/cdp')]).encode()
            self.send_response(200)
            self.send_header('Content-Length', str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        self.send_response(101)
        self.send_header('Upgrade', 'websocket')
        self.send_header('Connection', 'Upgrade')
        key = self.headers['Sec-WebSocket-Key'] + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11'
        self.send_header('Sec-WebSocket-Accept', base64.b64encode(hashlib.sha1(key.encode()).digest()).decode())
        self.end_headers()
        while True:
            header = self.rfile.read(2)
            if not header: return
            size = header[1] & 127
            if size == 126: size = struct.unpack('!H', self.rfile.read(2))[0]
            mask = self.rfile.read(4)
            payload = bytes(v ^ mask[i % 4] for i, v in enumerate(self.rfile.read(size)))
            if header[0] & 15 == 8: return
            req = json.loads(payload)
            if req['method'] == 'Page.captureScreenshot':
                os._exit(37)
            resp = json.dumps(dict(id=req['id'], result={})).encode()
            self.wfile.write(bytes([129, len(resp)]) + resp)
server = HTTPServer(('127.0.0.1', 0), Handler)
profile = Path(next(x.split('=', 1)[1] for x in sys.argv if x.startswith('--user-data-dir=')))
(profile / 'DevToolsActivePort').write_text(str(server.server_port))
server.serve_forever()
""",
                encoding="utf-8",
            )
            fake_cdp_code.chmod(0o755)
            shot_res = self.run_command(
                [
                    "bash",
                    "scripts/check-widget-vscode.sh",
                    "--use-display",
                    "--no-lake-cache",
                    "--extensions-dir",
                    str(ext_root),
                    "--code-bin",
                    str(fake_cdp_code),
                    "--timeout",
                    "2",
                    "--screenshot",
                    str(shot_tmp / "shot.png"),
                ],
                env={**os.environ, "DISPLAY": ":0", "TMPDIR": str(shot_tmp)},
            )
            self.assertEqual(shot_res.returncode, 37, msg=shot_res.stdout + shot_res.stderr)
            self.assertEqual(list(shot_tmp.glob("vbp-widget-vscode-*")), [])

    def test_check_widget_vscode_extension_sorting_and_cdp_client(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            ext_root = Path(tmp) / "exts"
            for ver in ("0.0.99", "0.0.100", "0.0.10"):
                d = ext_root / f"leanprover.lean4-{ver}"
                d.mkdir(parents=True)
                (d / "package.json").write_text(
                    f'{{"publisher":"leanprover","name":"lean4","version":"{ver}"}}\n',
                    encoding="utf-8",
                )
            # Non-extension file matching prefix should be ignored.
            (ext_root / "leanprover.lean4-9.9.9").write_text("not a dir", encoding="utf-8")

            script = r"""
import assert from "node:assert/strict";
import { writeFileSync } from "node:fs";
import { join } from "node:path";
import {
  compareVersions,
  findLeanExtension,
  connectCdp,
  resolveDefaultFixtureSpec,
} from "./tests/integration/check_widget_vscode.mjs";

const ext = findLeanExtension(process.env.TEST_EXT_ROOT);
assert.equal(ext.version, "0.0.100", `Expected numeric sort to pick 0.0.100, got ${ext.version}`);
assert.ok(compareVersions("1.2.3-rc.10", "1.2.3-rc.2") > 0, "Pre-release numeric segments must sort numerically");

// Verify marker derivation uses real line numbers and fails when markers are missing.
const shiftedFile = join(process.env.TEST_TMP_DIR, "shifted.lean");
writeFileSync(shiftedFile, "\n\n@[blueprint \"widget.test.formal\"]\nthm\n\n\n:::theorem \"widget.test.informal\"\n");
const shiftedSpec = resolveDefaultFixtureSpec(shiftedFile);
assert.equal(shiftedSpec.startLine, 7);
assert.deepEqual(shiftedSpec.jumpRange, { min: 2, max: 4 });
const badFile = join(process.env.TEST_TMP_DIR, "missing-markers.lean");
writeFileSync(badFile, "-- no markers here\n");
assert.throws(() => resolveDefaultFixtureSpec(badFile), /Missing default fixture marker/);

// Mock WebSocket transport to verify CDP protocol errors, executionContextsCleared, and socket cleanup.
let closedSockets = 0;
let lastSocket = null;
class FakeWebSocket {
  constructor(url) {
    this.url = url;
    lastSocket = this;
    setTimeout(() => this.onopen?.(), 5);
  }
  send(raw) {
    const msg = JSON.parse(raw);
    if (this.url.includes("fail-enable")) {
      setTimeout(() => this.onmessage?.({
        data: JSON.stringify({ id: msg.id, error: { code: -32000, message: "enable rejected" } }),
      }), 5);
      return;
    }
    if (msg.method === "Runtime.enable") {
      setTimeout(() => {
        this.onmessage?.({ data: JSON.stringify({ method: "Runtime.executionContextCreated", params: { context: { id: 7 } } }) });
        this.onmessage?.({ data: JSON.stringify({ id: msg.id, result: {} }) });
      }, 5);
    } else if (msg.method === "Runtime.evaluate") {
      setTimeout(() => {
        this.onmessage?.({ data: JSON.stringify({ id: msg.id, error: { code: -32000, message: "Cannot find context" } }) });
      }, 5);
    }
  }
  close() {
    closedSockets += 1;
    this.onclose?.();
  }
}
globalThis.WebSocket = FakeWebSocket;

await assert.rejects(
  connectCdp({ url: "fail-enable", webSocketDebuggerUrl: "ws://fail-enable" }, performance.now() + 2000),
  /DevTools Runtime\.enable error: enable rejected/
);
assert.ok(closedSockets >= 1, "Failed Runtime.enable must close socket");

const client = await connectCdp({ url: "ok", webSocketDebuggerUrl: "ws://ok" }, performance.now() + 2000);
assert.ok(client.contexts.has(7));
lastSocket.onmessage?.({ data: JSON.stringify({ method: "Runtime.executionContextsCleared", params: {} }) });
assert.equal(client.contexts.size, 0, "executionContextsCleared must empty client.contexts");
await assert.rejects(client.eval("1+1", 7), /DevTools Runtime\.evaluate error: Cannot find context/);
client.close();
assert.equal(client.closed, true);
"""
            result = self.run_command(
                ["node", "--input-type=module", "-e", script],
                env={**os.environ, "TEST_EXT_ROOT": str(ext_root), "TEST_TMP_DIR": tmp},
            )
            self.assertEqual(result.returncode, 0, msg=result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
