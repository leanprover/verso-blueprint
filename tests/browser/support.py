from __future__ import annotations

from contextlib import contextmanager
import fcntl
import json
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


def wait_for_blueprint_render_api(page: Page) -> None:
    page.evaluate(blueprint_render_api_script("return true;"))


def reveal_summary_trigger(trigger: Locator) -> Locator:
    """Open just this row. Expanding the full summary stalls Firefox during accessibility snapshots."""
    trigger.locator("xpath=ancestor::details").evaluate_all(
        "panels => panels.forEach(panel => { panel.open = true; })"
    )
    return trigger


def route_rich_code_group(page: Page, key: str, failure: str | None = None) -> None:
    """Give one mixed group a rich fragment and an occurrence-specific diagnostic."""
    inline = None

    def rich_member(route):
        nonlocal inline
        manifest = route.fetch().json()
        entries = {row["key"]: row for row in manifest["previews"]}
        group = entries[key]
        members = {entries[k]["targetKind"]: k for k in group["leanCodePreviewKeys"]}
        inline = members["inlineLeanCode"]
        entries[inline]["declPopupItems"] = []
        group["panelOverrides"] = [[members["leanDecl"], {"kind": "missing", "value": "OccurrenceOnly"}]]
        route.fulfill(json=manifest)

    def fragment(route):
        if failure == "fetch":
            route.fulfill(status=503, body="unavailable")
            return
        html = (
            '<pre>rich panel</pre><span class="bp_math inline">a^2</span>'
            '<div class="bp_math display">b^2</div>'
        )
        entries = [] if failure == "absent" else [{"key": inline, "html": html}]
        route.fulfill(json={"entries": entries})

    page.route("**/blueprint-manifest.json", rich_member)
    page.route("**/blueprint-html-cache.json", fragment)


@contextmanager
def hold_preview_response(page: Page, resource: str, trigger):
    """Run the interaction while a real response is held at the fetch boundary."""
    page.evaluate("""resource => {
        const fetch = window.fetch;
        window.fetch = async (...args) => {
            const response = await fetch.call(window, ...args);
            if (!response.url.includes(resource)) return response;
            window.fetch = fetch;
            const body = await response.arrayBuffer();
            await new Promise(resolve => {
                window.resumeResponse = resolve;
                document.body.dataset.responseHeld = "true";
            });
            return new Response(body, {headers: response.headers});
        };
    }""", resource)
    trigger()
    # Wait for the exact marker without snapshotting the entire page on each retry.
    page.locator('body[data-response-held="true"]').wait_for(state="attached", timeout=15000)
    try:
        yield
    finally:
        page.evaluate("""async () => {
            window.resumeResponse();
            delete window.resumeResponse;
            delete document.body.dataset.responseHeld;
            // Let the promise chain settle and the browser report unhandled rejections.
            await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
        }""")


def manifest_entries(server):
    with urllib.request.urlopen(f"{server}/-verso-data/blueprint-manifest.json") as response:
        manifest = json.load(response)
    return manifest, {entry["key"]: entry for entry in manifest["previews"]}


def preview_body_texts(page: Page, keys: list[str]) -> list[str]:
    """The text each preview key shows in a page preview surface.

    Uses the surface's own choice between a typed body and a rendered fragment, as
    the page's graph and popups do; an unavailable preview shows no text.
    """
    return page.evaluate(
        blueprint_render_api_script(
            """
            await api.mountPageUi();
            const texts = [];
            for (const key of keys) {
                const panel = api.createPreviewPanel({ roleClass: "bp_test_panel", parent: document.body });
                const surface = api.createPreviewSurface({ panel });
                surface.showPreview({ previewKey: key });
                const body = panel.querySelector(".bp_preview_panel_body");
                const deadline = Date.now() + 5000;
                while (!body.textContent.trim() && Date.now() < deadline) {
                    await new Promise(resolve => setTimeout(resolve, 25));
                }
                texts.push(body.textContent);
                surface.hide();
                panel.remove();
            }
            return texts;
            """
        ).replace("async () =>", "async (keys) =>", 1),
        keys,
    )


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
