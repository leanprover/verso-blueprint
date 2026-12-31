import json
import re

from playwright.sync_api import expect, Page

from support import assert_no_runtime_errors, open_relation_popup, record_runtime_errors


class TestBlueprintGroupPreview:
    def test_manifest_uses_shared_group_catalog(self, server: str, page: Page):
        page.goto(f"{server}/Group-Previews/")

        result = page.evaluate(
            """
            async () => {
              const {previews, groups} = await (await fetch("../-verso-data/blueprint-manifest.json")).json();
              const entry = previews.find(row => row.key === "group_target--statement");
              const group = groups.find(row => row.label === entry.parent);
              return {
                parent: entry.parent,
                hasEmbeddedGroup: Object.prototype.hasOwnProperty.call(entry, "group"),
                groupCount: groups.length,
                matchingGroupCount: groups.filter(
                  (candidate) => candidate.label === entry.parent
                ).length,
                groupLabel: group && group.label,
                groupTitle: group && group.title,
                hasEmbeddedMembers: group && Object.hasOwn(group, "entries")
              };
            }
            """
        )

        assert result["parent"] == "preview_group"
        assert result["hasEmbeddedGroup"] is False
        assert result["groupCount"] >= 1
        assert result["matchingGroupCount"] == 1
        assert result["groupLabel"] == "preview_group"
        assert result["groupTitle"] == "Preview group title."
        assert result["hasEmbeddedMembers"] is False

    def test_group_chip_opens_panel_and_updates_preview(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Group-Previews/")

        wrapper = page.locator('.bp_wrapper[title="group_target"]').first
        group_slot = wrapper.locator(".bp_extra_slot_group")
        chip = group_slot.locator(".bp_relation_chip").first

        expect(group_slot).to_have_count(1)
        expect(chip).to_have_text("Preview group title.")
        expect(chip).to_have_attribute("title", "Other entries in group Preview group title.")
        # A long title is cut short on the chip rather than widening the header.
        assert chip.evaluate("el => el.getBoundingClientRect().width") <= chip.evaluate(
            "el => parseFloat(getComputedStyle(el).maxWidth)"
        )

        panel = open_relation_popup(page, chip)
        expect(panel).to_be_visible()
        expect(chip).to_have_attribute("aria-expanded", "true")
        # One header line names the group and counts its blocks; its label is the tooltip.
        header = panel.locator(":scope > .bp_preview_panel_header")
        expect(header.locator(".bp_preview_panel_eyebrow")).to_have_text("Group · Preview group title. · 3 blocks")
        expect(header.locator(".bp_preview_panel_title")).to_have_text("")
        expect(header.locator(".bp_preview_panel_heading")).to_have_attribute("title", re.compile(r"\S"))

        # The block itself is listed, marked, and not previewed.
        items = panel.locator(".bp_relation_item")
        expect(items).to_have_count(3)
        current = panel.locator(".bp_relation_item_current")
        expect(current).to_have_count(1)
        expect(current).to_contain_text("this block")
        active = panel.locator(".bp_relation_item.bp_relation_item_active")
        expect(active).to_have_count(1)
        expect(active.get_by_role("img", name="no Lean code yet", exact=True)).to_be_visible()
        expect(active.get_by_role("link")).to_have_accessible_name(re.compile("no Lean code yet"))
        expect(panel.locator(".bp_relation_preview_body")).to_contain_text("First peer in the same group.")
        panel.locator(".bp_relation_item:not(.bp_relation_item_current)").nth(1).hover()

        expect(panel.locator(".bp_relation_preview_body")).to_contain_text("Second peer in the same group.")

        page.keyboard.press("Escape")
        expect(panel).to_have_count(0)
        expect(chip).to_have_attribute("aria-expanded", "false")
        assert_no_runtime_errors(errors)

    def test_blocks_without_parent_do_not_render_group_chip(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Group-Previews/")

        wrapper = page.locator('.bp_wrapper[title="ungrouped_theorem"]').first

        expect(wrapper.locator(".bp_extra_slot_group")).to_have_count(0)
        assert_no_runtime_errors(errors)

    def test_group_page_local_table_shared_across_chips_and_repeated_opens(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Group-Previews/")

        # Exactly one page-local table script exists for preview_group across all three chips.
        shared_tables = page.locator(
            'script.bp-relation-table[data-bp-relation-table="preview_group"]'
        )
        expect(shared_tables).to_have_count(1)

        target_wrap = page.locator(
            '.bp_wrapper[title="group_target"] .bp_extra_slot_group .bp_relation_wrap'
        ).first
        peer1_wrap = page.locator(
            '.bp_wrapper[title="group_peer_one"] .bp_extra_slot_group .bp_relation_wrap'
        ).first
        peer2_wrap = page.locator(
            '.bp_wrapper[title="group_peer_two"] .bp_extra_slot_group .bp_relation_wrap'
        ).first

        expect(target_wrap).to_have_attribute("data-bp-relation-table", "preview_group")
        expect(target_wrap).to_have_attribute("data-bp-relation-current-index", "0")
        expect(target_wrap.locator(":scope > script.bp-relation-table")).to_have_count(1)

        expect(peer1_wrap).to_have_attribute("data-bp-relation-table", "preview_group")
        expect(peer1_wrap).to_have_attribute("data-bp-relation-current-index", "1")
        expect(peer1_wrap.locator(":scope > script.bp-relation-table")).to_have_count(0)

        expect(peer2_wrap).to_have_attribute("data-bp-relation-table", "preview_group")
        expect(peer2_wrap).to_have_attribute("data-bp-relation-current-index", "2")
        expect(peer2_wrap.locator(":scope > script.bp-relation-table")).to_have_count(0)

        # Direct uses / used-by panels remain independent inline scripts.
        used_by_wrap = page.locator(
            '.bp_wrapper[title="group_target"] .bp_extra_slot_used_by .bp_relation_wrap'
        ).first
        expect(used_by_wrap.locator(":scope > script.bp-relation-entries")).to_have_count(1)

        # Open group_target (index 0): target is current (span, not link), peer_one is active.
        panel0 = open_relation_popup(page, target_wrap.locator(".bp_relation_chip").first)
        expect(shared_tables).to_have_count(1)
        expect(panel0.locator(".bp_relation_item")).to_have_count(3)
        expect(panel0.locator(".bp_relation_item").nth(0)).to_have_class(
            re.compile(r"bp_relation_item_current")
        )
        expect(panel0.locator(".bp_relation_item").nth(0).locator("a.bp_relation_target")).to_have_count(0)
        expect(panel0.locator(".bp_relation_item").nth(1)).to_have_class(
            re.compile(r"bp_relation_item_active")
        )
        expect(panel0.locator(".bp_relation_item").nth(1).locator("a.bp_relation_target")).to_have_attribute(
            "href", re.compile(r"#")
        )
        expect(panel0.locator(".bp_relation_preview_body")).to_contain_text(
            "First peer in the same group."
        )
        page.keyboard.press("Escape")
        expect(panel0).to_have_count(0)

        # Open group_peer_one (index 1, no child <script>): peer_one is current, group_target is active.
        panel1 = open_relation_popup(page, peer1_wrap.locator(".bp_relation_chip").first)
        expect(shared_tables).to_have_count(1)
        expect(panel1.locator(".bp_relation_item")).to_have_count(3)
        expect(panel1.locator(".bp_relation_item").nth(1)).to_have_class(
            re.compile(r"bp_relation_item_current")
        )
        expect(panel1.locator(".bp_relation_item").nth(1).locator("a.bp_relation_target")).to_have_count(0)
        expect(panel1.locator(".bp_relation_item").nth(0)).to_have_class(
            re.compile(r"bp_relation_item_active")
        )
        expect(panel1.locator(".bp_relation_item").nth(0).locator("a.bp_relation_target")).to_have_attribute(
            "href", re.compile(r"#")
        )
        expect(panel1.locator(".bp_relation_preview_body")).to_contain_text(
            "Target statement in a declared group."
        )
        # Hovering group_peer_two switches the preview using the shared table's row metadata.
        panel1.locator(".bp_relation_item").nth(2).hover()
        expect(panel1.locator(".bp_relation_preview_body")).to_contain_text(
            "Second peer in the same group."
        )
        page.keyboard.press("Escape")
        expect(panel1).to_have_count(0)

        # Open group_peer_two (index 2): peer_two is current, group_target is active.
        panel2 = open_relation_popup(page, peer2_wrap.locator(".bp_relation_chip").first)
        expect(panel2.locator(".bp_relation_item").nth(2)).to_have_class(
            re.compile(r"bp_relation_item_current")
        )
        expect(panel2.locator(".bp_relation_item").nth(0)).to_have_class(
            re.compile(r"bp_relation_item_active")
        )
        expect(panel2.locator(".bp_relation_preview_body")).to_contain_text(
            "Target statement in a declared group."
        )
        page.keyboard.press("Escape")
        expect(panel2).to_have_count(0)

        # Repeated open of group_target still finds the shared table and restores its own state.
        panel0_again = open_relation_popup(page, target_wrap.locator(".bp_relation_chip").first)
        expect(shared_tables).to_have_count(1)
        expect(panel0_again.locator(".bp_relation_item").nth(0)).to_have_class(
            re.compile(r"bp_relation_item_current")
        )
        expect(panel0_again.locator(".bp_relation_item").nth(1)).to_have_class(
            re.compile(r"bp_relation_item_active")
        )
        expect(panel0_again.locator(".bp_relation_preview_body")).to_contain_text(
            "First peer in the same group."
        )
        page.keyboard.press("Escape")
        expect(panel0_again).to_have_count(0)
        assert_no_runtime_errors(errors)

    def test_group_retries_after_invalid_table_and_uses_a_valid_copy(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Group-Previews/")
        wrap = page.locator(
            '.bp_wrapper[title="group_target"] .bp_extra_slot_group .bp_relation_wrap'
        ).first
        chip = wrap.locator(".bp_relation_chip")
        table = wrap.locator(":scope > script.bp-relation-table")
        original = table.text_content()
        assert original
        diagnostic = "Blueprint: missing or invalid group table 'preview_group'"

        # Neither a broken table nor an empty popup should survive the failed open.
        # A partial decode would move the last peer into the missing row's slot.
        broken = json.loads(original)
        del broken[1]["label"]
        invalid_tables = ("{", "[]", "[null]", json.dumps(broken))
        for payload in invalid_tables:
            table.evaluate("(node, data) => { node.textContent = data; }", payload)
            with page.expect_console_message(lambda msg: msg.text == diagnostic, timeout=5000):
                panel = open_relation_popup(page, chip)
            expect(chip).to_have_attribute("aria-expanded", "false")
            expect(panel).to_have_count(0)

        # Nested blocks may supply another copy. Recover on the original chip
        # even when its own script is still broken and comes first in the DOM.
        table.evaluate(
            """(node, data) => {
                const copy = node.cloneNode(false);
                copy.textContent = data;
                document.body.appendChild(copy);
            }""",
            original,
        )
        panel = open_relation_popup(page, chip)
        expect(panel.locator(".bp_relation_item")).to_have_count(3)
        expect(panel.locator(".bp_relation_preview_body")).to_contain_text(
            "First peer in the same group."
        )
        assert errors.count(diagnostic) == len(invalid_tables)
        assert_no_runtime_errors(errors)

    def test_group_shared_table_preserves_unavailable_preview_and_links(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Group-Previews/")

        # Clear previewKey for group_peer_two in the shared table before first open
        # to verify the browser runtime handles absent preview keys in shared tables
        # while keeping links and sibling previews working across chips.
        page.evaluate(
            """
            () => {
              const script = document.querySelector(
                'script.bp-relation-table[data-bp-relation-table="preview_group"]'
              );
              const rows = JSON.parse(script.textContent);
              rows[2].previewKey = {kind: "none"};
              script.textContent = JSON.stringify(rows);
            }
            """
        )

        peer1_chip = page.locator(
            '.bp_wrapper[title="group_peer_one"] .bp_extra_slot_group .bp_relation_chip'
        ).first
        panel1 = open_relation_popup(page, peer1_chip)
        expect(panel1.locator(".bp_relation_preview_body")).to_contain_text(
            "Target statement in a declared group."
        )
        peer2_item = panel1.locator(".bp_relation_item").nth(2)
        expect(peer2_item.locator("a.bp_relation_target")).to_have_attribute(
            "href", re.compile(r"#")
        )
        peer2_item.hover()
        expect(panel1.locator(".bp_relation_preview_body")).to_contain_text(
            "Preview unavailable"
        )
        expect(panel1.locator(".bp_relation_preview_body")).to_contain_text(
            "This block has no rendered preview."
        )
        page.keyboard.press("Escape")
        expect(panel1).to_have_count(0)
        assert_no_runtime_errors(errors)
