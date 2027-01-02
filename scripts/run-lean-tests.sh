#!/usr/bin/env bash

set -euo pipefail

package_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$package_root"

VBP_RUN_PDF_TESTS=0 ./scripts/lean-low-priority lake test
if [ "${VBP_RUN_PDF_TESTS:-0}" = "1" ]; then
  ./scripts/lean-low-priority lake lean tests/VersoBlueprintTests/BlueprintTexMacros.lean
fi

# Pre-build all shared libraries and executables once before running read-only /
# tempdir integration and verification checks concurrently, preventing parallel
# `lake lean` invocations from racing on `.lake/build/`.
./scripts/lean-low-priority lake build VersoBlueprint VersoBlueprintSite vbp VersoBlueprintLaws

python3 - "$package_root" <<'PY'
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor, as_completed
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time


def resolve_jobs(env_var: str, default: int) -> int:
    raw = os.environ.get(env_var)
    if raw is None or not raw.strip():
        return default
    try:
        value = int(raw)
    except ValueError as err:
        raise SystemExit(f"[run-lean-tests] invalid {env_var}={raw!r}: expected a positive integer") from err
    if value < 1:
        raise SystemExit(f"[run-lean-tests] invalid {env_var}={raw!r}: expected >= 1")
    return value


def main() -> int:
    package_root = Path(sys.argv[1])
    has_node = shutil.which("node") is not None
    if not has_node:
        print(
            "Skipping the graph and realization display contract checks because Node.js is unavailable",
            flush=True,
        )

    # Every check below is read-only on repository files and writes only to its
    # own TemporaryDirectory (including check_embedded_asset_cache.py, which
    # uses a private LAKE_CACHE_DIR under TemporaryDirectory). Order longest
    # checks first (LPT) to minimize overall wall-clock makespan.
    checks: list[tuple[str, list[str]]] = [
        ("check_default_site", ["python3", "tests/integration/check_default_site.py"]),
        ("check_vbp_failure_protocol", ["python3", "tests/integration/check_vbp_failure_protocol.py"]),
        ("check_split_package_policy", ["python3", "tests/integration/check_split_package_policy.py"]),
        ("check_native_reattachment", ["python3", "tests/integration/check_native_reattachment.py"]),
    ]
    if has_node:
        checks.extend([
            ("check_realization_display_contract", ["node", "tests/integration/check_realization_display_contract.mjs"]),
            ("check_graph_contract", ["node", "tests/integration/check_graph_contract.mjs"]),
        ])
    checks.extend([
        ("check_lean_run_external_markup", ["python3", "tests/integration/check_lean_run_external_markup.py"]),
        ("check_frontier_site", ["python3", "tests/integration/check_frontier_site.py"]),
        (
            "check_lake_library_ownership",
            ["./scripts/lean-low-priority", "lake", "lean", "tests/integration/check_lake_library_ownership.lean"],
        ),
        ("check_embedded_asset_cache", ["python3", "tests/integration/check_embedded_asset_cache.py"]),
        ("check_source_schema", ["python3", "tests/integration/check_source_schema.py"]),
        (
            "LeafValidationAxiomAudit",
            ["./scripts/lean-low-priority", "lake", "lean", "tests/verification/LeafValidationAxiomAudit.lean"],
        ),
        ("check_metadata_commands", ["python3", "tests/integration/check_metadata_commands.py"]),
        (
            "AssemblyAxiomAudit",
            ["./scripts/lean-low-priority", "lake", "lean", "tests/verification/AssemblyAxiomAudit.lean"],
        ),
        (
            "AxiomPolicyTests",
            ["./scripts/lean-low-priority", "lake", "lean", "tests/verification/AxiomPolicyTests.lean"],
        ),
    ])

    default_jobs = min(4, max(1, os.cpu_count() or 1))
    jobs = min(len(checks), resolve_jobs("VBP_INTEGRATION_JOBS", default_jobs))

    child_env = os.environ.copy()
    if "VBP_INTEGRATION_SUBJOBS" not in child_env:
        child_env["VBP_INTEGRATION_SUBJOBS"] = "1" if jobs == 1 else "2"

    print(
        f"[run-lean-tests] running {len(checks)} integration/verification checks (jobs={jobs})",
        flush=True,
    )
    t_suite_start = time.monotonic()

    def run_one(name: str, command: list[str]) -> tuple[str, int, float, str, str]:
        t0 = time.monotonic()
        result = subprocess.run(
            command,
            cwd=package_root,
            env=child_env,
            check=False,
            text=True,
            capture_output=True,
        )
        return name, result.returncode, time.monotonic() - t0, result.stdout, result.stderr

    failures: list[tuple[str, int, float, str, str]] = []
    if jobs == 1:
        for name, command in checks:
            res = run_one(name, command)
            r_name, rc, elapsed, _out, _err = res
            if rc == 0:
                print(f"[run-lean-tests] PASS ({elapsed:6.2f}s) {r_name}", flush=True)
            else:
                print(f"[run-lean-tests] FAIL ({elapsed:6.2f}s, rc={rc}) {r_name}", flush=True)
                failures.append(res)
    else:
        with ThreadPoolExecutor(max_workers=jobs) as executor:
            future_map = {executor.submit(run_one, name, command): name for name, command in checks}
            for future in as_completed(future_map):
                res = future.result()
                r_name, rc, elapsed, _out, _err = res
                if rc == 0:
                    print(f"[run-lean-tests] PASS ({elapsed:6.2f}s) {r_name}", flush=True)
                else:
                    print(f"[run-lean-tests] FAIL ({elapsed:6.2f}s, rc={rc}) {r_name}", flush=True)
                    failures.append(res)

    total_elapsed = time.monotonic() - t_suite_start
    print(
        f"[run-lean-tests] completed {len(checks)} checks in {total_elapsed:.2f}s ({len(failures)} failed)",
        flush=True,
    )
    if failures:
        for r_name, rc, elapsed, stdout, stderr in failures:
            print(f"\n=== FAIL: {r_name} (rc={rc}, {elapsed:.2f}s) ===", file=sys.stderr)
            if stdout.strip():
                print("--- stdout ---", file=sys.stderr)
                print(stdout.rstrip(), file=sys.stderr)
            if stderr.strip():
                print("--- stderr ---", file=sys.stderr)
                print(stderr.rstrip(), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
PY
