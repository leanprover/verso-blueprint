from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass
import os
from pathlib import Path
import shutil
import sys

from scripts.blueprint_harness_utils import StepFailure, run_capturing_failure


UV_CACHE_DIR = "/tmp/verso-blueprint-uv-cache"


@dataclass(frozen=True)
class SiteValidationCheck:
    label: str
    site_dir: Path
    panel_regression_script: str | None
    browser_tests_path: str | None


def resolve_package_relative_path(package_root: Path, path_text: str) -> Path:
    path = Path(path_text)
    if path.is_absolute():
        return path
    return package_root / path


def panel_regression_command(package_root: Path, script_path: str, site_dir: Path) -> list[str]:
    return [
        sys.executable,
        str(resolve_package_relative_path(package_root, script_path)),
        "--site-dir",
        str(site_dir),
    ]


def default_browser_workers() -> str:
    override = os.environ.get("VBP_BROWSER_WORKERS", "").strip()
    if override:
        return override
    return str(min(4, os.cpu_count() or 1))


def _explicit_worker_count(pytest_args: Sequence[str]) -> str | None:
    for index, arg in enumerate(pytest_args):
        if arg in ("-n", "--numprocesses"):
            return pytest_args[index + 1] if index + 1 < len(pytest_args) else "auto"
        if arg.startswith("--numprocesses="):
            return arg.split("=", 1)[1]
        if arg.startswith("-n") and len(arg) > 2 and (arg[2:] in ("auto", "logical") or arg[2:].isdigit()):
            return arg[2:]
    return None


def _has_dist_arg(pytest_args: Sequence[str]) -> bool:
    return any(arg == "--dist" or arg.startswith("--dist=") for arg in pytest_args)


def _has_fixed_port_arg(pytest_args: Sequence[str]) -> bool:
    return any(arg == "--port" or arg.startswith("--port=") for arg in pytest_args)


def _has_server_url_arg(pytest_args: Sequence[str]) -> bool:
    return any(arg == "--server-url" or arg.startswith("--server-url=") for arg in pytest_args)


def browser_test_command(
    package_root: Path,
    tests_path_text: str,
    site_dir: Path,
    pytest_args: Sequence[str],
) -> list[str]:
    tests_path = resolve_package_relative_path(package_root, tests_path_text)
    if shutil.which("uv") is not None:
        command = [
            "env",
            f"UV_CACHE_DIR={UV_CACHE_DIR}",
            "uv",
            "run",
            "--project",
            str(tests_path),
            *(("--frozen",) if (tests_path / "uv.lock").exists() else ()),
            "--extra",
            "test",
            "python",
            "-m",
            "pytest",
        ]
    else:
        command = [sys.executable, "-m", "pytest"]
    parallel_args: list[str] = []
    explicit_workers = _explicit_worker_count(pytest_args)
    fixed_local_port = _has_fixed_port_arg(pytest_args) and not _has_server_url_arg(pytest_args)
    if explicit_workers is None:
        if not fixed_local_port:
            workers = default_browser_workers()
            if workers not in ("0", "1", "off"):
                parallel_args.extend(["-n", workers])
                if not _has_dist_arg(pytest_args):
                    parallel_args.extend(["--dist", "loadgroup"])
    elif explicit_workers not in ("0", "1", "off"):
        if fixed_local_port:
            raise ValueError(
                "Cannot combine a fixed --port with multiple pytest-xdist workers (-n); "
                "omit --port, pass --server-url, or pass -n 0"
            )
        if not _has_dist_arg(pytest_args):
            parallel_args.extend(["--dist", "loadgroup"])
    return [
        *command,
        str(tests_path),
        "-q",
        "--browser",
        "chromium",
        "--site-dir",
        str(site_dir),
        *parallel_args,
        *pytest_args,
    ]


def run_site_validation_checks(
    package_root: Path,
    checks: Iterable[SiteValidationCheck],
    pytest_args: Sequence[str],
    *,
    skip_panel_regression: bool = False,
    skip_browser_tests: bool = False,
    stop_on_first_failure: bool = False,
) -> list[StepFailure]:
    failures: list[StepFailure] = []
    for check in checks:
        if check.panel_regression_script is not None and not skip_panel_regression:
            failure = run_capturing_failure(
                f"{check.label} panel regression",
                panel_regression_command(package_root, check.panel_regression_script, check.site_dir),
                cwd=package_root,
            )
            if failure is not None:
                failures.append(failure)
                if stop_on_first_failure:
                    return failures

        if check.browser_tests_path is not None and not skip_browser_tests:
            failure = run_capturing_failure(
                f"{check.label} browser tests",
                browser_test_command(package_root, check.browser_tests_path, check.site_dir, pytest_args),
                cwd=package_root,
            )
            if failure is not None:
                failures.append(failure)
                if stop_on_first_failure:
                    return failures
    return failures
