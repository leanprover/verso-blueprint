import json
import re
import urllib.request

from playwright.sync_api import expect, Locator, Page

from support import (
    assert_no_runtime_errors,
    blueprint_render_api_script,
    open_relation_popup,
    open_source_popup,
    preview_body_texts,
    record_runtime_errors,
    wait_for_blueprint_render_api,
)


def preview_store_script(body: str) -> str:
    return blueprint_render_api_script("""
        const { createBlueprintDataApi } = await import(
            new URL("-verso-data/Commands/preview-runtime-data.mjs", document.baseURI).href
        );
        const { resolveBlueprintPreview } = await import(
            new URL("-verso-data/Commands/preview-runtime-render.mjs", document.baseURI).href
        );
    """ + body)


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
        assert all(message == "Blueprint HTML cache entry 0 (target) has empty html"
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
        # The available row is typed prose, which never needs the HTML cache.
        assert cache_requests == []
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
            blueprint_render_api_script("return api.dataApi.readHtmlCacheStatus();")
        )
        assert attempts["count"] == 0
        assert status["state"] == "idle"

        used_by_wrap.locator(".bp_relation_chip").first.click()
        page.locator(".bp_preview_panel.bp_relation_panel:not([hidden])").wait_for()
        page.evaluate(
            blueprint_render_api_script(
                """
                const deadline = Date.now() + 10000;
                while (api.dataApi.readHtmlCacheStatus().state !== "ready") {
                    if (Date.now() > deadline) {
                        throw new Error(
                            "Timed out waiting for HTML cache ready: " +
                            JSON.stringify(api.dataApi.readHtmlCacheStatus())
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
                await api.dataApi.loadHtmlCacheEntry("used_source--statement");
                return api.dataApi.readHtmlCacheStatus();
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

    def test_exact_preview_keys_keep_statement_and_proof_previews_distinct(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Preview-Relationships/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        statement_text, proof_text = preview_body_texts(
            page, ["preview_facets--statement", "preview_facets--proof"]
        )
        assert "Statement facet marker" in statement_text
        assert "Proof facet marker" in proof_text
        assert "Proof facet marker" not in statement_text
        previews = page.evaluate(
            blueprint_render_api_script(
                """
                const entry = async key => {
                    const found = await api.dataApi.loadManifestEntry(key);
                    return { label: found.label, facet: found.facet, href: found.href };
                };
                return {
                    statement: await entry("preview_facets--statement"),
                    proof: await entry("preview_facets--proof")
                };
                """
            )
        )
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
            preview_store_script(
                """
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
                    labelStatement: resolutionSnapshot(await api.dataApi.resolveLabel("preview_facets")),
                    labelProof: resolutionSnapshot(await api.dataApi.resolveLabel("preview_facets", { facet: "proof" })),
                    missingLabel: resolutionSnapshot(await api.dataApi.resolveLabel("missing_preview_runtime_label")),
                    declaration: resolutionSnapshot(await api.dataApi.resolveDeclaration("Nat.add")),
                    missingDeclaration: resolutionSnapshot(
                        await api.dataApi.resolveDeclaration("Missing.Declaration.For.Runtime")
                    ),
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

        assert_no_runtime_errors(errors)

    def test_preview_store_requires_manifest_source_location(
        self, server: str, page: Page
    ):
        page.goto(f"{server}/Source-Metadata/")

        result = page.evaluate(
            preview_store_script(
                """
                const data = createBlueprintDataApi({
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

    def test_preview_store_rejects_invalid_group_catalogs(
        self, server: str, page: Page
    ):
        page.goto(f"{server}/Source-Metadata/")

        result = page.evaluate(
            preview_store_script(
                """
                async function loadStatus(payload) {
                    const data = createBlueprintDataApi({
                        fetchJson(url) {
                            if (url.endsWith("blueprint-manifest.json")) {
                                return Promise.resolve(payload);
                            }
                            throw new Error("Unexpected custom loader URL: " + url);
                        }
                    });
                    await data.loadManifest();
                    return {
                        state: data.readManifestStatus().state,
                        message: data.readManifestStatus().lastError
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
                                realizations: { realizations: [], links: [], views: [], proofTargets: [], prerequisites: [] },
                                assessment: null
                            }));
                    return { nodes: resolvedNodes, previews, groups };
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
                    realizations: { realizations: [], links: [], views: [], proofTargets: [], prerequisites: [] },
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
                    missing: { previews: [] },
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
                    omittedNodes: { previews: [entry], groups: [group] },
                    nullNodes: { nodes: null, previews: [entry], groups: [group] },
                    objectNodes: { nodes: {}, previews: [entry], groups: [group] },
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
        assert "missing groups array" in result["missing"]["message"]
        assert result["valid"]["state"] == "ready"
        assert result["validExternal"]["state"] == "ready"
        assert result["bodylessMember"]["state"] == "ready"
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

    def test_preview_stores_resolve_source_documents_from_manifest(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Source-Metadata/")

        result = page.evaluate(
            preview_store_script(
                """
                const dataCalls = [];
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
                };
                const data = createBlueprintDataApi({
                    fetchJson(url) {
                        dataCalls.push(url);
                        return manifestPayload;
                    }
                });
                const entry = await data.loadManifestEntry("sample_node--statement");
                const sourceDocument = await data.loadSourceDocument(entry.sources[0].document);
                const sameDocument = await data.loadSourceDocument("paper");
                const missingDocument = await data.loadSourceDocument("missing");
                const emptyDocument = await data.loadSourceDocument("");
                const sourceMetadata = await data.resolveSourceMetadata(
                    "sample_node--statement"
                );
                const manifest = await data.loadManifest();
                return {
                    dataCalls: dataCalls.length,
                    manifestSize: manifest.size,
                    sourceDocumentId: sourceDocument && sourceDocument.id,
                    sourceDocumentTitle: sourceDocument && sourceDocument.title,
                    sourceDocumentPdf: sourceDocument && sourceDocument.pdf,
                    entrySourceDocument: entry && entry.sources[0].document,
                    sameObject: sourceDocument === sameDocument,
                    missingDocument,
                    emptyDocument,
                    dataHasSourceMetadataResolver:
                        typeof data.resolveSourceMetadata === "function",
                    dataSourceMetadataOk: sourceMetadata.ok,
                    dataSourceMetadataDocumentTitle: sourceMetadata.sources[0].document.title,
                    dataSourceMetadataSpans: sourceMetadata.sources[0].spans,
                };
                """
            )
        )

        assert result["dataCalls"] == 1
        assert result["manifestSize"] == 1
        assert result["sourceDocumentId"] == "paper"
        assert result["sourceDocumentTitle"] == "Representation Theory"
        assert result["sourceDocumentPdf"] == "source/paper.pdf"
        assert result["entrySourceDocument"] == "paper"
        assert result["sameObject"] is True
        assert result["missingDocument"] is None
        assert result["emptyDocument"] is None
        assert result["dataHasSourceMetadataResolver"] is True
        assert result["dataSourceMetadataOk"] is True
        assert result["dataSourceMetadataDocumentTitle"] == "Representation Theory"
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
        assert result["dataSourceMetadataSpans"] == expected_spans
        assert_no_runtime_errors(errors)

    def test_preview_store_resolves_source_metadata(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Source-Metadata/")

        result = page.evaluate(
            preview_store_script(
                """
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
                };
                const preview = createBlueprintDataApi({
                    fetchJson(url) {
                        calls.push(url);
                        return manifestPayload;
                    }
                });

                const native = await preview.resolveSourceMetadata(
                    "sample_node--statement"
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
                    key: "sample_node--statement",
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
            preview_store_script(
                """
                // Typed prose never reads the HTML cache: retry with a rendered fragment.
                let previewKey = "";
                for (const trigger of document.querySelectorAll(
                    ".bp_summary_preview_wrap_active[data-bp-preview-key]"
                )) {
                    const key = (trigger.getAttribute("data-bp-preview-key") || "").trim();
                    const entry = await api.dataApi.loadManifestEntry(key);
                    if (entry && !entry.typedBody) { previewKey = key; break; }
                }
                const first = await resolveBlueprintPreview(previewKey, api.dataApi);
                const statusAfterFirst = api.dataApi.readHtmlCacheStatus();
                const firstHtml = first.diagnosticHtml;
                const second = await resolveBlueprintPreview(previewKey, api.dataApi);
                const statusAfterSecond = api.dataApi.readHtmlCacheStatus();
                return {
                    previewKey: previewKey,
                    firstOk: first.ok,
                    firstReason: first.reason,
                    firstHtml: firstHtml,
                    secondOk: second.ok,
                    secondReason: second.reason,
                    secondHtml: second.html,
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
        assert cache["secondHtml"].strip()
        assert cache["statusAfterSecond"]["state"] == "ready"
        assert cache["statusAfterSecond"]["attempts"] >= 2
        assert attempts["count"] > 1
        assert_no_runtime_errors(errors)

    def test_semantic_only_external_markup_preview_has_explicit_reason(
        self, server: str, page: Page
    ):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Source-Metadata/")

        result = page.evaluate(
            preview_store_script(
                """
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
                };
                const htmlCachePayload = {
                    entries: []
                };
                const preview = createBlueprintDataApi({
                    fetchJson(url) {
                        return String(url).includes("blueprint-html-cache.json")
                            ? htmlCachePayload
                            : manifestPayload;
                    }
                });
                const key = "externalMarkup:semantic_only_external";
                const resolved = await resolveBlueprintPreview(key, preview);
                const emptyCodeGroup = await resolveBlueprintPreview("«E8-Lattice»--statement", preview);
                const byAuthoredDefault = await preview.resolveLabel("E8-Lattice");
                const byAuthoredStatement = await preview.resolveLabel("E8-Lattice", { facet: "statement" });
                const externalStatement = await preview.resolveLabel("semantic_only_external", { facet: "statement" });
                const externalProof = await preview.resolveLabel("semantic_only_external", { facet: "proof" });
                return {
                    resolvedOk: resolved.ok,
                    resolvedReason: resolved.reason,
                    emptyCodeGroupOk: emptyCodeGroup.ok,
                    emptyCodeGroupReason: emptyCodeGroup.reason,
                    byAuthoredDefaultKey: byAuthoredDefault.ok ? byAuthoredDefault.key : null,
                    byAuthoredStatementKey: byAuthoredStatement.ok ? byAuthoredStatement.key : null,
                    externalStatementKey: externalStatement.ok ? externalStatement.key : null,
                    externalProofOk: externalProof.ok,
                    manifestStatus: preview.readManifestStatus(),
                    htmlCacheStatus: preview.readHtmlCacheStatus(),
                    html: resolved.diagnosticHtml
                };
                """
            )
        )

        assert result["resolvedOk"] is False
        assert result["resolvedReason"] == "semantic-preview-body-missing"
        assert result["emptyCodeGroupOk"] is False
        assert result["emptyCodeGroupReason"] == "semantic-preview-body-missing"
        assert result["byAuthoredDefaultKey"] == "«E8-Lattice»--statement"
        assert result["byAuthoredStatementKey"] == "«E8-Lattice»--statement"
        assert result["externalStatementKey"] == "externalMarkup:semantic_only_external"
        assert result["externalProofOk"] is False
        assert result["manifestStatus"]["state"] == "ready"
        assert result["htmlCacheStatus"]["state"] == "ready"
        assert "Preview body unavailable" in result["html"]
        assert "Preview HTML cache unavailable" not in result["html"]
        assert_no_runtime_errors(errors)

    def test_relation_panel_fits_after_keyboard_open(self, server: str, page: Page):
        page.goto(f"{server}/Preview-Relationships/")
        page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
        chip = page.locator('.bp_wrapper[title="used_target"] .bp_relation_wrap .bp_relation_chip').first
        chip.press("Enter")
        panel = page.locator(".bp_relation_panel")
        expect(panel.locator(".bp_relation_target:focus")).to_have_count(1)
        expect(panel).to_have_attribute("style", re.compile(r"(?:^|; )height: [1-9]"))

    def test_relation_panel_fits_after_early_row_switch(self, server: str, page: Page):
        page.goto(f"{server}/Preview-Relationships/")
        page.evaluate(blueprint_render_api_script("await api.mountPageUi();"))
        chip = page.locator('.bp_wrapper[title="used_target"] .bp_relation_wrap .bp_relation_chip').first
        # Switch rows in the same turn, before the initial preview can commit.
        chip.evaluate("""chip => {
            chip.dispatchEvent(new MouseEvent("click", {bubbles: true, detail: 1}));
            document.querySelector('.bp_relation_panel [data-bp-relation-preview-key="used_proof--statement"]')
                .dispatchEvent(new MouseEvent("mousemove"));
        }""")
        panel = page.locator(".bp_relation_panel")
        body = panel.locator(".bp_relation_preview_body")
        expect(body).to_contain_text("Statement facet marker for preview relationships.")
        expect(panel).to_have_attribute("style", re.compile(r"(?:^|; )height: [1-9]"))
        # When fitting the panel moves a different row under a still pointer,
        # mouseenter alone must not replace the selection. Keyboard focus can.
        other = panel.locator('[data-bp-relation-preview-key="used_statement--statement"]')
        other.dispatch_event("mouseenter")
        expect(body).to_contain_text("Statement facet marker for preview relationships.")
        other.locator("a.bp_relation_target").focus()
        expect(body).to_contain_text("Statement depends on")
        page.keyboard.press("Escape")
        expect(panel).to_be_hidden()
        expect(body).to_be_empty()

    def test_used_by_panel_switches_previews_at_fixed_height(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Preview-Relationships/")

        wrap = page.locator('.bp_wrapper[title="used_target"] .bp_relation_wrap').first
        expect(wrap).to_have_count(1)
        assert "bp_relation_preview_fallback_tpl" not in page.content()

        chip = wrap.locator(".bp_relation_chip").first
        payload = wrap.locator(":scope > script.bp-relation-entries")
        expect(payload).to_have_count(1)
        panel = open_relation_popup(page, chip)
        expect(payload).to_have_count(1)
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
        page.goto(f"{server}/Source-Metadata/")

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
        page.goto(f"{server}/Source-Metadata/")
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

    def test_prose_popups_render_typed_bodies_without_the_html_cache(self, server: str, page: Page):
        """Prose popups and their nested triggers come from typed bodies, not cached HTML."""
        errors = record_runtime_errors(page)
        requests: list[str] = []
        page.on("request", lambda req: requests.append(req.url))
        page.route("**/blueprint-html-cache.json", lambda route: route.fulfill(status=404, body="unused"))
        page.goto(f"{server}/Inline-Hover-Previews/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        page.locator('.bp_inline_preview_ref[data-bp-preview-key="nested_outer--statement"]').first.hover()
        main_body = page.locator("#bp-inline-preview-panel .bp_preview_panel_body")
        expect(main_body).to_contain_text("Outer theorem refers to")
        nested = main_body.locator('.bp_inline_preview_ref[data-bp-preview-key="nested_inner--statement"]').first
        expect(nested).to_have_attribute("data-bp-preview-id", re.compile(r"^bp-uses-"))
        expect(nested.locator("a")).to_have_attribute("href", re.compile(r"nested_inner"))

        nested.hover()
        child_body = page.locator("#bp-inline-preview-child-panel .bp_preview_panel_body")
        expect(child_body).to_contain_text("Nested inner preview definition.")
        assert any("/bodies/" in u for u in requests), requests
        assert not any("blueprint-html-cache.json" in u for u in requests), requests
        assert_no_runtime_errors(errors)

    def test_relation_and_template_previews_render_typed_prose_without_the_html_cache(
        self, server: str, page: Page
    ):
        """Relation panels and summary template previews read typed prose, never cached HTML."""
        errors = record_runtime_errors(page)
        requests: list[str] = []
        page.on("request", lambda req: requests.append(req.url))
        page.route("**/blueprint-html-cache.json", lambda route: route.fulfill(status=404, body="unused"))
        page.goto(f"{server}/Inline-Hover-Previews/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        chip = page.locator('.bp_wrapper[title="nested_outer"] .bp_extra_slot_uses .bp_relation_chip').first
        panel = open_relation_popup(page, chip)
        expect(panel.locator(".bp_relation_preview_body")).to_contain_text("Nested inner preview definition.")
        page.keyboard.press("Escape")

        page.goto(f"{server}/Blueprint-Summary/")
        page.locator(".bp_summary[data-bp-template-preview-bound='1']").wait_for()
        page.locator("details").evaluate_all("els => els.forEach(el => { el.open = true; })")
        trigger = page.locator(
            '.bp_summary_preview_wrap_active[data-bp-preview-key="nested_inner--statement"]'
        ).first
        trigger.scroll_into_view_if_needed()
        trigger.hover()
        template_panel = page.locator(".bp_summary_preview_panel:not([hidden])").first
        expect(template_panel.locator(".bp_preview_panel_body")).to_contain_text(
            "Nested inner preview definition."
        )
        assert any("/bodies/" in u for u in requests), requests
        assert not any("blueprint-html-cache.json" in u for u in requests), requests
        assert_no_runtime_errors(errors)

    def test_typed_prose_popup_reports_a_missing_body_without_the_html_cache(self, server: str, page: Page):
        """A typed prose entry has no HTML recovery path: a missing body is a diagnostic."""
        errors = record_runtime_errors(page)
        requests: list[str] = []
        page.on("request", lambda req: requests.append(req.url))
        page.route("**/bodies/*.json", lambda route: route.fulfill(status=404, body="missing"))
        page.goto(f"{server}/Inline-Hover-Previews/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        page.locator('.bp_inline_preview_ref[data-bp-preview-key="nested_outer--statement"]').first.hover()
        body = page.locator("#bp-inline-preview-panel .bp_preview_panel_body")
        expect(body.locator('[data-bp-preview-message="error"]')).to_contain_text("Preview unavailable")
        expect(body).to_contain_text("nested_outer--statement")
        expect(body).not_to_contain_text("Outer theorem refers to")
        assert any("/bodies/" in u for u in requests), requests
        assert not any("blueprint-html-cache.json" in u for u in requests), requests
        assert_no_runtime_errors(errors)

    def test_typed_prose_popup_keeps_verso_section_links(self, server: str, page: Page):
        """An ordinary Verso section reference stays a working link in a typed body."""
        errors = record_runtime_errors(page)
        requests: list[str] = []
        page.on("request", lambda req: requests.append(req.url))
        page.goto(f"{server}/Inline-Hover-Previews/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        page.locator('.bp_inline_preview_ref[data-bp-preview-key="typed_section_link--statement"]').first.hover()
        body = page.locator("#bp-inline-preview-panel .bp_preview_panel_body")
        link = body.locator("a", has_text="nested heading example")
        expect(link).to_have_attribute("href", re.compile(r"#issue-130-external-decl-heading-repro$"))
        link.click()
        page.wait_for_url(re.compile(r"#issue-130-external-decl-heading-repro$"))
        expect(page.locator("#issue-130-external-decl-heading-repro")).to_be_attached()
        assert any("/bodies/" in u for u in requests), requests
        assert not any("blueprint-html-cache.json" in u for u in requests), requests
        assert_no_runtime_errors(errors)

    def test_typed_prose_popup_trims_edge_margins(self, server: str, page: Page):
        """A typed prose body trims top/bottom margins at the preview panel edges."""
        errors = record_runtime_errors(page)
        page.goto(f"{server}/Inline-Hover-Previews/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        page.locator('.bp_inline_preview_ref[data-bp-preview-key="nested_outer--statement"]').first.hover()
        bare = page.locator("#bp-inline-preview-panel .bp_preview_panel_body > :first-child > .vir-verso-bare")
        expect(bare).to_be_visible()
        margins = bare.evaluate("""el => {
            const first = el.firstElementChild;
            const last = el.lastElementChild;
            return {
                firstTag: first ? first.tagName : null,
                lastTag: last ? last.tagName : null,
                marginTop: first ? getComputedStyle(first).marginTop : null,
                marginBottom: last ? getComputedStyle(last).marginBottom : null,
            };
        }""")
        assert margins["firstTag"] == "P", margins
        assert margins["lastTag"] == "P", margins
        assert margins["marginTop"] == "0px", margins
        assert margins["marginBottom"] == "0px", margins
        assert_no_runtime_errors(errors)

    def test_prose_with_unsupported_extensions_keeps_its_rendered_fragment(self, server: str, page: Page):
        """Prose the browser cannot render faithfully has no typed body and uses native HTML."""
        errors = record_runtime_errors(page)
        requests: list[str] = []
        page.on("request", lambda req: requests.append(req.url))
        page.goto(f"{server}/Inline-Hover-Previews/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()

        page.locator('.bp_inline_preview_ref[data-bp-preview-key="typed_native_only--statement"]').first.hover()
        body = page.locator("#bp-inline-preview-panel .bp_preview_panel_body")
        # Verso's index role renders no visible text in native HTML either.
        expect(body).to_contain_text("keeps its rendered body")
        assert any("blueprint-html-cache.json" in u for u in requests), requests
        assert not any("/bodies/" in u for u in requests), requests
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
            const { blueprintPageRuntime } = await import('/-verso-data/blueprint-page-runtime.mjs');
            await blueprintPageRuntime.mountPageUi();
        }""")
        reopened = open_relation_popup(page, second_chip)
        expect(reopened).to_be_visible()
        expect(second_chip).to_have_attribute("aria-expanded", "true")
        assert_no_runtime_errors(errors)
