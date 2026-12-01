import os
import pytest
from contextlib import ExitStack, contextmanager
import random
import shutil
import subprocess
import sys
import warnings
from pathlib import Path
from playwright.sync_api import sync_playwright

from support import PACKAGE_ROOT, find_free_port, wait_for_server

if str(PACKAGE_ROOT) not in sys.path:
    sys.path.insert(0, str(PACKAGE_ROOT))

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


def build_test_blueprint_site(name: str) -> Path:
    output_dir = canonical_test_blueprint_output_dir(name, Path(__file__))
    output_dir.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [
            sys.executable,
            "-m",
            "scripts.blueprint_test_blueprints",
            "generate-all",
            name,
        ],
        cwd=PACKAGE_ROOT,
        check=True,
    )
    return output_dir / "html-multi"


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


@pytest.fixture(scope="session")
def server(request):
    external_url = request.config.getoption("--server-url")

    if external_url:
        yield external_url
        return

    site_dir = request.config.getoption("--site-dir")
    if site_dir is None:
        site_dir = build_test_blueprint_site(request.config.getoption("--test-blueprint"))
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


SITE_SOURCE_ROOTS = ("src", "tests/VersoBlueprintTests", "tests/test_blueprints")
SITE_SOURCE_SUFFIXES = {".lean", ".mjs", ".js", ".css"}
SKIPPED_SOURCE_DIRS = {".lake", "_out", ".venv", "node_modules"}
_newest_site_source_mtime: float | None = None


def newest_site_source_mtime() -> float:
    """The newest modification time among the sources a generated site is built from."""
    global _newest_site_source_mtime
    if _newest_site_source_mtime is None:
        newest = 0.0
        for root in SITE_SOURCE_ROOTS:
            for directory, subdirs, files in os.walk(PACKAGE_ROOT / root):
                subdirs[:] = [d for d in subdirs if d not in SKIPPED_SOURCE_DIRS]
                for file in files:
                    if Path(file).suffix in SITE_SOURCE_SUFFIXES:
                        newest = max(newest, os.path.getmtime(os.path.join(directory, file)))
        _newest_site_source_mtime = newest
    return _newest_site_source_mtime


def prebuilt_site_is_current(site: Path) -> bool:
    """Whether a prebuilt site exists and is newer than every source it is built from.

    A site left over from an earlier build would otherwise be served as is, and its
    tests would fail, or pass, against old output."""
    index = site / "index.html"
    if not index.is_file():
        return False
    if index.stat().st_mtime >= newest_site_source_mtime():
        return True
    warnings.warn(f"prebuilt site {site} predates its sources; building a fresh copy")
    return False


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
                if prebuilt_site is not None and prebuilt_site_is_current(prebuilt_site):
                    target_site = prebuilt_site
                else:
                    isolated_root = tmp_path_factory.mktemp(f"named-site-{name}")
                    subprocess.run(
                        [
                            sys.executable,
                            "-m",
                            "scripts.blueprint_test_blueprints",
                            "generate-all",
                            "--output-root",
                            str(isolated_root),
                            name,
                        ],
                        cwd=PACKAGE_ROOT,
                        check=True,
                    )
                    target_site = isolated_root / name / "html-multi"
                sites[name] = stack.enter_context(serve_site(target_site))
            return sites[name]

        yield get_site


@pytest.fixture(scope="session")
def playwright_instance():
    with sync_playwright() as p:
        yield p


@pytest.fixture(scope="session", params=["chromium", "firefox"])
def browser(request, playwright_instance):
    browser_type = request.param
    selected_browsers = selected_browser_types(request.config.getoption("browser"))
    if browser_type not in selected_browsers:
        pytest.skip(f"browser {browser_type} not selected")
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
