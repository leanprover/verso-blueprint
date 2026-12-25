"""Regressions for BPC-0001 on the `visual_inspection` test Blueprint."""

import json
import re

import pytest
from playwright.sync_api import Page, expect

from support import (
    PACKAGE_ROOT,
    assert_no_runtime_errors,
    blueprint_render_api_script,
    record_runtime_errors,
    wait_for_blueprint_render_api,
)

LABEL_PIXELS = """() => {
  const label = document.querySelector('.bp_graph_canvas svg g.node text');
  return label ? label.getBoundingClientRect().height : 0;
}"""


def heading_status(page: Page, label: str) -> tuple[str, str]:
    link = page.locator(f'.bp_wrapper[title="{label}"] .bp_extra_slot_code .bp_code_link').first
    symbol = link.locator(".bp_code_status_symbol").inner_text().strip()
    status = next(
        name.removeprefix("bp_code_link_status_")
        for name in link.get_attribute("class").split()
        if name.startswith("bp_code_link_status_")
    )
    return symbol, status


def test_heading_status_distinguishes_each_formalization_state(named_site, page: Page):
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Status-Matrix/")
    expected = {
        "status_statement_only": ("○", "absent"),
        "status_definition_complete": ("✓", "proved"),
        "status_definition_body_sorry": ("⚠", "warning"),
        "status_sorry": ("⚠", "warning"),
        "status_local_complete_prerequisite_open": ("◐", "requirements_open"),
        "status_fully_closed": ("✓", "proved"),
        "status_axiom": ("A", "axiom"),
        "status_proof_attachment": ("✓", "proved"),
        "status_external_missing": ("!", "missing"),
        "status_proof_attachment_sorry": ("⚠", "warning"),
        "status_wrong_expectation": ("⚠", "warning"),
    }
    observed = {label: heading_status(page, label) for label in expected}
    assert observed == expected
    page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
    trigger = page.locator(
        '[title="status_proof_attachment"] .bp_extra_slot_code .bp_code_summary_preview_wrap_active'
    )
    expect(trigger).to_have_accessible_name(re.compile("Proof: complete"))
    trigger.focus()
    popup = page.locator(".bp_code_summary_preview_panel:visible")
    expect(popup).to_contain_text("Proof: complete")
    expect(popup.locator(".bp_code_hover_none, .bp_code_decl_list")).to_have_count(0)
    assert_no_runtime_errors(errors)


def open_work(page: Page, label: str):
    return page.locator(f'.bp_wrapper[title="{label}"] .bp_open_work')


def test_cards_list_open_work_that_the_mark_summarizes(named_site, page: Page):
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Status-Matrix/")
    # No request concerns this node any more. A node whose own work is complete can still
    # have a list, for an open translation or a review it shares with another node.
    expect(open_work(page, "status_fully_closed")).to_have_count(0)
    # Each list is one line until the reader opens it. Its count includes every request.
    lists = page.locator("details.bp_open_work")
    assert lists.count() > 5 and page.locator("details.bp_open_work[open]").count() == 0
    # A formalization nobody started is one short row.
    missing = open_work(page, "status_statement_only").locator(".bp_open_work_item")
    expect(missing).to_have_count(1)
    expect(missing).to_have_text(re.compile(r"Formalization \(Lean statement\):\s+Not written yet\."))
    expect(missing).to_be_hidden()
    open_work(page, "status_statement_only").locator("summary").click()
    assert missing.bounding_box()["height"] < 30
    # The mark reports this sorry, and so does the card, also when only the proof has code.
    for label in ("status_sorry", "status_proof_attachment_sorry"):
        expect(open_work(page, label)).to_have_count(1)
        expect(open_work(page, label)).to_contain_text("Lean found sorry in its proof.")
        # Two requests are open for one reason, on one line that names both.
        row = open_work(page, label).locator(".bp_open_work_item")
        expect(row).to_have_count(1)
        expect(row).to_contain_text("Lean proof, Formalization (Lean proof):")
        expect(open_work(page, label).locator(".bp_open_work_title")).to_have_text("Open work (2)")
    # A definition has a body, not a proof.
    expect(open_work(page, "status_definition_body_sorry")).to_contain_text("Lean found sorry in its body.")
    # What a node waits on is the unfinished node, however long the chain to it.
    expect(open_work(page, "status_local_complete_prerequisite_open")).to_contain_text(
        "Waits on status_statement_only."
    )
    wrong = open_work(page, "status_wrong_expectation")
    expect(wrong.locator(".bp_open_work_item")).to_have_count(1)
    expect(wrong).to_contain_text("Requested: statusBase = 2")
    expect(wrong).to_contain_text("Declared type: statusBase = 1")
    assert_no_runtime_errors(errors)


# A trigger with no code link is a button and takes Enter. One that links to its code
# keeps Enter for that, and Arrow Down enters its popup.
@pytest.mark.parametrize(
    ("label", "key"), [("status_statement_only", "Enter"), ("status_sorry", "ArrowDown")]
)
def test_mark_popup_links_to_the_open_work_by_keyboard(named_site, page: Page, label: str, key: str):
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Status-Matrix/")
    page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
    trigger = page.locator(f'.bp_wrapper[title="{label}"] .bp_code_summary_preview_wrap_active').first
    control = trigger if key == "Enter" else trigger.locator("a.bp_code_link")
    control.focus()
    popup = page.locator(".bp_code_summary_preview_panel:visible")
    link = popup.locator("a.bp_code_summary_open_work")
    expect(link).to_be_visible()

    page.keyboard.press(key)
    assert popup.evaluate("(panel) => panel.contains(document.activeElement)")
    page.keyboard.press("Escape")
    expect(control).to_be_focused()

    page.keyboard.press(key)
    for _ in range(5):
        if link.evaluate("(el) => el === document.activeElement"):
            break
        page.keyboard.press("Tab")
    expect(link).to_be_focused()
    page.keyboard.press("Enter")
    target = open_work(page, label)
    line = target.locator("summary")
    expect(target).to_have_js_property("open", True)
    expect(target).to_be_in_viewport()
    expect(line).to_be_focused()
    expect(popup).to_have_count(0)
    assert page.url.endswith("#" + line.get_attribute("id"))
    assert "/Status-Matrix/" in page.url

    # The same link opens a list that the reader closed, though the address stays the same.
    page.keyboard.press("Enter")
    expect(target).to_have_js_property("open", False)
    trigger.hover()
    link.click()
    expect(target).to_have_js_property("open", True)
    expect(popup).to_have_count(0)
    line.press("Enter")
    expect(target).to_have_js_property("open", False)
    control.focus()
    expect(link).to_be_visible()
    link.press("Enter")
    expect(target).to_have_js_property("open", True)
    expect(line).to_be_focused()
    expect(popup).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_open_work_address_opens_the_list_before_vir_starts(named_site, page: Page):
    errors = record_runtime_errors(page)
    requests: list[str] = []
    page.on("request", lambda request: requests.append(request.url))
    page.goto(f"{named_site('visual_inspection')}/Status-Matrix/")
    address = open_work(page, "status_sorry").locator("summary").get_attribute("id")
    page.goto("about:blank")
    page.goto(f"{named_site('visual_inspection')}/Status-Matrix/#{address}")
    expect(open_work(page, "status_sorry")).to_have_js_property("open", True)
    expect(open_work(page, "status_sorry")).to_be_in_viewport()
    assert page.locator("details.bp_open_work[open]").count() == 1
    assert not [url for url in requests if "/vir/" in url]
    assert_no_runtime_errors(errors)


def test_open_work_opens_and_closes_without_javascript(named_site, browser):
    context = browser.new_context(java_script_enabled=False)
    try:
        page = context.new_page()
        page.goto(f"{named_site('visual_inspection')}/Status-Matrix/")
        card = page.locator('.bp_wrapper[title="status_sorry"] .bp_open_work')
        row = card.locator(".bp_open_work_item")
        expect(row).to_be_hidden()
        card.locator("summary").click()
        expect(row).to_be_visible()
        card.locator("summary").click()
        expect(row).to_be_hidden()
        # Only a script opens the list at its address, which still leads to the line.
        line = card.locator("summary")
        page.goto(f"{page.url}#{line.get_attribute('id')}")
        expect(line).to_be_in_viewport()
        expect(line).to_be_focused()
        expect(row).to_be_hidden()
        page.keyboard.press("Enter")
        expect(row).to_be_visible()
    finally:
        context.close()


def card_link(page: Page, label: str, title: str):
    return page.locator(f'.bp_wrapper[title="{label}"] .bp_card_link').filter(has_text=title)


def test_cards_show_their_links_and_open_work_explains_them(named_site, page: Page):
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Card-Links/")
    # The node's own card, then its graft.
    cards = page.locator('.bp_wrapper[title="links_sort"]')
    expect(cards).to_have_count(2)
    for card in cards.all():
        expect(card.locator(".bp_card_link")).to_have_count(4)
        rows = card.locator(".bp_open_work").text_content()
        for title in card.locator(".bp_card_link_title").all_text_contents():
            unfinished = card.locator(".bp_card_link").filter(has_text=title).locator(
                ".bp_card_link_standing_open")
            assert unfinished.count() == 0 or title in rows, f"no reason given for {title}"
    ids = page.locator(".bp_card_links [id]").evaluate_all("all => all.map(e => e.id)")
    assert len(ids) == len(set(ids)) and len(ids) > 8

    rocq = card_link(page, "links_sort", "Correspondence rocq").first
    expect(rocq).to_contain_text("◐ awaits review by BobMock")
    expect(rocq.locator(".bp_card_link_claim")).to_be_hidden()
    rocq.locator("summary").click()
    expect(rocq.locator(".bp_card_link_claim")).to_be_visible()
    expect(rocq).to_contain_text("List elements are positive")
    expect(card_link(page, "links_sort", "Correspondence prose").first).to_contain_text(
        "↻ review by AliceMock is out of date")

    expect(card_link(page, "links_sort", "Proves rocqProof (Rocq proof → Rocq statement)")).to_have_count(2)

    # Both ends of a link between two nodes show it. Other cards show nothing new.
    expect(card_link(page, "links_general", "links_sort → links_general")).to_have_count(1)
    expect(page.locator('.bp_wrapper[title="links_none"] .bp_card_links')).to_have_count(0)
    assert_no_runtime_errors(errors)


@pytest.mark.parametrize("javascript", [True, False])
def test_card_link_address_leads_to_the_link(named_site, browser, javascript: bool):
    context = browser.new_context(java_script_enabled=javascript)
    try:
        page = context.new_page()
        url = f"{named_site('visual_inspection')}/Card-Links/"
        page.goto(url)
        rocq = card_link(page, "links_sort", "Correspondence rocq").first
        line = rocq.locator("summary")
        address = line.get_attribute("id")
        page.goto("about:blank")
        page.goto(f"{url}#{address}")
        expect(line).to_be_in_viewport()
        # Only a script opens the link. Without one, the address leads to the closed line.
        expect(rocq).to_have_js_property("open", javascript)
        if not javascript:
            expect(line).to_be_focused()
            page.keyboard.press("Enter")
            expect(rocq.locator(".bp_card_link_claim")).to_be_visible()
    finally:
        context.close()


def test_summary_keys_ignore_the_row_under_the_pointer(named_site, page: Page):
    """The summary's rows share one popup, which can show the hovered row. Keys stay with
    the focused row, so Down must not follow a link of the other one."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Blueprint-Summary/")
    page.locator('.bp_summary[data-bp-template-preview-bound="1"]').wait_for()
    triggers = page.locator(".bp_summary_preview_wrap_active")
    focused, hovered = triggers.nth(0).locator("a").first, triggers.nth(3)
    popup = page.locator(".bp_summary_preview_panel:visible")
    focused.focus()
    expect(popup).to_have_count(1)
    before = popup.inner_text()
    hovered.hover()
    expect(popup).not_to_have_text(before, use_inner_text=True)
    page.keyboard.press("ArrowDown")
    expect(focused).to_be_focused()
    page.keyboard.press("Escape")
    expect(focused).to_be_focused()
    assert_no_runtime_errors(errors)


def test_empty_relation_chips_are_hidden_but_keep_their_column(named_site, page: Page):
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Block-Anatomy/Header-Slots/")
    isolated = page.locator('.bp_wrapper[title="anatomy_isolated"]').first
    empty = isolated.locator(".bp_relation_chip_empty")
    expect(empty.first).to_be_attached()
    for index in range(empty.count()):
        expect(empty.nth(index)).to_be_hidden()
    hub_uses = page.locator('.bp_wrapper[title="anatomy_hub"] .bp_extra_slot_uses').first
    user_uses = page.locator('.bp_wrapper[title="anatomy_hub_user_one"] .bp_extra_slot_uses').first
    assert abs(hub_uses.bounding_box()["x"] - user_uses.bounding_box()["x"]) < 1
    assert_no_runtime_errors(errors)


def test_large_graph_opens_with_readable_labels(named_site, page: Page):
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Dependency-Graph/")
    toggle = page.locator(".bp_graph_controls .bp_graph_zoom_toggle")
    expect(toggle).to_have_text("Show whole graph", timeout=30000)
    assert page.evaluate(LABEL_PIXELS) >= 7.5

    toggle.click()
    expect(toggle).to_have_text("Zoom to readable size")
    page.wait_for_function(f"() => ({LABEL_PIXELS})() < 7.5")

    # Resizing re-renders the graph but keeps the reader's choice of view.
    size = page.viewport_size
    page.set_viewport_size({"width": size["width"] - 120, "height": size["height"]})
    page.wait_for_timeout(1500)
    expect(toggle).to_have_text("Zoom to readable size")
    assert page.evaluate(LABEL_PIXELS) < 7.5

    toggle.click()
    expect(toggle).to_have_text("Show whole graph")
    page.wait_for_function(f"() => ({LABEL_PIXELS})() >= 7.5")

    assert_no_runtime_errors(errors)


def test_large_graph_keeps_the_readers_pan_across_a_resize(named_site, page: Page):
    """A resize re-renders the graph; the reader's own zoom and pan survive it rather
    than resetting to the readable preset at the graph's top-left."""
    errors = record_runtime_errors(page)
    page.set_viewport_size({"width": 1160, "height": 720})
    page.goto(f"{named_site('visual_inspection')}/Dependency-Graph/")
    canvas = page.locator(".bp_graph_canvas[data-bp-graph-render]").first
    expect(canvas).to_have_attribute("data-bp-graph-render", "1", timeout=30000)
    view = canvas.locator("svg > g").first
    # Poll with plain pauses: Playwright's own waits stall while the graph re-renders.
    state = "() => { const c = document.querySelector('.bp_graph_canvas');" \
        " return [Number(c.getAttribute('data-bp-graph-render')), c.querySelector('svg > g').getAttribute('transform')]; }"

    def settled_render(after: int) -> int:
        """Wait for a render newer than `after`, then for no further renders."""
        last = None
        for _ in range(60):
            page.wait_for_timeout(500)
            render = page.evaluate(state)[0]
            if render > after and render == last:
                return render
            last = render
        raise AssertionError("the graph must finish rendering")

    settled_render(0)
    svg_box = canvas.locator("svg").bounding_box()
    page.mouse.move(svg_box["x"] + svg_box["width"] / 2, svg_box["y"] + svg_box["height"] / 2)
    preset = view.get_attribute("transform")
    for _ in range(3):
        page.mouse.wheel(0, 200)
        page.wait_for_timeout(100)
    page.wait_for_timeout(300)
    panned = view.get_attribute("transform")
    assert panned != preset, "zooming out must change the view"
    before_resize = page.evaluate(state)[0]
    page.set_viewport_size({"width": 1000, "height": 720})
    settled_render(before_resize)
    assert page.evaluate(state)[1] == panned
    assert_no_runtime_errors(errors)


def test_graph_explains_when_its_libraries_fail_to_load(named_site, page: Page):
    page.route("**/blueprint-graphviz-bundle.mjs", lambda route: route.abort())
    page.goto(f"{named_site('visual_inspection')}/Dependency-Graph/")
    message = page.locator(".bp_graph_canvas .bp_graph_load_error")
    expect(message).to_be_visible()
    expect(message).to_contain_text("could not be drawn")


def test_graph_renders_offline_without_cdn(named_site, page: Page):
    errors = record_runtime_errors(page)
    page.route("**/cdn.jsdelivr.net/**", lambda route: route.abort())
    page.goto(f"{named_site('visual_inspection')}/Dependency-Graph/")
    canvas = page.locator(".bp_graph_canvas").first
    expect(canvas.locator("svg g.node").first).to_be_visible(timeout=20000)
    expect(canvas.locator(".bp_graph_load_error")).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_offline_graphviz_preserves_preexisting_d3_and_partial_custom_urls(named_site, page: Page):
    errors = record_runtime_errors(page)
    site_url = named_site("visual_inspection")
    d3_umd = (PACKAGE_ROOT / "node_modules" / "d3" / "dist" / "d3.min.js").read_text(encoding="utf-8")

    # 1. Pre-existing independent window.d3 without graphviz keeps its identity,
    # binds graphviz to the selected element (not the options object), and supports repeat renders.
    page.route(
        "**/preexisting-d3.js",
        lambda route: route.fulfill(body=d3_umd, content_type="application/javascript"),
    )
    page.goto(f"{site_url}/")
    page.add_script_tag(url="/preexisting-d3.js")
    preexisting_result = page.evaluate(
        """async () => {
            const origD3 = window.d3;
            const hadGraphvizBefore = typeof origD3.select(document.createElement("div")).graphviz === "function";
            const graphModule = await import(new URL("-verso-data/Commands/graph.mjs", document.baseURI));
            await graphModule.ensureGraphRuntimeLibraries();
            const host = document.createElement("div");
            document.body.appendChild(host);
            const opts1 = { useWorker: false };
            const gv1 = window.d3.select(host).graphviz(opts1);
            await new Promise((resolve, reject) => {
                try {
                    gv1.onerror(reject).renderDot("digraph { alpha -> beta; }", resolve);
                } catch (err) {
                    reject(err);
                }
            });
            const firstNodes = Array.from(host.querySelectorAll("svg g.node title")).map((el) => el.textContent);
            const selectionNodeMatches = gv1._selection && gv1._selection.node() === host;
            const hostHasGraphviz = !!host.__graphviz__;
            const optsHasGraphviz = "__graphviz__" in opts1;

            const opts2 = { useWorker: false };
            const gv2 = window.d3.select(host).graphviz(opts2);
            await new Promise((resolve, reject) => {
                try {
                    gv2.onerror(reject).renderDot("digraph { gamma -> delta; }", resolve);
                } catch (err) {
                    reject(err);
                }
            });
            const secondNodes = Array.from(host.querySelectorAll("svg g.node title")).map((el) => el.textContent);
            host.remove();
            return {
                sameD3: window.d3 === origD3,
                hadGraphvizBefore,
                selectionNodeMatches,
                hostHasGraphviz,
                optsHasGraphviz,
                firstNodes,
                secondNodes,
            };
        }"""
    )
    assert preexisting_result["hadGraphvizBefore"] is False
    assert preexisting_result["sameD3"] is True
    assert preexisting_result["selectionNodeMatches"] is True
    assert preexisting_result["hostHasGraphviz"] is True
    assert preexisting_result["optsHasGraphviz"] is False
    assert set(preexisting_result["firstNodes"]) == {"alpha", "beta"}
    assert set(preexisting_result["secondNodes"]) == {"gamma", "delta"}

    # 2. Custom URL override supplying only `libraries.d3` loads custom D3 and falls back
    # to the bundled graphviz wrapper without replacing the custom D3 instance.
    page.route(
        "**/custom-d3.js",
        lambda route: route.fulfill(
            body=d3_umd + "\nwindow.d3.__customD3Marker = true;\n",
            content_type="application/javascript",
        ),
    )
    page.goto(f"{site_url}/")
    d3_only_result = page.evaluate(
        """async () => {
            delete window.d3;
            const graphModule = await import(new URL("-verso-data/Commands/graph.mjs", document.baseURI));
            await graphModule.ensureGraphRuntimeLibraries({ libraries: { d3: "/custom-d3.js" } });
            const host = document.createElement("div");
            document.body.appendChild(host);
            await new Promise((resolve, reject) => {
                try {
                    window.d3.select(host).graphviz({ useWorker: false })
                        .onerror(reject)
                        .renderDot("digraph { only_d3_a -> only_d3_b; }", resolve);
                } catch (err) {
                    reject(err);
                }
            });
            const nodes = Array.from(host.querySelectorAll("svg g.node title")).map((el) => el.textContent);
            host.remove();
            return {
                hasMarker: !!(window.d3 && window.d3.__customD3Marker),
                nodes,
            };
        }"""
    )
    assert d3_only_result["hasMarker"] is True
    assert set(d3_only_result["nodes"]) == {"only_d3_a", "only_d3_b"}

    # 3. Custom URL override supplying only `libraries.graphviz` loads bundled D3 first
    # and still executes the custom graphviz URL.
    page.route(
        "**/custom-graphviz.js",
        lambda route: route.fulfill(
            body="window.__customGraphvizSawD3 = !!(window.d3 && typeof window.d3.select === 'function');\n",
            content_type="application/javascript",
        ),
    )
    page.goto(f"{site_url}/")
    gv_only_result = page.evaluate(
        """async () => {
            delete window.d3;
            const graphModule = await import(new URL("-verso-data/Commands/graph.mjs", document.baseURI));
            await graphModule.ensureGraphRuntimeLibraries({ libraries: { graphviz: "/custom-graphviz.js" } });
            return {
                sawD3: !!window.__customGraphvizSawD3,
                hasGraphviz: typeof window.d3.select(document.createElement("div")).graphviz === "function",
            };
        }"""
    )
    assert gv_only_result["sawD3"] is True
    assert gv_only_result["hasGraphviz"] is True
    assert_no_runtime_errors(errors)


VISIBLE_PANEL_RECT = """(selector) => {
  const panel = [...document.querySelectorAll(selector)].find((element) => {
    const rect = element.getBoundingClientRect();
    return rect.width > 0 && rect.height > 0 && getComputedStyle(element).visibility !== "hidden";
  });
  if (!panel) return null;
  const rect = panel.getBoundingClientRect();
  return { left: rect.left, top: rect.top, right: rect.right, bottom: rect.bottom };
}"""


@pytest.mark.parametrize("width,height", [(1440, 900), (390, 844)])
def test_block_popups_stay_inside_the_viewport(named_site, page: Page, width: int, height: int):
    errors = record_runtime_errors(page)
    page.set_viewport_size({"width": width, "height": height})
    page.goto(f"{named_site('visual_inspection')}/Block-Anatomy/Kinds/")
    theorem = '.bp_wrapper[title="anatomy_theorem"]'
    # Code previews open on hover; relation popups open on click.
    popups = [
        (f"{theorem} .bp_extra_slot_code .bp_code_link", ".bp_code_summary_preview_panel", False),
        (f"{theorem} .bp_extra_slot_uses .bp_relation_chip", ".bp_relation_panel_placed", True),
        (f"{theorem} .bp_extra_slot_group .bp_relation_chip", ".bp_relation_panel_placed", True),
    ]
    for trigger_selector, panel_selector, click in popups:
        trigger = page.locator(trigger_selector).first
        trigger.scroll_into_view_if_needed()
        if click:
            trigger.click()
        else:
            trigger.hover()
        page.wait_for_function(
            f"(selector) => ({VISIBLE_PANEL_RECT})(selector) !== null",
            arg=panel_selector,
        )
        page.wait_for_timeout(200)
        rect = page.evaluate(VISIBLE_PANEL_RECT, panel_selector)
        assert rect["left"] >= 0 and rect["top"] >= 0, (trigger_selector, rect)
        assert rect["right"] <= width and rect["bottom"] <= height, (trigger_selector, rect)
        box = trigger.bounding_box()
        covers_trigger = (
            rect["left"] < box["x"] + box["width"] and box["x"] < rect["right"]
            and rect["top"] < box["y"] + box["height"] and box["y"] < rect["bottom"]
        )
        assert not covers_trigger, (trigger_selector, rect, box)
        if click:
            page.keyboard.press("Escape")
        page.mouse.move(1, 1)
        page.wait_for_function(
            f"(selector) => ({VISIBLE_PANEL_RECT})(selector) === null",
            arg=panel_selector,
        )
    assert_no_runtime_errors(errors)


def test_code_stays_upright_in_italic_statements(named_site, page: Page):
    page.goto(f"{named_site('visual_inspection')}/Block-Anatomy/Kinds/")
    code = page.locator(".bp_wrapper.bp_style_plain .bp_content code")
    assert code.count() > 0
    statement = code.first.locator("xpath=ancestor::*[contains(@class,'bp_content')][1]")
    assert statement.evaluate("el => getComputedStyle(el).fontStyle") == "italic"
    styles = code.evaluate_all("els => els.map(el => getComputedStyle(el).fontStyle)")
    assert set(styles) == {"normal"}, styles


def test_relation_popups_open_on_hover_where_a_chapter_asks(named_site, page: Page):
    """`verso.blueprint.relationPanels.openOnHover` opens a chapter's relation popups on
    hover; a click keeps one open. Other chapters still open them on click."""
    errors = record_runtime_errors(page)
    site = named_site("visual_inspection")
    visible = ".bp_relation_panel_placed:not([hidden])"
    page.goto(f"{site}/Hover-Relations/")
    chip = page.locator('.bp_wrapper[title="hover_result"] .bp_extra_slot_uses .bp_relation_chip').first
    chip.scroll_into_view_if_needed()
    chip.hover()
    expect(page.locator(visible)).to_have_count(1)
    page.mouse.move(1, 1)
    expect(page.locator(visible)).to_have_count(0)
    chip.hover()
    chip.click()
    page.mouse.move(1, 1)
    page.wait_for_timeout(400)
    expect(page.locator(visible)).to_have_count(1)
    page.keyboard.press("Escape")
    expect(page.locator(visible)).to_have_count(0)

    page.goto(f"{site}/Block-Anatomy/Kinds/")
    other = page.locator('.bp_wrapper[title="anatomy_theorem"] .bp_extra_slot_uses .bp_relation_chip').first
    other.scroll_into_view_if_needed()
    other.hover()
    page.wait_for_timeout(600)
    expect(page.locator(visible)).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_relation_popup_rows_stay_still_while_hovered(named_site, page: Page):
    """Hovering rows swaps the preview without resizing the popup, so rows never move."""
    errors = record_runtime_errors(page)
    page.set_viewport_size({"width": 1440, "height": 900})
    page.goto(f"{named_site('visual_inspection')}/Large-Graph/Rings/")
    chip = page.locator('.bp_wrapper[title="large_g00_n07"] .bp_extra_slot_used_by .bp_relation_chip').first
    # At the bottom of the viewport the popup opens above its chip, anchored by its
    # bottom edge: the case where a resize would move every row.
    chip.evaluate("(chip) => chip.scrollIntoView({ block: 'end' })")
    chip.click()
    panel = page.locator(".bp_relation_panel_placed:not([hidden])").first
    rows = panel.locator(".bp_relation_item:not(.bp_relation_item_current)")
    expect(rows).to_have_count(6)
    page.wait_for_timeout(300)
    opened = panel.bounding_box()
    assert opened["y"] + opened["height"] <= chip.bounding_box()["y"]
    def unmoved(step):
        box = panel.bounding_box()
        assert all(abs(box[key] - opened[key]) < 1 for key in ("x", "y", "width", "height")), (step, opened, box)

    for index in range(rows.count()):
        rows.nth(index).hover()
        page.wait_for_timeout(250)
        unmoved(index)
    # Previews of different heights must not resize it either.
    panel.locator(".bp_relation_preview_body").evaluate(
        "(body) => body.insertAdjacentHTML('beforeend', '<div style=\"height: 40rem\"></div>')"
    )
    page.wait_for_timeout(250)
    unmoved("taller preview")
    assert_no_runtime_errors(errors)


def test_closing_every_popup_closes_relation_popups_cleanly(named_site, page: Page):
    """Closing every popup at once, as Slides do on each slide change, closes a relation
    popup through its own close: its chip collapses and opens it again."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Large-Graph/Rings/")
    wait_for_blueprint_render_api(page)
    chip = page.locator('.bp_wrapper[title="large_g00_n07"] .bp_extra_slot_used_by .bp_relation_chip').first
    chip.click()
    panel = page.locator(".bp_relation_panel_placed:not([hidden])")
    expect(panel).to_have_count(1)
    expect(chip).to_have_attribute("aria-expanded", "true")
    page.evaluate(blueprint_render_api_script("api.hidePreviewSurfaces(document); return true;"))
    expect(panel).to_have_count(0)
    expect(chip).to_have_attribute("aria-expanded", "false")
    chip.click()
    expect(panel).to_have_count(1)
    expect(chip).to_have_attribute("aria-expanded", "true")
    assert_no_runtime_errors(errors)


def test_closing_every_popup_cancels_hidden_pending_popups(named_site, page: Page):
    """A popup still waiting for its content is hidden; closing every popup must still
    run its owner's close, which cancels that content, so it cannot appear on the
    next slide."""
    page.goto(f"{named_site('visual_inspection')}/Large-Graph/Rings/")
    wait_for_blueprint_render_api(page)
    closes = page.evaluate(blueprint_render_api_script("""
        await api.mountPageUi();
        const panel = api.createPreviewPanel({ roleClass: "bp_probe_panel", parent: document.body });
        let closes = 0;
        api.createPreviewSurface({ panel, onHide: () => { closes += 1; } });
        panel.hidden = true;
        api.hidePreviewSurfaces(document);
        return closes;
    """))
    assert closes == 1


def test_placed_panels_never_cover_a_visible_anchor(named_site, page: Page):
    """A panel whose CSS minimum is wider than the room beside its anchor is capped to
    that room, not pushed back over the anchor."""
    page.set_viewport_size({"width": 390, "height": 844})
    page.goto(f"{named_site('visual_inspection')}/Large-Graph/Rings/")
    wait_for_blueprint_render_api(page)
    overlap = page.evaluate(blueprint_render_api_script("""
        await api.mountPageUi();
        const anchor = document.createElement("span");
        anchor.style.cssText = "position: fixed; left: 175px; top: 300px; width: 40px; height: 20px;";
        document.body.appendChild(anchor);
        const panel = api.createPreviewPanel({ roleClass: "bp_inline_preview_panel", parent: document.body });
        panel.querySelector(".bp_preview_panel_body").textContent = "Preview text. ".repeat(40);
        panel.hidden = false;
        api.placeAnchoredPanel(panel, anchor, { side: "beside" });
        const a = anchor.getBoundingClientRect();
        const p = panel.getBoundingClientRect();
        return Math.max(0, Math.min(a.right, p.right) - Math.max(a.left, p.left)) *
          Math.max(0, Math.min(a.bottom, p.bottom) - Math.max(a.top, p.top));
    """))
    assert overlap == 0


def test_keyboard_opens_relation_popups_into_focus(named_site, page: Page):
    """Enter on a chip takes focus into its popup, and Escape brings it back."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Large-Graph/Rings/")
    chip = page.locator('.bp_wrapper[title="large_g00_n07"] .bp_extra_slot_used_by .bp_relation_chip').first
    chip.focus()
    page.keyboard.press("Enter")
    panel = page.locator(".bp_relation_panel_placed:not([hidden])")
    expect(panel).to_have_count(1)
    panel_id = panel.get_attribute("id")
    assert panel_id
    expect(chip).to_have_attribute("aria-controls", panel_id)
    first_row = panel.locator(".bp_relation_item:not(.bp_relation_item_current) > a.bp_relation_target").first
    expect(first_row).to_be_focused()
    page.keyboard.press("Tab")
    assert page.evaluate("(id) => document.getElementById(id).contains(document.activeElement)", panel_id)
    page.keyboard.press("Escape")
    expect(panel).to_have_count(0)
    expect(chip).to_be_focused()
    assert_no_runtime_errors(errors)


def test_pinned_relation_popup_stays_in_view_when_scrolled(named_site, page: Page):
    """A pinned popup whose chip scrolls out of view stays on screen, close button
    included."""
    errors = record_runtime_errors(page)
    page.set_viewport_size({"width": 1440, "height": 800})
    page.goto(f"{named_site('visual_inspection')}/Large-Graph/Rings/")
    chip = page.locator('.bp_wrapper[title="large_g00_n07"] .bp_extra_slot_used_by .bp_relation_chip').first
    chip.evaluate("(chip) => chip.scrollIntoView({ block: 'center' })")
    chip.click()
    panel = page.locator(".bp_relation_panel_placed:not([hidden])")
    expect(panel).to_have_count(1)
    page.evaluate("() => window.scrollBy(0, 1200)")
    page.wait_for_timeout(300)
    assert chip.bounding_box()["y"] < -400, "the chip must have scrolled well out of view"
    box = panel.bounding_box()
    assert box["y"] >= 0 and box["y"] + box["height"] <= 800, box
    expect(panel.locator(".bp_preview_panel_close")).to_be_in_viewport()
    assert_no_runtime_errors(errors)


def test_block_parts_join_into_one_card(named_site, page: Page):
    """A statement, its proof and its Lean code, placed together, read as one card."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Block-Anatomy/Kinds/")
    statement = page.locator('.bp_kind_theorem_wrapper[data-bp-owner="anatomy_theorem"]').first
    proof = page.locator('.bp_kind_proof_wrapper[data-bp-owner="anatomy_theorem"]').first
    code = page.locator('.bp_code_panel_wrapper[data-bp-owner="anatomy_theorem"]').first
    expect(statement).to_have_class(re.compile(r"\bbp_part_continues\b"))
    expect(proof).to_have_class(re.compile(r"\bbp_part_joined\b"))
    expect(proof).to_have_class(re.compile(r"\bbp_part_continues\b"))
    expect(code).to_have_class(re.compile(r"\bbp_part_joined\b"))

    # Joined, the proof reads "Proof." and the code panel "Lean"; their own
    # titles name the theorem only when they stand apart from it.
    expect(proof.locator(".bp_heading .bp_caption")).to_have_text("Proof.", use_inner_text=True)
    expect(code.locator(".bp_code_summary_text")).to_have_text(
        re.compile(r"^lean$", re.IGNORECASE), use_inner_text=True
    )
    for upper, lower in ((statement, proof), (proof, code)):
        upper_box, lower_box = upper.bounding_box(), lower.bounding_box()
        assert abs(upper_box["y"] + upper_box["height"] - lower_box["y"]) < 1

    # The next node starts its own card.
    corollary = page.locator('.bp_kind_corollary_wrapper[data-bp-owner="anatomy_corollary"]').first
    expect(corollary).not_to_have_class(re.compile(r"\bbp_part_joined\b"))
    assert_no_runtime_errors(errors)
