"""Interaction between Blueprint's page lifetime and nested Cast previews."""

import json
import re

import pytest
from playwright.sync_api import expect

from conftest import serve_site
from support import blueprint_render_api_script, hold_preview_response, reveal_summary_trigger, route_rich_code_group
from test_vir_client import external_markup_manifest, summary_declaration_link


@pytest.fixture
def declaration_page(page, external_markup_manifest):
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    with serve_site(external_markup_manifest.parent.parent) as url:
        page.goto(f"{url}/Blueprint-Summary/index.html", wait_until="networkidle")
        yield page
        assert not errors, errors


@pytest.fixture
def declaration_trigger(declaration_page):
    return summary_declaration_link(
        declaration_page, "PreviewRuntimeShowcase.CodePanelDecls.previewExternalTheorem"
    )


def test_typed_popup_empty_project_prelude_overrides_page(declaration_page, external_markup_manifest):
    assert json.loads(external_markup_manifest.read_text())["texPrelude"] == ""
    declaration_page.evaluate(r"""() => {
        window.bpTexPreludeTable = {default: "\\def\\hostmacro{OtherSite}"};
    }""")
    summary_declaration_link(
        declaration_page, "PreviewRuntimeShowcase.CodePanelDecls.docstringReferenceSource"
    ).hover()
    panel = declaration_page.locator("#bp-inline-preview-panel")
    # KaTeX records the full input (including any injected macros) in MathML.
    annotation = panel.locator('[data-verso-math-mode] annotation[encoding="application/x-tex"]').first
    annotation.wait_for(state="attached", timeout=15000)
    assert annotation.text_content() == "n + 1"


@pytest.mark.parametrize("failure", [
    "missing-host", "missing-chunk", "invalid-chunk", "invalid-row", "invalid-option", "missing-record",
])
def test_declaration_popup_load_failure_shows_diagnostic_without_cache(page, declaration_trigger, failure):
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
    requests = []
    page.on("request", lambda request: requests.append(request.url))
    page.route("**/blueprint-html-cache.json", lambda route: route.abort())
    if failure in ("invalid-row", "invalid-option", "missing-record"):
        page.route("**/blueprint-manifest.json", invalid_row)
    elif failure == "invalid-chunk":
        page.route("**/snippets/*.json", lambda route: route.fulfill(json={"records": []}))
    else:
        path = "**/blueprint-react-host.mjs" if failure == "missing-host" else "**/snippets/*.json"
        page.route(path, lambda route: route.fulfill(status=404, body="missing"))

    declaration_trigger.hover()
    panel = page.locator("#bp-inline-preview-panel")
    panel.wait_for(state="visible", timeout=15000)
    message = panel.locator('.bp_preview_message[data-bp-preview-message="error"]')
    message.wait_for(state="visible", timeout=15000)
    expect(message).to_contain_text("Preview unavailable")
    expect(message).to_contain_text(key)
    expect(panel.locator("li.bp_external_decl_item")).to_have_count(0)
    expect(panel.locator("[data-decl]")).to_have_count(0)
    assert not any("blueprint-html-cache.json" in url for url in requests), requests


@pytest.mark.parametrize("with_snippet, href", [(False, "#source"), (True, "#source"), (True, None), (False, "")])
def test_declaration_popup_preserves_diagnostic_rows(page, declaration_trigger, with_snippet, href):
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
                "sourceHref": {"kind": "some", "value": href} if href is not None else {"kind": "none"},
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
    expect(rows.last.locator(".bp_external_decl_render_error")).to_have_text("Render failed: module unavailable")
    assert rows.last.inner_text().lower().count("render failed") == 1
    if href:
        expect(rows.last.get_by_role("link", name="open source")).to_have_attribute("href", href)
    else:
        expect(rows.last.locator("a")).to_have_count(0)
    assert any("/snippets/" in url for url in requests) == with_snippet
    assert not any("blueprint-html-cache.json" in url for url in requests)


def dispatch_escape(page):
    """Report whether the active layer consumed Escape before it reached the host."""
    return page.evaluate("""() => {
        const event = new KeyboardEvent('keydown', {key: 'Escape', bubbles: true, cancelable: true});
        (document.activeElement ?? document).dispatchEvent(event);
        return event.defaultPrevented;
    }""")


def wait_for_first_token(tokens):
    # While the first token loads, Playwright's expect snapshots the expanded
    # summary on each missing-element retry. That can stall rendering in Firefox.
    token = tokens.first
    token.wait_for(state="visible", timeout=5000)
    return token


@pytest.mark.parametrize("resource", ["/blueprint-manifest.json", "/snippets/"])
@pytest.mark.parametrize("persisted", [False, True])
def test_pagehide_during_declaration_load(page, declaration_trigger, resource, persisted):
    with hold_preview_response(page, resource, declaration_trigger.hover):
        page.evaluate("""persisted => {
            window.dispatchEvent(new PageTransitionEvent('pagehide', {persisted}));
        }""", persisted)
    tokens = page.locator("#bp-inline-preview-panel [data-verso-token]")
    if persisted:
        wait_for_first_token(tokens)
    else:
        expect(tokens).to_have_count(0)


@pytest.mark.parametrize("child", [False, True])
def test_inline_response_does_not_cancel_a_newer_leave(page, declaration_trigger, child):
    """The request settles in the gap between leaving a trigger and hiding its panel."""
    page.clock.install()
    page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    main = page.locator("#bp-inline-preview-panel")
    if child:
        declaration_trigger.dispatch_event("mouseover")
        wait_for_first_token(main.locator("[data-verso-token]"))
    page.clock.pause_at(page.evaluate("new Date(Date.now() + 1000).toISOString()"))
    declaration_trigger.evaluate("""(trigger, child) => {
        if (child) {
            trigger = document.querySelector('#bp-inline-preview-panel .bp_preview_panel_title')
                .appendChild(trigger.cloneNode(true));
        }
        // Both events run before any promise continuation can paint the panel.
        trigger.dispatchEvent(new MouseEvent('mouseover', {bubbles: true}));
        trigger.dispatchEvent(new MouseEvent('mouseout', {bubbles: true}));
    }""", child)
    panel = page.locator("#bp-inline-preview-child-panel") if child else main
    expect(panel).to_be_visible(timeout=15000)
    page.clock.fast_forward(500)
    expect(panel).to_be_hidden()
    if child:
        expect(main).to_be_visible()


def test_old_trigger_leave_cannot_hide_a_second_link_to_the_same_preview(page, declaration_trigger):
    page.clock.install()
    page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    declaration_trigger.evaluate("""trigger => {
        const next = trigger.cloneNode(true);
        trigger.after(next);
        trigger.dispatchEvent(new MouseEvent('mouseover', {bubbles: true}));
        next.dispatchEvent(new MouseEvent('mouseover', {bubbles: true}));
    }""")
    main = page.locator("#bp-inline-preview-panel")
    wait_for_first_token(main.locator("[data-verso-token]"))
    page.clock.pause_at(page.evaluate("new Date(Date.now() + 1000).toISOString()"))
    declaration_trigger.dispatch_event("mouseout")
    page.clock.fast_forward(500)
    expect(main).to_be_visible()


def test_cast_portal_renders_token_markdown(declaration_page):
    page = declaration_page
    trigger = reveal_summary_trigger(
        page.locator('.bp_inline_preview_ref:has(a[href$="#PanelInlineDocstringedStructure"])').first
    )
    trigger.hover()
    panel = page.locator("#bp-inline-preview-panel")
    tokens = panel.locator("code.hl.lean[data-verso-hovers] [data-verso-token-index]")
    name = tokens.filter(has_text=re.compile("^PanelInlineDocstringedStructure$")).first
    name.wait_for(state="visible", timeout=15000)
    name.focus()
    page.keyboard.press("Enter")
    tooltip = panel.locator(".bp_preview_panel_portal [data-verso-hover-popover]")
    docs = tooltip.locator(".docstring")
    expect(docs.locator("li")).to_have_count(3)
    expect(docs.locator("li code")).to_have_text("left")
    expect(docs.locator("strong")).to_have_text("Bold text")
    expect(docs).to_contain_text("Lean reference")
    # Keep a tooltip noninteractive. Cast shows the label and the host supplies math.
    expect(docs.locator("a")).to_have_count(0)
    expect(docs.locator(".katex")).to_be_visible()
    page.keyboard.press("Escape")
    expect(tooltip).to_have_count(0)
    expect(name).to_be_focused()

    # A thematic break is outside Cast's supported subset. Preserve the source.
    right = tokens.filter(has_text=re.compile("^right$")).first
    right.focus()
    page.keyboard.press("Enter")
    expect(docs).to_contain_text("The right inline field.")
    expect(docs).to_contain_text("---")
    expect(docs).to_contain_text("A horizontal rule ends the example.")
    page.keyboard.press("Escape")
    expect(tooltip).to_have_count(0)
    expect(right).to_be_focused()
    expect(panel).to_be_visible()


@pytest.mark.parametrize("interaction", ["pointer", "keyboard", "child"])
def test_escape_dismisses_cast_before_inline_preview(page, declaration_trigger, interaction):
    snippets = []
    page.on("request", lambda r: snippets.append(r.url) if "/snippets/" in r.url else None)
    declaration_trigger.hover()
    main = page.locator("#bp-inline-preview-panel")
    panel = main
    if interaction == "child":
        # Reuse the same declaration as a nested trigger in the first panel.
        wait_for_first_token(main.locator("[data-verso-token]"))
        declaration_trigger.evaluate("""trigger => {
            const nested = trigger.cloneNode(true);
            document.querySelector('#bp-inline-preview-panel .bp_preview_panel_title').append(nested);
            nested.dispatchEvent(new MouseEvent('mouseover', {bubbles: true}));
        }""")
        panel = page.locator("#bp-inline-preview-child-panel")
    token = wait_for_first_token(panel.locator("code.hl.lean[data-verso-hovers] [data-verso-token-index]"))
    code_el = panel.locator("code.hl.lean[data-verso-hovers]").first
    source_before = code_el.text_content()
    if interaction != "pointer":
        expect(token).to_have_attribute("tabindex", "0")
        token.focus()
        page.keyboard.press("Enter")
    else:
        token.hover()
    # Both portals read one declaration chunk, but only the active one hosts the tooltip.
    assert len(snippets) == 1, snippets
    portal_layer = panel.locator(".bp_preview_panel_portal")
    tooltip = portal_layer.locator("[data-verso-hover-popover]")
    expect(tooltip).to_be_visible()
    expected_mode = "pointer" if interaction == "pointer" else "keyboard"
    expect(tooltip).to_have_attribute("data-verso-hover-portal", expected_mode)
    expect(token).to_have_attribute("data-verso-hover-anchor", "true")
    expect(panel.locator(".bp_preview_panel_body [data-verso-hover-popover]")).to_have_count(0)
    assert code_el.text_content() == source_before
    if interaction != "pointer":
        tooltip_id = tooltip.get_attribute("id")
        assert tooltip_id
        expect(token).to_have_attribute("aria-describedby", tooltip_id)
    page.keyboard.press("Escape")
    expect(tooltip).to_have_count(0)
    expect(panel.locator("[data-verso-hover-anchor]")).to_have_count(0)
    if interaction != "pointer":
        assert token.evaluate("el => document.activeElement === el")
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
    # A marker without a live Cast layer must never claim a key.
    panel.evaluate("""panel => {
        panel.appendChild(document.createElement('span')).dataset.versoHoverPopover = 'true';
    }""")
    assert dispatch_escape(page)
    expect(panel).to_be_hidden()
    if interaction == "child":
        expect(main).to_be_visible()
        assert dispatch_escape(page)
    expect(main).to_be_hidden()
    assert not dispatch_escape(page)
    if interaction == "pointer":
        # Dismissal can expose another inline or summary trigger under a
        # stationary pointer. Only a fresh entry should open a preview.
        page.evaluate("() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))")
        expect(page.locator(".bp_preview_panel:visible")).to_have_count(0)
        page.mouse.move(1, 1)
        declaration_trigger.hover()
        expect(main).to_be_visible()


def test_portal_travel_and_remount(page, declaration_trigger):
    """The hover is reachable, does not enter a code selection, and dies with the panel."""
    declaration_trigger.hover()
    main = page.locator("#bp-inline-preview-panel")
    layer = main.locator(":scope > .bp_preview_panel_portal")
    code = main.locator("code.hl.lean[data-verso-hovers]").first
    token = code.locator("[data-verso-token-index]").first
    expect(token).to_be_visible(timeout=15000)
    source = code.text_content()
    token.hover()
    tooltip = layer.get_by_role("tooltip")
    expect(tooltip).to_be_visible()
    tooltip.hover()
    expect(tooltip).to_be_visible()
    assert code.evaluate("""el => {
        const range = document.createRange();
        range.selectNodeContents(el);
        return range.toString();
    }""") == source
    page.evaluate("""async () => {
        const {disposePageUi} = await import('/-verso-data/Commands/page-ui-vir.mjs');
        const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
        disposePageUi();
        await api.mountPageUi();
    }""")
    expect(layer).to_have_count(1)
    expect(tooltip).to_have_count(0)
    expect(main).to_be_hidden()
    page.mouse.move(1, 1)
    declaration_trigger.hover()
    token.hover()
    expect(tooltip).to_be_visible()
    page.keyboard.press("Escape")
    expect(tooltip).to_have_count(0)
    expect(main).to_be_visible()


def test_portal_tooltip_escapes_body_scroller_and_ignores_stationary_child_dismissal(
    page, declaration_trigger
):
    """Portal tooltips render unclipped outside `.bp_preview_panel_body`, and dismissing an
    overlapping child panel under a stationary pointer must not spuriously open a token hover."""
    declaration_trigger.hover()
    main = page.locator("#bp-inline-preview-panel")
    expect(main.locator("[data-verso-token]").first).to_be_visible(timeout=15000)

    # Constrain the scrolling body so a tooltip inside it would be clipped, then verify
    # the portal tooltip sits outside `.bp_preview_panel_body` with valid viewport geometry.
    body = main.locator(".bp_preview_panel_body")
    body.evaluate("el => { el.style.maxHeight = '44px'; el.style.overflow = 'auto'; }")
    token = main.locator("code.hl.lean[data-verso-hovers] [data-verso-token-index]").first
    token.scroll_into_view_if_needed()
    token.hover()
    portal_tooltip = main.locator(".bp_preview_panel_portal [data-verso-hover-popover]")
    expect(portal_tooltip).to_be_visible(timeout=5000)
    geom = page.evaluate("""() => {
        const bodyRect = document.querySelector('#bp-inline-preview-panel .bp_preview_panel_body').getBoundingClientRect();
        const tip = document.querySelector('#bp-inline-preview-panel .bp_preview_panel_portal [data-verso-hover-popover]');
        const tipRect = tip.getBoundingClientRect();
        const style = getComputedStyle(tip);
        return {
            position: style.position,
            tipWidth: tipRect.width,
            tipHeight: tipRect.height,
            tipTop: tipRect.top,
            tipBottom: tipRect.bottom,
            tipLeft: tipRect.left,
            tipRight: tipRect.right,
            bodyBottom: bodyRect.bottom,
            bodyTop: bodyRect.top,
            viewportWidth: window.innerWidth,
            viewportHeight: window.innerHeight,
            insideBody: document.querySelector('#bp-inline-preview-panel .bp_preview_panel_body').contains(tip),
        };
    }""")
    assert geom["position"] == "fixed", geom
    assert not geom["insideBody"], geom
    assert geom["tipWidth"] > 0 and geom["tipHeight"] > 0, geom
    assert geom["tipLeft"] >= 0 and geom["tipRight"] <= geom["viewportWidth"] + 1, geom
    assert geom["tipTop"] >= 0 and geom["tipBottom"] <= geom["viewportHeight"] + 1, geom
    # Tooltip extends beyond the 44px scrolling body instead of being clipped inside it.
    assert geom["tipBottom"] > geom["bodyBottom"] or geom["tipTop"] < geom["bodyTop"], geom

    # Dismiss the tooltip and restore normal body height, then test stationary pointer
    # under an overlapping child panel dismissed by Escape.
    page.keyboard.press("Escape")
    expect(portal_tooltip).to_have_count(0)
    body.evaluate("el => { el.style.maxHeight = ''; el.style.overflow = ''; }")

    # Open a child panel and position it directly over the main panel's Cast token.
    declaration_trigger.evaluate("""trigger => {
        const nested = trigger.cloneNode(true);
        document.querySelector('#bp-inline-preview-panel .bp_preview_panel_title').append(nested);
        nested.dispatchEvent(new MouseEvent('mouseover', {bubbles: true}));
    }""")
    child = page.locator("#bp-inline-preview-child-panel")
    expect(child.locator("[data-verso-token]").first).to_be_visible(timeout=15000)
    token_box = token.bounding_box()
    assert token_box is not None
    tx = token_box["x"] + token_box["width"] / 2
    ty = token_box["y"] + token_box["height"] / 2
    child.evaluate(
        """(el, pos) => {
            el.style.left = `${Math.max(4, pos.x - 40)}px`;
            el.style.top = `${Math.max(4, pos.y - 20)}px`;
        }""",
        {"x": tx, "y": ty},
    )
    # Move pointer onto the child panel directly above the main token, wait for child panel
    # hover to settle, then dismiss child with Escape while pointer stays stationary.
    page.mouse.move(tx, ty)
    page.keyboard.press("Escape")
    # If a child token tooltip opened under the cursor, a second Escape closes the child panel.
    if child.is_visible():
        page.keyboard.press("Escape")
    expect(child).to_be_hidden()
    expect(main).to_be_visible()
    page.evaluate("() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))")
    expect(portal_tooltip).to_have_count(0)

    # Genuine pointer re-entry onto the token MUST still open the portal tooltip.
    page.mouse.move(1, 1)
    token.hover()
    expect(portal_tooltip).to_be_visible(timeout=5000)
    page.keyboard.press("Escape")
    expect(portal_tooltip).to_have_count(0)


def test_template_previews_follow_inserted_content_without_retaining_roots(page, server):
    page.goto(f"{server}/Code-Panels/")
    # Replacing a hydrated subtree must not leave one panel and its listeners per old root.
    sizes = page.evaluate(blueprint_render_api_script("""
        const source = document.querySelector('.bp_code_summary_preview_root');
        const fresh = source.cloneNode(true);
        const panels = () => document.querySelectorAll('.bp_preview_panel').length;
        await api.mountPageUi();
        const mounted = panels();
        const host = document.body.appendChild(document.createElement('div'));
        host.id = 'inserted';
        for (let i = 0; i < 4; ++i) {
            host.replaceChildren(fresh.cloneNode(true));
            api.hydrate(host);
        }
        // Insert a clone of a mounted root without a second hydration pass.
        host.replaceChildren(source.cloneNode(true));
        const link = document.createElement('a');
        link.href = '#latest';
        link.textContent = 'Current source';
        host.querySelector('template').content.replaceChildren(link);
        const trigger = host.querySelector('.bp_code_summary_preview_wrap');
        trigger.tabIndex = 0;
        trigger.focus();
        return [mounted, panels()];
    """))
    assert sizes[0] == sizes[1]
    panel = page.locator(".bp_code_summary_preview_panel")
    expect(panel).to_have_count(1)
    expect(panel).to_be_visible()
    link = panel.get_by_role("link", name="Current source")
    expect(link).to_be_visible()
    trigger = page.locator("#inserted .bp_code_summary_preview_wrap")
    assert trigger.evaluate("""node => {
        for (const flags of [{repeat: true}, {isComposing: true}, {canceled: true}]) {
            const ev = new KeyboardEvent('keydown', {key: 'ArrowDown', bubbles: true, cancelable: true, ...flags});
            if (flags.canceled) ev.preventDefault();
            node.dispatchEvent(ev);
            if (document.activeElement !== node || ev.defaultPrevented !== !!flags.canceled) return false;
        }
        return true;
    }""")
    # A pointer passing over another control must not redirect keyboard activation.
    page.locator(".bp_code_summary_preview_wrap").first.dispatch_event("mouseover")
    expect(link).to_have_count(0)
    expect(trigger).to_be_focused()
    page.keyboard.press("ArrowDown")
    expect(link).to_be_focused()
    page.keyboard.press("Escape")
    expect(panel).to_be_hidden()
    expect(trigger).to_be_focused()
    expect(page.locator("#inserted template")).to_have_count(1)
    trigger.dispatch_event("mouseover")
    expect(link).to_be_visible()
    trigger.evaluate("node => node.parentElement.remove()")
    expect(panel).to_be_hidden()


def test_source_button_opens_its_link_and_gets_focus_back(page, server):
    page.goto(f"{server}/Source-Metadata/")
    page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    chip = page.locator(
        '.bp_wrapper[title="custom_client_external_markdown_metadata"] .bp_source_ref_chip'
    ).first
    chip.focus()
    panel = page.locator(".bp_source_ref_panel")
    expect(panel).to_be_visible()
    for key in ["Enter", "Space", "ArrowDown"]:
        page.keyboard.press(key)
        expect(panel.locator("a[href]").first).to_be_focused()
        page.keyboard.press("Escape")
        expect(chip).to_be_focused()
        expect(panel).to_be_hidden()


def test_escape_cancels_source_activation_during_boot(page, server):
    page.goto(f"{server}/Source-Metadata/")
    chip = page.locator(
        '.bp_wrapper[title="custom_client_external_markdown_metadata"] .bp_source_ref_chip'
    ).first
    with hold_preview_response(page, ".wasm", chip.focus):
        page.keyboard.press("Enter")
        assert chip.evaluate("""el => el.dispatchEvent(new KeyboardEvent("keydown", {
            key: "Escape", bubbles: true, cancelable: true
        }))""")
    page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    expect(page.locator(".bp_source_ref_panel")).to_be_hidden()
    expect(chip).to_be_focused()
    page.keyboard.press("Space")
    expect(page.locator(".bp_source_ref_panel a").first).to_be_focused()


def test_failed_cold_activation_allows_passive_retry(page, server):
    page.goto(f"{server}/Source-Metadata/")
    chip = page.locator(
        '.bp_wrapper[title="custom_client_external_markdown_metadata"] .bp_source_ref_chip'
    ).first
    with hold_preview_response(page, ".wasm", chip.focus):
        page.evaluate("""() => {
            const append = document.body.appendChild;
            document.body.appendChild = function(node) {
                if (node.id === "bp-inline-preview-child-panel") {
                    delete document.body.appendChild;
                    throw Error("failed insertion");
                }
                return append.call(this, node);
            };
        }""")
        page.keyboard.press("Enter")
        page.evaluate(blueprint_render_api_script("""
            window.attempt = api.mountPageUi().then(() => false, () => true);
        """))
    assert page.evaluate("window.attempt")
    chip.dispatch_event("focusin")
    expect(page.locator(".bp_source_ref_panel")).to_be_visible()
    expect(chip).to_be_focused()


def test_source_activation_survives_cold_boot_and_pointer_crossover(page, server):
    page.goto(f"{server}/Source-Metadata/")
    chip = page.locator(
        '.bp_wrapper[title="custom_client_external_markdown_metadata"] .bp_source_ref_chip'
    ).first
    panel = page.locator(".bp_source_ref_panel")
    with hold_preview_response(page, ".wasm", chip.focus):
        page.keyboard.press("Enter")
    link = panel.locator("a[href]").first
    expect(link).to_be_focused()
    page.keyboard.press("Escape")
    expect(panel).to_be_hidden()
    chip.hover()
    chip.evaluate("button => button.click()")
    expect(link).to_be_focused()
    page.mouse.move(4, 4)
    page.locator(".bp_source_ref_chip").evaluate_all("""nodes => {
        const other = nodes.find(node => !node.closest('[title="custom_client_external_markdown_metadata"]'));
        other.dispatchEvent(new MouseEvent("mouseover", {bubbles: true}));
    }""")
    page.wait_for_timeout(400)  # outlast the hide timer
    expect(link).to_be_focused()
    page.keyboard.press("Escape")
    expect(chip).to_be_focused()
    chip.evaluate("button => button.click()")
    expect(link).to_be_focused()


@pytest.mark.parametrize("resource", [".wasm", "/blueprint-html-cache.json"])
def test_late_preview_activation_leaves_focus_where_the_reader_moved_it(page, server, resource):
    page.goto(f"{server}/Code-Panels/")
    if resource != ".wasm":
        page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    control = page.get_by_role("button", name="the Markdown source").first
    control.evaluate("""button => {
        const input = document.createElement('input');
        input.id = 'next-field';
        button.closest('.bp_inline_preview_ref').after(input);
    }""")
    with hold_preview_response(page, resource, control.focus):
        page.keyboard.press("Enter")
        page.keyboard.press("Tab")
        expect(page.locator("#next-field")).to_be_focused()
    page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    expect(page.locator("#next-field")).to_be_focused()
    expect(page.locator("#bp-inline-preview-panel")).to_be_hidden()


def test_summary_whitespace_does_not_mount_the_preview_controller(page, server):
    page.goto(f"{server}/Blueprint-Summary/")
    page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
    page.locator(".bp_summary").first.dispatch_event("mouseover")
    # Join any in-flight boot without asking for the controller. A mount triggered
    # by the whitespace would have completed by the time the same program is ready.
    mounted = page.evaluate("""async () => {
        const {getBlueprintProgram} = await import('/-verso-data/Commands/blueprint-vir-client.mjs');
        await getBlueprintProgram();
        return !!document.querySelector('#bp-inline-preview-panel');
    }""")
    assert not mounted


def test_summary_uses_inline_preview_on_cold_focus(page, server):
    page.goto(f"{server}/Blueprint-Summary/")
    page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
    summary = page.locator(".bp_summary").first
    trigger = summary.locator('[data-bp-preview-key="nested_inner--statement"]').first
    reveal_summary_trigger(trigger).locator("a").focus()
    panel = page.locator("#bp-inline-preview-panel")
    expect(panel).to_contain_text("Nested inner preview definition.", timeout=15000)
    expect(panel).to_have_attribute("data-bp-inline-host", "summary")
    expect(panel).to_be_visible()


def preview_panel(page, server, kind):
    path = {
        "summary": "Blueprint-Summary",
        "relation": "Preview-Relationships",
        "inline": "Inline-Hover-Previews",
    }[kind]
    page.goto(f"{server}/{path}/")
    if kind == "summary":
        trigger = page.locator('.bp_summary_preview_wrap[data-bp-preview-key="nested_inner--statement"]').first
        panels = page.locator("#bp-inline-preview-panel")
        expected = "Nested inner preview definition."
    elif kind == "relation":
        trigger = page.locator(
            '.bp_wrapper[title="prepared_resource_multiple"] .bp_extra_slot_uses .bp_relation_chip'
        ).first
        panels = page.locator(".bp_relation_panel")
        expected = "Available prepared resource body."
    else:
        trigger = page.locator('.bp_inline_preview_ref[data-bp-preview-key="nested_outer--statement"]').first
        panels = page.locator("#bp-inline-preview-panel")
        expected = "Outer theorem refers to"

    def select():
        trigger.dispatch_event("click" if kind == "relation" else "mouseover")

    return panels, select, expected


@pytest.mark.parametrize("kind", ["inline", "summary", "relation"])
def test_dismiss_pending_panel(page, server, kind):
    """Dismiss a panel while its first selection is loading, even if still hidden."""
    panels, select, expected = preview_panel(page, server, kind)
    page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    with hold_preview_response(page, "/bodies/", select):
        page.evaluate(blueprint_render_api_script("api.hidePreviewSurfaces();"))
        if kind == "relation":
            # Row listeners live until page disposal. Late focus must not reopen a closed panel.
            panels.locator('[data-bp-preview-header-label="prepared_resource_blank"]').dispatch_event("focusin")
    if kind == "relation":
        expect(panels.locator(".bp_relation_preview_body")).to_be_empty()
    expect(panels.filter(visible=True)).to_have_count(0)
    # A fresh selection of the same key must still work after cancellation.
    select()
    expect(panels.filter(visible=True).first).to_contain_text(expected)


@pytest.mark.parametrize("kind", ["summary", "relation"])
def test_preview_rebinds_after_page_disposal(page, server, kind):
    panels, select, expected = preview_panel(page, server, kind)
    for _ in range(2):
        page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
        select()
        if kind == "relation":
            expect(panels.locator(".bp_relation_item")).to_have_count(2)
        expect(panels.filter(visible=True)).to_contain_text(expected)
        page.evaluate("async () => (await import('/-verso-data/Commands/page-ui-vir.mjs')).disposePageUi()")
        expect(panels).to_have_count(0)


@pytest.fixture
def nested_panels(page, server):
    page.goto(f"{server}/Inline-Hover-Previews/")
    page.evaluate(blueprint_render_api_script("""
        await api.mountPageUi();
        api.registerPreviewHydrator("nested", root => {
            const panel = root.closest("#bp-inline-preview-child-panel");
            if (panel) panel.dataset.hydrations = String(Number(panel.dataset.hydrations || 0) + 1);
        });
    """))
    return page.locator("#bp-inline-preview-panel"), page.locator("#bp-inline-preview-child-panel")


@pytest.fixture
def child_reference(page, nested_panels):
    main, child = nested_panels
    first = page.locator('.bp_inline_preview_ref[data-bp-preview-key="nested_user--statement"] a').first
    second = main.locator('[data-bp-preview-key="nested_outer--statement"] a')
    first.focus()
    second.focus()
    expect(child).to_have_attribute("data-hydrations", "1")
    return first, second, child.locator('[data-bp-preview-key="nested_inner--statement"] a')


def test_late_passive_result_keeps_focused_panel_and_escape_anchor(page, nested_panels):
    main, _ = nested_panels
    first = page.locator('.bp_inline_preview_ref[data-bp-preview-key="nested_user--statement"] a').first
    first.focus()
    nested = main.locator('[data-bp-preview-key="nested_outer--statement"] a')
    expect(nested).to_be_visible()

    def start_replacement():
        first.evaluate("""a => {
            const trigger = a.closest('[data-bp-preview-key]');
            const other = trigger.cloneNode(true);
            other.dataset.bpPreviewKey = 'typed_native_only--statement';
            trigger.after(other);
            other.dispatchEvent(new MouseEvent('mouseover', {bubbles: true}));
        }""")

    with hold_preview_response(page, "/blueprint-html-cache.json", start_replacement):
        main.focus()
    expect(main).to_be_focused()
    expect(nested).to_be_visible()
    page.keyboard.press("Escape")
    expect(main).to_be_hidden()
    expect(first).to_be_focused()


def test_child_keeps_keyboard_ownership_on_pointer_exit_and_crossover(page, nested_panels, child_reference):
    main, child = nested_panels
    first, second, link = child_reference
    link.focus()
    link.hover()
    page.mouse.move(2, 2)
    page.wait_for_timeout(450)  # Past the hide timer.
    expect(link).to_be_focused()
    outer = page.locator('.bp_inline_preview_ref[data-bp-preview-key="nested_inner--statement"] a').first
    outer.dispatch_event("mouseover")
    page.wait_for_timeout(450)
    expect(link).to_be_focused()
    page.keyboard.press("Escape")
    expect(child).to_be_hidden()
    expect(second).to_be_focused()
    page.keyboard.press("Escape")
    expect(main).to_be_hidden()
    expect(first).to_be_focused()


def test_child_focus_leaving_both_panels_retires_parent(page, nested_panels, child_reference):
    main, child = nested_panels
    _, _, link = child_reference
    link.focus()
    page.evaluate("document.body.appendChild(document.createElement('input')).focus()")
    expect(child).to_be_hidden()
    expect(main).to_be_hidden()


@pytest.mark.parametrize("move", ["hover", "mouseover", "leave", "escape"])
def test_mixed_pending_activation_owns_focus(page, server, move):
    page.goto(f"{server}/Code-Panels/")
    page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    control = page.get_by_role("button", name="the Markdown source").first
    panel = page.locator("#bp-inline-preview-panel")
    other = page.locator(
        '.bp_inline_preview_ref[data-bp-preview-key="panel_docstring_target--statement"]:visible'
    ).filter(has=page.locator("a")).first
    with hold_preview_response(page, "/blueprint-html-cache.json", control.hover):
        control.focus()
        page.keyboard.press("Enter")
        if move == "hover":
            other.hover()
        elif move == "mouseover":
            other.dispatch_event("mouseover")
        elif move == "escape":
            page.keyboard.press("Escape")
        else:
            page.mouse.move(2, 2)
        page.wait_for_timeout(450)  # Let a pointer-only hide timer expire.
        expect(control).to_be_focused()
        expect(panel).to_be_hidden()
    if move == "escape":
        expect(panel).to_be_hidden()
    else:
        expect(panel).to_be_focused()
        expect(panel.locator(".bp_preview_panel_title")).to_have_text("custom_client_external_markdown")
        page.keyboard.press("Escape")
    expect(control).to_be_focused()


def test_mixed_clicking_panel_text_protects_selection(page, nested_panels):
    main, _ = nested_panels
    first = page.locator('.bp_inline_preview_ref[data-bp-preview-key="nested_inner--statement"] a').first
    other = page.locator('.bp_inline_preview_ref[data-bp-preview-key="nested_outer--statement"] a').first
    first.hover()
    text = main.get_by_text("Nested inner preview definition.", exact=True).first
    text.click()
    expect(main).to_be_focused()
    other.hover()
    page.wait_for_timeout(450)
    expect(text).to_be_visible()
    page.keyboard.press("Escape")
    expect(first).to_be_focused()


def test_mixed_reinserted_trigger_retries_an_abandoned_load(page, server):
    page.goto(f"{server}/Code-Panels/")
    page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    control = page.get_by_role("button", name="the Markdown source").first
    with hold_preview_response(page, "/blueprint-html-cache.json", lambda: control.dispatch_event("mouseover")):
        restore = control.evaluate_handle("""button => {
            const trigger = button.closest(".bp_inline_preview_ref");
            const marker = document.createComment("placeholder");
            trigger.replaceWith(marker);
            return () => marker.replaceWith(trigger);
        }""")
    panel = page.locator("#bp-inline-preview-panel")
    expect(panel).to_be_hidden()
    restore.evaluate("restore => restore()")
    control.focus()
    page.keyboard.press("Enter")
    expect(panel).to_be_focused()


def test_mixed_click_without_focus_opens_without_moving_focus(page, server):
    page.goto(f"{server}/Code-Panels/")
    control = page.get_by_role("button", name="the Markdown source").first
    control.evaluate("button => button.click()")
    expect(page.locator("#bp-inline-preview-panel")).to_be_visible(timeout=15000)
    expect(page.locator("body")).to_be_focused()


def test_mixed_preview_activation_during_boot_can_be_cancelled(page, server):
    page.goto(f"{server}/Code-Panels/")
    control = page.get_by_role("button", name="the Markdown source").first
    with hold_preview_response(page, ".wasm", control.focus):
        page.keyboard.press("Enter")
        page.keyboard.press("Escape")
    page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    expect(page.locator("#bp-inline-preview-panel")).to_be_hidden()
    expect(control).to_be_focused()


@pytest.mark.parametrize("pending", [False, True])
def test_mixed_inline_activation_enters_one_rendered_panel(page, server, pending):
    page.goto(f"{server}/Code-Panels/")
    page.evaluate(blueprint_render_api_script("""
        await api.mountPageUi();
        api.registerPreviewHydrator("count", root => {
            const panel = root.closest("#bp-inline-preview-panel");
            if (panel) panel.dataset.hydrations = String(Number(panel.dataset.hydrations || 0) + 1);
        });
    """))
    control = page.get_by_role("button", name="the Markdown source").first
    panel = page.locator("#bp-inline-preview-panel")
    if pending:
        with hold_preview_response(page, "/blueprint-html-cache.json", control.hover):
            control.focus()
            page.keyboard.press("Enter")
    else:
        control.hover()
        expect(panel).to_be_visible()
        control.focus()
        page.keyboard.press("Enter")
    expect(panel).to_be_focused()
    page.locator('.bp_inline_preview_ref[data-bp-preview-key]:visible').filter(has=page.locator('a')).first.dispatch_event("mouseover")
    page.wait_for_timeout(450)
    expect(panel).to_have_attribute("data-hydrations", "1")
    page.keyboard.press("Escape")
    expect(control).to_be_focused()


@pytest.mark.parametrize("keyboard", [False, True])
def test_child_links_remain_navigable(page, nested_panels, child_reference, keyboard):
    _, child = nested_panels
    _, _, link = child_reference
    destination = link.evaluate("a => a.href")
    if keyboard:
        link.evaluate("a => a.parentElement.after(a.cloneNode(true))")
        link.focus()
        page.keyboard.press("Tab")
        expect(child.locator("a:focus")).to_have_attribute("href", re.compile("nested_inner"))
        expect(link).not_to_be_focused()
        page.keyboard.press("Shift+Tab")
        expect(link).to_be_focused()
        page.keyboard.press("Enter")
    else:
        link.hover()
        link.click()
    expect(page).to_have_url(destination)


@pytest.mark.parametrize("keyboard", [False, True])
def test_child_replacement_requires_explicit_activation(page, nested_panels, child_reference, keyboard):
    main, child = nested_panels
    first, second, link = child_reference
    link.evaluate("""a => {
        const button = document.createElement('button');
        button.type = 'button';
        button.className = 'bp_preview_only';
        button.textContent = a.textContent;
        a.replaceWith(button);
    }""")
    button = child.locator("button.bp_preview_only")
    if keyboard:
        button.focus()
        page.keyboard.press("Enter")
    else:
        button.hover()
        button.click()
    expect(child).to_contain_text("Nested inner preview definition.")
    expect(child).to_have_attribute("data-hydrations", "2")
    if keyboard:
        expect(child).to_be_focused()
        page.keyboard.press("Escape")
        expect(child).to_be_hidden()
        expect(second).to_be_focused()
        page.keyboard.press("Escape")
        expect(main).to_be_hidden()
        expect(first).to_be_focused()


def test_dismissing_parent_cancels_pending_child(page, nested_panels):
    main, child = nested_panels
    page.locator('.bp_inline_preview_ref[data-bp-preview-key="nested_outer--statement"]').first.dispatch_event("mouseover")
    nested = main.locator('.bp_inline_preview_ref[data-bp-preview-key="nested_inner--statement"]').first
    # Request a fragment so the child waits on a different resource than its parent.
    def select_child():
        nested.evaluate("""el => {
            el.dataset.bpPreviewKey = 'typed_native_only--statement';
            el.dispatchEvent(new MouseEvent('mouseover', {bubbles: true}));
        }""")

    with hold_preview_response(page, "/blueprint-html-cache.json", select_child):
        expect(main).to_contain_text("Outer theorem refers to")
        page.keyboard.press("Escape")
    expect(main).to_be_hidden()
    expect(child).to_be_hidden()
    assert child.get_attribute("data-hydrations") is None


@pytest.fixture
def external_surface(page, server):
    page.goto(server)
    page.evaluate("""async () => {
        const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
        await api.mountPageUi();
        window.surface = api.createPreviewSurface({
            id: 'surface-test', onHide: () => surface.panel.dataset.hiddenByUser = 'yes'
        });
    }""")
    return page.locator("#surface-test")


def test_hide_all_survives_a_failing_panel(page, server):
    page.goto(server)
    state = page.evaluate(blueprint_render_api_script("""
        await api.mountPageUi();
        const calls = [];
        const first = api.createPreviewSurface({onHide() { calls.push(1); throw Error("hide failed"); }});
        const second = api.createPreviewSurface({onHide() { calls.push(2); }});
        for (const surface of [first, second]) surface.show({heading: "Open", content: "Body"});
        try { api.hidePreviewSurfaces(); }
        catch (error) { return [calls, first.panel.hidden, second.panel.hidden, String(error)]; }
    """))
    assert state[:3] == [[1, 2], True, True]
    assert "hide failed" in state[3]


@pytest.mark.parametrize("action", ["hide", "dispose", "replace"])
def test_surface_fill_respects_synchronous_cancellation(page, server, action):
    page.goto(server)
    state = page.evaluate("""async action => {
        const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
        const {disposePageUi} = await import('/-verso-data/Commands/page-ui-vir.mjs');
        await api.mountPageUi();
        const options = {};
        if (action !== "dispose") {
            options.renderBody = (root, content) => {
                root.textContent = content;
                if (action === "hide") surface.hide();
                if (action === "replace" && content === "First") {
                    surface.show({heading: "New", content: "Second"});
                }
            };
        }
        const surface = api.createPreviewSurface(options);
        const panel = surface.panel;
        const body = panel.querySelector(".bp_preview_panel_body");
        if (action === "dispose") {
            api.registerPreviewHydrator("disposeDuringFill", root => {
                if (root === body) disposePageUi();
            });
        }
        surface.show({heading: "Old", content: "First"});
        const result = {hidden: panel.hidden, body: body.textContent};
        if (action !== "replace") {
            const event = new KeyboardEvent("keydown", {key: "Escape", bubbles: true, cancelable: true});
            document.dispatchEvent(event);
            result.escapeConsumed = event.defaultPrevented;
        }
        return result;
    }""", action)
    if action == "replace":
        assert state == {"hidden": False, "body": "Second"}
    else:
        assert state == {"hidden": True, "body": "", "escapeConsumed": False}


def test_hydrator_can_replace_a_preview_before_on_shown(page, external_surface):
    page.evaluate("""async () => {
        const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
        const body = surface.panel.querySelector(".bp_preview_panel_body");
        api.registerPreviewHydrator("replaceDiagnostic", root => {
            if (root === body && root.querySelector(".bp_preview_message")) {
                surface.show({heading: "New", content: "Replacement"});
            }
        });
        surface.showPreview({
            previewKey: "unknown--statement",
            onShown: () => surface.panel.dataset.stale = "yes"
        });
    }""")
    expect(external_surface.locator(".bp_preview_panel_body")).to_have_text("Replacement")
    expect(external_surface).to_be_visible()
    assert external_surface.get_attribute("data-stale") is None


def test_closing_one_reader_keeps_shared_chunk_for_another(declaration_page):
    page = declaration_page
    requests = []
    page.on("request", lambda r: requests.append(r.url) if "/snippets/" in r.url else None)

    def start():
        page.evaluate("""async () => {
            const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
            await api.mountPageUi();
            window.openRecord = (id, name) => {
                const popup = api.createPreviewSurface({id});
                popup.showPreview({previewKey: 'Informal.LeanCodePreview.PreviewRuntimeShowcase.CodePanelDecls.' + name});
                return popup;
            };
            window.firstReader = openRecord('first-reader', 'additionalCodeOnlyWitness');
        }""")

    with hold_preview_response(page, "/snippets/", start):
        page.evaluate("""async () => {
            openRecord('second-reader', 'docstringReferenceSource');
            await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
            firstReader.hide();
        }""")
    declaration = 'PreviewRuntimeShowcase.CodePanelDecls.docstringReferenceSource'
    expect(page.locator(f'#second-reader [data-decl="{declaration}"]').first).to_be_visible(timeout=15000)
    expect(page.locator("#first-reader")).to_be_hidden()
    assert len(requests) == 1, requests


def test_open_preview_follows_only_its_current_anchor(page, external_surface):
    """Resizing a trigger alone moves the popup, including after re-anchoring."""
    first_top = page.evaluate("""async () => {
        const anchor = top => {
            const button = document.createElement('button');
            button.style.cssText = `position:fixed;left:100px;top:${top}px;width:40px;height:20px`;
            document.body.appendChild(button);
            return button;
        };
        window.firstAnchor = anchor(60);
        window.nextAnchor = anchor(150);
        surface.panel.style.cssText = 'position:fixed;width:210px;height:80px';
        surface.show({heading: 'Heading', content: 'Body', anchor: firstAnchor});
        // Deliver the initial observer notification before changing only the anchor.
        await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
        const top = surface.panel.getBoundingClientRect().top;
        firstAnchor.style.height = '70px';
        return top;
    }""")
    page.wait_for_function("top => surface.panel.getBoundingClientRect().top === top + 50", arg=first_top)
    page.evaluate("""() => {
        surface.position(nextAnchor);
        firstAnchor.style.height = '120px';
        nextAnchor.style.height = '50px';
    }""")
    page.wait_for_function("top => surface.panel.getBoundingClientRect().top === top + 120", arg=first_top)
    page.evaluate("""async () => {
        surface.setBehavior({placement: 'docked'});
        nextAnchor.style.height = '90px';
        window.dispatchEvent(new Event('resize'));
        await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    }""")
    assert external_surface.get_attribute("data-bp-placed") is None
    assert external_surface.evaluate("panel => !panel.style.left && !panel.style.top")
    expect(external_surface).to_be_visible()


def test_open_preview_follows_boundary_resize_alone(page, server):
    page.goto(server)
    page.evaluate("""async () => {
        const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
        await api.mountPageUi();
        const fixed = (tag, style) => {
            const node = document.body.appendChild(document.createElement(tag));
            node.style.cssText = "position:fixed;" + style;
            return node;
        };
        const boundary = fixed("div", "top:30px;left:40px;width:780px;height:420px");
        const anchor = fixed("button", "top:110px;left:290px;width:30px;height:30px");
        const popup = api.createPreviewSurface({side: "beside", boundary, margin: 10, offset: 10});
        const {panel} = popup;
        panel.style.cssText = "position:fixed;width:210px;height:80px";
        popup.show({heading: "Heading", content: "Content", anchor});
        window.bounds = () => [panel, anchor, boundary].map(el => el.getBoundingClientRect());
        await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
        if (bounds()[0].left <= bounds()[1].right) throw Error("Expected placement on right");
        boundary.style.width = "360px";
    }""")
    page.wait_for_function("""() => {
        const [panel, anchor, boundary] = bounds();
        return panel.right <= anchor.left && panel.left >= boundary.left && panel.right <= boundary.right;
    }""")


def test_retired_surface_commands_cannot_reenter_a_page(page, external_surface):
    """Retained commands are inert after both page replacement and final shutdown."""
    result = page.evaluate("""async () => {
        const {disposePageUi} = await import('/-verso-data/Commands/page-ui-vir.mjs');
        const {disposeBlueprintProgram} = await import('/-verso-data/Commands/blueprint-vir-client.mjs');
        const {panel, hide, setBehavior, show, showPreview, position} = surface;
        const exercise = () => {
            hide();
            show({heading: 'Old', content: 'Stale'});
            setBehavior({mode: 'pinned'});
            showPreview({previewKey: 'group_peer_one--statement'});
            position(document.body);
        };
        disposePageUi();
        exercise();
        const retired = [panel.isConnected, panel.dataset.hiddenByUser, panel.dataset.bpPreviewMode, panel.hidden, panel.textContent];
        disposeBlueprintProgram();
        exercise();
        return retired;
    }""")
    assert result == [False, None, "hover", True, ""]


def test_surface_renderer_can_dispose_its_page(page, external_surface):
    result = page.evaluate("""async () => {
        const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
        const {disposePageUi} = await import('/-verso-data/Commands/page-ui-vir.mjs');
        const view = api.createPreviewSurface({renderBody: disposePageUi});
        view.show({heading: 'Retiring', content: 'Old'});
        return [view.panel.hidden, view.panel.isConnected, view.panel.textContent];
    }""")
    assert result == [True, False, ""]
    expect(external_surface).to_have_count(0)


def test_old_position_handle_cannot_move_a_remounted_panel(page, external_surface):
    coords = page.evaluate("""async () => {
        const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
        const {disposePageUi} = await import('/-verso-data/Commands/page-ui-vir.mjs');
        const {panel} = surface;
        const anchor = document.body.appendChild(document.createElement('button'));
        anchor.style.cssText = 'position:fixed;top:80px;left:100px;height:20px';
        surface.show({heading: 'Old', content: 'First', anchor});
        disposePageUi();
        await api.mountPageUi();
        const current = api.createPreviewSurface({id: panel.id});
        current.show({heading: 'Current', content: 'Second', anchor});
        const before = current.panel.style.top;
        surface.position(document.body);
        const moved = current.panel.style.top;
        surface.position(null);
        return [before, moved, current.panel.style.top];
    }""")
    assert coords[0] and coords[0] == coords[1] == coords[2]
    expect(external_surface).to_have_attribute("data-bp-placed", "1")


def test_surface_ignores_only_bodyless_external_markup(page, external_surface):
    page.route("**/-verso-data/blueprint-html-cache.json", lambda route: route.fulfill(json={"entries": []}))
    shown = page.evaluate(blueprint_render_api_script("""
        const key = 'externalMarkup:custom_client_external_markdown';
        // Both stores are warm, so both promise callbacks run before the next frame.
        await Promise.all([api.dataApi.loadManifest(), api.dataApi.loadFragments()]);
        surface.show({heading: 'Existing', content: '<p>Keep this panel</p>'});
        let shown = false;
        surface.showPreview({previewKey: key, onShown: () => shown = true});
        // A second, empty surface must release its pending dismissal layer.
        const empty = api.createPreviewSurface({});
        empty.showPreview({previewKey: key, onShown: () => shown = true});
        await new Promise(requestAnimationFrame);
        return shown;
    """))
    assert not shown
    body = external_surface.locator(".bp_preview_panel_body")
    expect(body).to_have_text("Keep this panel")
    assert dispatch_escape(page)
    expect(external_surface).to_be_hidden()
    assert not dispatch_escape(page)
    page.evaluate("surface.showPreview({previewKey: 'typed_native_only--statement'})")
    expect(body).to_contain_text("Preview entry missing from HTML cache")


@pytest.mark.parametrize(("key", "pending"), [
    ("group_peer_one--statement", "/bodies/"),
    ("panel_ordered_mixed--statement", "/bodies/"),
    ("panel_ordered_mixed--statement", "/snippets/"),
    ("panel_ordered_mixed--statement", "/blueprint-html-cache.json"),
])
@pytest.mark.parametrize("operation", ["show", "hide", "dispose"])
def test_surface_supersedes_pending_preview(page, external_surface, key, pending, operation):
    """No stale body, diagnostic or onShown after a replacement or teardown."""
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))

    def show():
        page.evaluate("""previewKey => surface.showPreview({
            previewKey,
            onShown: () => surface.panel.dataset.stale = 'yes'
        })""", key)

    if pending == "/blueprint-html-cache.json":
        route_rich_code_group(page, key)
    with hold_preview_response(page, pending, show):
        if operation == "dispose":
            page.evaluate("async () => (await import('/-verso-data/Commands/page-ui-vir.mjs')).disposePageUi()")
        else:
            page.evaluate("op => op === 'show' ? surface.show({heading: 'New', content: 'Replacement'}) : surface.hide()", operation)
    assert not errors, errors
    assert page.evaluate("surface.panel.hasAttribute('data-stale')") is False
    assert page.evaluate("surface.panel.dataset.hiddenByUser") == ("yes" if operation == "hide" else None)
    if operation in ("hide", "dispose"):
        expect(external_surface).to_be_hidden()
    else:
        expect(external_surface.locator(".bp_preview_panel_body")).to_have_text("Replacement")


def test_dispose_unmounts_open_surface(page, external_surface):
    page.evaluate("() => surface.showPreview({previewKey: 'group_peer_one--statement'})")
    expect(external_surface).to_contain_text("First peer in the same group.")
    page.evaluate("async () => (await import('/-verso-data/Commands/page-ui-vir.mjs')).disposePageUi()")
    expect(external_surface).to_have_count(0)
    assert page.evaluate("surface.panel.querySelector('.bp_preview_panel_body').childNodes.length") == 0


def test_remounted_panel_closes_only_its_current_surface(page, external_surface):
    page.evaluate("""async () => {
        const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
        const {disposePageUi} = await import('/-verso-data/Commands/page-ui-vir.mjs');
        const {panel} = surface;
        surface.setBehavior({mode: 'pinned'});
        disposePageUi();
        await api.mountPageUi();
        const next = api.createPreviewSurface({
            id: panel.id, mode: 'pinned', onHide: () => next.panel.dataset.closed = 'yes'
        });
        next.show({heading: 'Current', content: 'Second owner'});
    }""")
    external_surface.locator(".bp_preview_panel_close").click()
    expect(external_surface).to_be_hidden()
    assert external_surface.get_attribute("data-closed") == "yes"
    assert external_surface.get_attribute("data-hidden-by-user") is None


def test_only_the_top_open_surface_claims_escape(page, external_surface):
    page.evaluate(blueprint_render_api_script("""
        surface.show({heading: 'First', content: 'original'});
        const second = api.createPreviewSurface({id: 'second'});
        second.show({heading: 'Second', content: 'above'});
        // Updating the underlying surface must not cover the new layer.
        surface.show({heading: 'First', content: 'updated'});
    """))
    second = page.locator("#second")
    expect(second).to_be_visible()
    assert dispatch_escape(page)
    expect(second).to_be_hidden()
    expect(external_surface).to_contain_text("updated")
    assert dispatch_escape(page)
    expect(external_surface).to_be_hidden()
    assert not dispatch_escape(page)


def test_uncovering_a_summary_after_dismissal_is_not_pointer_entry(page, server):
    page.goto(f"{server}/Preview-Relationships/")
    page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    control = page.locator('button.bp_code_summary_preview_wrap:visible').first
    panel = page.locator(".bp_code_summary_preview_panel:visible")
    control.evaluate("""trigger => {
        const previous = document.querySelector('#bp-inline-preview-panel[hidden] .bp_preview_panel_body');
        if (!previous) throw new Error('Missing hidden inline panel');
        trigger.dispatchEvent(new MouseEvent('mouseover', {bubbles: true, relatedTarget: previous}));
    }""")
    expect(panel).to_have_count(0)
    control.hover()
    expect(panel).to_have_count(1)


@pytest.mark.parametrize("pending", [False, True])
def test_template_escape_restores_the_control_without_reopening(page, server, pending):
    """The first link in the code summary opens a nested declaration preview."""
    page.goto(f"{server}/Preview-Relationships/")
    page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    control = page.locator('button.bp_code_summary_preview_wrap:visible').first
    control.focus()
    panel = page.locator(".bp_code_summary_preview_panel:visible")
    expect(panel).to_have_count(1)
    nested = page.locator("#bp-inline-preview-panel")

    def enter():
        page.keyboard.press("ArrowDown")
        expect(panel.locator("a:focus")).to_have_count(1)

    if pending:
        with hold_preview_response(page, "/snippets/", enter):
            expect(nested).to_be_hidden()
            assert dispatch_escape(page)
            expect(panel).to_have_count(0)
    else:
        enter()
        nested.wait_for(state="visible", timeout=15000)
        assert dispatch_escape(page)
        expect(nested).to_be_hidden()
        expect(panel.locator("a:focus")).to_have_count(1)
        assert dispatch_escape(page)
    expect(nested).to_be_hidden()
    expect(control).to_be_focused()
    expect(panel).to_have_count(0)
    assert not dispatch_escape(page)


@pytest.mark.parametrize("editable", [None, "", "plaintext-only"])
def test_escape_in_an_unrelated_editor_remains_available_to_the_host(page, external_surface, editable):
    page.evaluate("""editable => {
        const editor = document.createElement(editable === null ? 'textarea' : 'div');
        if (editable !== null) editor.setAttribute('contenteditable', editable);
        editor.id = 'external-editor';
        document.body.appendChild(editor).focus();
        surface.show({heading: 'Hovered', content: 'Preview'});
    }""", editable)
    expect(external_surface).to_be_visible()
    expect(page.locator("#external-editor")).to_be_focused()
    assert not dispatch_escape(page)
    expect(external_surface).to_be_hidden()
    expect(page.locator("#external-editor")).to_be_focused()


def test_surface_reopened_during_close_keeps_its_new_layer(page, server):
    page.goto(server)
    page.evaluate("""async () => {
        const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
        await api.mountPageUi();
        let closes = 0;
        const surface = api.createPreviewSurface({id: 'reopen', onHide() {
            surface.panel.dataset.closes = String(++closes);
            if (closes === 1) surface.show({heading: 'Second', content: 'Reopened'});
        }});
        surface.show({heading: 'First', content: 'Initial'});
    }""")
    assert dispatch_escape(page)
    panel = page.locator("#reopen")
    expect(panel).to_contain_text("Reopened")
    assert dispatch_escape(page)
    expect(panel).to_be_hidden()
    assert not dispatch_escape(page)
    expect(panel).to_have_attribute("data-closes", "2")


def test_pinned_close_runs_only_the_surface_owner(page, external_surface):
    """Clicking the close button retires the surface and its dismissal layer once."""
    page.evaluate("""() => {
        surface.setBehavior({mode: 'pinned'});
        surface.show({heading: 'Pinned', content: 'Body'});
    }""")
    external_surface.locator(".bp_preview_panel_close").click()
    expect(external_surface).to_be_hidden()
    assert external_surface.get_attribute("data-hidden-by-user") == "yes"
    assert not dispatch_escape(page)


def test_superseded_react_commit_skips_hydration(page, external_surface):
    """Select another key after root.render but before React runs its ref."""
    def show():
        page.evaluate("""async () => {
            const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
            api.registerPreviewHydrator('observeCommit', root => {
                if (surface.panel.querySelector('.bp_preview_panel_body').contains(root)) surface.panel.dataset.hydrated = root.textContent;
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


@pytest.fixture
def relation_chip(page, external_markup_manifest):
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    with serve_site(external_markup_manifest.parent.parent) as url:
        page.goto(f"{url}/Code-Panels/index.html", wait_until="networkidle")
        yield page.locator(
            '.bp_graft_uses_wrap[data-bp-relation-label="panel_docstring_source"] > button.bp_relation_chip'
        ).first
        assert not errors, errors


def open_relation_panel(page, chip):
    """Open the chip's panel; it names its panel once the page program has mounted."""
    chip.click()
    expect(chip).to_have_attribute("aria-controls", re.compile(r"."))
    panel = page.locator(f"#{chip.get_attribute('aria-controls')}")
    expect(panel).to_be_visible()
    return panel


def test_pinning_cancels_the_hover_timer_across_reopen(page, relation_chip):
    page.clock.install()
    relation_chip.evaluate("""chip => {
        chip.closest('.bp_relation_wrap').dataset.bpPreviewMode = 'hover';
    }""")
    page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
    relation_chip.dispatch_event("mouseover")
    panel = page.locator(".bp_relation_panel:visible")
    expect(panel).to_have_count(1)
    page.clock.pause_at(page.evaluate("new Date(Date.now() + 1000).toISOString()"))
    relation_chip.dispatch_event("mouseout")
    relation_chip.dispatch_event("click", {"detail": 1})
    expect(panel).to_have_attribute("data-bp-preview-mode", "pinned")
    page.clock.fast_forward(500)
    expect(panel).to_have_count(1)
    relation_chip.dispatch_event("click", {"detail": 1})
    expect(panel).to_have_count(0)
    relation_chip.dispatch_event("mouseover")
    expect(panel).to_have_count(1)
    relation_chip.dispatch_event("mouseout")
    page.clock.fast_forward(500)
    expect(panel).to_have_count(0)
    expect(relation_chip).to_have_attribute("aria-expanded", "false")


@pytest.mark.parametrize("interaction", ["pointer", "keyboard"])
def test_escape_dismisses_cast_before_relation_panel(page, relation_chip, interaction):
    panel = open_relation_panel(page, relation_chip)
    token = panel.locator("code.hl.lean[data-verso-hovers] [data-verso-token-index]").first
    expect(token).to_be_visible(timeout=15000)

    # Held, composing, or already handled: the panel stays.
    page.evaluate("""() => {
        for (const flags of [{repeat: true}, {isComposing: true}, {prevented: true}]) {
            const event = new KeyboardEvent('keydown', {key: 'Escape', cancelable: true, ...flags});
            if (flags.prevented) event.preventDefault();
            document.dispatchEvent(event);
        }
    }""")
    expect(panel).to_be_visible()

    # A token's tooltip takes the first Escape; the second closes the panel.
    if interaction == "pointer":
        token.hover()
    else:
        expect(token).to_have_attribute("tabindex", "0")
        token.focus()
        page.keyboard.press("Enter")
    # The panel has no portal layer, so Cast shows the tooltip inside it.
    tooltip = panel.locator("[data-verso-hover-popover]")
    expect(tooltip).to_be_visible()
    page.keyboard.press("Escape")
    expect(tooltip).to_have_count(0)
    expect(panel.locator("[data-verso-hover-anchor]")).to_have_count(0)
    expect(panel).to_be_visible()

    assert dispatch_escape(page)
    expect(panel).to_be_hidden()
    expect(relation_chip).to_have_attribute("aria-expanded", "false")


def test_relation_ignores_a_plain_keydown_event(page, relation_chip):
    """Third-party scripts can dispatch an Event without a KeyboardEvent key."""
    relation = open_relation_panel(page, relation_chip)
    page.evaluate("document.dispatchEvent(new Event('keydown'))")
    expect(relation).to_be_visible()
    assert dispatch_escape(page)
    expect(relation).to_be_hidden()


def test_inline_layer_inside_a_relation_shields_its_parent(page, relation_chip):
    relation = open_relation_panel(page, relation_chip)
    # Use a link with a real preview key in the relation shell.
    relation.evaluate("""panel => {
        const link = document.querySelector('.bp_inline_preview_ref[data-bp-preview-key]');
        const nested = panel.appendChild(link.cloneNode(true));
        nested.dispatchEvent(new MouseEvent('mouseover', {bubbles: true}));
    }""")
    inline = page.locator("#bp-inline-preview-panel")
    expect(inline).to_be_visible(timeout=15000)
    inline.dispatch_event("pointerdown")
    expect(relation).to_be_visible()
    assert dispatch_escape(page)
    expect(inline).to_be_hidden()
    expect(relation).to_be_visible()
    assert dispatch_escape(page)
    expect(relation).to_be_hidden()
    assert not dispatch_escape(page)


def test_escape_from_a_focused_token_without_a_tooltip_closes_the_relation_panel(page, relation_chip):
    """With no tooltip open, Escape belongs to the panel even while a token has focus."""
    panel = open_relation_panel(page, relation_chip)
    token = panel.locator("code.hl.lean[data-verso-hovers] [data-verso-token-index]").first
    expect(token).to_be_visible(timeout=15000)
    token.focus()
    expect(page.locator("[data-verso-hover-popover]")).to_have_count(0)
    page.keyboard.press("Escape")
    expect(panel).to_be_hidden()


def test_relation_panel_rearms_listeners_after_close(page, relation_chip):
    """The same panel scope needs a fresh lifetime on each opening."""
    for dismissal in ("Escape", "body", "document", "Escape"):
        panel = open_relation_panel(page, relation_chip)
        if dismissal == "Escape":
            page.keyboard.press("Escape")
        else:
            # A document is an EventTarget, but cannot be queried as an Element.
            page.evaluate("""target => (target === 'body' ? document.body : document)
                .dispatchEvent(new PointerEvent('pointerdown', {bubbles: true}))""", dismissal)
        expect(panel).to_be_hidden()
        expect(relation_chip).to_have_attribute("aria-expanded", "false")
