import json
import re
import urllib.request

from playwright.sync_api import expect, Locator, Page

from support import (
    assert_no_runtime_errors,
    blueprint_render_api_script,
    open_relation_popup,
    open_source_popup,
    record_runtime_errors,
    wait_for_blueprint_render_api,
)
from tests.preview_runtime_api import runtime_api_methods


def require_box(locator: Locator):
    box = locator.bounding_box()
    assert box is not None
    return box


def assert_source_location_path(result: dict, needle: str):
    source_location = result["sourceLocation"]
    assert source_location["ok"] is True
    assert needle in source_location["location"]["path"]


def assert_source_location_error(result: dict, needle: str):
    source_location = result["sourceLocation"]
    assert source_location["ok"] is False
    assert needle in source_location["error"]


def text_baseline(locator: Locator) -> float:
    """Return the y of an element's first text baseline, which holds in any font."""
    return locator.evaluate(
        """element => {
          const text = document.createTreeWalker(element, NodeFilter.SHOW_TEXT).nextNode();
          const line = document.createElement("span");
          const probe = document.createElement("span");
          probe.style.cssText = "display: inline-block; width: 0; height: 0;";
          text.replaceWith(line);
          line.append(text, probe);
          const baseline = probe.getBoundingClientRect().bottom;
          line.replaceWith(text);
          return baseline;
        }"""
    )


class TestPreviewRuntimeRegressions:
    def test_html_cache_rejects_blank_bodies(self, server: str, page: Page):
        page.goto(server)
        result = page.evaluate(r"""async () => {
          const {decodeBlueprintHtmlCache} = await import(
            '/-verso-data/Commands/preview-runtime-data.mjs');
          const whitespace = [9, 10, 11, 12, 13, 32, 160, 5760,
            8192, 8193, 8194, 8195, 8196, 8197, 8198, 8199, 8200, 8201, 8202,
            8232, 8233, 8239, 8287, 12288, 65279];
          const decode = html => {
            try {
              decodeBlueprintHtmlCache({entries: [{key: 'target', html}]});
              return 'accepted';
            } catch (error) { return error.message; }
          };
          return {
            blank: ['', ' \t\r\n', ...whitespace.map(c => String.fromCodePoint(c))].map(decode),
            nonblank: ['<span></span>', ' body ', String.fromCodePoint(0x200B)].map(decode)
          };
        }""")
        assert all(message == "Blueprint HTML cache entry 0 has empty html"
                   for message in result["blank"])
        assert result["nonblank"] == ["accepted"] * 3

    def test_prepared_resources_preserve_relations_without_preview_bodies(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        cache_requests = []
        page.on("request", lambda request: cache_requests.append(request.url)
                if request.url.endswith("/blueprint-html-cache.json") else None)
        page.goto(f"{server}/Preview-Relationships/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
        blank_key = "prepared_resource_blank--statement"
        expect(page.locator(f'.bp_inline_preview_ref[data-bp-preview-key="{blank_key}"]')).to_have_count(0)
        blank_link = page.get_by_role("link", name="blank reference", exact=True)
        expect(blank_link).to_have_attribute("href", re.compile("prepared_resource_blank"))
        expect(blank_link.locator("xpath=ancestor::*[contains(@class, 'bp_inline_preview_ref')]")).to_have_count(0)

        single_chip = page.locator(
            '.bp_wrapper[title="prepared_resource_single"] .bp_extra_slot_uses .bp_relation_chip'
        ).first
        single = open_relation_popup(page, single_chip)
        # A one-row popup shows only the preview; the row keeps its link, and the
        # preview heading shows the row's status mark and badges.
        missing = single.locator('.bp_relation_item[data-bp-preview-header-label="prepared_resource_blank"]')
        expect(missing).to_have_count(1)
        expect(missing.locator("a.bp_relation_target")).to_have_attribute("href", blank_link.get_attribute("href"))
        heading = single.locator(".bp_relation_preview_heading")
        expect(heading.locator(".bp_relation_badge_intent_technical")).to_be_visible()
        status = heading.locator(".bp_relation_preview_status .bp_relation_status")
        expect(status).to_have_count(1)
        # The mark itself shows, not only its wrapper.
        expect(status).to_be_visible()
        expect(status).to_have_text(re.compile(r"\S"))
        # Hovering the mark says what it means.
        expect(status).to_have_attribute("title", re.compile(r"\w"))
        expect(single.locator(".bp_relation_preview_body")).to_contain_text("has no rendered preview")
        assert cache_requests == []
        page.keyboard.press("Escape")

        # From the keyboard, a one-row popup, whose list is hidden, takes focus to a
        # control it shows; Escape returns focus to the chip.
        single_chip.focus()
        page.keyboard.press("Enter")
        expect(single).to_be_visible()
        assert single.evaluate("(panel) => panel.contains(document.activeElement)")
        assert single.evaluate("() => document.activeElement.getClientRects().length > 0")
        page.keyboard.press("Escape")
        expect(single_chip).to_be_focused()

        # Missing resources remain selectable in multi-row panels, alongside
        # available resources that load normally when selected.
        multiple_chip = page.locator(
            '.bp_wrapper[title="prepared_resource_multiple"] .bp_extra_slot_uses .bp_relation_chip'
        ).first
        multiple = open_relation_popup(page, multiple_chip)
        missing = multiple.locator('.bp_relation_item[data-bp-preview-header-label="prepared_resource_blank"]')
        expect(missing).to_be_visible()
        available = multiple.locator('.bp_relation_item[data-bp-preview-header-label="prepared_resource_target"]')
        available.hover()
        body = multiple.locator(".bp_relation_preview_body").first
        expect(body).to_contain_text("Available prepared resource body.")
        cached_link = body.get_by_role("link", name="cached blank reference", exact=True)
        expect(cached_link).to_have_attribute("href", blank_link.get_attribute("href"))
        expect(cached_link.locator("xpath=ancestor::*[contains(@class, 'bp_inline_preview_ref')]")).to_have_count(0)
        expect(body.locator('.bp_inline_preview_ref[data-bp-preview-key="prepared_resource_single--statement"]')).not_to_have_count(0)
        assert len(cache_requests) == 1
        assert_no_runtime_errors(errors)

    def test_code_only_attribute_references_discover_preview(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Code-Panels/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        paragraph = page.locator("p").filter(has_text="An automatic title follows:").filter(
            has=page.locator(".bp_inline_preview_ref")
        ).first
        triggers = paragraph.locator(".bp_inline_preview_ref")
        expect(triggers).to_have_count(2)  # Authored uses and bpref, not header chips.
        key = "panel_docstring_target--statement"
        declarations = ["docstringReferenceTarget", "additionalCodeOnlyWitness"]
        for declaration in declarations:
            # The full graft must not repeat declarations in its body and code panel.
            expect(page.locator(
                f'.bp_external_decl_item:has([data-decl="PreviewRuntimeShowcase.CodePanelDecls.{declaration}"])'
            )).to_have_count(1)
        for index in range(2):
            trigger = triggers.nth(index)
            expect(trigger).to_have_attribute("data-bp-preview-key", key)
            trigger.hover()
            panel = page.locator("#bp-inline-preview-panel")
            expect(panel).to_be_visible()
            for declaration in declarations:
                expect(panel.locator(".bp_preview_panel_body")).to_contain_text(declaration)
                expect(panel.locator(
                    f'.bp_external_decl_item:has([data-decl="PreviewRuntimeShowcase.CodePanelDecls.{declaration}"])'
                )).to_have_count(1)
            page.mouse.move(0, 0)
            expect(panel).to_be_hidden(timeout=1000)
        assert_no_runtime_errors(errors)

    def test_attribute_summary_destinations_exist_once(self, server: str, page: Page):
        page.goto(f"{server}/Blueprint-Summary/")
        links = page.locator("a[href*='--informal-external-decl-']").evaluate_all(
            """anchors => [...new Set(anchors
                .filter(a => /docstringReference(Source|Target)/.test(a.textContent))
                .map(a => a.href))]"""
        )
        assert len(links) == 2, "Both placed attribute declarations need code destinations"
        for href in links:
            page.goto(href)
            result = page.evaluate(
                """() => {
                    const id = decodeURIComponent(location.hash.slice(1));
                    const matches = [...document.querySelectorAll('[id]')]
                        .filter(el => el.id === id);
                    const row = matches[0];
                    return {
                        count: matches.length,
                        isCodeRow: !!row?.matches('.bp_external_decl_item'),
                        compact: row?.closest('[data-bp-blueprint-node]')
                            ?.getAttribute('data-bp-compact'),
                    };
                }"""
            )
            assert result == {"count": 1, "isCodeRow": True, "compact": "false"}, href

    def test_public_xref_excludes_internal_blueprint_indexes(self, server: str):
        with urllib.request.urlopen(f"{server}/xref.json") as response:
            data = json.load(response)

        def has_domain(name: str) -> bool:
            return name in data or ("\u00ab" + name + "\u00bb") in data

        assert has_domain("Verso.Genre.Manual.section")
        assert has_domain("Informal.Block.informal")
        assert has_domain("Informal.Block.group")

        excluded = [
            "Informal.Block.informalCode",
            "Informal.Block.informalPreview",
            "Informal.Block.externalRenderedDecl",
            "Informal.Inline.bpCite.usages",
            "Informal.LeanCodePreview",
            "Informal.inlinePreview.store",
        ]
        assert not any(has_domain(name) for name in excluded)

        with urllib.request.urlopen(f"{server}/find/index.html") as response:
            find_html = response.read().decode("utf-8")
        for name in excluded:
            assert name not in find_html

    def test_highlighted_startup_js_guards_tactic_state_and_avoids_inner_text(self, server: str):
        with urllib.request.urlopen(f"{server}/Blueprint-Summary/") as response:
            html = response.read().decode("utf-8")

        assert "const str = d.innerText;" not in html
        assert "if (toggle && toggle.checked)" in html
        assert 'tgt.querySelector(":scope > .tactic-state")?.cloneNode(true)' in html
        assert "if (state instanceof HTMLElement)" in html

    def test_external_declaration_docstrings_render_markdown(self, server: str, page: Page):
        page.goto(f"{server}/Code-Panels/")

        doc_def = page.locator(
            '[data-decl="PreviewRuntimeShowcase.CodePanelDecls.previewDocstringedDefinition"]'
        ).first
        expect(doc_def).to_have_count(1)
        expect(doc_def).to_have_attribute("data-kind", "def")
        expect(doc_def.locator(".bp_external_decl_header_status").first).to_have_attribute("title", re.compile(r"^complete: "))
        # The signature mutes the declaration's namespace; its own name stays plain.
        name_token = doc_def.locator(".wide-only .bp_external_decl_signature .const.token").first
        expect(name_token.locator(".bp_decl_namespace")).to_have_text("PreviewRuntimeShowcase.CodePanelDecls.")
        expect(name_token).to_have_text("PreviewRuntimeShowcase.CodePanelDecls.previewDocstringedDefinition")
        # The first line is the signature; nothing above it restates the kind.
        expect(doc_def.locator(".bp_external_decl_kicker")).to_have_count(0)
        doc_def_line = doc_def.locator(".bp_external_decl_line").first
        expect(doc_def_line.locator(".wide-only .keyword.token").first).to_have_text("def")
        expect(doc_def_line.locator(".bp_external_decl_end .bp_code_origin")).to_have_text("source")
        expect(doc_def.locator(".bp_external_decl_body > div.docstring").first).to_contain_text(
            "The first documented preview definition"
        )

        unsafe_def = page.locator(
            '[data-decl="PreviewRuntimeShowcase.CodePanelDecls.previewExternalUnsafeDefinition"]'
        ).first
        expect(unsafe_def).to_have_attribute("data-kind", "def")
        expect(unsafe_def.locator(".wide-only .keyword.token").first).to_have_text("unsafe def")

        doc_fun = page.locator(
            '[data-decl="PreviewRuntimeShowcase.CodePanelDecls.previewDocstringedFunction"]'
        ).first
        expect(doc_fun).to_have_count(1)
        fun_doc = doc_fun.locator(".bp_external_decl_body > div.docstring").first
        expect(fun_doc).to_contain_text("Adds a small preview offset")
        expect(fun_doc.locator("code").first).to_contain_text("n")

        verso_def = page.locator(
            '[data-decl="PreviewRuntimeShowcase.CodePanelDecls.previewVersoDocstringedDefinition"]'
        ).first
        expect(verso_def).to_have_count(1)
        verso_doc = verso_def.locator(".bp_external_decl_body > div.docstring").first
        expect(verso_doc.locator("strong")).to_contain_text("structural external-panel docstring")
        expect(verso_doc.locator("li")).to_have_count(2)
        verso_math = verso_doc.locator("code.bp_math.inline").first
        expect(verso_math).to_contain_text("6 + 1 = 7")
        expect(verso_math).to_have_attribute("data-bp-math-rendered", "1")
        expect(verso_math.locator(".katex")).to_have_count(1)
        verso_display_math = verso_doc.locator("code.bp_math.display").first
        expect(verso_display_math).to_contain_text("6 + 2 = 8")
        expect(verso_display_math).to_have_attribute("data-bp-math-rendered", "1")
        expect(verso_display_math.locator(".katex-display")).to_have_count(1)
        expect(verso_def.locator(".bp_external_decl_body > pre.docstring")).to_have_count(0)

        verso_structure = page.locator(
            '[data-decl="PreviewRuntimeShowcase.CodePanelDecls.PreviewVersoDocstringedStructure"]'
        ).first
        expect(verso_structure).to_have_count(1)
        expect(verso_structure.locator(".bp_external_decl_body > div.docstring strong")).to_contain_text(
            "structural container docstring"
        )
        field_doc = verso_structure.locator(".subdocs div.docstring").first
        expect(field_doc.locator("strong")).to_contain_text("structural field docstring")
        field_math = field_doc.locator("code.bp_math.inline").first
        expect(field_math).to_contain_text("8 + 1 = 9")
        expect(field_math).to_have_attribute("data-bp-math-rendered", "1")

        decl = page.locator(
            '[data-decl="PreviewRuntimeShowcase.CodePanelDecls.PreviewFreyPackage.ofCounterexample"]'
        ).first
        expect(decl).to_have_count(1)

        doc = decl.locator(".bp_external_decl_body > div.docstring").first
        expect(doc).to_be_visible()
        expect(doc).to_contain_text("Given a counterexample")
        expect(doc.locator("code").first).to_contain_text("a^p + b^p = c^p")
        expect(decl.locator(".bp_external_decl_body > pre.docstring")).to_have_count(0)

        stage = page.locator('[data-decl="PreviewRuntimeShowcase.CodePanelDecls.PreviewStage"]').first
        expect(stage).to_have_attribute("data-kind", "inductive")
        expect(stage.locator(".bp_external_decl_header_status").first).to_have_attribute("title", re.compile(r"^complete: "))
        expect(stage.locator(".wide-only .keyword.token").first).to_have_text("inductive")
        expect(stage.locator(".bp_external_decl_body").first).to_contain_text("Constructors")
        expect(stage.locator(".bp_external_decl_body").first).to_contain_text("The initial stage")
        # Constructors are named relative to their type, on one line each.
        expect(stage.locator(".constructor .name-and-type").first).to_contain_text("initial : PreviewStage")
        expect(stage.locator(".constructor .name-and-type").first).not_to_contain_text("PreviewStage.initial")
        expect(stage.locator(".bp_code_origin").first).to_have_attribute(
            "href",
            re.compile(
                r"https://github\.com/[^/]+/[^/]+/blob/[0-9a-f]{40}/tests/test_blueprints/preview_runtime_showcase/PreviewRuntimeShowcase/Chapters/CodePanels\.lean#L\d+-L\d+$"
            ),
        )

        cls = page.locator('[data-decl="PreviewRuntimeShowcase.CodePanelDecls.PreviewFold"]').first
        expect(cls).to_have_attribute("data-kind", "class")
        expect(cls.locator(".bp_external_decl_header_status").first).to_have_attribute("title", re.compile(r"^complete: "))
        expect(cls.locator(".wide-only .keyword.token").first).to_have_text("class")

        # An open panel lists its declarations, so its header gives their count instead.
        multi = page.locator("details.bp_code_panel", has=doc_def).first
        multi.evaluate("d => { d.open = true; }")
        rows = multi.locator(".bp_external_decl_item").count()
        assert rows > 1
        expect(multi.locator("summary .bp_code_panel_count")).to_have_text(f"{rows} declarations")
        expect(multi.locator("summary .bp_code_panel_decls")).to_be_hidden()
        multi.evaluate("d => { d.open = false; }")
        expect(multi.locator("summary .bp_code_panel_decls")).to_be_visible()
        expect(multi.locator("summary .bp_code_panel_count")).to_be_hidden()
        expect(cls.locator(".bp_external_decl_body").first).to_contain_text("Methods")
        expect(cls.locator(".bp_external_decl_body").first).to_contain_text("The neutral preview value")

    def test_issue_130_showcase_labels_external_decl_subsections_without_h1(
        self, server: str, page: Page
    ):
        page.goto(f"{server}/External-Declaration-Heading-Repro/Nested-External-Declaration-Panels/")

        expect(
            page.get_by_role("heading", name=re.compile("Nested External Declaration Panels"))
        ).to_be_visible()
        expect(page.locator(".bp_external_decl_body h1")).to_have_count(0)

        section_labels = page.locator(".bp_external_decl_section_label")
        expect(page.locator("p.bp_external_decl_section_label")).to_have_count(section_labels.count())
        labels = {label.strip() for label in section_labels.all_text_contents()}
        assert {"Fields", "Methods", "Constructors", "Extends"} <= labels

        groups = page.locator(".bp_external_decl_section[role='group'][aria-labelledby]")
        expect(groups).to_have_count(section_labels.count())

    def test_inline_docstringed_constructs_showcase(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Code-Panels/")

        body = page.locator("body")
        expect(body).to_contain_text("PanelInlineDocstringedStructure")
        expect(body).to_contain_text("Inline package docstring used to compare literate Lean")
        expect(body).to_contain_text("dependent-looking field")
        expect(body).to_contain_text("PanelInlineDocstringedStage")
        expect(body).to_contain_text("Inline workflow stage docstring used to compare")
        expect(body).to_contain_text("A follow-up inline stage carrying a counter.")
        expect(body).to_contain_text("PanelInlineMixedConfig")
        expect(body).to_contain_text("PanelInlineMixedState")
        expect(body).to_contain_text("PanelInlineMixedFold")
        expect(body).to_contain_text("Inline mixed fold class docstring.")

        structure_name = page.locator("#PanelInlineDocstringedStructure").first
        expect(structure_name).to_have_count(1)
        page.wait_for_function(
            """() => !!document.querySelector("#PanelInlineDocstringedStructure")?._tippy"""
        )
        assert page.evaluate("(el) => !!el._tippy", structure_name.element_handle())

        inline_code = structure_name.locator("xpath=ancestor::code[1]")
        expect(inline_code.locator(".doc-comment.token").first).to_contain_text("/--")
        expect(inline_code.locator("div.docstring")).to_have_count(0)
        expect(inline_code.locator("pre.docstring")).to_have_count(0)

        structure_name.hover()
        hover = page.locator(".tippy-box").last
        expect(hover).to_contain_text("PanelInlineDocstringedStructure")
        expect(hover.locator("li").first).to_contain_text("The field")
        expect(hover.locator("code").filter(has_text="left").first).to_be_visible()
        expect(hover.locator("strong").filter(has_text="Bold text").first).to_be_visible()
        assert not any("cloneNode" in err for err in errors), "\n".join(errors)

    def test_used_by_panel_loads_html_cache_only_when_opened(self, server: str, page: Page):
        attempts = {"count": 0}

        def count_cache_fetch(route):
            attempts["count"] += 1
            route.continue_()

        page.route("**/-verso-data/blueprint-html-cache.json", count_cache_fetch)
        page.goto(f"{server}/Preview-Relationships/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
        used_by_wrap = page.locator(
            '.bp_wrapper[title="used_target"] .bp_extra_slot_used_by .bp_relation_wrap'
        ).first
        used_by_wrap.wait_for()
        page.wait_for_timeout(250)

        # This intentionally uses the low-level status API: the regression is
        # about lazy cache fetch timing, not custom rendering.
        status = page.evaluate(
            blueprint_render_api_script("return api.readHtmlCacheStatus();")
        )
        assert attempts["count"] == 0
        assert status["state"] == "idle"

        used_by_wrap.locator(".bp_relation_chip").first.click()
        page.locator(".bp_preview_panel.bp_relation_panel:not([hidden])").wait_for()
        page.evaluate(
            blueprint_render_api_script(
                """
                const deadline = Date.now() + 10000;
                while (api.readHtmlCacheStatus().state !== "ready") {
                    if (Date.now() > deadline) {
                        throw new Error(
                            "Timed out waiting for HTML cache ready: " +
                            JSON.stringify(api.readHtmlCacheStatus())
                        );
                    }
                    await new Promise((resolve) => setTimeout(resolve, 25));
                }
                """
            )
        )
        assert attempts["count"] == 1

    def test_html_cache_rejects_legacy_array_shape(self, server: str, page: Page):
        def legacy_array_cache(route):
            route.fulfill(
                status=200,
                body='[{"key":"used_source--statement","html":"<p>stale</p>"}]',
                content_type="application/json",
            )

        page.route("**/-verso-data/blueprint-html-cache.json", legacy_array_cache)
        page.goto(f"{server}/Preview-Relationships/")

        # Keep one direct cache-entry test so schema failures remain visible to
        # advanced clients that opt into explicit cache control.
        status = page.evaluate(
            blueprint_render_api_script(
                """
                await api.loadHtmlCacheEntry("used_source--statement");
                return api.readHtmlCacheStatus();
                """
            )
        )

        assert status["state"] == "error"
        assert "object with an entries array" in status["lastError"]

    def test_code_summary_preview_opens_from_keyboard_focus_for_nonlink_trigger(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Preview-Relationships/")

        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        trigger = page.locator(
            '.bp_wrapper[title="used_target"] .bp_extra_slot_code .bp_code_summary_preview_wrap_active'
        ).first
        expect(trigger).to_have_count(1)
        expect(trigger).to_have_attribute("tabindex", "0")

        trigger.focus()

        panel = page.locator(".bp_code_summary_preview_panel").first
        expect(panel).to_be_visible()
        # The popup sits on its block's heading, so its one-line header is just
        # "Lean code": no title, no label, no footer.
        expect(panel.locator(".bp_preview_panel_eyebrow")).to_have_text("Lean code")
        expect(panel.locator(".bp_preview_panel_title")).to_have_text("")
        expect(panel.locator(".bp_preview_panel_label, .bp_preview_panel_footer")).to_have_count(0)
        # The popup ends with the block's mark and what it means, complete included.
        status = panel.locator(".bp_code_summary_status")
        expect(status).to_have_count(1)
        expect(status.locator(".bp_code_status_symbol")).to_have_text("✓")
        expect(status).to_contain_text("Complete: the Lean code checks")
        # Each declaration row's mark says what it means on hover.
        expect(panel.locator(".bp_code_decl_mark").first).to_have_attribute(
            "title", re.compile(r"^complete: ")
        )
        expect(panel.locator(".bp_code_decl_item")).to_have_count(1)
        expect(panel.locator(".bp_code_decl_item").first).to_contain_text("Nat.add")

        bbox = panel.bounding_box()
        viewport = page.viewport_size
        assert bbox is not None
        assert viewport is not None
        assert bbox["x"] >= 0
        assert bbox["y"] >= 0
        assert bbox["x"] + bbox["width"] <= viewport["width"]
        assert bbox["y"] + bbox["height"] <= viewport["height"]

        assert_no_runtime_errors(errors)

    def test_code_summary_decl_link_hover_loads_canonical_lean_preview(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Code-Panels/")

        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        wrapper = page.locator(
            '.bp_wrapper[title="panel_external_short_name_definition"]'
        ).first
        trigger = wrapper.locator(
            ".bp_extra_slot_code .bp_code_summary_preview_wrap_active"
        ).first
        expect(trigger).to_have_count(1)
        trigger.hover()

        summary_panel = page.locator(".bp_code_summary_preview_panel:not([hidden])").first
        expect(summary_panel).to_be_visible()
        expect(summary_panel.locator(".bp_code_decl_item").first).to_contain_text(
            "previewExternalDefinition"
        )

        canonical_key = (
            "Informal.LeanCodePreview."
            "PreviewRuntimeShowcase.CodePanelDecls.previewExternalDefinition"
        )
        decl_link = summary_panel.locator(
            f'.bp_inline_preview_ref[data-bp-preview-key="{canonical_key}"]'
        ).first
        expect(decl_link).to_have_count(1)
        expect(decl_link.locator("code")).to_have_text("previewExternalDefinition")

        decl_link.hover()

        panel = page.locator("#bp-inline-preview-panel")
        body = panel.locator(".bp_preview_panel_body")
        expect(panel).to_be_visible()
        expect(panel.locator(".bp_preview_panel_title")).to_have_text(
            "previewExternalDefinition"
        )
        expect(body).to_contain_text(
            "PreviewRuntimeShowcase.CodePanelDecls.previewExternalDefinition"
        )
        expect(body).to_contain_text("def")

        assert_no_runtime_errors(errors)

    def test_blueprint_summary_decl_link_hover_loads_html_cache_backed_code_preview(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Blueprint-Summary/")

        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
        page.locator("details").evaluate_all("els => els.forEach(el => { el.open = true; })")

        trigger = page.locator(
            '.bp_summary_decl_list .bp_inline_preview_ref[data-bp-preview-key^="Informal.LeanCodePreview"]'
        ).first
        expect(trigger).to_have_count(1)
        trigger.scroll_into_view_if_needed()
        trigger.hover()

        panel = page.locator("#bp-inline-preview-panel")
        body = panel.locator(".bp_preview_panel_body")

        expect(panel).to_be_visible()
        expect(panel.locator(".bp_preview_panel_eyebrow")).to_have_text("Lean declaration")
        expect(panel.locator(".bp_preview_panel_title")).not_to_have_text(re.compile(r"^Lean declaration "))

        page.wait_for_function(
            """
            () => {
              const body = document.querySelector("#bp-inline-preview-panel .bp_preview_panel_body");
              if (!body) return false;
              const html = body.innerHTML || "";
              const text = body.textContent || "";
              return html.trim().length > 0 && text.trim().length > 0;
            }
            """
        )

        assert body.inner_text().strip()
        assert body.inner_html().strip()

        assert_no_runtime_errors(errors)

    def test_blueprint_summary_external_markup_entries_have_previews(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Blueprint-Summary/")
        wait_for_blueprint_render_api(page)
        page.locator(".bp_summary[data-bp-template-preview-bound='1']").wait_for()

        page.locator("details").evaluate_all("els => els.forEach(el => { el.open = true; })")

        trigger = page.locator(
            '.bp_summary_item_head '
            '.bp_summary_preview_wrap_active'
            '[data-bp-preview-key="externalMarkup:custom_client_external_markdown"]'
        ).first
        expect(trigger).to_have_count(1)
        trigger.scroll_into_view_if_needed()
        trigger.hover()

        panel = page.locator(".bp_summary_preview_panel:not([hidden])").first
        expect(panel).to_be_visible()
        expect(panel.locator(".bp_preview_panel_title")).to_have_text(
            "custom_client_external_markdown"
        )
        expect(panel.locator(".bp_preview_panel_body")).to_contain_text(
            "External Markdown source"
        )
        expect(panel.locator(".bp_preview_panel_body")).to_contain_text("only Markdown")

        assert_no_runtime_errors(errors)

    def test_blueprint_summary_preview_title_uses_manifest_display_title(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Blueprint-Summary/")
        wait_for_blueprint_render_api(page)
        page.locator(".bp_summary[data-bp-template-preview-bound='1']").wait_for()

        page.locator("details").evaluate_all("els => els.forEach(el => { el.open = true; })")

        trigger = page.locator(
            '.bp_summary_item_head '
            '.bp_summary_preview_wrap_active'
            '[data-bp-preview-key="preview_base--statement"]'
        ).first
        expect(trigger).to_have_count(1)
        trigger.scroll_into_view_if_needed()
        trigger.hover()

        panel = page.locator(".bp_summary_preview_panel:not([hidden])").first
        expect(panel).to_be_visible()
        expect(panel.locator(".bp_preview_panel_title")).to_have_text("Definition 1.1")

        assert_no_runtime_errors(errors)

    def test_mobile_block_header_extras_wrap_without_page_overflow(self, server: str, page: Page):
        page.set_viewport_size({"width": 390, "height": 844})
        page.goto(f"{server}/Core-Previews/")
        page.locator(".bp_wrapper").first.wait_for()

        metrics = page.evaluate(
            """() => {
                const viewportRight = window.innerWidth + 1;
                const headings = Array.from(document.querySelectorAll(".bp_heading"));
                const overflowing = headings.flatMap((heading) => {
                    const extras = heading.querySelector(".bp_extras");
                    if (!extras) return [];
                    const headingRect = heading.getBoundingClientRect();
                    const extrasRect = extras.getBoundingClientRect();
                    const spillsViewport =
                        extrasRect.right > viewportRight ||
                        heading.scrollWidth > heading.clientWidth + 1;
                    if (!spillsViewport) return [];
                    return [{
                        headingText: heading.textContent.trim().replace(/\\s+/g, " ").slice(0, 120),
                        headingWidth: headingRect.width,
                        headingScrollWidth: heading.scrollWidth,
                        extrasRight: extrasRect.right,
                        extrasWidth: extrasRect.width
                    }];
                });
                return {
                    documentWidth: Math.max(document.body.scrollWidth, document.documentElement.scrollWidth),
                    viewportWidth: window.innerWidth,
                    overflowing
                };
            }"""
        )

        assert metrics["overflowing"] == []

    def test_mobile_summary_decl_names_wrap_without_page_overflow(self, server: str, page: Page):
        page.set_viewport_size({"width": 390, "height": 844})
        page.goto(f"{server}/Blueprint-Summary/")
        page.locator(".bp_summary_decl_list").first.wait_for(state="attached")
        page.locator("details").evaluate_all("els => els.forEach(el => { el.open = true; })")

        metrics = page.evaluate(
            """() => {
                const viewportRight = window.innerWidth + 1;
                const overflowItem = (node) => {
                    const rect = node.getBoundingClientRect();
                    return node.scrollWidth > node.clientWidth + 1 || rect.right > viewportRight;
                };
                const declLists = Array.from(document.querySelectorAll(".bp_summary_decl_list"));
                const links = Array.from(document.querySelectorAll(".bp_summary_decl_list .bp_inline_preview_ref"));
                const overflowingLists = declLists.filter((list) => list.scrollWidth > list.clientWidth + 1);
                const overflowingItems = Array.from(
                    document.querySelectorAll(
                        ".bp_summary_item_head, .bp_summary_item_body, .bp_summary_item_actions"
                    )
                ).flatMap((node) => {
                    if (!overflowItem(node)) return [];
                    const rect = node.getBoundingClientRect();
                    return [{
                        text: node.textContent.trim().replace(/\\s+/g, " ").slice(0, 160),
                        right: rect.right,
                        width: rect.width,
                        scrollWidth: node.scrollWidth,
                        clientWidth: node.clientWidth
                    }];
                });
                const overflowingLinks = links.flatMap((link) => {
                    const rect = link.getBoundingClientRect();
                    if (rect.right <= viewportRight) return [];
                    return [{
                        text: link.textContent.trim().replace(/\\s+/g, " ").slice(0, 160),
                        right: rect.right,
                        width: rect.width
                    }];
                });
                return {
                    linkCount: links.length,
                    documentWidth: Math.max(document.body.scrollWidth, document.documentElement.scrollWidth),
                    viewportWidth: window.innerWidth,
                    overflowingLists: overflowingLists.length,
                    overflowingItems,
                    overflowingLinks
                };
            }"""
        )

        assert metrics["linkCount"] > 0
        assert metrics["overflowingLists"] == 0
        assert metrics["overflowingItems"] == []
        assert metrics["overflowingLinks"] == []

    def test_exact_cache_keys_keep_statement_and_proof_previews_distinct(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Preview-Relationships/")

        previews = page.evaluate(
            blueprint_render_api_script(
                """
                const statement = await api.resolvePreview("preview_facets--statement");
                const proof = await api.resolvePreview("preview_facets--proof");
                return {
                    statement: {
                        ok: statement.ok,
                        reason: statement.reason,
                        html: statement.html,
                        label: statement.manifestEntry ? statement.manifestEntry.label : null,
                        facet: statement.manifestEntry ? statement.manifestEntry.facet : null,
                        href: statement.manifestEntry ? statement.manifestEntry.href : null
                    },
                    proof: {
                        ok: proof.ok,
                        reason: proof.reason,
                        html: proof.html,
                        label: proof.manifestEntry ? proof.manifestEntry.label : null,
                        facet: proof.manifestEntry ? proof.manifestEntry.facet : null,
                        href: proof.manifestEntry ? proof.manifestEntry.href : null
                    }
                };
                """
            )
        )

        assert previews["statement"]["ok"]
        assert previews["statement"]["reason"] == ""
        assert previews["proof"]["ok"]
        assert previews["proof"]["reason"] == ""
        assert "Proof facet marker" in previews["proof"]["html"]
        assert "Proof facet marker" not in previews["statement"]["html"]
        assert "Statement facet marker" in previews["statement"]["html"]
        assert previews["statement"]["label"] == "preview_facets"
        assert previews["statement"]["facet"] == "statement"
        assert previews["proof"]["label"] == "preview_facets"
        assert previews["proof"]["facet"] == "proof"
        assert previews["statement"]["href"].startswith("Preview-Relationships/")
        assert "#--informal-preview-" in previews["statement"]["href"]
        assert previews["proof"]["href"].startswith("Preview-Relationships/")
        assert previews["proof"]["href"] != previews["statement"]["href"]
        assert previews["statement"]["href"].endswith("preview_facets--statement")
        assert previews["proof"]["href"].endswith("preview_facets--proof")
        assert "bp_label_preview_tpl" not in page.content()

        assert_no_runtime_errors(errors)

    def test_preview_runtime_resolves_labels_and_declarations(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Preview-Relationships/")

        previews = page.evaluate(
            blueprint_render_api_script(
                """
                const { createPreviewData } = await import(api.dataApiModuleUrl());
                const data = createPreviewData();
                function resolutionSnapshot(result) {
                    const snapshot = {
                        ok: result.ok,
                        reason: result.reason,
                        key: result.key,
                        href: result.href,
                        sourceLocation: result.sourceLocation,
                        targetKind: result.manifestEntry ? result.manifestEntry.targetKind : null
                    };
                    if ("label" in result) snapshot.label = result.label;
                    if ("facet" in result) snapshot.facet = result.facet;
                    if ("declaration" in result) snapshot.declaration = result.declaration;
                    return snapshot;
                }
                return {
                    labelStatement: resolutionSnapshot(await api.resolveLabel("preview_facets")),
                    labelProof: resolutionSnapshot(await api.resolveLabel("preview_facets", { facet: "proof" })),
                    missingLabel: resolutionSnapshot(await api.resolveLabel("missing_preview_runtime_label")),
                    declaration: resolutionSnapshot(await api.resolveDeclaration("Nat.add")),
                    missingDeclaration: resolutionSnapshot(
                        await api.resolveDeclaration("Missing.Declaration.For.Runtime")
                    ),
                    dataLabelStatement: resolutionSnapshot(await data.resolveLabel("preview_facets")),
                    dataDeclaration: resolutionSnapshot(await data.resolveDeclaration("Nat.add"))
                };
                """
            )
        )

        assert previews["labelStatement"]["ok"]
        assert previews["labelStatement"]["reason"] == ""
        assert previews["labelStatement"]["key"] == "preview_facets--statement"
        assert previews["labelStatement"]["label"] == "preview_facets"
        assert previews["labelStatement"]["facet"] == "statement"
        assert previews["labelStatement"]["href"].endswith("preview_facets--statement")
        assert_source_location_path(previews["labelStatement"], "PreviewRelationships.lean")
        assert previews["labelProof"]["ok"]
        assert previews["labelProof"]["reason"] == ""
        assert previews["labelProof"]["key"] == "preview_facets--proof"
        assert previews["labelProof"]["label"] == "preview_facets"
        assert previews["labelProof"]["facet"] == "proof"
        assert previews["labelProof"]["href"].endswith("preview_facets--proof")
        assert_source_location_path(previews["labelProof"], "PreviewRelationships.lean")
        assert previews["missingLabel"]["ok"] is False
        assert previews["missingLabel"]["reason"] == "label-entry-missing"
        assert previews["missingLabel"]["key"] == "missing_preview_runtime_label--statement"
        assert_source_location_error(previews["missingLabel"], "label entry missing")
        assert previews["declaration"]["ok"]
        assert previews["declaration"]["reason"] == ""
        assert previews["declaration"]["declaration"] == "Nat.add"
        assert previews["declaration"]["key"] == "Informal.LeanCodePreview.Nat.add"
        assert previews["declaration"]["targetKind"] == "leanDecl"
        assert previews["declaration"]["href"].startswith("Core-Previews/")
        assert "#--informal-preview-" in previews["declaration"]["href"]
        assert_source_location_path(previews["declaration"], "Init/Prelude.lean")
        assert previews["missingDeclaration"]["ok"] is False
        assert previews["missingDeclaration"]["reason"] == "declaration-entry-missing"
        assert previews["missingDeclaration"]["declaration"] == "Missing.Declaration.For.Runtime"
        assert previews["missingDeclaration"]["key"] == (
            "Informal.LeanCodePreview.Missing.Declaration.For.Runtime"
        )
        assert_source_location_error(previews["missingDeclaration"], "declaration entry missing")
        assert previews["dataLabelStatement"]["ok"]
        assert previews["dataLabelStatement"]["key"] == "preview_facets--statement"
        assert_source_location_path(previews["dataLabelStatement"], "PreviewRelationships.lean")
        assert previews["dataDeclaration"]["ok"]
        assert previews["dataDeclaration"]["key"] == "Informal.LeanCodePreview.Nat.add"
        assert_source_location_path(previews["dataDeclaration"], "Init/Prelude.lean")

        assert_no_runtime_errors(errors)

    def test_standalone_render_client_uses_public_render_api(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Custom-Render-Client/")

        client = page.locator("#custom-render-client-example").first
        expect(client).to_have_attribute("data-bp-custom-client-status", "ready")
        expect(client.locator("[data-bp-custom-client-example]")).to_have_count(10)
        preview_module_card = client.locator("[data-bp-preview-module-example]").first
        expect(preview_module_card).to_have_attribute("data-bp-preview-module-ok", "true")
        expect(preview_module_card).to_have_attribute(
            "data-bp-preview-module-render-api", "true"
        )
        expect(preview_module_card).to_have_attribute(
            "data-bp-preview-module-key", "preview_facets--statement"
        )
        expect(preview_module_card).to_have_attribute(
            "data-bp-preview-module-entry-count", re.compile(r"^[1-9][0-9]*$")
        )
        expect(
            preview_module_card.locator("[data-bp-preview-module-body]").first
        ).to_contain_text("Statement facet marker")
        standalone_module = page.evaluate(
            """
            async () => {
                const hadOwnNamespace = Object.prototype.hasOwnProperty.call(
                    window,
                    "VersoBlueprint"
                );
                const previousNamespace = window.VersoBlueprint;
                try {
                    delete window.VersoBlueprint;
                    const preview = await import(
                        "../-verso-data/blueprint-preview-api.mjs?standalone-no-window=" +
                          Date.now()
                    );
                    const api = preview.createPreview({
                        bindTemplatePreviews: false,
                        inheritPageHydrators: false,
                        hydrators: {
                            constructorOption(root, context) {
                                root.dataset.bpConstructorHydrator =
                                  context && context.name ? context.name : "missing";
                            }
                        }
                    });
                    const host = document.createElement("section");
                    document.body.appendChild(host);
                    const key = api.previewKey("preview_facets", "statement");
                    const result = await api.renderPreviewInto(
                        host,
                        key,
                        { renderMath: false }
                    );
                    const callHost = document.createElement("section");
                    document.body.appendChild(callHost);
                    const callResult = await api.renderPreviewInto(
                        callHost,
                        key,
                        {
                            renderMath: false,
                            hydrators: [
                                function (root, context) {
                                    root.dataset.bpCallHydrator =
                                      context && context.source ? context.source : "missing";
                                }
                            ]
                        }
                    );
                    const customCalls = [];
                    const unavailableSourceLocation = {
                        ok: false,
                        location: null,
                        error: "source location unavailable"
                    };
                    const customFetchJson = function (url) {
                        customCalls.push(url);
                        if (url.endsWith("blueprint-manifest.json")) {
                            return Promise.resolve({
                                previews: [
                                    {
                                        key: "custom_loader--statement",
                                        label: "custom_loader",
                                        facet: "statement",
                                        title: "Custom loader",
                                        sourceLocation: unavailableSourceLocation
                                    }
                                ],
                                nodes: [],
                                groups: []
                            });
                        }
                        if (url.endsWith("blueprint-html-cache.json")) {
                            return Promise.resolve({
                                entries: [
                                    {
                                        key: "custom_loader--statement",
                                        html: "<p>Custom loader body</p>"
                                    }
                                ]
                            });
                        }
                        throw new Error("Unexpected custom loader URL: " + url);
                    };
                    const customApi = preview.createPreview({
                        bindTemplatePreviews: false,
                        dataBaseUrl:
                          "https://example.invalid/html-multi/-verso-data/api/preview.mjs",
                        fetchJson: customFetchJson
                    });
                    const customHost = document.createElement("section");
                    document.body.appendChild(customHost);
                    const customResult = await customApi.renderPreviewInto(
                        customHost,
                        "custom_loader--statement",
                        { hydrate: false, renderMath: false }
                    );
                    const afterCustomHost = document.createElement("section");
                    document.body.appendChild(afterCustomHost);
                    const afterCustomResult = await api.renderPreviewInto(
                        afterCustomHost,
                        key,
                        { renderMath: false }
                    );
                    const hasWindowNamespace = Object.prototype.hasOwnProperty.call(
                        window,
                        "VersoBlueprint"
                    );
                    const text = host.textContent || "";
                    const callText = callHost.textContent || "";
                    const customText = customHost.textContent || "";
                    const afterCustomText = afterCustomHost.textContent || "";
                    const constructorHydrator = host.dataset.bpConstructorHydrator || "";
                    const callConstructorHydrator =
                      callHost.dataset.bpConstructorHydrator || "";
                    const callHydrator = callHost.dataset.bpCallHydrator || "";
                    host.remove();
                    callHost.remove();
                    customHost.remove();
                    afterCustomHost.remove();
                    return {
                        ok: result.ok,
                        key: result.key,
                        text: text,
                        callOk: callResult.ok,
                        callText: callText,
                        customOk: customResult.ok,
                        customText: customText,
                        customCalls: customCalls,
                        afterCustomOk: afterCustomResult.ok,
                        afterCustomText: afterCustomText,
                        constructorHydrator: constructorHydrator,
                        callConstructorHydrator: callConstructorHydrator,
                        callHydrator: callHydrator,
                        hasWindowNamespace: hasWindowNamespace
                    };
                } finally {
                    if (hadOwnNamespace) {
                        window.VersoBlueprint = previousNamespace;
                    } else {
                        delete window.VersoBlueprint;
                    }
                }
            }
            """
        )
        assert standalone_module["ok"]
        assert standalone_module["key"] == "preview_facets--statement"
        assert "Statement facet marker" in standalone_module["text"]
        assert standalone_module["callOk"]
        assert "Statement facet marker" in standalone_module["callText"]
        assert standalone_module["customOk"]
        assert "Custom loader body" in standalone_module["customText"]
        assert standalone_module["afterCustomOk"]
        assert "Statement facet marker" in standalone_module["afterCustomText"]
        assert any(
            call.endswith("blueprint-manifest.json")
            for call in standalone_module["customCalls"]
        )
        assert any(
            call.endswith("blueprint-html-cache.json")
            for call in standalone_module["customCalls"]
        )
        assert standalone_module["constructorHydrator"] == "constructorOption"
        assert standalone_module["callConstructorHydrator"] == ""
        assert standalone_module["callHydrator"] == "options"
        assert not standalone_module["hasWindowNamespace"]
        graph_card = client.locator("[data-bp-custom-client-graph]").first
        expect(graph_card.locator("[data-bp-custom-client-title]").first).to_have_text(
            "Graph manifest data"
        )
        expect(graph_card).to_have_attribute("data-bp-graph-ok", "true")
        expect(graph_card).to_have_attribute("data-bp-data-module-ok", "true")
        with urllib.request.urlopen(f"{server}/-verso-data/blueprint-manifest.json") as response:
            manifest = json.load(response)
        assert "graphs" not in manifest
        assert manifest["nodes"] and manifest["groups"]
        node_labels = {row["label"] for row in manifest["nodes"]}
        visible_uses = [
            edge for edge in manifest["frontier"]["uses"]
            if edge.get("defaultVisible")
            and edge["source"]["node"] in node_labels
            and (
                target := (
                    edge["authoredSelector"].get("bare", {}).get("label")
                    or edge["authoredSelector"].get("reachedBase", {}).get("base", {}).get("node")
                    or edge["authoredSelector"].get("exact", {}).get("key", {}).get("node")
                )
            )
            and target != edge["source"]["node"]
        ]
        assert visible_uses
        expect(graph_card).to_have_attribute("data-bp-graph-node-count", str(len(manifest["nodes"])))
        expect(graph_card).to_have_attribute("data-bp-data-module-node-count", str(len(manifest["nodes"])))
        expect(graph_card).to_have_attribute("data-bp-graph-edge-count", str(len(visible_uses)))
        expect(graph_card).to_have_attribute("data-bp-graph-group-count", str(len(manifest["groups"])))
        expect(graph_card.locator("[data-bp-custom-client-graph-summary]").first).to_contain_text(
            f"Nodes {len(manifest['nodes'])}"
        )
        used_target_link = graph_card.locator('[data-bp-graph-node-label="used_target"]').first
        expect(used_target_link).to_have_text(re.compile(r"Definition"))
        expect(used_target_link).to_have_attribute(
            "href", re.compile(r"Preview-Relationships/#--informal-preview-used_target--statement")
        )
        expect(page.locator("body")).not_to_contain_text(
            "end PreviewRuntimeShowcase.Chapters.CustomRenderClient"
        )

        fragment_card = client.locator('[data-bp-custom-client-body="statement"]').locator(
            "xpath=ancestor::article[1]"
        ).first
        expect(fragment_card.locator("[data-bp-custom-client-title]").first).to_have_text(
            "Body fragment"
        )
        expect(fragment_card).to_have_attribute("data-bp-render-ok", "true")
        expect(fragment_card).to_have_attribute("data-bp-canonical-preview", "false")
        expect(fragment_card).to_have_attribute(
            "data-bp-preview-key", "preview_facets--statement"
        )
        expect(fragment_card).to_have_attribute("data-bp-manifest-label", "preview_facets")
        expect(fragment_card).to_have_attribute("data-bp-manifest-facet", "statement")
        statement_header = fragment_card.locator(
            "[data-bp-custom-client-preview-header]"
        ).first
        expect(statement_header).to_contain_text("Theorem")
        expect(statement_header).to_contain_text("facet statement")
        expect(statement_header).to_contain_text("preview_facets--statement")
        expect(statement_header.locator(".bp_custom_render_client_preview_title").first).to_have_attribute(
            "href", re.compile(r"Preview-Relationships/#--informal-preview-preview_facets--statement")
        )
        fragment_body = fragment_card.locator('[data-bp-custom-client-body="statement"]').first
        expect(fragment_body).to_contain_text("Statement facet marker")
        expect(fragment_body).not_to_contain_text("Proof facet marker")
        expect(fragment_body.locator(".bp_wrapper")).to_have_count(0)

        native_node_card = client.locator(
            '[data-bp-custom-client-body="label-native"]'
        ).locator("xpath=ancestor::article[1]").first
        expect(
            native_node_card.locator("[data-bp-custom-client-title]").first
        ).to_have_text("Label native preview")
        expect(native_node_card).to_have_attribute("data-bp-render-ok", "true")
        expect(native_node_card).to_have_attribute("data-bp-render-mode", "native")
        expect(native_node_card).to_have_attribute("data-bp-canonical-preview", "true")
        expect(native_node_card).to_have_attribute(
            "data-bp-preview-key", "preview_facets--statement"
        )
        native_node_body = native_node_card.locator(
            '[data-bp-custom-client-body="label-native"]'
        ).first
        expect(native_node_body.locator(".bp_wrapper").first).to_have_attribute(
            "title", "preview_facets"
        )
        expect(native_node_body.locator(".bp_heading").first).to_contain_text("Theorem")
        expect(native_node_body).to_contain_text("Statement facet marker")
        expect(native_node_body).not_to_contain_text("Proof facet marker")

        canonical_statement_card = client.locator(
            '[data-bp-custom-client-body="canonical-statement"]'
        ).locator("xpath=ancestor::article[1]").first
        expect(
            canonical_statement_card.locator("[data-bp-custom-client-title]").first
        ).to_have_text("Canonical statement")
        expect(canonical_statement_card).to_have_attribute("data-bp-render-ok", "true")
        expect(canonical_statement_card).to_have_attribute("data-bp-canonical-preview", "true")
        expect(
            canonical_statement_card.locator("[data-bp-custom-client-summary]").first
        ).to_be_hidden()
        canonical_statement_body = canonical_statement_card.locator(
            '[data-bp-custom-client-body="canonical-statement"]'
        ).first
        expect(canonical_statement_body.locator(".bp_wrapper").first).to_have_attribute(
            "title", "preview_facets"
        )
        expect(canonical_statement_body.locator(".bp_heading").first).to_contain_text("Theorem")
        expect(canonical_statement_body).to_contain_text("Statement facet marker")
        expect(canonical_statement_body).not_to_contain_text("Proof facet marker")

        proof_card = client.locator('[data-bp-preview-label="preview_facets"][data-bp-preview-facet="proof"]').first
        expect(proof_card.locator("[data-bp-custom-client-title]").first).to_have_text(
            "Canonical proof"
        )
        expect(proof_card).to_have_attribute("data-bp-render-ok", "true")
        expect(proof_card).to_have_attribute("data-bp-canonical-preview", "true")
        expect(proof_card.locator("[data-bp-custom-client-summary]").first).to_be_hidden()
        expect(proof_card).to_have_attribute("data-bp-preview-key", "preview_facets--proof")
        expect(proof_card).to_have_attribute("data-bp-manifest-label", "preview_facets")
        expect(proof_card).to_have_attribute("data-bp-manifest-facet", "proof")
        proof_body = proof_card.locator('[data-bp-custom-client-body="proof"]').first
        expect(proof_body.locator(".bp_wrapper").first).to_have_attribute(
            "title", "preview_facets"
        )
        expect(proof_body.locator(".bp_heading").first).to_contain_text("Proof of Theorem")
        expect(proof_body).to_contain_text("Proof facet marker")
        expect(proof_body).not_to_contain_text("Statement facet marker")

        used_by_card = client.locator('[data-bp-preview-label="used_target"]').first
        expect(used_by_card.locator("[data-bp-custom-client-title]").first).to_have_text(
            "Used-by and code"
        )
        expect(used_by_card).to_have_attribute("data-bp-render-ok", "true")
        expect(used_by_card).to_have_attribute("data-bp-canonical-preview", "true")
        expect(used_by_card).to_have_attribute("data-bp-manifest-title", re.compile(r"Definition"))
        expect(used_by_card.locator("[data-bp-custom-client-preview-header]")).to_be_hidden()
        expect(used_by_card.locator("[data-bp-custom-client-summary]").first).to_be_hidden()
        used_by_body = used_by_card.locator('[data-bp-custom-client-body="used-target"]').first
        expect(used_by_body.locator(".bp_wrapper").first).to_have_attribute("title", "used_target")
        expect(used_by_body.locator(".bp_extra_slot_used_by")).to_have_count(1)
        expect(used_by_body.locator(".bp_extra_slot_code")).to_have_count(1)
        expect(used_by_body).to_contain_text(
            "Target statement with associated Lean code"
        )

        group_card = client.locator('[data-bp-preview-label="group_target"]').first
        expect(group_card.locator("[data-bp-custom-client-title]").first).to_have_text(
            "Group header data"
        )
        expect(group_card).to_have_attribute("data-bp-render-ok", "true")
        expect(group_card).to_have_attribute("data-bp-canonical-preview", "true")
        expect(group_card.locator("[data-bp-custom-client-summary]").first).to_be_hidden()
        group_body = group_card.locator('[data-bp-custom-client-body="group-target"]').first
        expect(group_body.locator(".bp_extra_slot_group")).to_have_count(1)
        expect(group_body.locator(".bp_extra_slot_used_by")).to_have_count(1)

        grouped_statement_card = client.locator(
            '[data-bp-preview-label="used_grouped_proof_panel"][data-bp-preview-facet="statement"]'
        ).first
        expect(
            grouped_statement_card.locator("[data-bp-custom-client-title]").first
        ).to_have_text("Grouped theorem")
        expect(grouped_statement_card).to_have_attribute("data-bp-render-ok", "true")
        expect(grouped_statement_card).to_have_attribute("data-bp-canonical-preview", "true")
        expect(
            grouped_statement_card.locator("[data-bp-custom-client-summary]").first
        ).to_be_hidden()
        grouped_statement_body = grouped_statement_card.locator(
            '[data-bp-custom-client-body="grouped-statement"]'
        ).first
        expect(grouped_statement_body.locator(".bp_extra_slot_group")).to_have_count(1)
        expect(grouped_statement_body.locator(".bp_extra_slot_uses")).to_have_count(1)
        expect(grouped_statement_body.locator(".bp_extra_slot_used_by")).to_have_count(1)
        expect(grouped_statement_body.locator(".bp_extra_slot_code")).to_have_count(1)

        external_markdown_card = client.locator(
            '[data-bp-custom-client-body="external-markdown"]'
        ).locator("xpath=ancestor::article[1]").first
        expect(
            external_markdown_card.locator("[data-bp-custom-client-title]").first
        ).to_have_text("External Markdown fallback")
        expect(external_markdown_card).to_have_attribute("data-bp-render-ok", "true")
        expect(external_markdown_card).to_have_attribute("data-bp-render-mode", "external-markup")
        expect(external_markdown_card).to_have_attribute("data-bp-canonical-preview", "true")
        expect(external_markdown_card).to_have_attribute(
            "data-bp-preview-key", "custom_client_external_markdown_metadata--statement"
        )
        expect(external_markdown_card).to_have_attribute(
            "data-bp-manifest-label", "custom_client_external_markdown_metadata"
        )
        expect(external_markdown_card).to_have_attribute("data-bp-manifest-facet", "statement")
        expect(external_markdown_card).to_have_attribute(
            "data-bp-external-markup-language", "markdown"
        )
        expect(external_markdown_card).to_have_attribute(
            "data-bp-external-markup-slot", "original"
        )
        expect(
            external_markdown_card.locator("[data-bp-custom-client-summary]").first
        ).to_contain_text("Source refs 1")
        external_markdown_body = external_markdown_card.locator(
            '[data-bp-custom-client-body="external-markdown"]'
        ).first
        external_wrapper = external_markdown_body.locator(".bp_wrapper").first
        expect(external_wrapper).to_have_attribute("title", "custom_client_external_markdown_metadata")
        expect(external_wrapper.locator(".bp_heading").first).to_contain_text("Theorem")
        expect(external_wrapper.locator(".bp_heading").first).to_contain_text("3.1")
        expect(external_wrapper.locator(".bp_extra_slot_uses .bp_relation_chip").first).to_have_text(
            "uses 1"
        )
        expect(
            external_wrapper.locator(".bp_extra_slot_used_by .bp_relation_chip").first
        ).to_have_text("used by 1")
        # The rendered block's relation chips open the shared relation popup,
        # whose single row previews the related block.
        uses_panel = open_relation_popup(
            page, external_wrapper.locator(".bp_extra_slot_uses .bp_relation_chip").first
        )
        expect(uses_panel.locator(".bp_relation_preview_label")).to_contain_text("used_target")
        expect(uses_panel.locator(".bp_relation_preview_body")).to_contain_text(
            "Target statement with associated Lean code."
        )
        page.keyboard.press("Escape")
        expect(uses_panel).to_have_count(0)

        used_by_panel = open_relation_popup(
            page, external_wrapper.locator(".bp_extra_slot_used_by .bp_relation_chip").first
        )
        expect(used_by_panel.locator(".bp_relation_preview_label")).to_contain_text(
            "custom_client_external_metadata_consumer"
        )
        expect(used_by_panel.locator(".bp_relation_preview_body")).to_contain_text(
            "Consumer node that gives the Markdown fallback target a used-by relation."
        )
        page.keyboard.press("Escape")
        expect(used_by_panel).to_have_count(0)

        external_code_trigger = external_wrapper.locator(
            ".bp_extra_slot_code .bp_code_summary_preview_wrap_active"
        ).first
        external_code_trigger.hover()
        code_panel = page.locator(".bp_code_summary_preview_panel:not([hidden])").first
        expect(code_panel).to_be_visible()
        expect(code_panel.locator(".bp_preview_panel_eyebrow")).to_have_text("Lean code")
        expect(code_panel.locator(".bp_preview_panel_title")).to_have_text("")
        expect(code_panel.locator(".bp_preview_panel_body")).to_contain_text(
            "No Lean declarations are associated with this block yet."
        )

        page.mouse.move(0, 0)
        expect(code_panel).to_be_hidden(timeout=1000)

        expect(external_wrapper.locator(".bp_extra_slot_code")).to_have_count(1)
        metadata_panel = external_wrapper.locator(".bp_metadata_panel").first
        expect(metadata_panel).to_contain_text("Effort")
        expect(metadata_panel).to_contain_text("small")
        expect(metadata_panel).to_contain_text("Priority")
        expect(metadata_panel).to_contain_text("medium")
        expect(metadata_panel).to_contain_text("Tags")
        expect(metadata_panel).to_contain_text("external")
        expect(metadata_panel).to_contain_text("markdown")
        external_content = external_wrapper.locator(".bp_content").first
        expect(external_content).to_contain_text("Markdown fallback")
        expect(external_content.locator("h4").first).to_have_text(
            "External Markdown with metadata"
        )
        expect(external_content).to_contain_text("manifest metadata")
        expect(external_content).to_contain_text("Source markdown/original")

        standalone = page.locator("#standalone-render-node-markdown-example").first
        expect(standalone).to_have_attribute("data-bp-render-ok", "true")
        expect(standalone).to_have_attribute("data-bp-render-mode", "external-markup")
        expect(standalone).to_have_attribute("data-bp-canonical-preview", "true")
        expect(standalone).to_have_attribute(
            "data-bp-preview-key", "custom_client_external_markdown_metadata--statement"
        )
        expect(standalone).to_have_attribute(
            "data-bp-manifest-label", "custom_client_external_markdown_metadata"
        )
        expect(standalone).to_have_attribute("data-bp-external-markup-language", "markdown")
        standalone_target = standalone.locator("[data-bp-standalone-render-node-target]").first
        standalone_wrapper = standalone_target.locator(".bp_wrapper").first
        expect(standalone_wrapper).to_have_attribute(
            "title", "custom_client_external_markdown_metadata"
        )
        expect(standalone_wrapper.locator(".bp_heading").first).to_contain_text("Theorem")
        expect(standalone_wrapper.locator(".bp_extra_slot_uses .bp_relation_chip").first).to_have_text(
            "uses 1"
        )
        expect(standalone_wrapper.locator(".bp_content h4").first).to_have_text(
            "External Markdown with metadata"
        )
        expect(standalone_wrapper.locator(".bp_content")).to_contain_text("manifest metadata")

        broken_custom_links = page.evaluate(
            """
            async () => {
                const links = Array.from(
                    document.querySelectorAll("#custom-render-client-example a[href]")
                );
                const broken = [];
                for (const link of links) {
                    const href = link.href;
                    const url = new URL(href);
                    if (url.origin !== location.origin) continue;
                    const response = await fetch(url.pathname + url.search);
                    if (!response.ok) {
                        broken.push({ href, reason: `HTTP ${response.status}` });
                        continue;
                    }
                    if (url.hash) {
                        let doc = document;
                        if (url.pathname !== location.pathname) {
                            const html = await response.text();
                            doc = new DOMParser().parseFromString(html, "text/html");
                        }
                        const id = decodeURIComponent(url.hash.slice(1));
                        if (!doc.getElementById(id)) {
                            broken.push({ href, reason: "missing anchor" });
                        }
                    }
                }
                return broken;
            }
            """
        )
        assert broken_custom_links == []

        missing_card = client.locator('[data-bp-preview-label="missing_custom_client_target"]').first
        expect(missing_card.locator("[data-bp-custom-client-title]").first).to_have_text(
            "Missing preview diagnostic"
        )
        expect(missing_card).to_have_attribute("data-bp-render-ok", "false")
        expect(missing_card).to_have_attribute("data-bp-expected-ok", "false")
        expect(missing_card).to_have_attribute("data-bp-canonical-preview", "false")
        expect(missing_card).to_have_attribute("data-bp-render-reason", "manifest-entry-missing")
        expect(missing_card.locator("[data-bp-custom-client-summary]").first).to_contain_text(
            "manifest-entry-missing"
        )
        missing_body = missing_card.locator('[data-bp-custom-client-body="missing"]').first
        expect(missing_body).to_contain_text("Preview entry missing from manifest")
        expect(missing_body).to_contain_text("missing_custom_client_target--statement")

        assert_no_runtime_errors(errors)

    def test_public_data_api_requires_manifest_source_location(
        self, server: str, page: Page
    ):
        page.goto(f"{server}/Custom-Render-Client/")

        result = page.evaluate(
            blueprint_render_api_script(
                """
                const { createPreviewData } = await import(api.dataApiModuleUrl());
                const data = createPreviewData({
                    fetchJson(url) {
                        if (url.endsWith("blueprint-manifest.json")) {
                            return Promise.resolve({
                                previews: [
                                    {
                                        key: "missing_source_location--statement",
                                        label: "missing_source_location",
                                        facet: "statement",
                                        title: "Missing source location"
                                    }
                                ],
                                nodes: [],
                                groups: [],
                                graphs: []
                            });
                        }
                        throw new Error("Unexpected custom loader URL: " + url);
                    }
                });
                const manifest = await data.loadManifest();
                const status = data.readManifestStatus();
                return {
                    state: status.state,
                    message: status.lastError,
                    manifestSize: manifest.size
                };
                """
            )
        )

        assert result["state"] == "error"
        assert result["manifestSize"] == 0
        assert "missing sourceLocation" in result["message"]

    def test_public_data_api_rejects_invalid_group_catalogs(
        self, server: str, page: Page
    ):
        page.goto(f"{server}/Custom-Render-Client/")

        result = page.evaluate(
            blueprint_render_api_script(
                """
                const { createPreviewData } = await import(api.dataApiModuleUrl());
                async function loadStatus(payload) {
                    const data = createPreviewData({
                        fetchJson(url) {
                            if (url.endsWith("blueprint-manifest.json")) {
                                return Promise.resolve(payload);
                            }
                            throw new Error("Unexpected custom loader URL: " + url);
                        }
                    });
                    const groups = await data.loadGroups();
                    return {
                        state: data.readManifestStatus().state,
                        message: data.readManifestStatus().lastError,
                        groupCount: groups.length
                    };
                }
                const sourceLocation = {
                    ok: false,
                    location: null,
                    error: "source location unavailable"
                };
                const member = {
                    label: "group_member",
                    title: "Group member",
                    href: null,
                    previewKey: null,
                    dependencies: []
                };
                const entry = {
                    key: "informal:group_member:statement",
                    targetKind: "block",
                    label: "group_member",
                    facet: "statement",
                    title: "Group member",
                    sourceLocation,
                    parent: "sample_group",
                    parentTitle: "Sample group"
                };
                const group = {
                    label: "sample_group",
                    title: "Sample group",
                    declared: true,
                    entries: [member]
                };
                const secondGroup = {
                    label: "second_group",
                    title: "Second group",
                    declared: true,
                    entries: []
                };
                function manifest(previews, groups, nodes) {
                    const resolvedNodes = Array.isArray(nodes)
                        ? nodes
                        : previews
                            .filter((item) => item && (item.targetKind === "block" || item.targetKind === "externalMarkup"))
                            .map((item) => ({
                                label: item.label,
                                primaryKey: item.key,
                                bodyless: null,
                                realizations: { realizations: [], links: [], views: [], prerequisites: [] },
                                assessment: null
                            }));
                    return { nodes: resolvedNodes, previews, groups, graphs: [] };
                }
                const bodylessNodeRow = {
                    label: "group_member",
                    primaryKey: null,
                    bodyless: {
                        label: "group_member",
                        authoredLabel: "group_member",
                        title: "Group member",
                        parent: "sample_group",
                        parentTitle: "Sample group"
                    },
                    realizations: { realizations: [], links: [], views: [], prerequisites: [] },
                    assessment: null
                };
                const valid = manifest([entry], [group]);
                const duplicateMemberGroup = {
                    ...group,
                    entries: [member, member]
                };
                const crossGroup = {
                    ...secondGroup,
                    entries: [member]
                };
                const payloads = {
                    missing: { previews: [], graphs: [] },
                    valid,
                    validExternal: manifest([
                        {
                            ...entry,
                            key: "externalMarkup:group_member",
                            targetKind: "externalMarkup"
                        }
                    ], [group]),
                    duplicate: manifest([], [group, group]),
                    duplicateMember: manifest([], [duplicateMemberGroup]),
                    crossGroupMember: manifest([], [group, crossGroup]),
                    missingMember: manifest([entry], [{ ...group, entries: [] }]),
                    bodylessMember: manifest([], [group], [bodylessNodeRow]),
                    unbackedBodylessMember: manifest([], [group], []),
                    missingNodeRow: manifest([entry], [group], []),
                    omittedNodes: { previews: [entry], groups: [group], graphs: [] },
                    nullNodes: { nodes: null, previews: [entry], groups: [group], graphs: [] },
                    objectNodes: { nodes: {}, previews: [entry], groups: [group], graphs: [] },
                    mismatchedBodylessTitle: manifest([], [group], [{
                        ...bodylessNodeRow,
                        bodyless: { ...bodylessNodeRow.bodyless, parentTitle: "Stale group title" }
                    }]),
                    orphanMember: manifest([], [{ ...group,
                        entries: [{ ...member, previewKey: entry.key }]
                    }]),
                    mismatchedParent: manifest([
                        { ...entry, parent: "second_group", parentTitle: "Second group" }
                    ], [group, secondGroup]),
                    mismatchedTitle: manifest([
                        { ...entry, parentTitle: "Stale group title" }
                    ], [group]),
                    unparentedMember: manifest([
                        { ...entry, parent: null, parentTitle: null }
                    ], [group]),
                    emptyGroupLabel: manifest([entry], [{ ...group, label: " " }]),
                    emptyGroupTitle: manifest([entry], [{ ...group, title: " " }]),
                    emptyMemberLabel: manifest([entry], [{
                        ...group,
                        entries: [{ ...member, label: " " }]
                    }]),
                    emptyEntryLabel: manifest([{ ...entry, label: " " }], [group]),
                    invalidParent: manifest([{ ...entry, parent: " " }], [group])
                };
                const statuses = {};
                for (const [name, payload] of Object.entries(payloads)) {
                    statuses[name] = await loadStatus(payload);
                }
                return statuses;
                """
            )
        )

        assert result["missing"]["state"] == "error"
        assert result["missing"]["groupCount"] == 0
        assert "missing groups array" in result["missing"]["message"]
        assert result["valid"]["state"] == "ready"
        assert result["valid"]["groupCount"] == 1
        assert result["validExternal"]["state"] == "ready"
        assert result["validExternal"]["groupCount"] == 1
        assert result["bodylessMember"]["state"] == "ready"
        assert result["bodylessMember"]["groupCount"] == 1
        assert result["unbackedBodylessMember"]["state"] == "error"
        assert (
            "group sample_group member group_member has no matching manifest entry"
            in result["unbackedBodylessMember"]["message"]
        )
        assert result["missingNodeRow"]["state"] == "error"
        assert (
            "group sample_group member group_member has no matching manifest entry"
            in result["missingNodeRow"]["message"]
        )
        for bad_nodes_key in ("omittedNodes", "nullNodes", "objectNodes"):
            assert result[bad_nodes_key]["state"] == "error"
            assert "missing nodes array" in result[bad_nodes_key]["message"]
        assert result["mismatchedBodylessTitle"]["state"] == "error"
        assert (
            "bodyless node group_member has inconsistent parentTitle"
            in result["mismatchedBodylessTitle"]["message"]
        )
        assert result["duplicate"]["state"] == "error"
        assert result["duplicate"]["groupCount"] == 0
        assert "duplicate group sample_group" in result["duplicate"]["message"]
        assert (
            "duplicate member group_member in group sample_group"
            in result["duplicateMember"]["message"]
        )
        assert (
            "member group_member belongs to multiple groups"
            in result["crossGroupMember"]["message"]
        )
        assert (
            "entry informal:group_member:statement is missing from group sample_group"
            in result["missingMember"]["message"]
        )
        assert (
            "group sample_group member group_member has no matching manifest entry"
            in result["orphanMember"]["message"]
        )
        assert (
            "entry informal:group_member:statement belongs to group "
            "sample_group but references second_group"
            in result["mismatchedParent"]["message"]
        )
        assert (
            "entry informal:group_member:statement has inconsistent parentTitle"
            in result["mismatchedTitle"]["message"]
        )
        assert (
            "entry informal:group_member:statement has no parent but is listed in "
            "group sample_group"
            in result["unparentedMember"]["message"]
        )
        assert "missing label" in result["emptyGroupLabel"]["message"]
        assert "missing title" in result["emptyGroupTitle"]["message"]
        assert "member 0 is missing label" in result["emptyMemberLabel"]["message"]
        assert (
            "entry informal:group_member:statement is missing label"
            in result["emptyEntryLabel"]["message"]
        )
        assert (
            "entry informal:group_member:statement has invalid parent"
            in result["invalidParent"]["message"]
        )

    def test_render_node_external_markup_diagnostics(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Custom-Render-Client/")

        diagnostics = page.evaluate(
            blueprint_render_api_script(
                """
                const host = document.createElement("section");
                document.body.appendChild(host);

                async function run(request) {
                    host.replaceChildren();
                    const result = await api.renderNode(host, request);
                    return {
                        ok: result.ok,
                        key: result.key || "",
                        reason: result.reason || "",
                        renderMode: result.renderMode || "",
                        label: result.label || "",
                        facet: result.facet || "",
                        manifestLabel:
                            result.manifestEntry && result.manifestEntry.label
                                ? result.manifestEntry.label
                                : "",
                        externalMarkupLanguage:
                            result.externalMarkup && result.externalMarkup.language
                                ? result.externalMarkup.language
                                : "",
                        externalMarkupSlot:
                            result.externalMarkup && result.externalMarkup.slot
                                ? result.externalMarkup.slot
                                : "",
                        text: host.textContent || "",
                        html: host.innerHTML || ""
                    };
                }

                const missingEntry = await run({
                    label: "missing_custom_client_target",
                    externalMarkup: {
                        prefer: [{ display: "source" }]
                    }
                });

                const missingMarkup = await run({
                    label: "custom_client_external_markdown",
                    externalMarkup: {
                        prefer: [
                            {
                                language: "tex",
                                slot: "original",
                                render: function (_payload, target) {
                                    target.textContent = "unexpected TeX render";
                                }
                            }
                        ]
                    }
                });

                const missingRenderer = await run({
                    label: "custom_client_external_markdown",
                    externalMarkup: {
                        prefer: [
                            {
                                language: "markdown",
                                slot: "original"
                            }
                        ]
                    }
                });

                const rendererFailed = await run({
                    label: "custom_client_external_markdown_metadata",
                    externalMarkup: {
                        prefer: [
                            {
                                language: "markdown",
                                slot: "original",
                                render: function () {
                                    throw new Error("markdown renderer exploded");
                                }
                            }
                        ]
                    }
                });

                const sourceFallback = await run({
                    label: "custom_client_external_markdown_metadata",
                    externalMarkup: {
                        prefer: [
                            {
                                language: "tex",
                                slot: "original",
                                render: function (_payload, target) {
                                    target.textContent = "unexpected TeX render";
                                }
                            },
                            { display: "source" }
                        ]
                    }
                });

                const missingShell = await run({
                    label: "custom_client_external_markdown",
                    externalMarkup: {
                        prefer: [{ display: "source" }]
                    }
                });

                return {
                    missingEntry,
                    missingMarkup,
                    missingRenderer,
                    rendererFailed,
                    sourceFallback,
                    missingShell
                };
                """
            )
        )

        assert diagnostics["missingEntry"]["ok"] is False
        assert diagnostics["missingEntry"]["reason"] == "external-markup-entry-missing"
        assert diagnostics["missingEntry"]["renderMode"] == "diagnostic"
        assert diagnostics["missingEntry"]["label"] == "missing_custom_client_target"
        assert "External markup entry missing" in diagnostics["missingEntry"]["text"]
        assert "missing_custom_client_target--statement" in diagnostics["missingEntry"]["text"]

        assert diagnostics["missingMarkup"]["ok"] is False
        assert diagnostics["missingMarkup"]["reason"] == "external-markup-missing"
        assert diagnostics["missingMarkup"]["key"] == "externalMarkup:custom_client_external_markdown"
        assert diagnostics["missingMarkup"]["manifestLabel"] == "custom_client_external_markdown"
        assert diagnostics["missingMarkup"]["externalMarkupLanguage"] == ""
        assert "External markup missing" in diagnostics["missingMarkup"]["text"]
        assert "tex / original" in diagnostics["missingMarkup"]["text"]

        assert diagnostics["missingRenderer"]["ok"] is False
        assert diagnostics["missingRenderer"]["reason"] == "external-markup-renderer-missing"
        assert diagnostics["missingRenderer"]["externalMarkupLanguage"] == "markdown"
        assert diagnostics["missingRenderer"]["externalMarkupSlot"] == "original"
        assert "External markup renderer missing" in diagnostics["missingRenderer"]["text"]

        assert diagnostics["rendererFailed"]["ok"] is False
        assert diagnostics["rendererFailed"]["reason"] == "external-markup-render-failed"
        assert diagnostics["rendererFailed"]["externalMarkupLanguage"] == "markdown"
        assert diagnostics["rendererFailed"]["externalMarkupSlot"] == "original"
        assert "External markup renderer failed" in diagnostics["rendererFailed"]["text"]
        assert "markdown renderer exploded" in diagnostics["rendererFailed"]["text"]

        assert diagnostics["sourceFallback"]["ok"] is True
        assert diagnostics["sourceFallback"]["reason"] == ""
        assert diagnostics["sourceFallback"]["renderMode"] == "external-markup"
        assert diagnostics["sourceFallback"]["externalMarkupLanguage"] == "markdown"
        assert diagnostics["sourceFallback"]["externalMarkupSlot"] == "original"
        assert "Theorem" in diagnostics["sourceFallback"]["text"]
        assert "uses 1" in diagnostics["sourceFallback"]["text"]
        assert "# External Markdown with metadata" in diagnostics["sourceFallback"]["text"]
        assert "unexpected TeX render" not in diagnostics["sourceFallback"]["text"]

        assert diagnostics["missingShell"]["ok"] is False
        assert diagnostics["missingShell"]["reason"] == "external-markup-node-shell-missing"
        assert diagnostics["missingShell"]["renderMode"] == "external-markup"
        assert diagnostics["missingShell"]["externalMarkupLanguage"] == "markdown"
        assert "External markup node shell missing" in diagnostics["missingShell"]["text"]
        assert "generated-page link" in diagnostics["missingShell"]["text"]

        assert_no_runtime_errors(errors)

    def test_public_render_api_surface_keeps_state_private(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Custom-Render-Client/")

        public_client_methods = runtime_api_methods("publicCustomClientApi")
        bundled_helper_methods = runtime_api_methods("bundledFeatureRenderHelpers")
        rendered = page.evaluate(
            blueprint_render_api_script(
                """
                await Promise.all([api.loadManifest(), api.loadHtmlCache()]);
                const manifestStatus = api.readManifestStatus();
                const htmlCacheStatus = api.readHtmlCacheStatus();
                const mutatedManifestStatus = api.readManifestStatus();
                const mutatedHtmlCacheStatus = api.readHtmlCacheStatus();
                mutatedManifestStatus.state = "mutated";
                mutatedHtmlCacheStatus.state = "mutated";
                const publicClientMethods = __PUBLIC_CLIENT_METHODS__;
                const bundledHelperMethods = __BUNDLED_HELPER_METHODS__;
                return {
                    hasApi: true,
                    publicClientApiTypes: Object.fromEntries(
                        publicClientMethods.map((name) => [name, typeof api[name]])
                    ),
                    bundledHelperApiTypes: Object.fromEntries(
                        bundledHelperMethods.map((name) => [name, typeof api[name]])
                    ),
                    publicSurface: {
                        hasReadPreviewTemplate: typeof api.readPreviewTemplate === "function",
                        hasHydratePreviewSubtree: typeof api.hydratePreviewSubtree === "function",
                        hasRenderMath: typeof api.renderMath === "function",
                        hasReadManifestEntry: typeof api.readManifestEntry === "function",
                        hasReadHtmlCacheEntry: typeof api.readHtmlCacheEntry === "function",
                        hasBindCloseOnce: typeof api.bindCloseOnce === "function",
                        hasBindHoverablePanelLifetime: typeof api.bindHoverablePanelLifetime === "function",
                        hasBindTemplatePreview: typeof api.bindTemplatePreview === "function",
                        hasReadPanelBehavior: typeof api.readPanelBehavior === "function",
                        hasDiagnostics: typeof api.diagnostics !== "undefined",
                        hasReadHtml: typeof api.readHtml === "function"
                    },
                    removedGlobals: {
                        hasPreviewUtils: "bpPreviewUtils" in window,
                        hasPreviewHydrators: "bpPreviewHydrators" in window,
                        hasPreviewTrace: "bpPreviewTrace" in window,
                        hasManifestStatus: "bpBlueprintManifestStatus" in window,
                        hasManifestMap: "bpBlueprintManifest" in window,
                        hasManifestPromise: "bpBlueprintManifestPromise" in window,
                        hasManifestFile: "bpBlueprintManifestFile" in window,
                        hasHtmlCacheStatus: "bpBlueprintHtmlCacheStatus" in window,
                        hasHtmlCacheMap: "bpBlueprintHtmlCache" in window,
                        hasHtmlCachePromise: "bpBlueprintHtmlCachePromise" in window
                    },
                    manifestStatus: manifestStatus,
                    htmlCacheStatus: htmlCacheStatus,
                    manifestStatusAfterMutation: api.readManifestStatus(),
                    htmlCacheStatusAfterMutation: api.readHtmlCacheStatus()
                };
                """
                .replace("__PUBLIC_CLIENT_METHODS__", json.dumps(public_client_methods))
                .replace("__BUNDLED_HELPER_METHODS__", json.dumps(bundled_helper_methods))
            )
        )

        assert rendered["hasApi"]
        assert set(rendered["publicClientApiTypes"].values()) == {"function"}
        assert set(rendered["bundledHelperApiTypes"].values()) == {"function"}
        assert rendered["publicSurface"] == {
            "hasReadPreviewTemplate": False,
            "hasHydratePreviewSubtree": False,
            "hasRenderMath": False,
            "hasReadManifestEntry": False,
            "hasReadHtmlCacheEntry": False,
            "hasBindCloseOnce": False,
            "hasBindHoverablePanelLifetime": False,
            "hasBindTemplatePreview": False,
            "hasReadPanelBehavior": False,
            "hasDiagnostics": False,
            "hasReadHtml": False,
        }
        assert rendered["removedGlobals"] == {
            "hasPreviewUtils": False,
            "hasPreviewHydrators": False,
            "hasPreviewTrace": False,
            "hasManifestStatus": False,
            "hasManifestMap": False,
            "hasManifestPromise": False,
            "hasManifestFile": False,
            "hasHtmlCacheStatus": False,
            "hasHtmlCacheMap": False,
            "hasHtmlCachePromise": False,
        }
        assert rendered["manifestStatus"]["state"] == "ready"
        assert rendered["htmlCacheStatus"]["state"] == "ready"
        assert rendered["manifestStatusAfterMutation"]["state"] == "ready"
        assert rendered["htmlCacheStatusAfterMutation"]["state"] == "ready"

        assert_no_runtime_errors(errors)

    def test_generated_manifest_carries_source_metadata_for_external_markup(self, server: str):
        with urllib.request.urlopen(f"{server}/-verso-data/blueprint-manifest.json") as response:
            manifest = json.load(response)

        source_document = next(
            document
            for document in manifest["sourceDocuments"]
            if document["id"] == "custom-client-paper"
        )
        entry = next(
            entry
            for entry in manifest["previews"]
            if entry["key"] == "custom_client_external_markdown_metadata--statement"
        )
        source_ref = entry["sources"][0]
        span = source_ref["spans"][0]
        page_less_span = source_ref["spans"][1]

        # textUrl is read from the fixture's git checkout: its remote and commit.
        text_url = source_document.pop("textUrl")
        assert re.fullmatch(
            r"https://github\.com/[^/]+/[^/]+/blob/[0-9a-f]{40}/tests/test_blueprints/preview_runtime_showcase/source/",
            text_url,
        ), text_url
        assert source_document == {
            "id": "custom-client-paper",
            "imageRoot": "source/pages/images",
            "kind": "pdf",
            "pageRoot": "source/pages",
            "pdf": "source/paper.pdf",
            "textRoot": "source",
            "title": "Representation Theory",
        }
        assert entry["targetKind"] == "block"
        assert entry["sourceBackedPreview"] is True
        assert entry["label"] == "custom_client_external_markdown_metadata"
        assert entry["title"] == "Theorem 3.1"
        assert source_ref["document"] == "custom-client-paper"
        assert span["page"] == "42"
        assert span["anchor"] == "thm:custom-client"
        assert span["citation"] == "Theorem 4.2"
        assert span["text"]["path"] == "pages/page-42.md"
        assert span["text"]["startLine"] == 10
        assert span["text"]["endLine"] == 12
        assert span["pdf"]["path"] == "source/pages/page-42.pdf"
        assert span["pdf"]["image"] == "source/pages/images/page-42.png"
        assert span["pdf"]["box"] == {
            "pageHeight": 2200,
            "pageWidth": 1600,
            "scale": 2,
            "xMax": 980,
            "xMin": 120,
            "yMax": 520,
            "yMin": 240,
        }
        assert page_less_span == {
            "anchor": "itm:custom-client",
            "citation": "Theorem 4.2",
            "page": None,
            "pdf": None,
            "text": {
                "endCharacter": None,
                "endLine": 82,
                "path": "custom-client.tex",
                "startCharacter": None,
                "startLine": 80,
            },
        }

    def test_public_apis_resolve_source_documents_from_manifest(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Custom-Render-Client/")

        result = page.evaluate(
            blueprint_render_api_script(
                """
                const {
                    createPreviewData,
                    resolveSourceMetadata: resolveSourceMetadataFromDataModule,
                    statementPreviewKey: moduleStatementPreviewKey
                } = await import(api.dataApiModuleUrl());
                const { createPreview } = await import(api.previewApiModuleUrl());
                const dataCalls = [];
                const moduleCalls = [];
                const previewCalls = [];
                const unavailableSourceLocation = {
                    ok: false,
                    location: null,
                    error: "source location unavailable"
                };
                const manifestPayload = {
                    sourceDocuments: [
                        {
                            id: "paper",
                            title: "Representation Theory",
                            kind: "pdf",
                            pdf: "source/paper.pdf",
                            pageRoot: "source/pages",
                            imageRoot: "source/pages/images"
                        }
                    ],
                    previews: [
                        {
                            key: "sample_node--statement",
                            label: "sample_node",
                            authoredLabel: "sample_node",
                            facet: "statement",
                            sourceLocation: unavailableSourceLocation,
                            sources: [
                                {
                                    document: "paper",
                                    spans: [
                                        {
                                            page: "42",
                                            anchor: null,
                                            citation: null,
                                            text: null,
                                            pdf: {
                                                path: "source/pages/p42.pdf",
                                                image: "source/pages/images/p42.png",
                                                box: null
                                            }
                                        },
                                        {
                                            page: null,
                                            anchor: "thm:custom-render",
                                            citation: "Theorem 4.2",
                                            text: null,
                                            pdf: null
                                        }
                                    ]
                                }
                            ]
                        }
                    ],
                    nodes: [],
                    groups: [],
                    graphs: []
                };
                const data = createPreviewData({
                    fetchJson(url) {
                        dataCalls.push(url);
                        return manifestPayload;
                    }
                });
                const preview = createPreview({
                    fetchJson(url) {
                        previewCalls.push(url);
                        return manifestPayload;
                    }
                });
                const sourceDocuments = await data.loadSourceDocuments();
                const entry = await data.loadManifestEntry(data.statementPreviewKey("sample_node"));
                const sourceDocument = await data.loadSourceDocument(entry.sources[0].document);
                const sameDocument = await data.loadSourceDocument("paper");
                const missingDocument = await data.loadSourceDocument("missing");
                const emptyDocument = await data.loadSourceDocument("");
                const sourceMetadata = await data.resolveSourceMetadata(
                    data.statementPreviewKey("sample_node")
                );
                const moduleSourceMetadata = await resolveSourceMetadataFromDataModule(
                    moduleStatementPreviewKey("sample_node"),
                    {
                        fetchJson(url) {
                            moduleCalls.push(url);
                            return manifestPayload;
                        }
                    }
                );
                const manifest = await data.loadManifest();
                const previewSourceDocument = await preview.loadSourceDocument("paper");
                const previewSourceDocuments = await preview.loadSourceDocuments();
                const previewEntry = await preview.loadManifestEntry(
                    preview.statementPreviewKey("sample_node")
                );
                const previewSourceMetadata = await preview.resolveSourceMetadata(previewEntry);

                return {
                    dataCalls: dataCalls.length,
                    moduleCalls: moduleCalls.length,
                    previewCalls: previewCalls.length,
                    manifestSize: manifest.size,
                    sourceDocumentCount: sourceDocuments.length,
                    sourceDocumentId: sourceDocument && sourceDocument.id,
                    sourceDocumentTitle: sourceDocument && sourceDocument.title,
                    sourceDocumentPdf: sourceDocument && sourceDocument.pdf,
                    entrySourceDocument: entry && entry.sources[0].document,
                    sameObject: sourceDocument === sameDocument,
                    missingDocument,
                    emptyDocument,
                    dataHasSourceMetadataResolver:
                        typeof data.resolveSourceMetadata === "function",
                    moduleHasSourceMetadataResolver:
                        typeof resolveSourceMetadataFromDataModule === "function",
                    dataSourceMetadataOk: sourceMetadata.ok,
                    dataSourceMetadataDocumentTitle: sourceMetadata.sources[0].document.title,
                    dataSourceMetadataSpans: sourceMetadata.sources[0].spans,
                    moduleSourceMetadataOk: moduleSourceMetadata.ok,
                    moduleSourceMetadataDocumentTitle:
                        moduleSourceMetadata.sources[0].document.title,
                    moduleSourceMetadataSpans: moduleSourceMetadata.sources[0].spans,
                    previewSourceMetadataOk: previewSourceMetadata.ok,
                    previewSourceMetadataSpans: previewSourceMetadata.sources[0].spans,
                    previewSourceDocumentId: previewSourceDocument && previewSourceDocument.id,
                    previewSourceDocumentCount: previewSourceDocuments.length,
                    previewEntrySourceDocument: previewEntry && previewEntry.sources[0].document
                };
                """
            )
        )

        assert result["dataCalls"] == 1
        assert result["moduleCalls"] == 1
        assert result["previewCalls"] == 1
        assert result["manifestSize"] == 1
        assert result["sourceDocumentCount"] == 1
        assert result["sourceDocumentId"] == "paper"
        assert result["sourceDocumentTitle"] == "Representation Theory"
        assert result["sourceDocumentPdf"] == "source/paper.pdf"
        assert result["entrySourceDocument"] == "paper"
        assert result["sameObject"] is True
        assert result["missingDocument"] is None
        assert result["emptyDocument"] is None
        assert result["dataHasSourceMetadataResolver"] is True
        assert result["moduleHasSourceMetadataResolver"] is True
        assert result["dataSourceMetadataOk"] is True
        assert result["dataSourceMetadataDocumentTitle"] == "Representation Theory"
        assert result["moduleSourceMetadataOk"] is True
        assert result["moduleSourceMetadataDocumentTitle"] == "Representation Theory"
        assert result["previewSourceMetadataOk"] is True
        expected_spans = [
            {
                "page": "42",
                "anchor": None,
                "citation": None,
                "text": None,
                "pdf": {
                    "path": "source/pages/p42.pdf",
                    "image": "source/pages/images/p42.png",
                    "box": None,
                },
            },
            {
                "page": None,
                "anchor": "thm:custom-render",
                "citation": "Theorem 4.2",
                "text": None,
                "pdf": None,
            },
        ]
        for key in (
            "dataSourceMetadataSpans",
            "moduleSourceMetadataSpans",
            "previewSourceMetadataSpans",
        ):
            assert result[key] == expected_spans, key
        assert result["previewSourceDocumentId"] == "paper"
        assert result["previewSourceDocumentCount"] == 1
        assert result["previewEntrySourceDocument"] == "paper"
        assert_no_runtime_errors(errors)

    def test_public_preview_api_resolves_source_metadata(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Custom-Render-Client/")

        result = page.evaluate(
            blueprint_render_api_script(
                """
                const { createPreview } = await import(api.previewApiModuleUrl());
                const calls = [];
                const unavailableSourceLocation = {
                    ok: false,
                    location: null,
                    error: "source location unavailable"
                };
                const manifestPayload = {
                    sourceDocuments: [
                        {
                            id: "paper",
                            title: "Representation Theory",
                            kind: "pdf",
                            pdf: "source/paper.pdf",
                            pageRoot: "source/pages",
                            imageRoot: "source/pages/images"
                        }
                    ],
                    previews: [
                        {
                            key: "sample_node--statement",
                            label: "sample_node",
                            authoredLabel: "sample_node",
                            facet: "statement",
                            sourceLocation: unavailableSourceLocation,
                            sources: [
                                {
                                    document: "paper",
                                    spans: [
                                        {
                                            page: "42",
                                            anchor: "thm:custom-render",
                                            citation: "Theorem 4.2",
                                            text: {
                                                path: "source/pages/page-42.md",
                                                startLine: 10,
                                                endLine: 12,
                                                startCharacter: 3,
                                                endCharacter: 20
                                            },
                                            pdf: {
                                                path: "source/pages/page-42.pdf",
                                                image: "source/pages/images/page-42.png",
                                                box: {
                                                    scale: 2,
                                                    pageWidth: 1600,
                                                    pageHeight: 2200,
                                                    xMin: 120,
                                                    yMin: 240,
                                                    xMax: 980,
                                                    yMax: 520
                                                }
                                            }
                                        }
                                    ]
                                }
                            ]
                        },
                        {
                            key: "externalMarkup:external_node",
                            label: "external_node",
                            authoredLabel: "external_node",
                            sourceLocation: unavailableSourceLocation,
                            externalMarkup: [
                                {
                                    language: "markdown",
                                    slot: "original",
                                    raw: "External source"
                                }
                            ],
                            sources: [
                                {
                                    document: "paper",
                                    spans: [
                                        {
                                            page: "43",
                                            anchor: null,
                                            citation: null,
                                            text: null,
                                            pdf: {
                                                path: "source/pages/page-43.pdf",
                                                image: null,
                                                box: null
                                            }
                                        }
                                    ]
                                }
                            ]
                        },
                        {
                            key: "unsourced--statement",
                            label: "unsourced",
                            authoredLabel: "unsourced",
                            facet: "statement",
                            sourceLocation: unavailableSourceLocation,
                            sources: []
                        },
                        {
                            key: "unknown_source_document--statement",
                            label: "unknown_source_document",
                            authoredLabel: "unknown_source_document",
                            facet: "statement",
                            sourceLocation: unavailableSourceLocation,
                            sources: [
                                {
                                    document: "missing-paper",
                                    spans: [
                                        {
                                            page: "44",
                                            anchor: null,
                                            citation: null,
                                            text: null,
                                            pdf: null
                                        }
                                    ]
                                }
                            ]
                        }
                    ],
                    nodes: [],
                    groups: [],
                    graphs: []
                };
                const preview = createPreview({
                    fetchJson(url) {
                        calls.push(url);
                        return manifestPayload;
                    }
                });

                const native = await preview.resolveSourceMetadata(
                    preview.statementPreviewKey("sample_node")
                );
                const externalEntry = await preview.loadManifestEntry("externalMarkup:external_node");
                const external = await preview.resolveSourceMetadata(externalEntry);
                const renderResult = {
                    ok: true,
                    key: externalEntry.key,
                    manifestEntry: externalEntry,
                    html: "<section>Rendered externally</section>",
                    renderMode: "external-markup"
                };
                const externalFromRenderResult = await preview.resolveSourceMetadata(renderResult);
                const failedRenderResult = {
                    ok: false,
                    key: preview.statementPreviewKey("sample_node"),
                    reason: "html-cache-entry-missing",
                    manifestEntry: null,
                    diagnosticHtml: "<p>Missing rendered body</p>"
                };
                const nativeFromFailedRenderResult = await preview.resolveSourceMetadata(
                    failedRenderResult
                );
                const missingFromFailedFacetRenderResult = await preview.resolveSourceMetadata({
                    ok: false,
                    key: "missing--statement",
                    facet: "statement",
                    reason: "manifest-entry-missing",
                    manifestEntry: null,
                    diagnosticHtml: "<p>Missing entry</p>"
                });
                const missing = await preview.resolveSourceMetadata("missing--statement");
                const unsourced = await preview.resolveSourceMetadata("unsourced--statement");
                const unknownDocument = await preview.resolveSourceMetadata(
                    "unknown_source_document--statement"
                );

                return {
                    calls: calls.length,
                    hasRenderHelper: typeof preview.renderSourceMetadataInto === "function",
                    native: {
                        ok: native.ok,
                        key: native.key,
                        sourceCount: native.sources.length,
                        documentTitle: native.sources[0].document.title,
                        documentId: native.sources[0].documentId,
                        anchor: native.sources[0].spans[0].anchor,
                        citation: native.sources[0].spans[0].citation,
                        textPath: native.sources[0].spans[0].text.path,
                        textStartLine: native.sources[0].spans[0].text.startLine,
                        textEndLine: native.sources[0].spans[0].text.endLine,
                        textStartCharacter: native.sources[0].spans[0].text.startCharacter,
                        textEndCharacter: native.sources[0].spans[0].text.endCharacter,
                        pdfPath: native.sources[0].spans[0].pdf.path,
                        pdfImage: native.sources[0].spans[0].pdf.image,
                        pdfBox: native.sources[0].spans[0].pdf.box,
                        hasHtml: Object.prototype.hasOwnProperty.call(native, "html"),
                        hasDiagnosticHtml:
                            Object.prototype.hasOwnProperty.call(native, "diagnosticHtml")
                    },
                    external: {
                        ok: external.ok,
                        sourceCount: external.sources.length,
                        documentTitle: external.sources[0].document.title,
                        page: external.sources[0].spans[0].page,
                        pdfPath: external.sources[0].spans[0].pdf.path
                    },
                    externalFromRenderResult: {
                        ok: externalFromRenderResult.ok,
                        key: externalFromRenderResult.key,
                        sourceCount: externalFromRenderResult.sources.length,
                        documentId: externalFromRenderResult.sources[0].documentId
                    },
                    nativeFromFailedRenderResult: {
                        ok: nativeFromFailedRenderResult.ok,
                        key: nativeFromFailedRenderResult.key,
                        sourceCount: nativeFromFailedRenderResult.sources.length,
                        documentId: nativeFromFailedRenderResult.sources[0].documentId
                    },
                    missingFromFailedFacetRenderResult: {
                        ok: missingFromFailedFacetRenderResult.ok,
                        reason: missingFromFailedFacetRenderResult.reason
                    },
                    missing: {
                        ok: missing.ok,
                        reason: missing.reason
                    },
                    unsourced: {
                        ok: unsourced.ok,
                        reason: unsourced.reason,
                        sourceCount: unsourced.sources.length
                    },
                    unknownDocument: {
                        ok: unknownDocument.ok,
                        sourceCount: unknownDocument.sources.length,
                        documentId: unknownDocument.sources[0].documentId,
                        documentMissing: unknownDocument.sources[0].document === null,
                        page: unknownDocument.sources[0].spans[0].page
                    }
                };
                """
            )
        )

        assert result["calls"] == 1
        assert result["hasRenderHelper"] is False
        assert result["native"]["ok"] is True
        assert result["native"]["key"] == "sample_node--statement"
        assert result["native"]["sourceCount"] == 1
        assert result["native"]["documentTitle"] == "Representation Theory"
        assert result["native"]["documentId"] == "paper"
        assert result["native"]["anchor"] == "thm:custom-render"
        assert result["native"]["citation"] == "Theorem 4.2"
        assert result["native"]["textPath"] == "source/pages/page-42.md"
        assert result["native"]["textStartLine"] == 10
        assert result["native"]["textEndLine"] == 12
        assert result["native"]["textStartCharacter"] == 3
        assert result["native"]["textEndCharacter"] == 20
        assert result["native"]["pdfPath"] == "source/pages/page-42.pdf"
        assert result["native"]["pdfImage"] == "source/pages/images/page-42.png"
        assert result["native"]["pdfBox"] == {
            "scale": 2,
            "pageWidth": 1600,
            "pageHeight": 2200,
            "xMin": 120,
            "yMin": 240,
            "xMax": 980,
            "yMax": 520,
        }
        assert result["native"]["hasHtml"] is False
        assert result["native"]["hasDiagnosticHtml"] is False

        assert result["external"]["ok"] is True
        assert result["external"]["sourceCount"] == 1
        assert result["external"]["documentTitle"] == "Representation Theory"
        assert result["external"]["page"] == "43"
        assert result["external"]["pdfPath"] == "source/pages/page-43.pdf"

        assert result["externalFromRenderResult"]["ok"] is True
        assert result["externalFromRenderResult"]["key"] == "externalMarkup:external_node"
        assert result["externalFromRenderResult"]["sourceCount"] == 1
        assert result["externalFromRenderResult"]["documentId"] == "paper"

        assert result["nativeFromFailedRenderResult"]["ok"] is True
        assert result["nativeFromFailedRenderResult"]["key"] == "sample_node--statement"
        assert result["nativeFromFailedRenderResult"]["sourceCount"] == 1
        assert result["nativeFromFailedRenderResult"]["documentId"] == "paper"
        assert result["missingFromFailedFacetRenderResult"]["ok"] is False
        assert result["missingFromFailedFacetRenderResult"]["reason"] == "manifest-entry-missing"

        assert result["missing"]["ok"] is False
        assert result["missing"]["reason"] == "manifest-entry-missing"

        assert result["unsourced"]["ok"] is False
        assert result["unsourced"]["reason"] == "source-missing"
        assert result["unsourced"]["sourceCount"] == 0

        assert result["unknownDocument"]["ok"] is True
        assert result["unknownDocument"]["sourceCount"] == 1
        assert result["unknownDocument"]["documentId"] == "missing-paper"
        assert result["unknownDocument"]["documentMissing"] is True
        assert result["unknownDocument"]["page"] == "44"
        assert_no_runtime_errors(errors)

    def test_summary_preview_retries_after_html_cache_fetch_failure(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        attempts = {"count": 0}

        def fail_once(route):
            attempts["count"] += 1
            if attempts["count"] == 1:
                route.fulfill(
                    status=503,
                    body="preview HTML cache temporarily unavailable",
                    content_type="application/json",
                )
            else:
                route.continue_()

        page.route("**/-verso-data/blueprint-html-cache.json", fail_once)
        page.goto(f"{server}/Blueprint-Summary/")
        wait_for_blueprint_render_api(page)

        cache = page.evaluate(
            blueprint_render_api_script(
                """
                const host = document.createElement("div");
                document.body.appendChild(host);
                const trigger = document.querySelector(
                    ".bp_summary_preview_wrap_active[data-bp-preview-key]"
                );
                const previewKey =
                    trigger instanceof Element
                        ? (trigger.getAttribute("data-bp-preview-key") || "").trim()
                        : "";
                const first = await api.renderPreviewInto(host, previewKey);
                const statusAfterFirst = api.readHtmlCacheStatus();
                const firstHtml = host.innerHTML;
                const second = await api.renderPreviewInto(host, previewKey);
                const statusAfterSecond = api.readHtmlCacheStatus();
                return {
                    previewKey: previewKey,
                    firstOk: first.ok,
                    firstReason: first.reason,
                    firstHtml: firstHtml,
                    secondOk: second.ok,
                    secondReason: second.reason,
                    secondHtml: host.innerHTML,
                    statusAfterFirst: statusAfterFirst,
                    statusAfterSecond: statusAfterSecond
                };
                """
            )
        )

        assert cache["previewKey"]
        assert not cache["firstOk"]
        assert cache["firstReason"] == "html-cache-entry-missing"
        assert "Preview HTML cache unavailable" in cache["firstHtml"]
        assert cache["statusAfterFirst"]["state"] == "error"
        assert "503" in cache["statusAfterFirst"]["lastError"]
        assert cache["secondOk"]
        assert cache["secondReason"] == ""
        assert "<p" in cache["secondHtml"]
        assert cache["statusAfterSecond"]["state"] == "ready"
        assert cache["statusAfterSecond"]["attempts"] >= 2
        assert attempts["count"] > 1
        assert_no_runtime_errors(errors)

    def test_semantic_only_external_markup_preview_has_explicit_reason(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Custom-Render-Client/")

        result = page.evaluate(
            blueprint_render_api_script(
                """
                const { createPreview } = await import(api.previewApiModuleUrl());
                const unavailableSourceLocation = {
                    ok: false,
                    location: null,
                    error: "source location unavailable"
                };
                const manifestPayload = {
                    sourceDocuments: [],
                    previews: [
                        {
                            key: "externalMarkup:semantic_only_external",
                            targetKind: "externalMarkup",
                            label: "semantic_only_external",
                            authoredLabel: "semantic_only_external",
                            facet: "statement",
                            title: "Semantic-only external theorem",
                            sourceLocation: unavailableSourceLocation,
                            externalMarkup: [],
                            sources: []
                        },
                        {
                            key: "«E8-Lattice»--statement",
                            targetKind: "block",
                            label: "«E8-Lattice»",
                            authoredLabel: "E8-Lattice",
                            facet: "statement",
                            title: "E8 lattice",
                            defaultPreview: true,
                            codeOnlyPreview: true,
                            leanCodePreviewKeys: [],
                            sourceLocation: unavailableSourceLocation,
                            externalMarkup: [],
                            sources: []
                        },
                        {
                            key: "proof_missing_cache--proof",
                            targetKind: "block",
                            label: "proof_missing_cache",
                            authoredLabel: "proof_missing_cache",
                            facet: "proof",
                            title: "Proof missing cache",
                            sourceLocation: unavailableSourceLocation,
                            externalMarkup: [
                                { language: "markdown", slot: "statement", raw: "Statement only" }
                            ],
                            sources: []
                        }
                    ],
                    nodes: [],
                    groups: [],
                    graphs: []
                };
                const htmlCachePayload = {
                    entries: [
                        { key: "«E8-Lattice»--statement", html: '<span class="bp_code_only_preview"></span>' }
                    ]
                };
                const preview = createPreview({
                    fetchJson(url) {
                        return String(url).includes("blueprint-html-cache.json")
                            ? htmlCachePayload
                            : manifestPayload;
                    }
                });
                const host = document.createElement("div");
                document.body.appendChild(host);
                const key = "externalMarkup:semantic_only_external";
                const resolved = await preview.resolvePreview(key);
                const rendered = await preview.renderPreviewInto(host, key);
                const inertCodeOnly = await preview.resolvePreview("«E8-Lattice»--statement");
                const byAuthoredDefault = await preview.resolveLabel("E8-Lattice");
                const byAuthoredStatement = await preview.resolveLabel("E8-Lattice", { facet: "statement" });
                const externalStatement = await preview.resolveLabel("semantic_only_external", { facet: "statement" });
                const externalProof = await preview.resolveLabel("semantic_only_external", { facet: "proof" });
                const proofRenderHost = document.createElement("div");
                document.body.appendChild(proofRenderHost);
                const proofExternalFallback = await preview.renderNode(proofRenderHost, {
                    label: "semantic_only_external",
                    facet: "proof",
                    externalMarkup: { prefer: [{ display: "source" }] }
                });
                const proofStatementSlotLeak = await preview.renderNode(proofRenderHost, {
                    label: "proof_missing_cache",
                    facet: "proof",
                    externalMarkup: {
                        prefer: [{ language: "markdown", display: "source" }]
                    }
                });
                return {
                    resolvedOk: resolved.ok,
                    resolvedReason: resolved.reason,
                    renderedOk: rendered.ok,
                    renderedReason: rendered.reason,
                    inertCodeOnlyOk: inertCodeOnly.ok,
                    inertCodeOnlyReason: inertCodeOnly.reason,
                    byAuthoredDefaultKey: byAuthoredDefault.ok ? byAuthoredDefault.key : null,
                    byAuthoredStatementKey: byAuthoredStatement.ok ? byAuthoredStatement.key : null,
                    externalStatementKey: externalStatement.ok ? externalStatement.key : null,
                    externalProofOk: externalProof.ok,
                    proofExternalFallbackOk: proofExternalFallback.ok,
                    proofExternalFallbackReason: proofExternalFallback.reason,
                    proofStatementSlotLeakOk: proofStatementSlotLeak.ok,
                    proofStatementSlotLeakReason: proofStatementSlotLeak.reason,
                    manifestStatus: preview.readManifestStatus(),
                    htmlCacheStatus: preview.readHtmlCacheStatus(),
                    html: host.innerHTML
                };
                """
            )
        )

        assert result["resolvedOk"] is False
        assert result["resolvedReason"] == "semantic-preview-body-missing"
        assert result["renderedOk"] is False
        assert result["renderedReason"] == "semantic-preview-body-missing"
        assert result["inertCodeOnlyOk"] is False
        assert result["inertCodeOnlyReason"] == "semantic-preview-body-missing"
        assert result["byAuthoredDefaultKey"] == "«E8-Lattice»--statement"
        assert result["byAuthoredStatementKey"] == "«E8-Lattice»--statement"
        assert result["externalStatementKey"] == "externalMarkup:semantic_only_external"
        assert result["externalProofOk"] is False
        assert result["proofExternalFallbackOk"] is False
        assert result["proofExternalFallbackReason"] == "external-markup-entry-missing"
        assert result["proofStatementSlotLeakOk"] is False
        assert result["proofStatementSlotLeakReason"] == "external-markup-missing"
        assert result["manifestStatus"]["state"] == "ready"
        assert result["htmlCacheStatus"]["state"] == "ready"
        assert "Preview body unavailable" in result["html"]
        assert "Preview HTML cache unavailable" not in result["html"]
        assert_no_runtime_errors(errors)

    def test_used_by_panel_loads_html_cache_backed_preview(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Preview-Relationships/")

        wrap = page.locator('.bp_wrapper[title="used_target"] .bp_relation_wrap').first
        expect(wrap).to_have_count(1)
        assert "bp_relation_preview_fallback_tpl" not in page.content()

        chip = wrap.locator(".bp_relation_chip").first
        payload = wrap.locator(":scope > script.bp-relation-entries")
        expect(payload).to_have_count(1)
        panel = open_relation_popup(page, chip)
        expect(payload).to_have_count(0)
        relation_list = panel.locator(".bp_relation_list")
        preview_surface = panel.locator(".bp_relation_preview")

        expect(panel.locator(":scope > .bp_preview_panel_header .bp_preview_panel_eyebrow")).to_have_text(re.compile(r"^Used by · \d+$"))
        # The header names only what the popup lists; the block it belongs to is the
        # one whose chip opened it, so only its label stays, as the tooltip.
        expect(panel.locator(":scope > .bp_preview_panel_header .bp_preview_panel_title")).to_have_text("")
        expect(
            panel.locator(":scope > .bp_preview_panel_header .bp_preview_panel_heading")
        ).to_have_attribute("title", "used_target")
        expect(
            relation_list.locator(":scope > .bp_relation_item.bp_relation_item_active")
        ).to_have_count(1)

        statement_item = relation_list.locator(
            ':scope > .bp_relation_item[data-bp-relation-preview-key="used_statement--statement"]'
        ).first
        expect(statement_item).to_be_visible()
        statement_item.hover()
        expect(statement_item).to_have_class(re.compile(r"bp_relation_item_active"))
        expect(statement_item.locator(".bp_relation_badge_statement")).to_have_text(
            "statement"
        )
        expect(
            statement_item.locator(".bp_relation_badge_origin_automatic")
        ).to_have_attribute("title", "Origin: automatic")
        expect(
            statement_item.locator(".bp_relation_badge_intent_technical")
        ).to_have_attribute("title", "Intent: technical")

        header_label = preview_surface.locator(".bp_relation_preview_label")
        expect(header_label).to_be_visible()
        expect(header_label).to_contain_text("used_statement")
        expect(header_label).to_have_attribute("href", re.compile(r"#--informal-preview-used_statement"))

        body = preview_surface.locator(".bp_relation_preview_body")
        page.wait_for_function(
            "(el) => !!el && el.innerHTML.includes('<p')",
            arg=body.element_handle(),
        )
        expect(preview_surface.locator(".bp_relation_preview_title")).to_have_text("Lemma 6.3")
        expect(body).to_contain_text("Statement depends on")
        # The popup fits its rows and first preview, well under the cap, and keeps that
        # height while rows swap the preview.
        page.wait_for_function("(el) => el.style.height !== ''", arg=panel.element_handle())
        fitted_height = panel.evaluate("el => el.getBoundingClientRect().height")
        assert fitted_height < 400, fitted_height

        proof_item = relation_list.locator(
            ':scope > .bp_relation_item[data-bp-relation-preview-key="used_proof--statement"]'
        ).first
        proof_item.hover()
        expect(proof_item).to_have_class(re.compile(r"bp_relation_item_active"))
        expect(proof_item.locator(".bp_relation_badge_proof")).to_have_text("proof")
        expect(
            proof_item.locator(".bp_relation_badge_intent_auxiliary")
        ).to_have_attribute("title", "Intent: auxiliary")
        expect(header_label).to_contain_text("used_proof")
        expect(header_label).to_have_attribute("href", re.compile(r"#--informal-preview-used_proof"))
        page.wait_for_function(
            "(el) => !!el && el.textContent.includes('Statement facet marker for preview relationships.')",
            arg=body.element_handle(),
        )
        expect(preview_surface.locator(".bp_relation_preview_title")).to_have_text("Theorem 6.4")
        expect(body).to_contain_text("Statement facet marker for preview relationships.")
        assert panel.evaluate("el => el.getBoundingClientRect().height") == fitted_height

        assert_no_runtime_errors(errors)

    def test_reference_popup_header_is_its_target(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Core-Previews/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        trigger = page.locator(
            '.bp_inline_preview_ref[data-bp-preview-header-label="preview_base"]'
        ).first
        trigger.scroll_into_view_if_needed()
        trigger.hover()

        panel = page.locator("#bp-inline-preview-panel")
        expect(panel).to_be_visible()
        # One line: the target's status mark and title, linked to the target, with its
        # label in the tooltip. No eyebrow, no visible label.
        header = panel.locator(":scope > .bp_preview_panel_header")
        expect(header.locator(".bp_preview_panel_eyebrow")).to_be_hidden()
        expect(header.locator(".bp_preview_panel_status")).to_be_visible()
        expect(header.locator(".bp_preview_panel_status")).to_have_attribute("title", re.compile(r"\w"))
        title = header.locator(".bp_preview_panel_title")
        expect(title).to_have_text("Definition 1.1")
        expect(title).to_have_attribute("title", "preview_base")
        expect(title.locator("a")).to_have_attribute(
            "href", re.compile(r"#--informal-preview-preview_base--statement$")
        )
        expect(header.locator(".bp_preview_panel_label")).to_have_count(0)
        assert header.evaluate("el => el.getBoundingClientRect().height") < 48

        assert_no_runtime_errors(errors)

    def test_source_header_chip_opens_source_preview(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Custom-Render-Client/")
        client = page.locator("#custom-render-client-example").first
        expect(client).to_have_attribute("data-bp-custom-client-status", "ready")

        statement = page.locator(
            '.bp_wrapper[title="custom_client_external_markdown_metadata"]'
        ).first
        source_slot = statement.locator(".bp_extra_slot_source").first
        chip = source_slot.locator(".bp_source_ref_chip").first
        expect(chip).to_have_text("source: Theorem 4.2")
        expect(statement.locator(".bp_caption").first).to_have_text("Theorem")
        expect(statement.locator(".bp_label").first).to_have_text("3.1")

        uses_chip = statement.locator(".bp_extra_slot_uses .bp_relation_chip").first
        source_box = require_box(chip)
        uses_box = require_box(uses_chip)
        source_bottom = source_box["y"] + source_box["height"]
        uses_bottom = uses_box["y"] + uses_box["height"]
        assert abs(source_bottom - uses_bottom) < 1

        panel = open_source_popup(page, chip)
        expect(panel).to_be_visible()
        # One line names the document; its spans follow with no card around them.
        expect(panel.locator(":scope > .bp_preview_panel_header .bp_preview_panel_eyebrow")).to_have_text("Source")
        expect(panel.locator(".bp_preview_panel_title")).to_have_text("Representation Theory")
        # The placement engine keeps the popup inside the viewport, beside its chip.
        panel_box = require_box(panel)
        viewport = page.viewport_size
        assert panel_box["x"] >= 0 and panel_box["x"] + panel_box["width"] <= viewport["width"]

        body = panel.locator(".bp_source_ref_panel_list").first
        expect(body.locator(".bp_source_ref_panel_document")).to_have_count(0)
        expect(body).to_contain_text("citation Theorem 4.2")
        expect(body).to_contain_text("anchor thm:custom-client")
        expect(body).to_contain_text("page 42")
        # The document's textRoot is in a GitHub checkout, so each text span links to its
        # lines at the checkout's commit.
        text_link = body.get_by_role("link", name="pages/page-42.md:10-12")
        expect(text_link).to_have_attribute(
            "href",
            re.compile(
                r"^https://github\.com/[^/]+/[^/]+/blob/[0-9a-f]{40}/"
                r"tests/test_blueprints/preview_runtime_showcase/source/pages/page-42\.md#L10-L12$"
            ),
        )
        expect(body).to_contain_text("source/pages/page-42.pdf")
        expect(body).to_contain_text("anchor itm:custom-client")
        expect(body).to_contain_text("custom-client.tex:80-82")
        expect(statement.locator(".bp_label").first).to_have_text("3.1")

        assert_no_runtime_errors(errors)

    def test_partially_cited_source_chip_keeps_all_regions(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Custom-Render-Client/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        statement = page.locator(
            '.bp_wrapper[title="custom_client_external_metadata_consumer"]'
        ).first
        source_slot = statement.locator(".bp_extra_slot_source").first
        chip = source_slot.locator(".bp_source_ref_chip").first
        expect(chip).to_have_text("source 1")
        panel = open_source_popup(page, chip)
        expect(panel).to_be_visible()
        body = panel.locator(".bp_source_ref_panel_list").first
        expect(body).to_contain_text("citation Remark A")
        expect(body).to_contain_text("page 42")
        expect(body).to_contain_text("page 43")
        text = body.inner_text()
        assert text.index("page 42") < text.index("page 43")
        assert_no_runtime_errors(errors)

    def _assert_single_use_popup(self, page: Page, slot, eyebrow: str) -> None:
        # One dependency opens the same popup as many, showing only its preview.
        chip = slot.locator(".bp_relation_chip").first
        expect(chip).to_have_text("uses 1")
        expect(slot.locator(".bp_inline_preview_ref")).to_have_count(0)
        panel = open_relation_popup(page, chip)
        expect(panel).to_be_visible()
        expect(panel).to_have_class(re.compile(r"bp_relation_panel_single"))
        expect(panel.locator(":scope > .bp_preview_panel_header .bp_preview_panel_eyebrow")).to_have_text(eyebrow)

        body = panel.locator(".bp_relation_preview_body")
        page.wait_for_function(
            "(el) => !!el && el.innerHTML.includes('<p')",
            arg=body.element_handle(),
        )
        expect(body).to_contain_text("Target statement with associated Lean code.")

        header_label = panel.locator(".bp_relation_preview_label")
        expect(header_label).to_be_visible()
        expect(header_label).to_contain_text("used_target")
        expect(header_label).to_have_attribute("href", re.compile(r"#--informal-preview-used_target"))

        page.keyboard.press("Escape")
        expect(panel).to_have_count(0)

    def test_uses_single_dependency_opens_one_row_popup(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Preview-Relationships/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        slot = page.locator('.bp_wrapper[title="used_statement"] .bp_extra_slot_uses').first
        self._assert_single_use_popup(page, slot, "Statement uses · 1")
        assert_no_runtime_errors(errors)

    def test_proof_uses_single_dependency_opens_from_proof_header(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Preview-Relationships/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        statement = page.locator(
            '.bp_wrapper.bp_kind_theorem_wrapper[title="used_proof"]'
        ).first
        statement_uses = statement.locator(".bp_extra_slot_uses .bp_relation_chip").first
        expect(statement_uses).to_have_text("uses 0")

        proof = page.locator('.bp_wrapper.bp_kind_proof_wrapper[title="used_proof"]').first
        expect(proof.locator(".bp_extra_slot_used_by")).to_have_count(0)
        expect(proof.locator(".bp_extra_slot_code")).to_have_count(0)
        self._assert_single_use_popup(page, proof.locator(".bp_extra_slot_uses").first, "Proof uses · 1")
        assert_no_runtime_errors(errors)

    def test_proof_uses_multiple_dependencies_loads_panel_previews(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Preview-Relationships/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        statement = page.locator(
            '.bp_wrapper.bp_kind_theorem_wrapper[title="used_proof_panel"]'
        ).first
        statement_uses_chip = statement.locator(".bp_extra_slot_uses .bp_relation_chip").first
        expect(statement_uses_chip).to_have_text("uses 0")

        proof = page.locator(
            '.bp_wrapper.bp_kind_proof_wrapper[title="used_proof_panel"]'
        ).first
        slot = proof.locator(".bp_extra_slot_uses").first
        wrap = slot.locator(".bp_relation_wrap").first
        expect(wrap).to_have_count(1)
        expect(slot.locator(".bp_inline_preview_ref")).to_have_count(0)

        chip = wrap.locator("button.bp_relation_chip").first
        expect(chip).to_have_text("uses 2")
        statement_uses_box = require_box(statement_uses_chip)
        chip_box = require_box(chip)
        assert abs(statement_uses_box["x"] - chip_box["x"]) < 1
        assert abs(text_baseline(proof.locator(".bp_caption").first) - text_baseline(chip)) < 1
        panel = open_relation_popup(page, chip)
        expect(panel.locator(":scope > .bp_preview_panel_header .bp_preview_panel_eyebrow")).to_have_text("Proof uses · 2")
        # Every row is a proof use, so rows do not repeat the proof badge.
        expect(panel.locator(".bp_relation_badge_proof")).to_have_count(0)

        header_label = panel.locator(".bp_relation_preview_label")
        expect(header_label).to_be_visible()
        expect(header_label).to_contain_text("used_target")
        expect(header_label).to_have_attribute("href", re.compile(r"#--informal-preview-used_target"))

        body = panel.locator(".bp_relation_preview_body")
        page.wait_for_function(
            "(el) => !!el && el.textContent.includes('Target statement with associated Lean code.')",
            arg=body.element_handle(),
        )

        second_item = panel.locator(".bp_relation_item").nth(1)
        second_item.hover()
        expect(second_item).to_have_class(re.compile(r"bp_relation_item_active"))
        expect(header_label).to_contain_text("used_aux_target")
        expect(header_label).to_have_attribute("href", re.compile(r"#--informal-preview-used_aux_target"))
        page.wait_for_function(
            "(el) => !!el && el.textContent.includes('Auxiliary target statement for multi-use proof previews.')",
            arg=body.element_handle(),
        )

        assert_no_runtime_errors(errors)

    def test_grouped_statement_and_proof_uses_columns_align(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Preview-Relationships/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        statement = page.locator(
            '.bp_wrapper.bp_kind_theorem_wrapper[title="used_grouped_proof_panel"]'
        ).first
        expect(statement.locator(".bp_extra_slot_group .bp_relation_chip").first).to_have_text(
            "Preview relation group."
        )
        statement_uses_chip = statement.locator(".bp_extra_slot_uses .bp_relation_chip").first
        expect(statement_uses_chip).to_have_text("uses 0")
        expect(statement.locator(".bp_extra_slot_used_by .bp_relation_chip").first).to_have_text(
            "used by 1"
        )
        expect(statement.locator(".bp_extra_slot_code .bp_code_link")).to_have_count(1)

        proof = page.locator(
            '.bp_wrapper.bp_kind_proof_wrapper[title="used_grouped_proof_panel"]'
        ).first
        expect(proof.locator(".bp_extra_slot_group")).to_have_count(0)
        expect(proof.locator(".bp_extra_slot_used_by")).to_have_count(0)
        expect(proof.locator(".bp_extra_slot_code")).to_have_count(0)

        chip = proof.locator(".bp_extra_slot_uses .bp_relation_chip").first
        expect(chip).to_have_text("uses 2")

        group_box = require_box(statement.locator(".bp_extra_slot_group").first)
        statement_uses_box = require_box(statement_uses_chip)
        used_by_box = require_box(statement.locator(".bp_extra_slot_used_by").first)
        code_box = require_box(statement.locator(".bp_extra_slot_code").first)
        proof_uses_box = require_box(chip)

        assert group_box["x"] < statement_uses_box["x"] < used_by_box["x"] < code_box["x"]
        assert abs(statement_uses_box["x"] - proof_uses_box["x"]) < 1
        assert abs(text_baseline(proof.locator(".bp_caption").first) - text_baseline(chip)) < 1

        assert_no_runtime_errors(errors)

    def test_closing_every_popup_cancels_a_popup_still_loading(self, server: str, page: Page):
        """A popup whose content is still loading when every popup is closed, as Slides
        do on each slide change, stays closed when the content arrives."""
        errors = record_runtime_errors(page)
        held = []
        page.route("**/-verso-data/blueprint-html-cache.json", lambda route: held.append(route))
        page.goto(f"{server}/Blueprint-Summary/")
        wait_for_blueprint_render_api(page)
        page.locator(".bp_summary[data-bp-template-preview-bound='1']").wait_for()
        page.locator("details").evaluate_all("els => els.forEach(el => { el.open = true; })")

        trigger = page.locator(
            '.bp_summary_item_head '
            '.bp_summary_preview_wrap_active'
            '[data-bp-preview-key="externalMarkup:custom_client_external_markdown"]'
        ).first
        trigger.scroll_into_view_if_needed()
        trigger.hover()
        for _ in range(50):
            if held:
                break
            page.wait_for_timeout(100)
        assert held, "the popup must be waiting on the preview cache"

        page.evaluate(blueprint_render_api_script("api.hidePreviewSurfaces(document); return true;"))
        for route in held:
            route.continue_()
        page.wait_for_timeout(800)

        # The pointer never left the trigger, so only the dismissal keeps it closed.
        expect(page.locator(".bp_summary_preview_panel:not([hidden])")).to_have_count(0)
        assert_no_runtime_errors(errors)

    def test_bibliography_hover_does_not_throw_and_opens_panel(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Inline-Hover-Previews/")

        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        trigger = page.locator(
            '.bp_inline_preview_ref[data-bp-preview-title="Bibliography: preview.showcase.cite"]'
        ).first
        expect(trigger).to_have_count(1)
        assert "bp_inline_preview_tpl" not in page.content()

        trigger.hover()

        panel = page.locator("#bp-inline-preview-panel")
        expect(panel).to_be_visible()
        body = panel.locator(".bp_preview_panel_body")
        expect(body).to_contain_text("Preview showcase citation")
        expect(body).to_contain_text("Locator")

        assert_no_runtime_errors(errors)

    def test_nested_inline_subhover_uses_child_panel(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Inline-Hover-Previews/")

        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        outer = page.locator(
            '.bp_inline_preview_ref[data-bp-preview-key="nested_outer--statement"]'
        ).first
        expect(outer).to_have_count(1)

        outer.hover()

        main_panel = page.locator("#bp-inline-preview-panel")
        expect(main_panel).to_be_visible()

        nested = main_panel.locator(
            '.bp_preview_panel_body .bp_inline_preview_ref[data-bp-preview-key="nested_inner--statement"]'
        ).first
        expect(nested).to_have_count(1)

        nested.hover()

        child_panel = page.locator("#bp-inline-preview-child-panel")
        expect(child_panel).to_be_visible()
        expect(child_panel.locator(".bp_preview_panel_body")).to_contain_text(
            "Nested inner preview definition."
        )
        expect(main_panel.locator(".bp_preview_panel_body")).to_contain_text(
            "Outer theorem refers to"
        )

        assert_no_runtime_errors(errors)

    def test_page_ui_hash_opens_closed_details_on_load_and_hashchange(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        vir_requests: list[str] = []

        def track_vir(req):
            if "/-verso-data/vir/" in req.url:
                vir_requests.append(req.url)

        page.on("request", track_vir)
        try:
            # 1. Dynamic hashchange opens nested closed <details> synchronously in plain JS
            #    (including percent-encoded Unicode IDs) with ZERO `/vir/` requests.
            page.goto(f"{server}/Preview-Relationships/")
            page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
            page.evaluate("""() => {
                const outer = document.createElement('details');
                outer.id = 'bp-hash-test-outer';
                const outerSummary = document.createElement('summary');
                outerSummary.textContent = 'Outer folded section';
                const details = document.createElement('details');
                details.id = 'bp-hash-test-details';
                const summary = document.createElement('summary');
                summary.textContent = 'Folded section';
                const target = document.createElement('span');
                target.id = '«hash-test»--target';
                target.textContent = 'Encoded anchor target';
                details.append(summary, target);
                outer.append(outerSummary, details);
                document.body.appendChild(outer);
            }""")
            outer = page.locator("#bp-hash-test-outer")
            details = page.locator("#bp-hash-test-details")
            assert outer.evaluate("el => el.open") is False
            assert details.evaluate("el => el.open") is False
            page.evaluate("() => { window.location.hash = '#' + encodeURIComponent('«hash-test»--target'); }")
            expect(outer).to_have_js_property("open", True)
            expect(details).to_have_js_property("open", True)
            assert vir_requests == [], f"hashchange must not wake VIR, got: {vir_requests}"

            # 2. Initial page load with a percent-encoded fragment targeting a nested closed
            #    <details> opens both automatically with ZERO `/vir/` requests.
            def inject_closed_details(route):
                resp = route.fetch()
                body = resp.text().replace(
                    "</body>",
                    '<details id="bp-initial-hash-outer"><summary>Outer</summary>'
                    '<details id="bp-initial-hash-details"><summary>Folded</summary>'
                    '<span id="«initial-hash»--target">Initial target</span></details></details></body>',
                )
                route.fulfill(response=resp, body=body)

            page.route("**/Preview-Relationships/", inject_closed_details)
            try:
                page.goto("about:blank")
                page.goto(f"{server}/Preview-Relationships/#%C2%ABinitial-hash%C2%BB--target")
                page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
                expect(page.locator("#bp-initial-hash-outer")).to_have_js_property("open", True)
                expect(page.locator("#bp-initial-hash-details")).to_have_js_property("open", True)
                assert vir_requests == [], f"initial #fragment load must not wake VIR, got: {vir_requests}"
            finally:
                page.unroute("**/Preview-Relationships/", inject_closed_details)
        finally:
            page.remove_listener("request", track_vir)
        assert_no_runtime_errors(errors)

    def test_page_ui_pagehide_runs_before_dispose_in_lifo_order_before_program_dispose(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Preview-Relationships/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        chip = page.locator(
            '.bp_wrapper[title="used_target"] .bp_extra_slot_used_by .bp_relation_chip'
        ).first
        panel = open_relation_popup(page, chip)
        expect(panel).to_be_visible()
        expect(chip).to_have_attribute("aria-expanded", "true")

        # Register a React-portal-like hook after PageUi mounted; it must run BEFORE
        # PageUi's controller dispose and BEFORE program.dispose() on non-persisted pagehide.
        result = page.evaluate("""async () => {
            const client = await import('/-verso-data/Commands/blueprint-vir-client.mjs');
            const pageUi = await import('/-verso-data/Commands/page-ui-vir.mjs');
            const events = [];
            const unregisterIgnored = client.registerBeforeProgramDispose(() => {
                events.push('should-not-run');
            });
            unregisterIgnored();
            client.registerBeforeProgramDispose(() => {
                // While this LIFO hook runs, PageUi and the VIR program are still alive.
                const cur = pageUi.currentPageUi();
                const stillAlive = Boolean(cur && cur.controller && cur.program);
                let canCallVir = false;
                if (stillAlive) {
                    const html = pageUi.previewMessageHtmlViaVir({ title: 'ok' });
                    canCallVir = typeof html === 'string' && html.includes('ok');
                }
                events.push({ step: 'inner-hook', stillAlive, canCallVir });
            });

            // Persisted pagehide (bfcache) must NOT tear down PageUi or the VIR program.
            window.dispatchEvent(new PageTransitionEvent('pagehide', { persisted: true }));
            const aliveAfterPersisted = Boolean(pageUi.currentPageUi());

            // Non-persisted pagehide triggers single-owner LIFO teardown.
            window.dispatchEvent(new PageTransitionEvent('pagehide', { persisted: false }));
            const aliveAfterDispose = Boolean(pageUi.currentPageUi());

            let postDisposeRejected = false;
            try {
                await client.getBlueprintProgram();
            } catch (_err) {
                postDisposeRejected = true;
            }
            return { events, aliveAfterPersisted, aliveAfterDispose, postDisposeRejected };
        }""")
        assert result["aliveAfterPersisted"] is True
        assert result["aliveAfterDispose"] is False
        assert result["postDisposeRejected"] is True
        assert result["events"] == [{"step": "inner-hook", "stillAlive": True, "canCallVir": True}]
        expect(page.locator(".bp_preview_panel.bp_relation_panel")).to_have_count(0)
        expect(chip).to_have_attribute("aria-expanded", "false")
        assert_no_runtime_errors(errors)

    def test_page_ui_dispose_detaches_listeners_and_remounts_cleanly(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Preview-Relationships/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        chip = page.locator(
            '.bp_wrapper[title="used_target"] .bp_extra_slot_used_by .bp_relation_chip'
        ).first
        panel = open_relation_popup(page, chip)
        expect(panel).to_be_visible()
        expect(chip).to_have_attribute("aria-expanded", "true")

        # Disposing closes active popups, removes built relation panels, and detaches listeners.
        page.evaluate("""async () => {
            const mod = await import('/-verso-data/Commands/page-ui-vir.mjs');
            mod.disposePageUi();
        }""")
        expect(page.locator(".bp_preview_panel.bp_relation_panel")).to_have_count(0)
        expect(chip).to_have_attribute("aria-expanded", "false")

        # Clicking after dispose must NOT reopen a popup (all listeners detached).
        second_chip = page.locator(
            '.bp_wrapper[title="used_statement"] .bp_extra_slot_uses .bp_relation_chip'
        ).first
        second_chip.click()
        page.wait_for_timeout(200)
        expect(page.locator(".bp_preview_panel.bp_relation_panel:not([hidden])")).to_have_count(0)

        # Remounting re-binds cleanly and relation popups work again.
        page.evaluate("""async () => {
            const mod = await import('/-verso-data/Commands/page-ui-vir.mjs');
            await mod.ensurePageUiMounted();
        }""")
        reopened = open_relation_popup(page, second_chip)
        expect(reopened).to_be_visible()
        expect(second_chip).to_have_attribute("aria-expanded", "true")
        assert_no_runtime_errors(errors)
