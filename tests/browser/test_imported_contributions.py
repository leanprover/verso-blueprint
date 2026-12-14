import json
import urllib.request
from urllib.parse import urljoin

from playwright.sync_api import Page, expect

from support import (
    assert_no_runtime_errors,
    blueprint_render_api_script,
    open_source_popup,
    record_runtime_errors,
    wait_for_blueprint_render_api,
)


def manifest_entries(server):
    with urllib.request.urlopen(f"{server}/-verso-data/blueprint-manifest.json") as response:
        manifest = json.load(response)
    return manifest, {entry["key"]: entry for entry in manifest["previews"]}


def assert_rendered_previews(page, keys, expected_text):
    rendered = page.evaluate(
        """async (keys) => {
          const { blueprintPageRuntime } = await import("/-verso-data/blueprint-page-runtime.mjs");
          const { resolveBlueprintPreview, renderHtmlInto } = await import(
            "/-verso-data/Commands/preview-runtime-render.mjs"
          );
          const results = [];
          for (const key of keys) {
            const host = document.createElement("div");
            document.body.appendChild(host);
            const result = await resolveBlueprintPreview(key, blueprintPageRuntime.dataApi);
            renderHtmlInto(host, result.html, blueprintPageRuntime);
            results.push({ ok: result.ok, text: host.textContent });
          }
          return results;
        }""",
        keys,
    )
    assert all(result["ok"] for result in rendered)
    text = "\n".join(result["text"] for result in rendered)
    assert all(expected in text for expected in expected_text)


def test_late_attachments_reach_generated_previews(named_site, page: Page):
    server = named_site("imported-late-attachments")
    errors = record_runtime_errors(page)
    manifest, entries = manifest_entries(server)
    label = "key_theorem"
    statement = entries[f"{label}--statement"]
    page.goto(f"{server}/")
    proof = entries["key_theorem--proof"]
    assert [ref["label"] for ref in proof["proofUses"]] == ["proof_dep", "statement_dep"]
    assert proof["proofUses"] == statement["proofUses"]
    assert "late" in statement["tags"]
    assert proof["effort"] == "small"
    graph_node = next(
        node for graph in manifest["graphs"] for node in graph["nodes"]
        if node["label"] == "key_theorem"
    )
    assert graph_node["proofUses"] == proof["proofUses"]
    keys = [statement["key"], proof["key"]]
    expected_text = ["A statement declared in this module", "A proof declared in a different module"]
    assert_rendered_previews(page, keys, expected_text)
    assert_no_runtime_errors(errors)


def test_literate_attachments_reach_generated_previews(named_site, page: Page):
    server = named_site("imported-literate-attachments")
    errors = record_runtime_errors(page)
    manifest, entries = manifest_entries(server)
    label = "key_theorem"
    statement = entries[f"{label}--statement"]
    page.goto(f"{server}/")
    keys = statement["leanCodePreviewKeys"]
    assert len(keys) == len(set(keys)) == 2
    assert all(entries[key]["title"] == "Lean code for key_theorem" for key in keys)
    paths = {entries[key]["sourceLocation"]["location"]["path"] for key in keys}
    assert any("InlineAttachment.lean" in path for path in paths)
    assert any("LiterateSecond.lean" in path for path in paths)
    expected_text = ["inlineAttached", "inlineSecond"]
    assert_rendered_previews(page, keys, expected_text)
    assert_no_runtime_errors(errors)


def test_filled_facets_reach_generated_previews(named_site, page: Page):
    server = named_site("imported-filled-facets")
    errors = record_runtime_errors(page)
    manifest, entries = manifest_entries(server)
    label = "filled_facet"
    statement = entries[f"{label}--statement"]
    page.goto(f"{server}/")
    page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
    references = page.locator('.bp_inline_preview_ref[data-bp-preview-key="filled_facet--statement"]')
    expect(references).to_have_count(2)
    expect(references.nth(1)).to_have_text("the completed result")
    references.first.hover()
    panel = page.locator("#bp-inline-preview-panel")
    expect(panel).to_be_visible()
    expect(panel).to_contain_text("A completed statement from page one.")
    proof = entries["filled_facet--proof"]
    keys = [statement["key"], proof["key"]]
    expected_text = [
        "A completed statement from page one.",
        "A completed proof from page two.",
    ]
    for entry, source_page, source_module, source_document, source_title in [
        (statement, "1", "FacetStatement.lean", "facet-paper", "Facet source"),
        (proof, "2", "FacetProof.lean", "facet-proof-paper", "Proof source"),
    ]:
        assert [span["page"] for source in entry["sources"] for span in source["spans"]] == [source_page]
        assert [source["document"] for source in entry["sources"]] == [source_document]
        assert source_module in entry["sourceLocation"]["location"]["path"]
        assert len(entry["leanCodePreviewKeys"]) == (2 if entry["facet"] == "statement" else 1)
        code = entries[entry["leanCodePreviewKeys"][0]]
        assert {source["document"] for source in code["sources"]} == {"facet-paper", "facet-proof-paper"}
        # The pointer stays where the previous page's popup was hovered; move it
        # off, or a hover preview opened there can cover this page's chip.
        page.mouse.move(0, 0)
        page.goto(urljoin(f"{server}/", entry["href"]))
        if entry["facet"] == "proof":
            expect(page.get_by_text("Lean declarations attached to this proof", exact=True)).to_be_visible()
        source_slot = page.locator(":target .bp_extra_slot_source")
        source_preview = open_source_popup(page, source_slot.locator(".bp_source_ref_chip"))
        expect(source_preview).to_be_visible()
        # The header names the document by its registered title, and its id stays in
        # the tooltip.
        expect(source_preview.locator(".bp_preview_panel_title")).to_have_text(source_title)
        expect(source_preview.locator(".bp_source_ref_panel_document")).to_have_count(0)
        expect(source_preview.locator(".bp_source_ref_panel_item")).to_have_attribute(
            "title", f"Source document {source_document}"
        )
        expect(source_preview).to_contain_text(f"page {source_page}")
    graph_node = next(
        node for graph in manifest["graphs"] for node in graph["nodes"]
        if node["label"] == label
    )
    assert graph_node["href"] == statement["href"]
    page.goto(urljoin(f"{server}/", statement["href"]))
    expect(page.locator(":target")).to_contain_text(expected_text[0])

    assert_rendered_previews(page, keys, expected_text)
    assert_no_runtime_errors(errors)


def test_closing_every_popup_keeps_source_popups_working(named_site, page: Page):
    """Closing every popup at once, as Slides do on each slide change, leaves source
    popups able to open again."""
    server = named_site("imported-filled-facets")
    errors = record_runtime_errors(page)
    _manifest, entries = manifest_entries(server)
    page.goto(urljoin(f"{server}/", entries["filled_facet--statement"]["href"]))
    wait_for_blueprint_render_api(page)
    page.evaluate(blueprint_render_api_script("api.hidePreviewSurfaces(document); return true;"))
    source_slot = page.locator(":target .bp_extra_slot_source")
    source_popup = open_source_popup(page, source_slot.locator(".bp_source_ref_chip"))
    expect(source_popup.locator(".bp_source_ref_panel_list")).to_be_visible()
    assert_no_runtime_errors(errors)


def test_repeated_external_panels_have_distinct_targets(named_site, page: Page):
    server = named_site("imported-filled-facets")
    _, entries = manifest_entries(server)
    statement = entries["filled_facet--statement"]
    page.goto(urljoin(f"{server}/", statement["href"]))
    duplicate_ids = page.evaluate("""() => {
      const ids = [...document.querySelectorAll('[id]')].map(node => node.id);
      return ids.filter((id, index) => ids.indexOf(id) !== index);
    }""")
    assert duplicate_ids == []
    expect(page.locator(".bp_external_decl_list > li[id]")).to_have_count(2)
    selected = page.locator(":target")
    selected_id = selected.get_attribute("id")
    expect(selected).to_contain_text("A completed statement from page one.")
    page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
    selected.locator(".bp_extra_slot_code .bp_code_summary_preview_wrap_active").hover()
    summary_panel = page.locator(".bp_code_summary_preview_panel:not([hidden])").first
    expect(summary_panel).to_be_visible()
    link = summary_panel.locator("a").filter(has_text="facetExternal").first
    href = link.get_attribute("href")
    assert href
    page.goto(urljoin(f"{server}/", href))
    expect(page.locator(":target")).to_contain_text("facetExternal")
    # The declaration row belongs to the completed statement's companion panel.
    owner_id = page.locator(":target").evaluate(
        'row => row.closest(".bp_code_panel_wrapper").previousElementSibling.id'
    )
    assert owner_id == selected_id
