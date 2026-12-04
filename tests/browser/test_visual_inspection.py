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
        "status_external_missing": ("!", "missing"),
    }
    observed = {label: heading_status(page, label) for label in expected}
    assert observed == expected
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
    page.wait_for_function(f"({LABEL_PIXELS})() < 7.5")

    # Resizing re-renders the graph but keeps the reader's choice of view.
    size = page.viewport_size
    page.set_viewport_size({"width": size["width"] - 120, "height": size["height"]})
    page.wait_for_timeout(1500)
    expect(toggle).to_have_text("Zoom to readable size")
    assert page.evaluate(LABEL_PIXELS) < 7.5

    toggle.click()
    expect(toggle).to_have_text("Show whole graph")
    page.wait_for_function(f"({LABEL_PIXELS})() >= 7.5")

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
        query = f"({VISIBLE_PANEL_RECT})({json.dumps(panel_selector)})"
        page.wait_for_function(f"{query} !== null")
        page.wait_for_timeout(200)
        rect = page.evaluate(query)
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
        page.wait_for_function(f"{query} === null")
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
        const panel = api.createPreviewPanel({ roleClass: "bp_probe_panel", parent: document.body });
        let closes = 0;
        api.createPreviewSurface({ panel, onClose: () => { closes += 1; } });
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
    # A node with only Lean code and prose has no realizations section.
    expect(page.locator('.bp_realizations_wrapper[data-bp-owner="anatomy_theorem"]')).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_realizations_section_ends_the_card(named_site, page: Page):
    """A node with other realizations and links lists them as the last part of its card."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    owner = '[data-bp-owner="realization_sort_perm"]'
    section = page.locator(f".bp_realizations_wrapper{owner}")
    expect(section).to_have_count(1)
    expect(section).to_have_class(re.compile(r"\bbp_part_joined\b"))
    # It moved after the proof and the Lean code, ending the node's run of parts.
    code = page.locator(f".bp_code_panel_wrapper{owner}").last
    assert code.evaluate("(code, section) => code.nextElementSibling === section", section.element_handle())

    rows = section.locator(".bp_realizations_table tbody tr")
    expect(rows.locator("th")).to_have_text(["Lean", "Rocq", "Prose"])
    expect(rows.nth(0).locator(".bp_realization_status")).to_have_text(["✓ checked", "✓ complete"])
    expect(rows.nth(1).locator(".bp_realization_status")).to_have_text(["not assessed", "not assessed"])

    links = section.locator(".bp_realization_link")
    expect(links).to_have_count(3)
    expect(links.filter(has_text="Prose statement → Lean statement")).to_contain_text("review out of date")
    expect(links.filter(has_text="Rocq statement → Lean statement")).to_contain_text(
        "awaiting review by BobMock"
    )
    assert_no_runtime_errors(errors)


def test_link_opens_its_comparison(named_site, page: Page):
    """A link's ends open its claims and the realizations it relates, side by side."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    button = page.locator("button.bp_realization_compare[data-bp-popup]", has_text="Rocq statement → Lean statement")
    button.click()
    panel = page.locator(".bp_realization_popup_compare")
    expect(panel).to_be_visible()
    expect(button).to_have_attribute("aria-expanded", "true")
    expect(panel.locator(".bp_preview_panel_eyebrow")).to_have_text("Compare · Correspondence")
    expect(panel.locator(".bp_comparison_assumptions li")).to_contain_text("Nat, which also contains 0")
    expect(panel.locator(".bp_comparison_review")).to_contain_text("Needs a review by BobMock")

    sides = panel.locator(".bp_comparison_side")
    expect(sides.locator(".bp_comparison_side_name")).to_have_text(["Rocq statement", "Lean statement"])
    # Rocq shows its captured file; Lean the rendered code block defining its declarations.
    expect(sides.nth(0).locator(".bp_comparison_document pre")).to_contain_text("Fixpoint insertion_sort")
    expect(sides.nth(1).locator(".bp_comparison_preview")).to_contain_text("theorem insertionSort_perm")
    assert page.evaluate("location.hash") == "#bp-compare=realization_sort_perm%2FrocqStatement"

    page.keyboard.press("Escape")
    expect(panel).to_be_hidden()
    assert page.evaluate("location.hash") == ""
    assert_no_runtime_errors(errors)


def test_comparison_sides_share_content_and_open_from_their_address(named_site, page: Page):
    """A statement and proof in one file share a side; a comparison's address opens it."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-compare=realization_sort_perm%2FrocqProof")
    panel = page.locator(".bp_realization_popup_compare")
    expect(panel).to_be_visible()
    expect(panel.locator(".bp_comparison_side_name")).to_have_text(["Rocq proof and Rocq statement"])
    page.keyboard.press("Escape")

    # Prose shows its rendered statement.
    page.locator("button.bp_realization_compare[data-bp-popup]", has_text="Prose statement → Lean statement").click()
    panel = page.locator(".bp_realization_popup_compare").filter(visible=True)
    expect(panel.locator(".bp_comparison_review")).to_contain_text("made for earlier content")
    expect(panel.locator(".bp_comparison_side").first.locator(".bp_comparison_preview")).to_contain_text(
        "insertion sort returns a permutation"
    )
    assert_no_runtime_errors(errors)


def test_status_opens_its_realization(named_site, page: Page):
    """A status opens its realization: content, requirements, and links into comparisons."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    section = page.locator('.bp_realizations_wrapper[data-bp-owner="realization_sort_perm"]')
    rows = section.locator(".bp_realizations_table tbody tr")

    # Lean's checks are its requirements, each met.
    rows.nth(0).locator("button.bp_realization_open").first.click()
    panel = page.locator(".bp_realization_popup_realization").filter(visible=True)
    expect(panel.locator(".bp_preview_panel_title")).to_have_text("Lean statement")
    expect(panel.locator(".bp_comparison_preview")).to_contain_text("theorem insertionSort_perm")
    requirements = panel.locator(".bp_realization_requirement")
    expect(requirements.first).to_contain_text("Lean checks the statement of orderedInsert_perm")
    for index in range(requirements.count()):
        expect(requirements.nth(index).locator(".bp_realization_status")).to_have_text("✓ met")
    assert page.evaluate("location.hash") == "#bp-realization=realization_sort_perm%2Flean.statement"
    page.keyboard.press("Escape")

    # Nothing checks Rocq, so it is not assessed; its links open their comparisons.
    rows.nth(1).locator("button.bp_realization_open").first.click()
    panel = page.locator(".bp_realization_popup_realization").filter(visible=True)
    expect(panel.locator(".bp_preview_panel_title")).to_have_text("Rocq statement")
    expect(panel.locator(".bp_explain_note")).to_contain_text("no-requirements Nothing checks this yet")
    expect(panel.locator(".bp_comparison_document pre")).to_contain_text("Fixpoint insert")
    links = panel.locator(".bp_realization_popup_links button")
    expect(links).to_have_text(["Rocq proof proves Rocq statement", "Rocq statement → Lean statement"])
    links.nth(1).click()
    expect(panel).to_be_hidden()
    comparison = page.locator(".bp_realization_popup_compare").filter(visible=True)
    expect(comparison.locator(".bp_preview_panel_title")).to_have_text("Rocq statement → Lean statement")
    assert page.evaluate("location.hash") == "#bp-compare=realization_sort_perm%2FrocqStatement"
    assert_no_runtime_errors(errors)


def test_card_switches_to_another_realization(named_site, page: Page):
    """A card's switcher shows another realization in place of the Lean code, and back."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    owner = '[data-bp-owner="realization_sort_perm"]'
    statement = page.locator(f".bp_kind_theorem_wrapper{owner}").first
    switcher = statement.locator(".bp_view_switcher")
    button = switcher.locator(".bp_view_switcher_button")
    expect(button).to_have_text("+2")

    button.click()
    menu = page.locator(".bp_view_menu_panel")
    expect(menu).to_be_visible()
    choices = menu.locator("[data-bp-view-choice]")
    expect(choices.locator(".bp_view_choice_name")).to_have_text(["Lean", "Rocq", "Prose"])
    expect(choices.nth(0)).to_have_attribute("aria-checked", "true")
    expect(choices.nth(1).locator(".bp_realization_status")).to_have_text("? not assessed")
    choices.nth(1).click()
    expect(menu).to_be_hidden()

    # The heading names the view; Lean's mark, code and table step aside.
    expect(switcher.locator('[data-bp-view-mark="rocq"]')).to_be_visible()
    expect(statement.locator(".bp_extra_slot_code .bp_code_summary_preview_root")).to_be_hidden()
    expect(page.locator(f".bp_code_panel_wrapper{owner}")).to_be_hidden()
    expect(page.locator(f".bp_realizations_wrapper{owner}")).to_be_hidden()
    expect(statement.locator(".bp_view_banner")).to_contain_text("Viewing the Rocq realization")
    view = page.locator(f'[data-bp-view-panel="rocq"]{owner}')
    expect(view).to_be_visible()
    expect(view.locator(".bp_realization_view_statuses span")).to_have_text(["? statement", "? proof"])
    expect(view.locator(".bp_comparison_document pre")).to_have_count(1)
    expect(view.locator(".bp_comparison_document pre")).to_contain_text("Theorem insertion_sort_perm")
    # The view ends the card: hidden parts leave no gap in its border.
    expect(view).to_have_class(re.compile(r"\bbp_part_joined\b"))
    expect(view).not_to_have_class(re.compile(r"\bbp_part_continues\b"))

    # A link opens its comparison by the view's own control.
    view.locator("button.bp_realization_compare", has_text="Rocq statement → Lean statement").click()
    comparison = page.locator(".bp_realization_popup_compare").filter(visible=True)
    expect(comparison.locator(".bp_preview_panel_title")).to_have_text("Rocq statement → Lean statement")
    page.keyboard.press("Escape")

    statement.locator(".bp_view_banner button", has_text="Back to Lean").click()
    expect(view).to_be_hidden()
    expect(statement.locator(".bp_view_banner")).to_have_count(0)
    expect(page.locator(f".bp_code_panel_wrapper{owner}").first).to_be_visible()
    section = page.locator(f".bp_realizations_wrapper{owner}")
    expect(section).to_be_visible()
    expect(section).not_to_have_class(re.compile(r"\bbp_part_continues\b"))
    assert_no_runtime_errors(errors)


def test_page_view_switches_every_card_and_is_remembered(named_site, page: Page):
    """The page control switches every card; a node without that realization says so."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    bar = page.locator(".bp_view_bar")
    expect(bar.locator(".bp_view_bar_control button")).to_have_text(["Lean", "Rocq", "Prose", "Reader"])
    expect(bar.locator(".bp_view_bar_summary")).to_be_hidden()

    bar.locator("button", has_text="Rocq").click()
    expect(bar.locator(".bp_view_bar_summary")).to_contain_text("2 nodes without a Rocq realization")
    definition = '[data-bp-owner="realization_insertion_sort"]'
    expect(page.locator(f".bp_view_missing_wrapper{definition}")).to_contain_text(
        "This node has no Rocq realization."
    )
    expect(page.locator(f".bp_kind_definition_wrapper{definition} .bp_view_mark_missing")).to_have_text("– no Rocq")
    expect(page.locator(f".bp_code_panel_wrapper{definition}")).to_be_hidden()
    # A page-wide view needs no banner on each card.
    expect(page.locator(".bp_view_banner")).to_have_count(0)

    page.reload()
    expect(page.locator(".bp_view_bar_control [aria-checked='true']")).to_have_text("Rocq")
    page.locator(f".bp_view_missing_wrapper{definition} button", has_text="Show Lean here").click()
    expect(page.locator(f".bp_code_panel_wrapper{definition}")).to_be_visible()
    expect(page.locator(f".bp_view_missing_wrapper{definition}")).to_have_count(0)

    # Every block is its own prose, so the prose view never reports one missing.
    bar.locator("button", has_text="Prose").click()
    expect(page.locator(".bp_view_missing_wrapper")).to_have_count(0)
    expect(page.locator(f".bp_code_panel_wrapper{definition}")).to_be_hidden()

    bar.locator(".bp_view_bar_summary button", has_text="Reset").click()
    expect(page.locator(f".bp_code_panel_wrapper{definition}")).to_be_visible()
    assert page.evaluate("localStorage.getItem('verso-blueprint:realization-view')") is None
    assert_no_runtime_errors(errors)


def test_pages_without_views_have_no_view_control(named_site, page: Page):
    """Blueprints with only Lean code and prose look as before."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Block-Anatomy/Kinds/")
    expect(page.locator(".bp_wrapper").first).to_be_visible()
    expect(page.locator(".bp_view_bar")).to_have_count(0)
    expect(page.locator(".bp_view_switcher")).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_narrow_cards_switch_from_a_row_of_views(named_site, page: Page):
    """At phone width a row of views, each with its status, replaces the menu button."""
    errors = record_runtime_errors(page)
    page.set_viewport_size({"width": 390, "height": 844})
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    owner = '[data-bp-owner="realization_sort_perm"]'
    statement = page.locator(f".bp_kind_theorem_wrapper{owner}").first
    expect(statement.locator(".bp_view_switcher_button")).to_be_hidden()
    segments = statement.locator(".bp_view_segments [data-bp-view-choice]")
    expect(segments.locator(".bp_view_segment_name")).to_have_text(["Lean", "Rocq", "Prose"])
    expect(segments.nth(1).locator(".bp_view_segment_status")).to_have_text("? not assessed")
    for index in range(segments.count()):
        assert segments.nth(index).bounding_box()["height"] >= 44
    segments.nth(1).click()
    expect(segments.nth(1)).to_have_attribute("aria-checked", "true")
    expect(page.locator(f'[data-bp-view-panel="rocq"]{owner}')).to_be_visible()
    assert page.evaluate("document.documentElement.scrollWidth") <= 390
    assert_no_runtime_errors(errors)


def test_rows_of_views_answer_arrow_keys(named_site, page: Page):
    """A row of views is one tab stop; arrow keys choose the next or previous view."""
    errors = record_runtime_errors(page)
    page.set_viewport_size({"width": 390, "height": 844})
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    owner = '[data-bp-owner="realization_sort_perm"]'
    segments = page.locator(f".bp_kind_theorem_wrapper{owner}").first.locator(".bp_view_segments [role=radio]")
    expect(segments).to_have_count(3)
    assert segments.evaluate_all("els => els.map(e => e.tabIndex)") == [0, -1, -1]
    segments.first.focus()
    page.keyboard.press("ArrowRight")
    expect(segments.nth(1)).to_have_attribute("aria-checked", "true")
    expect(segments.nth(1)).to_be_focused()
    assert segments.evaluate_all("els => els.map(e => e.tabIndex)") == [-1, 0, -1]
    page.keyboard.press("ArrowLeft")
    expect(segments.first).to_be_focused()
    expect(page.locator(f'[data-bp-view-panel="rocq"]{owner}')).to_be_hidden()

    # The page bar's views behave the same way, though they are rebuilt on each choice.
    page.set_viewport_size({"width": 1280, "height": 900})
    bar = page.locator(".bp_view_bar_control [role=radio]")
    bar.first.focus()
    page.keyboard.press("ArrowRight")
    expect(bar.nth(1)).to_have_attribute("aria-checked", "true")
    expect(bar.nth(1)).to_be_focused()
    page.evaluate("localStorage.clear()")
    assert_no_runtime_errors(errors)


def test_attached_declaration_compares_with_wrapped_reader_text(named_site, page: Page):
    """An attached declaration shows its signature; plain prose wraps in the text font."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-compare=realization_external%2FreaderCorrespondence")
    panel = page.locator(".bp_realization_popup_compare").filter(visible=True)
    sides = panel.locator(".bp_comparison_side")
    expect(sides.nth(1).locator(".bp_comparison_preview")).to_contain_text("lengthAppendMock (l m")
    prose = sides.nth(0).locator(".bp_comparison_document_prose pre")
    expect(prose).to_contain_text("must wrap in a narrow comparison pane")
    assert prose.evaluate("e => e.scrollWidth <= e.clientWidth")
    assert "monospace" not in prose.locator("code").evaluate("e => getComputedStyle(e).fontFamily")
    assert_no_runtime_errors(errors)


def test_reader_view_names_its_file_once_and_statuses_wrap(named_site, page: Page):
    """A narrow row of views wraps each status; a Reader view names its file once."""
    errors = record_runtime_errors(page)
    page.set_viewport_size({"width": 390, "height": 844})
    page.goto(f"{named_site('visual_inspection')}/Realizations/")
    owner = '[data-bp-owner="realization_external"]'
    statuses = page.locator(f".bp_kind_theorem_wrapper{owner}").first.locator(".bp_view_segment_status")
    expect(statuses).to_have_count(2)
    assert statuses.evaluate_all("els => els.every(e => e.scrollWidth <= e.clientWidth)")
    page.locator(f".bp_kind_theorem_wrapper{owner}").first.locator(
        '.bp_view_segments [data-bp-view-choice="reader"]').click()
    view = page.locator(f'[data-bp-view-panel="reader"]{owner}')
    expect(view).to_be_visible()
    expect(view.locator(".bp_comparison_document_prose pre")).to_contain_text("must wrap")
    assert view.inner_text().count("realization_external.txt") == 1
    page.evaluate("localStorage.clear()")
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
    expect(start).to_contain_text("check-not-passed Lean found sorry in its proof.")
    expect(start.locator(".bp_evidence_axioms")).to_contain_text("Relies on sorryAx")
    # The proof also waits on a dependency without Lean code, on another node.
    expect(why).to_contain_text("missing-native-contract Dependency has no ordinary native declarations (status_ready)")
    assert_no_runtime_errors(errors)


def test_link_comparison_says_why_not_complete(named_site, page: Page):
    """A link's comparison starts its explanation at the review it is missing."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-compare=realization_sort_perm%2FrocqStatement")
    panel = page.locator(".bp_realization_popup_compare").filter(visible=True)
    start = panel.locator(".bp_explain .bp_explain_first")
    expect(start).to_contain_text("Mathematical correspondence review by BobMock")
    expect(start).to_contain_text("no-current-review No current approval selected")
    # The page does not link to itself.
    expect(start.locator(".bp_explain_where a")).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_link_page_shows_its_reviews(named_site, page: Page):
    """A link's page says who reviewed what, which review counts, and why it does not."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-compare=realization_sort_perm%2FproseStatement")
    panel = page.locator(".bp_realization_popup_compare").filter(visible=True)
    start = panel.locator(".bp_explain .bp_explain_first")
    expect(start).to_contain_text("stale-content The selected review was recorded for other content.")
    review = start.locator(".bp_evidence_review")
    expect(review).to_have_count(1)
    expect(review).to_contain_text("AliceMock approves · selected, recorded for other content")
    expect(review.locator(".bp_evidence_note")).to_have_text("MOCK judgment; not a human review")
    # What "Why not complete?" explains is not listed again as the contract.
    expect(panel.locator(".bp_contract")).to_have_count(0)
    assert_no_runtime_errors(errors)


def test_lean_proof_lists_the_axioms_it_relies_on(named_site, page: Page):
    """A checked Lean proof's requirements say which axioms it relies on."""
    errors = record_runtime_errors(page)
    page.goto(f"{named_site('visual_inspection')}/Realizations/#bp-realization=realization_sort_perm%2Flean.proof")
    panel = page.locator(".bp_realization_popup_realization").filter(visible=True)
    requirements = panel.locator(".bp_realization_requirement")
    expect(requirements).to_have_count(2)
    expect(requirements.locator(".bp_evidence_axioms")).to_have_text(["Relies on no axioms"] * 2)
    assert_no_runtime_errors(errors)
