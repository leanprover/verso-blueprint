"""Regressions for BPC-0001 on the `visual_inspection` test Blueprint."""

import json
import re

import pytest
from playwright.sync_api import Page, expect

from support import (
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
        # A missing name is said in words, not with a node mark of its own.
        "status_external_missing": ("⚠", "warning"),
    }
    observed = {label: heading_status(page, label) for label in expected}
    assert observed == expected
    # The previews say what the mark no longer does.
    for label, words in [
        ("status_external_missing", "A Lean declaration named here was not found."),
    ]:
        page.locator(f'.bp_wrapper[title="{label}"] .bp_extra_slot_code .bp_code_link').first.hover()
        expect(page.locator(".bp_code_summary_preview_panel").filter(visible=True)).to_contain_text(words)
    # The row naming the missing declaration keeps its own mark.
    panel = page.locator(".bp_code_summary_preview_panel").filter(visible=True)
    expect(panel.locator(".bp_code_decl_mark.bp_code_link_status_missing")).to_have_count(1)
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
    page.route("**/cdn.jsdelivr.net/**", lambda route: route.abort())
    page.goto(f"{named_site('visual_inspection')}/Dependency-Graph/")
    message = page.locator(".bp_graph_canvas .bp_graph_load_error")
    expect(message).to_be_visible()
    expect(message).to_contain_text("could not be drawn")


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
    # A node with only Lean code and prose has no open claims beside its mark.
    expect(page.locator('[data-bp-owner="anatomy_theorem"] .bp_open_claims_chip')).to_have_count(0)
    # Nor does prose without Lean code: its formalization is the mark's "no Lean code yet".
    expect(page.locator(".bp_open_claims_chip")).to_have_count(0)
    # Such cards carry no realization popups either.
    expect(page.locator(".bp_realization_popups")).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_unfinished_lean_code_shows_no_links(named_site, page: Page):
    """Unfinished Lean code is the mark's to say: its generated formalization links are not on the card."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Status-Matrix/")
    # sorry, axiom, missing declaration and open prerequisites all have prose and Lean only.
    expect(page.locator('[data-bp-owner="status_sorry"] .bp_code_link').first).to_contain_text("⚠")
    expect(page.locator(".bp_card_links")).to_have_count(0)
    expect(page.locator(".bp_open_claims_chip")).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_card_links_are_always_on_the_card(named_site, page: Page):
    """A card's links are pills under its statement, open ones first; no count sits beside the mark."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    card = page.locator('.bp_wrapper[data-bp-owner="realization_sort_perm"]').first
    # The mark keeps meaning the Lean code's status, and the pills say what is open.
    expect(card.locator(".bp_extra_slot_code .bp_code_link")).to_contain_text("✓")
    expect(card.locator(".bp_open_claims_chip")).to_have_count(0)
    pills = card.locator(".bp_card_links summary.bp_link_pill")
    expect(pills.locator(".bp_link_pill_ends")).to_have_text(
        ["Prose statement ↔ Lean statement", "Rocq statement ↔ Lean statement", "Rocq proof proves Rocq statement"]
    )
    expect(pills.locator(".bp_realization_status")).to_have_text(
        ["↻ review out of date", "◐ awaiting review by BobMock", "not assessed"]
    )
    # A Lean proof proving its Lean statement is the mark's business, so it is no pill.
    expect(card.locator(".bp_card_links")).not_to_contain_text("Lean proof")
    # Each link has one home: none inside the layers.
    expect(page.locator(".bp_layers .bp_link_pill")).to_have_count(0)

    external = page.locator('.bp_wrapper[data-bp-owner="realization_external"]').first
    expect(external.locator(".bp_card_links .bp_link_pill_ends")).to_have_text(["Reader statement ↔ Lean statement"])
    # A card with nothing beyond Lean and its prose has no links.
    expect(page.locator('.bp_wrapper[data-bp-owner="realization_insertion_sort"] .bp_card_links')).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_lean_mark_says_why_not_complete(named_site, page: Page):
    """A Lean mark's preview names where to start and follows what it waits on."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Status-Matrix/")
    card = page.locator('.bp_wrapper[data-bp-owner="status_proof_open"]').first
    card.locator(".bp_extra_slot_code .bp_code_link").hover()
    panel = page.locator(".bp_code_summary_preview_panel").filter(visible=True)
    why = panel.locator(".bp_explain")
    expect(why).to_be_visible()
    start = why.locator(".bp_explain_first")
    expect(start).to_have_count(1)
    expect(start).to_contain_text("Lean found sorry in its proof.")
    # Registry codes are for agents: kept in an attribute and the tooltip, not the text.
    expect(start).not_to_contain_text("check-not-passed")
    expect(start.locator('[data-bp-reason-code="check-not-passed"]')).to_have_count(1)
    expect(start.locator(".bp_evidence_axioms")).to_contain_text("Relies on sorryAx")
    # A prose citation is the prose's dependency, so the Lean proof does not wait on it.
    expect(why).not_to_contain_text("status_ready")

    # A dependency the Lean code declares is followed to the node where it ends.
    card = page.locator('.bp_wrapper[data-bp-owner="status_local_complete_prerequisite_open"]').first
    card.locator(".bp_extra_slot_code .bp_code_link").hover()
    why = page.locator(".bp_code_summary_preview_panel").filter(visible=True).locator(".bp_explain").first
    expect(why).to_contain_text("Its own evidence passes; it waits on prerequisites.")
    start = why.locator(".bp_explain_first")
    expect(start).to_contain_text("Dependency realization is absent")
    expect(start).to_contain_text("status_statement_only")
    assert_no_runtime_errors(errors)


def lean_mark_preview(page: Page, owner: str):
    """Hover `owner`'s Lean mark and return its preview panel."""
    card = page.locator(f'.bp_wrapper[data-bp-owner="{owner}"]').first
    card.locator(".bp_extra_slot_code .bp_code_link").hover()
    return page.locator(".bp_code_summary_preview_panel").filter(visible=True)


@pytest.mark.parametrize(
    "path",
    ["Realizations/", "Status-Matrix/", "Grafted-Blocks/Compact-Grafts/", "Grafted-Blocks/Full-Grafts/"],
)
def test_every_popup_opener_has_its_popup(named_site, page: Page, path: str):
    """A name is a popup button only where its card renders the popup; grafts and plain Lean cards have none."""
    page.goto(f"{named_site('visual_inspection')}/{path}")
    dead = page.evaluate(
        """() => [...document.querySelectorAll('[data-bp-popup-opens]')]
            .map((opener) => opener.getAttribute('data-bp-popup-opens'))
            .filter((address) => !document.getElementById(address)?.matches('button[data-bp-popup]'))"""
    )
    assert dead == [], f"openers without a popup on {path}: {sorted(set(dead))}"


def test_lean_mark_says_what_its_plus_is(named_site, page: Page):
    """The Lean mark's preview names the Lean parts, then each other language with its actions."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    card = page.locator('.bp_wrapper[data-bp-owner="realization_sort_perm"]').first
    mark = card.locator(".bp_extra_slot_code .bp_code_link")
    expect(mark.locator(".bp_code_link_more")).to_have_text("+1")
    expect(mark).to_have_attribute("title", re.compile(r"Also shown in Rocq\.$"))
    plain = page.locator('.bp_wrapper[data-bp-owner="realization_insertion_sort"] .bp_extra_slot_code')
    expect(plain.locator(".bp_code_link_more")).to_have_count(0)

    # Pinned by a click, Escape closes it and returns focus to the mark's link.
    mark.click()
    pinned = page.locator(".bp_code_summary_preview_panel").filter(visible=True)
    expect(pinned.locator(".bp_preview_panel_close")).to_be_focused()
    page.keyboard.press("Escape")
    expect(pinned).to_have_count(0)
    expect(mark).to_be_focused()
    mark.blur()
    page.mouse.move(5, 600)

    panel = lean_mark_preview(page, "realization_sort_perm")
    expect(panel.locator(".bp_lean_parts .bp_realization_name")).to_have_text(["Lean statement", "Lean proof"])
    shows = panel.locator(".bp_layer_shows")
    expect(shows.locator(".bp_comparison_label")).to_have_text("Also on this card · +1")
    row = shows.locator(".bp_layer_show_row")
    expect(row).to_have_count(1)
    expect(row.locator(".bp_layer_show_name")).to_have_text("Rocq")
    expect(row.locator(".bp_realization_status")).to_have_text("not assessed")
    expect(row.locator(".bp_layer_show")).to_have_text(["Show", "Side by side", "Review"])
    # Links are on the card, not listed again here.
    expect(panel.locator(".bp_link_pill, .bp_realization_compare")).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_lean_mark_opens_a_realization(named_site, page: Page):
    """A realization in the Lean mark's preview opens its content and requirements."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    panel = lean_mark_preview(page, "realization_sort_perm")
    panel.locator(".bp_lean_parts button.bp_realization_name", has_text="Lean statement").click()
    popup = page.locator(".bp_realization_popup_realization").filter(visible=True)
    expect(popup.locator(".bp_preview_panel_title")).to_have_text("Lean statement")
    expect(popup.locator(".bp_comparison_preview")).to_have_count(2)
    expect(popup.locator(".bp_comparison_preview").first).to_contain_text("theorem orderedInsert_perm")
    expect(popup.locator(".bp_comparison_preview").last).to_contain_text("theorem insertionSort_perm")
    requirements = popup.locator(".bp_realization_requirement")
    expect(requirements.first).to_contain_text("Lean checks the statement of orderedInsert_perm")
    for index in range(requirements.count()):
        expect(requirements.nth(index).locator(".bp_realization_status")).to_have_text("✓ met")
    assert_no_runtime_errors(errors)


def test_realization_popup_toggles_closes_outside_and_takes_keyboard_focus(named_site, link_address, page: Page):
    """An opener toggles its popup, a click elsewhere closes it, and the keyboard moves into it."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-realization=realization_sort_perm%2Frocq.statement")
    realization = page.locator(".bp_realization_popup_realization").filter(visible=True)
    opener = realization.locator(".bp_realization_popup_links button", has_text="Rocq statement ↔ Lean statement")
    popup = page.locator(".bp_realization_popup_compare")
    # One popup at a time: the comparison replaces the realization.
    opener.click()
    expect(popup).to_be_visible()
    expect(realization).to_be_hidden()

    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    pill = page.locator(f'[id="bp-review=realization_sort_perm/{link_address("visual_inspection", "realization_sort_perm", "rocqStatement")}"]')
    pill.locator("summary").click()
    opener = pill.locator(".bp_link_review_compare")
    opener.click()
    expect(popup).to_be_visible()
    opener.click()
    expect(popup).to_be_hidden()
    expect(opener).to_have_attribute("aria-expanded", "false")

    opener.click()
    expect(popup).to_be_visible()
    page.locator('.bp_wrapper[data-bp-owner="realization_external"] p').first.click()
    expect(popup).to_be_hidden()

    opener.focus()
    page.keyboard.press("Enter")
    expect(popup).to_be_visible()
    expect(popup.locator(".bp_preview_panel_close")).to_be_focused()
    page.keyboard.press("Escape")
    expect(popup).to_be_hidden()
    expect(opener).to_be_focused()
    assert_no_runtime_errors(errors)


def test_realization_address_opens_it_with_its_links(named_site, page: Page):
    """A realization's address opens it; nothing checks Rocq, and its links open comparisons."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-realization=realization_sort_perm%2Frocq.statement")
    popup = page.locator(".bp_realization_popup_realization").filter(visible=True)
    expect(popup.locator(".bp_preview_panel_title")).to_have_text("Rocq statement")
    expect(popup.locator(".bp_explain_note")).to_have_text("Nothing checks this yet, so it is not assessed.")
    expect(popup.locator(".bp_explain_note")).to_have_attribute("data-bp-reason-code", "no-requirements")
    expect(popup.locator(".bp_comparison_document pre")).to_contain_text("Fixpoint insert")
    links = popup.locator(".bp_realization_popup_links button")
    expect(links).to_have_text(["Rocq proof proves Rocq statement", "Rocq statement ↔ Lean statement"])
    # Opened by address, it sits beside its card.
    card = page.locator('.bp_wrapper[data-bp-owner="realization_sort_perm"]').first
    card_box, popup_box = card.bounding_box(), popup.bounding_box()
    assert popup_box["y"] < card_box["y"] + card_box["height"], (card_box, popup_box)
    assert_no_runtime_errors(errors)


def test_addressed_popup_takes_focus_closes_on_back_and_reopens(named_site, page: Page):
    """A popup its address opens takes focus; going back closes it; its link opens it again."""
    errors = record_runtime_errors(page)
    base = f"{named_site('visual_inspection')}/Realizations/"
    page.goto(base)
    page.goto(base + "#bp-realization=realization_sort_perm%2Frocq.statement")
    popup = page.locator(".bp_realization_popup_realization")
    expect(popup).to_be_visible()
    expect(popup.locator(".bp_preview_panel_close")).to_be_focused()
    page.go_back()
    expect(popup).to_be_hidden()

    # A link to the hash already in the location opens its popup again.
    page.evaluate(
        """() => {
            const link = document.createElement("a");
            link.id = "bp-test-address-link";
            link.href = location.pathname + "#bp-realization=realization_sort_perm/rocq.statement";
            link.textContent = "Rocq statement";
            document.querySelector('.bp_wrapper[data-bp-owner="realization_external"] p').append(link);
        }"""
    )
    link = page.locator("#bp-test-address-link")
    link.click()
    expect(popup).to_be_visible()
    page.keyboard.press("Escape")
    expect(popup).to_be_hidden()
    link.click()
    expect(popup).to_be_visible()
    assert_no_runtime_errors(errors)


def test_popup_opened_from_a_popup_sits_beside_the_card(named_site, page: Page):
    """A comparison opened from a realization's popup takes its place beside the card."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-realization=realization_sort_perm%2Frocq.statement")
    realization = page.locator(".bp_realization_popup_realization").filter(visible=True)
    realization.locator(".bp_realization_popup_links button", has_text="Rocq statement ↔ Lean statement").click()
    popup = page.locator(".bp_realization_popup_compare").filter(visible=True)
    expect(popup).to_be_visible()
    card = page.locator('.bp_wrapper[data-bp-owner="realization_sort_perm"]').first
    card_box, popup_box = card.bounding_box(), popup.bounding_box()
    assert card_box["y"] - popup_box["height"] < popup_box["y"] < card_box["y"] + card_box["height"], (
        card_box,
        popup_box,
    )
    assert_no_runtime_errors(errors)


def test_lean_mark_shows_another_layer_and_back(named_site, page: Page):
    """The Lean mark's preview shows another layer on the card; the layer says what it is and leads back."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    layers = page.locator('.bp_layers[data-bp-owner="realization_sort_perm"]').first
    lean = layers.locator('.bp_layer[data-bp-layer="lean"]')
    rocq = layers.locator('.bp_layer[data-bp-layer="rocq"]')
    # No switch on the card: Lean shows, and the layer state is hidden radios.
    expect(layers.locator(".bp_layer_tools")).to_be_hidden()
    expect(layers.locator('input[value="lean"]')).to_be_checked()
    expect(lean).to_be_visible()
    expect(lean).to_contain_text("orderedInsert_perm")
    expect(rocq).to_be_hidden()
    # Prose is the card itself, not a layer.
    expect(layers.locator('input[value="verso"]')).to_have_count(0)

    # A folded code panel opens when the preview shows one of its layers.
    panel_details = layers.locator("xpath=ancestor::details[1]")
    panel_details.evaluate("(details) => { details.open = false; }")
    history_length = page.evaluate("history.length")
    preview = lean_mark_preview(page, "realization_sort_perm")
    preview.locator(".bp_layer_show", has_text=re.compile(r"^Show$")).click()
    expect(preview).to_be_hidden()
    expect(panel_details).to_have_attribute("open", "")
    expect(layers.locator('input[value="rocq"]')).to_be_checked()
    expect(rocq).to_be_visible()
    expect(rocq).to_be_focused()
    expect(lean).to_be_hidden()
    # The statement and proof share one file and one status, so one heading.
    head = rocq.locator(".bp_layer_part_head")
    expect(head.locator(".bp_realization_name")).to_have_text(["Rocq statement and proof"])
    expect(head.locator(".bp_realization_status")).to_have_text(["not assessed"])
    expect(rocq.locator("pre")).to_contain_text("Fixpoint insert")
    # The panel's header steps back: its Lean status does not describe Rocq.
    expect(panel_details.locator(":scope > summary .bp_code_panel_summary")).to_be_hidden()

    # The address names the layer shown, keeping the page, without adding history.
    expect(page).to_have_url(re.compile(r"/Realizations/#bp-view=realization_sort_perm/rocq$"))
    assert page.evaluate("history.length") == history_length
    page.reload()
    expect(layers.locator('input[value="rocq"]')).to_be_checked()
    expect(rocq.locator("pre")).to_contain_text("Fixpoint insert")

    # "Back to Lean" leads back.
    rocq.locator(".bp_layer_back").click()
    expect(lean).to_be_visible()
    expect(rocq).to_be_hidden()
    expect(lean).to_be_focused()
    expect(page).to_have_url(re.compile(r"#bp-view=realization_sort_perm/lean$"))
    expect(panel_details.locator(":scope > summary .bp_code_panel_summary")).to_be_visible()

    # A card with nothing beyond Lean and its prose has no layers.
    expect(page.locator('.bp_wrapper[data-bp-owner="realization_insertion_sort"] .bp_layers')).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_link_pill_opens_its_review_in_place(named_site, link_address, page: Page):
    """A link pill opens its claims and reviews in place, saying the review state once."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    card = page.locator('.bp_wrapper[data-bp-owner="realization_sort_perm"]').first
    review = card.locator(f'[id="bp-review=realization_sort_perm/{link_address("visual_inspection", "realization_sort_perm", "proseStatement")}"]')
    pill = review.locator("summary.bp_link_pill")
    expect(pill.locator(".bp_link_pill_ends")).to_have_text("Prose statement ↔ Lean statement")
    expect(pill.locator(".bp_realization_status")).to_have_text("↻ review out of date")
    expect(pill).to_have_class(re.compile(r"\bbp_link_pill_stale\b"))

    body = review.locator(".bp_link_review_body")
    expect(body).to_be_hidden()
    pill.click()
    expect(body).to_be_visible()
    expect(body.locator(".bp_comparison_claim_text")).to_have_text("The prose statement says what the Lean statement says.")
    # Said once: a sentence for who and what, then the review without its marks.
    expect(body.locator(".bp_comparison_review")).to_have_text(
        "The selected review by AliceMock was made for earlier content."
    )
    expect(body.locator(".bp_evidence_review")).to_contain_text("AliceMock approves")
    expect(body).not_to_contain_text("recorded for other content")
    expect(body).not_to_contain_text("Requires")
    expect(body.locator(".bp_realization_status")).to_have_count(0)

    # One pill is open at a time.
    other = card.locator(f'[id="bp-review=realization_sort_perm/{link_address("visual_inspection", "realization_sort_perm", "rocqStatement")}"]')
    other.locator("summary").click()
    expect(body).to_be_hidden()
    pill.click()
    expect(other.locator(".bp_link_review_body")).to_be_hidden()

    # The realizations themselves compare in the link's popup.
    compare = body.locator(".bp_link_review_compare")
    compare.click()
    popup = page.locator(".bp_realization_popup_compare").filter(visible=True)
    expect(popup.locator(".bp_preview_panel_title")).to_have_text("Prose statement ↔ Lean statement")
    expect(popup.locator(".bp_comparison_side").first.locator(".bp_comparison_preview")).to_contain_text(
        "insertion sort returns a permutation"
    )
    page.keyboard.press("Escape")
    expect(popup).to_be_hidden()
    expect(compare).to_be_focused()
    pill.click()
    expect(body).to_be_hidden()
    assert_no_runtime_errors(errors)


def test_review_opens_a_layers_link_on_the_card(named_site, link_address, page: Page):
    """"Review" in the Lean mark's preview opens the layer's link to Lean on the card and moves there."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    preview = lean_mark_preview(page, "realization_sort_perm")
    preview.locator(".bp_layer_show", has_text="Review").click()
    expect(preview).to_be_hidden()
    review = page.locator(f'[id="bp-review=realization_sort_perm/{link_address("visual_inspection", "realization_sort_perm", "rocqStatement")}"]')
    body = review.locator(".bp_link_review_body")
    expect(body).to_be_visible()
    expect(review.locator("summary")).to_be_focused()
    expect(body.locator(".bp_comparison_assumptions li")).to_contain_text("Nat, which also contains 0")
    # Awaited: the pill already says by whom, so the body does not repeat it.
    expect(body.locator(".bp_comparison_review")).to_have_count(0)
    # Its address opens it too.
    address = link_address("visual_inspection", "realization_sort_perm", "rocqProof")
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-review=realization_sort_perm%2F{address}")
    expect(page.locator(f'[id="bp-review=realization_sort_perm/{address}"] .bp_link_review_body')).to_be_visible()
    assert_no_runtime_errors(errors)


def test_side_by_side_shows_lean_beside_a_layer(named_site, page: Page):
    """"Side by side" keeps Lean in the first column and the other layer in the second, on wide cards only."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    layers = page.locator('.bp_layers[data-bp-owner="realization_sort_perm"]').first
    lean = layers.locator('.bp_layer[data-bp-layer="lean"]')
    rocq = layers.locator('.bp_layer[data-bp-layer="rocq"]')
    expect(lean.locator(".bp_layer_caption")).to_be_hidden()
    preview = lean_mark_preview(page, "realization_sort_perm")
    preview.locator(".bp_layer_show", has_text="Side by side").click()
    expect(layers.locator(".bp_side_by_side input")).to_be_checked()
    expect(lean).to_be_visible()
    expect(rocq).to_be_visible()
    expect(rocq.locator("pre")).to_contain_text("Fixpoint insert")
    expect(lean.locator(".bp_layer_caption")).to_contain_text("Lean")
    lean_box, rocq_box = lean.bounding_box(), rocq.bounding_box()
    assert abs(lean_box["y"] - rocq_box["y"]) < 2 and lean_box["x"] < rocq_box["x"]
    # Both describe themselves, so the panel's header still reads for Lean.
    panel_details = layers.locator("xpath=ancestor::details[1]")
    expect(panel_details.locator(":scope > summary .bp_code_panel_summary")).to_be_visible()

    # A narrow card shows one layer, the chosen one.
    page.set_viewport_size({"width": 390, "height": 844})
    expect(lean).to_be_hidden()
    expect(rocq).to_be_visible()
    page.set_viewport_size({"width": 1280, "height": 900})

    # "Back to Lean" ends side by side.
    rocq.locator(".bp_layer_back").click()
    expect(layers.locator(".bp_side_by_side input")).not_to_be_checked()
    expect(lean).to_be_visible()
    expect(rocq).to_be_hidden()
    assert_no_runtime_errors(errors)


def test_layer_address_opens_that_layer(named_site, page: Page):
    """`#bp-view=<node>/<language>` opens the card's code panel on that layer, with its text."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-view=realization_sort_perm/rocq")
    layers = page.locator('.bp_layers[data-bp-owner="realization_sort_perm"]').first
    expect(layers.locator('input[value="rocq"]')).to_be_checked()
    rocq = layers.locator('.bp_layer[data-bp-layer="rocq"]')
    expect(rocq).to_be_visible()
    expect(rocq.locator("pre")).to_contain_text("Fixpoint insert")
    assert_no_runtime_errors(errors)


def test_layers_show_once_per_node(named_site, page: Page):
    """A node whose Lean code spans two blocks shows its layers in the first, so each
    `#bp-view` address names one switcher."""
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    expect(page.locator('.bp_layers[data-bp-owner="realization_sort_perm"]')).to_have_count(1)
    expect(page.locator('.bp_layers[data-bp-owner="realization_sort_perm"]')).to_contain_text("orderedInsert_perm")
    ids = page.evaluate("""() => [...document.querySelectorAll('[id^="bp-view="]')].map(e => e.id)""")
    assert len(ids) == len(set(ids)), ids
    # The second block is still a code panel of its own.
    expect(page.locator(".bp_code_panel", has_text="insertionSort_perm")).to_have_count(1)


def test_linked_lean_mark_opens_its_popup(named_site, page: Page):
    """The heading's Lean mark is the card's menu: a click or Enter pins its popup even
    when it links to the card's code, before and after the page program mounts. A
    modified click still opens the link."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    mark = page.locator('.bp_wrapper[title="realization_sort_perm"] .bp_extra_slot_code a.bp_code_link')
    url = page.url
    mark.click()
    pinned = page.locator(".bp_code_summary_preview_panel").filter(visible=True)
    expect(pinned.locator(".bp_preview_panel_close")).to_be_focused()
    assert page.url == url
    page.keyboard.press("Escape")
    expect(mark).to_be_focused()
    page.keyboard.press("Enter")
    expect(pinned.locator(".bp_preview_panel_close")).to_be_focused()
    assert page.url == url
    page.keyboard.press("Escape")
    with page.context.expect_page() as opened:
        mark.click(modifiers=["Control"])
    assert "#" in opened.value.url, opened.value.url
    assert page.url == url
    assert_no_runtime_errors(errors)

def test_layer_address_does_not_overwrite_later_navigation(named_site, page: Page):
    """A layer address fills its layer once the program mounts, without taking back the
    URL from a link the reader followed meanwhile."""
    errors = record_runtime_errors(page)
    held = []
    hold = {"on": True}
    page.route("**/-verso-data/vir/**", lambda route: held.append(route) if hold["on"] else route.continue_())
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-view=realization_sort_perm/rocq")
    rocq = page.locator('.bp_layers[data-bp-owner="realization_sort_perm"] .bp_layer[data-bp-layer="rocq"]')
    expect(page.locator('.bp_layers[data-bp-owner="realization_sort_perm"] input[value="rocq"]')).to_be_checked()
    expect(rocq).to_be_visible()
    page.evaluate("location.hash = 'later'")
    page.wait_for_function("() => true")
    assert held, "the page program was not requested before the reader moved on"
    hold["on"] = False
    for route in held:
        route.continue_()
    expect(rocq.locator("pre")).to_contain_text("Fixpoint insert")
    page.wait_for_timeout(300)
    expect(page).to_have_url(re.compile("#later$"))
    assert_no_runtime_errors(errors)


def test_document_retries_after_a_failed_load(named_site, page: Page):
    """A document whose file failed to load loads when its layer shows again."""
    errors = record_runtime_errors(page)
    failures = {"left": 1}

    def fail_once(route):
        if failures["left"]:
            failures["left"] -= 1
            route.fulfill(status=503, body="")
        else:
            route.continue_()

    page.route("**/-verso-data/documents/**", fail_once)
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-view=realization_sort_perm/rocq")
    layers = page.locator('.bp_layers[data-bp-owner="realization_sort_perm"]')
    rocq = layers.locator('.bp_layer[data-bp-layer="rocq"] pre')
    expect(rocq).to_contain_text("could not be loaded")
    page.evaluate("location.hash = 'bp-view=realization_sort_perm/lean'")
    expect(layers.locator('input[value="lean"]')).to_be_checked()
    page.evaluate("location.hash = 'bp-view=realization_sort_perm/rocq'")
    expect(rocq).to_contain_text("Fixpoint insert")
    assert_no_runtime_errors(errors)


def test_dotted_label_compares_its_prose(named_site, compare_fragment, page: Page):
    """A string label with a dot finds its prose statement for a comparison."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/" + compare_fragment("visual_inspection", "realization.dotted", "dottedProse"))
    popup = page.locator(".bp_realization_popup_compare").filter(visible=True)
    sides = popup.locator(".bp_comparison_side")
    expect(sides.nth(0)).to_contain_text("Reversing a list twice gives the list back.")
    expect(sides.nth(1)).to_contain_text("reverseReverseMock")
    # A Markdown statement beside the block's own shows its own captured text.
    page.goto(f"{named_site('visual_inspection')}/Realizations/" + compare_fragment("visual_inspection", "realization.dotted", "dottedMarkdown"))
    popup = page.locator(".bp_realization_popup_compare").filter(visible=True)
    sides = popup.locator(".bp_comparison_side")
    expect(sides.nth(0).locator(".bp_comparison_document pre")).to_contain_text("returns the list you started with")
    expect(sides.nth(1)).to_contain_text("reverseReverseMock")
    assert_no_runtime_errors(errors)


def test_markdown_extraction_compares_with_its_rewrite(named_site, compare_fragment, page: Page):
    """A Markdown extraction kept beside the block's own prose shows its own text, not
    the prose the block renders."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/" + compare_fragment("visual_inspection", "realization_rewrite", "rewriteExtraction"))
    popup = page.locator(".bp_realization_popup_compare").filter(visible=True)
    sides = popup.locator(".bp_comparison_side")
    expect(sides).to_have_count(2)
    expect(sides.nth(0).locator(".bp_comparison_document pre")).to_contain_text("original Markdown extraction")
    expect(sides.nth(0)).not_to_contain_text("rewritten in Verso")
    expect(sides.nth(0).locator("figcaption")).to_have_count(0)
    expect(sides.nth(1)).to_contain_text("rewritten in Verso")
    assert_no_runtime_errors(errors)


def test_alternative_statement_leaves_the_block_its_prose(named_site, compare_fragment, page: Page):
    """An alternative Verso statement beside the block's own does not take the block's
    prose, whichever sorts first."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/" + compare_fragment("visual_inspection", "realization_alternative", "alternativeStatement"))
    popup = page.locator(".bp_realization_popup_compare").filter(visible=True)
    sides = popup.locator(".bp_comparison_side")
    expect(sides).to_have_count(2)
    expect(sides.nth(0)).not_to_contain_text("in the block's own words")
    expect(sides.nth(1)).to_contain_text("in the block's own words")
    # The alternative shows its own text, not a placeholder.
    expect(sides.nth(0)).to_contain_text("An alternative statement.")
    expect(sides.nth(0)).not_to_contain_text("not captured")
    # Both ends are prose statements, so each also names its origin.
    names = sides.locator(".bp_comparison_side_name")
    expect(names).to_have_text(["Prose statement (alternative)", re.compile(r"^Prose statement \(.+\)$")])
    assert names.nth(0).inner_text() != names.nth(1).inner_text()
    assert_no_runtime_errors(errors)


def test_layers_show_once_for_a_declaration_attached_twice(named_site, page: Page):
    """A declaration attached to the statement and the proof gives two Lean panels; only
    the statement's carries the layers."""
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-view=realization_attached_twice/rocq")
    layers = page.locator('.bp_layers[data-bp-owner="realization_attached_twice"]')
    expect(layers).to_have_count(1)
    expect(layers.locator('input[value="rocq"]')).to_be_checked()
    expect(layers.locator('.bp_layer[data-bp-layer="rocq"] pre')).to_contain_text("app_length_mock")
    ids = page.evaluate("""() => [...document.querySelectorAll('[id^="bp-view="]')].map(e => e.id)""")
    assert len(ids) == len(set(ids)), ids
    # With Lean attached to the proof alone, the proof's panel carries them.
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-view=realization_proof_only/rocq")
    proof_only = page.locator('.bp_layers[data-bp-owner="realization_proof_only"]')
    expect(proof_only).to_have_count(1)
    expect(proof_only.locator('.bp_layer[data-bp-layer="rocq"] pre')).to_contain_text("app_length_mock")


def test_last_layer_choice_before_mount_names_the_url(named_site, page: Page):
    """Of several layer switches made while the page program loads, the last names the
    layer in the URL, even after the reader moved on and chose the same layer again."""
    errors = record_runtime_errors(page)
    held = []
    hold = {"on": True}
    page.route("**/-verso-data/vir/**", lambda route: held.append(route) if hold["on"] else route.continue_())
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    layers = page.locator('.bp_layers[data-bp-owner="realization_sort_perm"]')

    def choose(language):
        # The radios are hidden; a choice checks one and fires `change`.
        layers.locator(f'input[value="{language}"]').evaluate(
            "e => { e.checked = true; e.dispatchEvent(new Event('change', { bubbles: true })); }")

    choose("rocq")
    page.evaluate("history.replaceState(null, '', location.pathname + '#later')")
    choose("lean")
    choose("rocq")
    page.wait_for_function("() => true")
    assert held, "the page program was not requested before the switches"
    hold["on"] = False
    for route in held:
        route.continue_()
    expect(layers.locator('.bp_layer[data-bp-layer="rocq"] pre')).to_contain_text("Fixpoint insert")
    expect(page).to_have_url(re.compile(r"#bp-view=realization_sort_perm/rocq$"))
    assert_no_runtime_errors(errors)


def test_popups_stay_below_the_site_header(named_site, compare_fragment, page: Page):
    """A popup near the top of the page keeps its title and close button below the fixed header."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/" + compare_fragment("visual_inspection", "realization_sort_perm", "proseStatement"))
    popup = page.locator(".bp_realization_popup_compare").filter(visible=True)
    expect(popup).to_be_visible()
    header_bottom = page.locator("body > header").bounding_box()["y"] + page.locator("body > header").bounding_box()["height"]
    assert popup.bounding_box()["y"] >= header_bottom, (popup.bounding_box(), header_bottom)
    close = popup.locator(".bp_preview_panel_close")
    close.click()
    expect(popup).to_be_hidden()
    assert_no_runtime_errors(errors)


def test_comparison_sides_share_content(named_site, compare_fragment, page: Page):
    """A statement and proof in one file share a side."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/" + compare_fragment("visual_inspection", "realization_sort_perm", "rocqProof"))
    popup = page.locator(".bp_realization_popup_compare").filter(visible=True)
    expect(popup.locator(".bp_comparison_side_name")).to_have_text(["Rocq proof and Rocq statement"])
    assert_no_runtime_errors(errors)


def test_attached_declaration_compares_with_wrapped_reader_text(named_site, compare_fragment, page: Page):
    """An attached declaration shows its signature; plain prose wraps in the text font."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/" + compare_fragment("visual_inspection", "realization_external", "readerCorrespondence"))
    popup = page.locator(".bp_realization_popup_compare").filter(visible=True)
    sides = popup.locator(".bp_comparison_side")
    expect(sides.nth(1).locator(".bp_comparison_preview")).to_contain_text("lengthAppendMock (l m")
    prose = sides.nth(0).locator(".bp_comparison_document_prose pre")
    expect(prose).to_contain_text("must wrap in a narrow comparison pane")
    assert prose.evaluate("e => e.scrollWidth <= e.clientWidth")
    assert "monospace" not in prose.locator("code").evaluate("e => getComputedStyle(e).fontFamily")
    assert_no_runtime_errors(errors)


def test_link_comparison_says_why_not_complete(named_site, compare_fragment, page: Page):
    """A link's comparison starts its explanation at the review it is missing."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/" + compare_fragment("visual_inspection", "realization_sort_perm", "rocqStatement"))
    popup = page.locator(".bp_realization_popup_compare").filter(visible=True)
    start = popup.locator(".bp_explain .bp_explain_first")
    expect(start).to_contain_text("Mathematical correspondence review by BobMock")
    expect(start).to_contain_text("No current approval selected")
    # The popup does not open itself.
    expect(start.locator(".bp_explain_where [data-bp-popup-opens]")).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_link_page_shows_its_reviews(named_site, compare_fragment, page: Page):
    """A link's popup says who reviewed what, which review counts, and why it does not."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/" + compare_fragment("visual_inspection", "realization_sort_perm", "proseStatement"))
    popup = page.locator(".bp_realization_popup_compare").filter(visible=True)
    start = popup.locator(".bp_explain .bp_explain_first")
    expect(start).to_contain_text("The selected review was recorded for other content.")
    review = start.locator(".bp_evidence_review")
    expect(review).to_have_count(1)
    expect(review).to_contain_text("AliceMock approves · selected, recorded for other content")
    expect(review.locator(".bp_evidence_note")).to_have_text("MOCK judgment; not a human review")
    # What "Why not complete?" explains is not listed again as the contract.
    expect(popup.locator(".bp_contract")).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_lean_proof_lists_the_axioms_it_relies_on(named_site, page: Page):
    """A checked Lean proof's requirements say which axioms it relies on."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-realization=realization_sort_perm%2Flean.proof")
    popup = page.locator(".bp_realization_popup_realization").filter(visible=True)
    requirements = popup.locator(".bp_realization_requirement")
    expect(requirements).to_have_count(2)
    expect(requirements.locator(".bp_evidence_axioms")).to_have_text(["Relies on no axioms"] * 2)
    assert_no_runtime_errors(errors)
