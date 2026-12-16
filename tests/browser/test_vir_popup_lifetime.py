"""Interaction between Blueprint's page lifetime and nested Cast previews."""

import re

import pytest
from playwright.sync_api import expect

from conftest import serve_site
from support import hold_preview_response
from test_vir_client import external_markup_manifest


@pytest.fixture
def declaration_trigger(page, external_markup_manifest):
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    with serve_site(external_markup_manifest.parent.parent) as url:
        page.goto(f"{url}/Blueprint-Summary/index.html", wait_until="networkidle")
        page.evaluate("document.querySelectorAll('details').forEach(d => d.open = true)")
        yield page.locator(
            '.bp_inline_preview_ref[data-bp-preview-key="Informal.LeanCodePreview.'
            'PreviewRuntimeShowcase.CodePanelDecls.previewExternalTheorem"]'
        ).first
        assert not errors, errors


@pytest.mark.parametrize("failure", [
    "missing-host", "missing-chunk", "invalid-chunk", "invalid-row", "invalid-option", "missing-record",
])
def test_declaration_popup_falls_back_to_cached_html(page, declaration_trigger, failure):
    def invalid_row(route):
        manifest = route.fetch().json()
        entry = next(row for row in manifest["previews"] if row["key"] == key)
        if failure == "invalid-option":
            entry["declPopupItems"][0]["fields"]["badge"] = {"kind": "none", "value": "unexpected"}
        elif failure == "missing-record":
            entry["declPopupItems"][0]["fields"]["locator"]["recordKey"] = "MissingRecord"
        else:
            entry["declPopupItems"] = [{"kind": "invalid"}]
        route.fulfill(json=manifest)

    key = declaration_trigger.get_attribute("data-bp-preview-key")
    if failure in ("invalid-row", "invalid-option", "missing-record"):
        page.route("**/blueprint-manifest.json", invalid_row)
    elif failure == "invalid-chunk":
        page.route("**/snippets/*.json", lambda route: route.fulfill(json={"records": []}))
    else:
        path = "**/blueprint-react-host.mjs" if failure == "missing-host" else "**/snippets/*.json"
        page.route(path, lambda route: route.fulfill(status=404, body="missing"))

    with page.expect_request("**/blueprint-html-cache.json", timeout=15000):
        declaration_trigger.hover()
    panel = page.locator("#bp-inline-preview-panel")
    declaration = panel.locator('[data-decl="PreviewRuntimeShowcase.CodePanelDecls.previewExternalTheorem"]')
    expect(declaration).to_be_visible()
    expect(declaration).to_contain_text("previewExternalTheorem")
    expect(declaration.locator("[data-verso-token]")).to_have_count(0)


@pytest.mark.parametrize("with_snippet", [False, True])
def test_declaration_popup_preserves_diagnostic_rows(page, declaration_trigger, with_snippet):
    key = declaration_trigger.get_attribute("data-bp-preview-key")
    requests = []
    page.on("request", lambda request: requests.append(request.url))

    def insert_diagnostics(route):
        manifest = route.fetch().json()
        entry = next(row for row in manifest["previews"] if row["key"] == key)
        snippets = entry["declPopupItems"] if with_snippet else []
        entry["declPopupItems"] = [
            {"kind": "missing", "value": "UnknownDecl"},
            *snippets,
            {"kind": "renderError", "fields": {
                "written": "BrokenDecl", "message": "module unavailable",
                "sourceHref": {"kind": "some", "value": "#source"},
            }},
        ]
        route.fulfill(json=manifest)

    page.route("**/blueprint-manifest.json", insert_diagnostics)
    declaration_trigger.hover()
    rows = page.locator("#bp-inline-preview-panel .bp_external_decl_list > li.bp_external_decl_item")
    expect(rows).to_have_count(3 if with_snippet else 2, timeout=15000)
    expect(rows.first).to_contain_text("UnknownDecl")
    if with_snippet:
        expect(rows.nth(1)).to_contain_text("previewExternalTheorem")
        expect(rows.nth(1).locator("[data-verso-token]").first).to_be_visible()
    expect(rows.last).to_contain_text("BrokenDecl")
    expect(rows.last).to_contain_text("module unavailable")
    expect(rows.last.locator("a")).to_have_attribute("href", "#source")
    assert any("/snippets/" in url for url in requests) == with_snippet
    assert not any("blueprint-html-cache.json" in url for url in requests)


@pytest.mark.parametrize("resource", ["/blueprint-manifest.json", "/snippets/"])
@pytest.mark.parametrize("persisted", [False, True])
def test_pagehide_during_declaration_load(page, declaration_trigger, resource, persisted):
    with hold_preview_response(page, resource, declaration_trigger.hover):
        page.evaluate("""persisted => {
            window.dispatchEvent(new PageTransitionEvent('pagehide', {persisted}));
        }""", persisted)
    tokens = page.locator("#bp-inline-preview-panel [data-verso-token]")
    if persisted:
        expect(tokens.first).to_be_visible()
    else:
        expect(tokens).to_have_count(0)


@pytest.mark.parametrize("interaction", ["pointer", "keyboard", "child"])
def test_escape_dismisses_cast_before_inline_preview(page, declaration_trigger, interaction):
    declaration_trigger.hover()
    main = page.locator("#bp-inline-preview-panel")
    panel = main
    if interaction == "child":
        # Reuse the same declaration as a nested trigger in the first panel.
        expect(main.locator("[data-verso-token]").first).to_be_visible()
        declaration_trigger.evaluate("""trigger => {
            const nested = trigger.cloneNode(true);
            document.querySelector('#bp-inline-preview-panel .bp_preview_panel_title').append(nested);
            nested.dispatchEvent(new MouseEvent('mouseover', {bubbles: true}));
        }""")
        panel = page.locator("#bp-inline-preview-child-panel")
    token = panel.locator("code.hl.lean[data-verso-hovers] [data-verso-token-index]").first
    expect(token).to_be_visible()
    if interaction != "pointer":
        expect(token).to_have_attribute("tabindex", "0")
        token.focus()
        page.keyboard.press("Enter")
    else:
        token.hover()
    tooltip = panel.locator("[data-verso-hover-popover]")
    expect(tooltip).to_be_visible()
    page.keyboard.press("Escape")
    expect(tooltip).to_have_count(0)
    expect(panel).to_be_visible()
    expect(main).to_be_visible()

    # Holding the same key, composing, or an earlier handler consuming Escape
    # must not dismiss the enclosing preview.
    page.evaluate("""() => {
        for (const flags of [{repeat: true}, {isComposing: true}, {prevented: true}]) {
            const event = new KeyboardEvent('keydown', {key: 'Escape', cancelable: true, ...flags});
            if (flags.prevented) event.preventDefault();
            document.dispatchEvent(event);
        }
    }""")
    expect(panel).to_be_visible()
    # A different Cast instance elsewhere on the page cannot claim this panel.
    page.evaluate("""() => {
        const other = document.body.appendChild(document.createElement('span'));
        other.dataset.versoHoverPopover = 'true';
    }""")
    page.keyboard.press("Escape")
    expect(panel).to_be_hidden()
    if interaction == "child":
        expect(main).to_be_visible()
        page.keyboard.press("Escape")
    expect(main).to_be_hidden()
    if interaction == "pointer":
        # Firefox sends a new mouseover from the hidden panel to the link
        # exposed underneath. Only a fresh pointer entry should reopen it.
        page.evaluate("() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))")
        expect(main).to_be_hidden()
        page.mouse.move(1, 1)
        declaration_trigger.hover()
        expect(main).to_be_visible()


@pytest.fixture
def external_surface(page, server):
    page.goto(server)
    page.evaluate("""async () => {
        const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
        await api.mountPageUi();
        const panel = document.createElement('aside');
        panel.id = 'surface-test';
        panel.hidden = true;
        panel.innerHTML = '<header></header><section></section>';
        document.body.appendChild(panel);
        window.surface = api.createPreviewSurface({
            panel, titleSelector: 'header', bodySelector: 'section',
            onHide: () => panel.dataset.hiddenByUser = 'yes'
        });
    }""")
    return page.locator("#surface-test")


@pytest.mark.parametrize("operation", ["showContent", "replaceBody", "hide", "dispose"])
def test_surface_supersedes_pending_preview(page, external_surface, operation):
    """No stale body, diagnostic or onShown after a replacement or teardown."""
    def show():
        page.evaluate("""() => surface.showPreview({
            previewKey: 'group_peer_one--statement',
            onShown: () => surface.panel.dataset.stale = 'yes'
        })""")

    with hold_preview_response(page, "/bodies/", show):
        if operation == "dispose":
            page.evaluate("async () => (await import('/-verso-data/Commands/page-ui-vir.mjs')).disposePageUi()")
        else:
            page.evaluate("op => surface[op]({heading: 'New', html: 'Replacement'})", operation)
    assert external_surface.get_attribute("data-stale") is None
    assert external_surface.get_attribute("data-hidden-by-user") == ("yes" if operation == "hide" else None)
    if operation in ("hide", "dispose"):
        expect(external_surface).to_be_hidden()
    else:
        expect(external_surface.locator("section")).to_have_text("Replacement")


def test_dispose_unmounts_open_surface(page, external_surface):
    page.evaluate("() => surface.showPreview({previewKey: 'group_peer_one--statement'})")
    expect(external_surface).to_contain_text("First peer in the same group.")
    page.evaluate("async () => (await import('/-verso-data/Commands/page-ui-vir.mjs')).disposePageUi()")
    expect(external_surface).to_be_hidden()
    expect(external_surface.locator("section")).to_be_empty()


def test_superseded_react_commit_skips_hydration(page, external_surface):
    """Select another key after root.render but before React runs its ref."""
    def show():
        page.evaluate("""async () => {
            const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
            api.registerPreviewHydrator('observeCommit', root => {
                if (surface.body.contains(root)) surface.panel.dataset.hydrated = root.textContent;
            });
            surface.showPreview({
                previewKey: 'group_peer_one--statement',
                onShown: () => queueMicrotask(() => surface.showPreview({
                    previewKey: 'typed_native_only--statement'
                }))
            });
        }""")

    with hold_preview_response(page, "/blueprint-html-cache.json", show):
        expect(external_surface).to_contain_text("First peer in the same group.")
        assert external_surface.get_attribute("data-hydrated") is None
    expect(external_surface).to_have_attribute("data-hydrated", re.compile("keeps its rendered body"))
