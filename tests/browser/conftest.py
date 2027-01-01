import os
import pytest
from contextlib import ExitStack, contextmanager
import random
import shutil
import subprocess
import sys
import tempfile
import warnings
from pathlib import Path
from playwright.sync_api import sync_playwright

from support import (
    PACKAGE_ROOT,
    find_free_port,
    lake_build_lock,
    wait_for_server,
)

if str(PACKAGE_ROOT) not in sys.path:
    sys.path.insert(0, str(PACKAGE_ROOT))

from scripts.blueprint_harness_utils import lean_low_priority_command
from scripts.blueprint_harness_paths import (
    canonical_test_blueprint_output_dir,
)


DEFAULT_TEST_BLUEPRINT = "preview_runtime_showcase"
DEFAULT_BROWSER_TYPES = {"chromium"}


def selected_browser_types(selected) -> set[str]:
    if isinstance(selected, (list, tuple, set)):
        return set(selected) or set(DEFAULT_BROWSER_TYPES)
    if selected in (None, ""):
        return set(DEFAULT_BROWSER_TYPES)
    return {selected}


def browser_executable(browser_type: str) -> str | None:
    candidates = {
        "chromium": ["google-chrome", "chromium", "chromium-browser"],
        "firefox": ["firefox"],
    }.get(browser_type, [])
    for candidate in candidates:
        path = shutil.which(candidate)
        if path:
            return path
    return None


SITE_REQUIRED_FILES = (
    "index.html",
    "-verso-data/blueprint-manifest.json",
    "-verso-data/blueprint-html-cache.json",
    "-verso-data/blueprint-page-runtime.mjs",
)


def _shared_session_root(tmp_path_factory) -> Path:
    """Return a directory shared across all xdist workers of this pytest invocation."""
    base = tmp_path_factory.getbasetemp()
    return base.parent if os.environ.get("PYTEST_XDIST_WORKER") else base


def resolve_prebuilt_showcase_dir(site_dir_opt: str | None) -> Path | None:
    """Return `<test-blueprints-root>/preview_runtime_showcase` when `--site-dir` points into a test-blueprints root."""
    if site_dir_opt is None:
        return None
    resolved = Path(site_dir_opt)
    if not resolved.is_absolute():
        resolved = (Path(__file__).parent / resolved).resolve()
    if resolved.name != "html-multi":
        return None
    candidate = resolved.parent
    if candidate.name != DEFAULT_TEST_BLUEPRINT:
        candidate = candidate.parent / DEFAULT_TEST_BLUEPRINT
    return candidate


def build_test_blueprint_site(name: str, session_root: Path) -> Path:
    """Generate a test blueprint site into an immutable per-session directory.

    All workers in the same pytest invocation share one generated immutable directory
    under `session_root` (never mutating a canonical directory that another live HTTP
    server may be serving).
    """
    destination = session_root / f"session-multi-{name}"
    with lake_build_lock():
        if destination.is_dir() and all((destination / rel).is_file() for rel in SITE_REQUIRED_FILES):
            return destination
        staging_root = Path(tempfile.mkdtemp(prefix=f".staging-{name}-", dir=session_root))
        try:
            subprocess.run(
                [
                    sys.executable,
                    "-m",
                    "scripts.blueprint_test_blueprints",
                    "generate-all",
                    "--output-root",
                    str(staging_root),
                    name,
                ],
                cwd=PACKAGE_ROOT,
                check=True,
            )
            staged_multi = staging_root / name / "html-multi"
            if not all((staged_multi / rel).is_file() for rel in SITE_REQUIRED_FILES):
                raise RuntimeError(f"Incomplete staged multi-page site at {staged_multi}")
            os.replace(staged_multi, destination)
        finally:
            shutil.rmtree(staging_root, ignore_errors=True)
    return destination


def _resolve_prebuilt_showcase_output(site_dir_opt: str | None) -> Path | None:
    candidate = resolve_prebuilt_showcase_dir(site_dir_opt)
    if candidate is None:
        return None
    single = candidate / "html-single"
    if prebuilt_site_is_current(single, SITE_REQUIRED_FILES):
        return candidate
    return None


def resolve_or_build_showcase_single_output(site_dir_opt: str | None, session_root: Path) -> Path:
    prebuilt = _resolve_prebuilt_showcase_output(site_dir_opt)
    if prebuilt is not None:
        return prebuilt
    destination = session_root / "session-single-preview_runtime_showcase"
    with lake_build_lock():
        if destination.is_dir() and all(
            (destination / "html-single" / rel).is_file() for rel in SITE_REQUIRED_FILES
        ):
            return destination
        project_dir = PACKAGE_ROOT / "tests" / "test_blueprints" / "preview_runtime_showcase"
        subprocess.run(
            lean_low_priority_command(PACKAGE_ROOT, "lake", "build", "PreviewRuntimeShowcase"),
            cwd=project_dir,
            check=True,
        )
        staging_root = Path(tempfile.mkdtemp(prefix=".staging-single-", dir=session_root))
        try:
            subprocess.run(
                lean_low_priority_command(
                    PACKAGE_ROOT,
                    "lake",
                    "exe",
                    "vbp",
                    "build",
                    "--site",
                    "PreviewRuntimeShowcase.Site:PreviewRuntimeShowcase.siteSingle",
                    "--output",
                    str(staging_root),
                ),
                cwd=project_dir,
                check=True,
            )
            staged_single = staging_root / "html-single"
            if not all((staged_single / rel).is_file() for rel in SITE_REQUIRED_FILES):
                raise RuntimeError(f"Incomplete staged single-page showcase at {staged_single}")
            os.replace(staging_root, destination)
        finally:
            if staging_root.exists():
                shutil.rmtree(staging_root, ignore_errors=True)
    return destination


@pytest.fixture(scope="session")
def preview_runtime_showcase_output_dir(request, tmp_path_factory) -> Path:
    return resolve_or_build_showcase_single_output(
        request.config.getoption("--site-dir"),
        _shared_session_root(tmp_path_factory),
    )


def pytest_addoption(parser):
    parser.addoption(
        "--test-blueprint",
        action="store",
        default=DEFAULT_TEST_BLUEPRINT,
        help="Named in-repo test blueprint to build and serve by default",
    )
    parser.addoption(
        "--port",
        action="store",
        default=None,
        help="Port for the local test server (default: auto-select)",
    )
    parser.addoption(
        "--site-dir",
        action="store",
        default=None,
        help="Path to the built site directory (overrides --test-blueprint)",
    )
    parser.addoption(
        "--server-url",
        action="store",
        default=None,
        help="Use an existing server instead of starting one (e.g., http://localhost:3000)",
    )
    parser.addoption(
        "--seed",
        action="store",
        default=None,
        type=int,
        help="Random seed for reproducible redirect selection",
    )


def pytest_configure(config):
    seed = config.getoption("--seed")
    if seed is not None:
        random.seed(seed)
    if config.getoption("--port") is not None and config.getoption("--server-url") is None:
        numprocesses = getattr(config.option, "numprocesses", None)
        worker_count_env = os.environ.get("PYTEST_XDIST_WORKER_COUNT")
        multi_worker = False
        if worker_count_env is not None:
            multi_worker = worker_count_env.isdigit() and int(worker_count_env) > 1
        elif numprocesses not in (None, 0, 1, "0", "1"):
            multi_worker = True
        if multi_worker:
            raise pytest.UsageError(
                "Cannot combine a fixed --port with multiple pytest-xdist workers; "
                "omit --port, pass --server-url, or pass -n 0/-n 1"
            )


@pytest.fixture(scope="session")
def server(request, tmp_path_factory):
    external_url = request.config.getoption("--server-url")

    if external_url:
        yield external_url
        return

    site_dir = request.config.getoption("--site-dir")
    if site_dir is None:
        site_dir = build_test_blueprint_site(
            request.config.getoption("--test-blueprint"),
            session_root=_shared_session_root(tmp_path_factory),
        )
    else:
        site_dir = Path(site_dir)
        if not site_dir.is_absolute():
            site_dir = (Path(__file__).parent / site_dir).resolve()
        # An explicitly chosen site is served as given, with a warning when it is stale.
        prebuilt_site_is_current(site_dir)
    port = request.config.getoption("--port")
    with serve_site(site_dir, int(port) if port is not None else None) as url:
        yield url


@contextmanager
def serve_site(site_dir: Path, port: int | None = None):
    port = find_free_port() if port is None else port
    proc = subprocess.Popen(
        [sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1"],
        cwd=site_dir,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    url = f"http://127.0.0.1:{port}"
    try:
        wait_for_server(url, proc)
        yield url
    finally:
        proc.terminate()
        proc.wait()


SITE_SOURCE_ROOTS = ("src", "static-web", "tests/VersoBlueprintTests", "tests/test_blueprints")
SITE_SOURCE_FILES = ("lakefile.lean", "lake-manifest.json", "lean-toolchain")
SITE_SOURCE_SUFFIXES = {".lean", ".mjs", ".js", ".css"}
SKIPPED_SOURCE_DIRS = {".lake", "_out", ".venv", "node_modules"}
_newest_site_source_mtime: float | None = None


def newest_site_source_mtime() -> float:
    """The newest modification time among the sources a generated site is built from."""
    global _newest_site_source_mtime
    if _newest_site_source_mtime is None:
        newest = 0.0
        for rel_file in SITE_SOURCE_FILES:
            file_path = PACKAGE_ROOT / rel_file
            if file_path.is_file():
                newest = max(newest, file_path.stat().st_mtime)
        for root in SITE_SOURCE_ROOTS:
            root_path = PACKAGE_ROOT / root
            if not root_path.exists():
                continue
            for directory, subdirs, files in os.walk(root_path):
                subdirs[:] = [d for d in subdirs if d not in SKIPPED_SOURCE_DIRS]
                for file in files:
                    if Path(file).suffix in SITE_SOURCE_SUFFIXES:
                        newest = max(newest, os.path.getmtime(os.path.join(directory, file)))
        _newest_site_source_mtime = newest
    return _newest_site_source_mtime


def prebuilt_site_is_current(site: Path, required_files: tuple[str, ...] = ("index.html",)) -> bool:
    """Whether a prebuilt site exists with all required artifacts newer than every source it is built from.

    A site left over from an earlier or incomplete build would otherwise be served as is, and its
    tests would fail, or pass, against stale or partial output."""
    newest_source = newest_site_source_mtime()
    for relative in required_files:
        artifact = site / relative
        if not artifact.is_file():
            return False
        if artifact.stat().st_mtime < newest_source:
            warnings.warn(f"prebuilt site {site} predates its sources ({relative}); building a fresh copy")
            return False
    return True


@pytest.fixture(scope="session")
def named_site(request, tmp_path_factory):
    """Serve prebuilt fixtures when available, or build into an isolated temp root."""
    site_dir_opt = request.config.getoption("--site-dir")
    prebuilt_root: Path | None = None
    if site_dir_opt is not None:
        resolved_site = Path(site_dir_opt)
        if not resolved_site.is_absolute():
            resolved_site = (Path(__file__).parent / resolved_site).resolve()
        # `<test-blueprints-root>/<slug>/html-multi` -> `<test-blueprints-root>`
        if resolved_site.name == "html-multi":
            prebuilt_root = resolved_site.parent.parent

    with ExitStack() as stack:
        sites = {}

        def get_site(name: str) -> str:
            if name not in sites:
                prebuilt_site = (
                    prebuilt_root / name / "html-multi"
                    if prebuilt_root is not None
                    else None
                )
                if prebuilt_site is not None and prebuilt_site_is_current(
                    prebuilt_site, SITE_REQUIRED_FILES
                ):
                    target_site = prebuilt_site
                else:
                    target_site = build_test_blueprint_site(
                        name,
                        session_root=_shared_session_root(tmp_path_factory),
                    )
                sites[name] = stack.enter_context(serve_site(target_site))
            return sites[name]

        yield get_site


@pytest.fixture(scope="session")
def playwright_instance():
    with sync_playwright() as p:
        yield p


@pytest.fixture(scope="session")
def browser(playwright_instance, browser_name):
    browser_type = browser_name
    launcher = getattr(playwright_instance, browser_type)
    try:
        browser = launcher.launch()
    except Exception as err:
        if os.environ.get("CI"):
            raise RuntimeError(
                f"Playwright-managed {browser_type} failed to launch in CI: {err}"
            ) from err
        executable = browser_executable(browser_type)
        if executable is None:
            pytest.skip(f"no Playwright-managed or system browser available for {browser_type}: {err}")
        browser = launcher.launch(executable_path=executable)
    yield browser
    browser.close()


@pytest.fixture
def page(browser):
    page = browser.new_page()
    yield page
    page.close()
