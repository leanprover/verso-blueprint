from __future__ import annotations

from contextlib import contextmanager
import fcntl
import socket
import subprocess
import time
import urllib.request
from pathlib import Path

from playwright.sync_api import Locator, Page


PACKAGE_ROOT = Path(__file__).resolve().parents[2]


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


@contextmanager
def lake_build_lock():
    """Serialize Lake builds and Lean runs against PACKAGE_ROOT across xdist workers.

    Lake has no inter-process build lock, so concurrent `lake build`, `lake exe`, or
    `lake lean` invocations against the shared package root can race on `.lake/build/`
    artifacts or `project_template/` files.
    """
    lock_dir = PACKAGE_ROOT / ".lake" / "browser-locks"
    lock_dir.mkdir(parents=True, exist_ok=True)
    lock_path = lock_dir / "lake-build.lock"
    with open(lock_path, "w", encoding="utf-8") as handle:
        fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(handle.fileno(), fcntl.LOCK_UN)


def wait_for_server(url: str, proc: subprocess.Popen[bytes], timeout_s: float = 10.0) -> None:
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        if proc.poll() is not None:
            raise RuntimeError(f"local test server exited early with code {proc.returncode}")
        try:
            with urllib.request.urlopen(url):
                return
        except OSError:
            time.sleep(0.1)
    raise RuntimeError(f"timed out waiting for local test server at {url}")


def record_runtime_errors(page: Page) -> list[str]:
    errors: list[str] = []

    page.on("pageerror", lambda exc: errors.append(str(exc)))

    def on_console(msg) -> None:
        if msg.type == "error":
            errors.append(msg.text)

    page.on("console", on_console)
    return errors


def assert_no_runtime_errors(errors: list[str]) -> None:
    relevant = [
        err
        for err in errors
        if "cancelChildHide" in err or "ReferenceError" in err or "Uncaught" in err
    ]
    assert not relevant, "\n".join(relevant)


def blueprint_render_api_script(body: str) -> str:
    return f"""
    async () => {{
        async function loadBlueprintRenderApi() {{
            const moduleUrl = new URL(
                "-verso-data/blueprint-page-runtime.mjs",
                document.baseURI
            ).href;
            const runtime = await import(moduleUrl);
            if (runtime && runtime.blueprintPageRuntime) {{
                return runtime;
            }}
            throw new Error("Blueprint page runtime did not expose a render API");
        }}
        const runtime = await loadBlueprintRenderApi();
        const api = runtime.blueprintPageRuntime;
        {body}
    }}
    """


def standalone_preview_script(body: str) -> str:
    return f"""
    async () => {{
        const module = await import(new URL("-verso-data/api/preview.mjs", document.baseURI).href);
        const api = module.createPreview();
        {body}
    }}
    """


def wait_for_blueprint_render_api(page: Page) -> None:
    page.evaluate(blueprint_render_api_script("return true;"))


def open_relation_popup(page: Page, chip: Locator) -> Locator:
    """Open a relation chip's popup and return it.

    Relation popups open on click and are built in the page body, beside their chip
    rather than inside it.
    """
    chip.click()
    return page.locator(".bp_preview_panel.bp_relation_panel:not([hidden])")


def open_source_popup(page: Page, chip: Locator) -> Locator:
    """Hover a source provenance chip and return its popup.

    The page runtime builds source popups from the chip's template, in the page body.
    """
    chip.hover()
    return page.locator(".bp_preview_panel.bp_source_ref_panel:not([hidden])")
