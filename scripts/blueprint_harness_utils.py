from __future__ import annotations

from contextlib import contextmanager
from dataclasses import dataclass
import os
from pathlib import Path
import signal
import subprocess
import sys
import time


@dataclass(frozen=True)
class StepFailure:
    step: str
    detail: str


def format_command(command: list[str]) -> str:
    return " ".join(command)


def run(command: list[str], *, cwd: Path) -> None:
    print(f"[blueprint-harness] $ {format_command(command)}")
    subprocess.run(command, cwd=cwd, check=True)


def format_elapsed(seconds: float) -> str:
    total_seconds = int(seconds)
    minutes, seconds = divmod(total_seconds, 60)
    if minutes:
        return f"{minutes}m{seconds:02d}s"
    return f"{seconds}s"


@contextmanager
def timed_step(label: str):
    start = time.monotonic()
    print(f"[blueprint-harness] starting {label}", flush=True)
    try:
        yield
    except BaseException:
        elapsed = format_elapsed(time.monotonic() - start)
        print(f"[blueprint-harness] failed {label} after {elapsed}", flush=True)
        raise
    else:
        elapsed = format_elapsed(time.monotonic() - start)
        print(f"[blueprint-harness] finished {label} in {elapsed}", flush=True)


def spawn_managed_process(command: list[str], *, cwd: Path) -> subprocess.Popen[bytes]:
    return subprocess.Popen(command, cwd=cwd, start_new_session=os.name == "posix")


def terminate_managed_process(proc: subprocess.Popen[bytes], *, timeout_seconds: int = 5) -> None:
    if proc.poll() is not None:
        return
    if os.name == "posix":
        try:
            os.killpg(proc.pid, signal.SIGTERM)
        except ProcessLookupError:
            return
    else:
        proc.terminate()
    try:
        proc.wait(timeout=timeout_seconds)
        return
    except subprocess.TimeoutExpired:
        pass
    if os.name == "posix":
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            return
    else:
        proc.kill()
    proc.wait()


def run_with_heartbeat(
    command: list[str],
    *,
    cwd: Path,
    label: str,
    heartbeat_seconds: int = 60,
) -> None:
    print(f"[blueprint-harness] $ {format_command(command)}")
    with timed_step(label):
        start = time.monotonic()
        proc = spawn_managed_process(command, cwd=cwd)
        try:
            while True:
                try:
                    returncode = proc.wait(timeout=heartbeat_seconds)
                    break
                except subprocess.TimeoutExpired:
                    elapsed = format_elapsed(time.monotonic() - start)
                    print(
                        f"[blueprint-harness] still running {label} after {elapsed}: {format_command(command)}",
                        flush=True,
                    )
            if returncode != 0:
                raise subprocess.CalledProcessError(returncode, command)
        except BaseException:
            terminate_managed_process(proc)
            raise


def run_capturing_failure(step: str, command: list[str], *, cwd: Path) -> StepFailure | None:
    try:
        run(command, cwd=cwd)
        return None
    except subprocess.CalledProcessError as err:
        return StepFailure(step=step, detail=f"exit code {err.returncode}: {format_command(command)}")


def print_failure_summary(failures: list[StepFailure], *, prefix: str) -> int:
    if not failures:
        print(f"{prefix} validation summary: all requested steps passed")
        return 0

    print(f"{prefix} validation summary: failures detected", file=sys.stderr)
    for failure in failures:
        print(f"{prefix}   {failure.step}: {failure.detail}", file=sys.stderr)
    return 1


def lean_low_priority_command(package_root: Path, *args: str) -> list[str]:
    return [str(package_root / "scripts" / "lean-low-priority"), *args]


def resolve_integration_jobs(
    num_tasks: int,
    *,
    label: str,
    env_vars: tuple[str, ...] = ("VBP_INTEGRATION_SUBJOBS", "VBP_INTEGRATION_JOBS"),
    default_cap: int = 4,
) -> int:
    """Resolve bounded concurrency for parallel integration checks."""
    default_jobs = min(default_cap, max(1, os.cpu_count() or 1))
    for var in env_vars:
        raw = os.environ.get(var)
        if raw is not None and raw.strip():
            try:
                value = int(raw)
            except ValueError as err:
                raise SystemExit(f"[{label}] invalid {var}={raw!r}: expected positive integer") from err
            if value < 1:
                raise SystemExit(f"[{label}] invalid {var}={raw!r}: expected >= 1")
            return min(num_tasks, value)
    return min(num_tasks, default_jobs)
