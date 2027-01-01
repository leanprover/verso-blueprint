import json
import os
import re
import shutil
import subprocess
import tempfile
import urllib.request
from pathlib import Path

import pytest
from playwright.sync_api import Page, expect

from conftest import _shared_session_root, serve_site
from support import (
    PACKAGE_ROOT,
    assert_no_runtime_errors,
    lake_build_lock,
    record_runtime_errors,
)
from scripts.blueprint_harness_project_commands import (
    maybe_rewrite_in_repo_blueprint_dependency,
    restore_tracked_project_manifest,
    seed_lake_packages_from_root,
    snapshot_tracked_project_manifest,
)
from scripts.blueprint_harness_utils import lean_low_priority_command


SLIDES_RUNTIME_REQUIRED_FILES = (
    "index.html",
    "-verso-data/blueprint-manifest.json",
    "-verso-data/blueprint-html-cache.json",
    "-verso-docs.json",
    "project-template-blueprint/html-multi/index.html",
    "single/index.html",
)

COLLATZ_STEP_HREF = "Collatz/Source-Entries/#--informal-preview-collatz_step--statement"
COLLATZ_STEP_REWRITTEN = (
    "/blueprint/Collatz/Source-Entries/#--informal-preview-collatz_step--statement"
)
COLLATZ_CONJECTURE_HREF = (
    "Collatz/Source-Entries/#--informal-preview-collatz_conjecture--statement"
)
COLLATZ_CONJECTURE_REWRITTEN = (
    "/blueprint/Collatz/Source-Entries/#--informal-preview-collatz_conjecture--statement"
)


def generate_project_template_preview_data(output_dir: Path) -> Path:
    project_dir = PACKAGE_ROOT / "project_template"
    manifest_snapshot = snapshot_tracked_project_manifest(project_dir)
    rewritten_lakefile, original_lakefile_text = maybe_rewrite_in_repo_blueprint_dependency(
        project_dir,
        PACKAGE_ROOT,
    )
    try:
        seed_lake_packages_from_root(PACKAGE_ROOT, project_dir)
        subprocess.run(
            lean_low_priority_command(PACKAGE_ROOT, "lake", "update"),
            cwd=project_dir,
            check=True,
        )
        subprocess.run(
            lean_low_priority_command(PACKAGE_ROOT, "lake", "build", "ProjectTemplate"),
            cwd=project_dir,
            check=True,
        )
        subprocess.run(
            lean_low_priority_command(
                PACKAGE_ROOT,
                "lake",
                "exe",
                "vbp",
                "build",
                "--output",
                str(output_dir),
            ),
            cwd=project_dir,
            check=True,
        )
        data_dir = output_dir / "html-multi" / "-verso-data"
        manifest_path = data_dir / "blueprint-manifest.json"
        html_cache_path = data_dir / "blueprint-html-cache.json"
        assert manifest_path.exists()
        assert html_cache_path.exists()
        return data_dir
    finally:
        if rewritten_lakefile is not None and original_lakefile_text is not None:
            rewritten_lakefile.write_text(original_lakefile_text, encoding="utf-8")
        restore_tracked_project_manifest(manifest_snapshot)


@pytest.fixture(scope="session")
def slides_server(tmp_path_factory, preview_runtime_showcase_output_dir):
    session_root = _shared_session_root(tmp_path_factory)
    output_dir = session_root / "session-blueprint-slides-runtime"
    with lake_build_lock():
        if not (
            output_dir.is_dir()
            and all((output_dir / rel).is_file() for rel in SLIDES_RUNTIME_REQUIRED_FILES)
        ):
            staging_dir = Path(tempfile.mkdtemp(prefix=".staging-slides-runtime-", dir=session_root))
            try:
                deck = staging_dir / "deck"
                template_data = generate_project_template_preview_data(
                    staging_dir / "project-template-blueprint"
                )
                subprocess.run(
                    ["scripts/lean-low-priority", "lake", "build", "VersoBlueprint.Slides"],
                    cwd=PACKAGE_ROOT,
                    check=True,
                )
                subprocess.run(
                    [
                        "scripts/lean-low-priority",
                        "lake",
                        "lean",
                        "tests/browser/BlueprintSlidesRuntime.lean",
                        "--",
                        "--run",
                        "tests/browser/BlueprintSlidesRuntime.lean",
                        str(deck),
                        str(template_data),
                        str(preview_runtime_showcase_output_dir / "html-single" / "-verso-data"),
                    ],
                    cwd=PACKAGE_ROOT,
                    check=True,
                )
                # Deploy the comparison site alongside the finished deck. The
                # renderer must start with a missing or previously marked folder.
                os.replace(staging_dir / "project-template-blueprint", deck / "project-template-blueprint")
                if not all((deck / rel).is_file() for rel in SLIDES_RUNTIME_REQUIRED_FILES):
                    raise RuntimeError(f"Incomplete staged slides runtime output at {staging_dir}")
                os.replace(deck, output_dir)
            finally:
                if staging_dir.exists():
                    shutil.rmtree(staging_dir, ignore_errors=True)

    with serve_site(output_dir) as url:
        yield url


def expect_slide_link(page: Page, selector: str, original_href: str, rewritten_suffix: str) -> None:
    page.wait_for_function(
        """
        ([selector, originalHref, rewrittenSuffix]) => {
          const link = document.querySelector(selector);
          if (!(link instanceof HTMLAnchorElement)) return false;
          return link.getAttribute("data-bp-slide-href") === originalHref &&
            link.href.endsWith(rewrittenSuffix) &&
            link.target === "bp-slide-blueprint" &&
            link.rel === "noopener" &&
            link.getAttribute("data-bp-slide-link") === "blueprint";
        }
        """,
        arg=[selector, original_href, rewritten_suffix],
    )


class TestBlueprintSlidesRuntime:
    def test_generated_slides_render_static_shell_and_rewrite_links(
        self, slides_server: str, page: Page
    ):
        with urllib.request.urlopen(
            f"{slides_server}/-verso-data/blueprint-manifest.json"
        ) as response:
            manifest = json.load(response)
        with urllib.request.urlopen(
            f"{slides_server}/-verso-data/blueprint-html-cache.json"
        ) as response:
            html_cache = json.load(response)
        with urllib.request.urlopen(f"{slides_server}/-verso-docs.json") as response:
            verso_docs = json.load(response)
        cached_keys = {entry["key"] for entry in html_cache["entries"]}
        previews = {entry["key"]: entry for entry in manifest["previews"]}

        def typed_body(entry) -> str:
            """Read prose and highlighted inline code from the deck's own body store."""
            assert entry["key"] not in cached_keys
            if entry["targetKind"] == "inlineLeanCode":
                row, = entry["declPopupItems"]
                assert row["kind"] == "inlineCode"
                locator = row["value"]
            else:
                locator = entry["typedBody"]
            with urllib.request.urlopen(
                f"{slides_server}/-verso-data/bodies/{locator['chunkName']}"
            ) as response:
                chunk = json.load(response)
            return next(
                json.dumps(record["snd"])
                for record in chunk["records"]
                if record["fst"] == locator["recordKey"]
            )

        assert "traverseState" not in manifest
        collatz_entry = previews["collatz_step--statement"]
        assert "uses" not in collatz_entry
        assert "usedBy" not in collatz_entry
        collatz_group = next(
            group for group in manifest["groups"] if group["label"] == "collatz_core"
        )
        assert collatz_group["declared"]
        assert "entries" not in collatz_group
        assert collatz_entry["parent"] == "collatz_core"
        assert "group" not in collatz_entry
        multiplication_entry = previews["multiplication_one_right--statement"]
        multiplication_proof_entry = previews["multiplication_one_right--proof"]
        multiplication_href = multiplication_entry["href"]
        page.goto(f"{slides_server}/project-template-blueprint/html-multi/{multiplication_href}")
        occurrence_id = multiplication_href.rsplit("#", 1)[1]
        multiplication_label = page.locator(
            f"[id='{occurrence_id}'] .bp_kind_theorem_heading .bp_heading_title_row > .bp_label"
        ).inner_text()
        assert re.fullmatch(r"\d+(?:\.\d+)*", multiplication_label)
        multiplication_title = f"Theorem {multiplication_label}"
        multiplication_proof_title = f"Proof of {multiplication_title}"
        assert multiplication_entry["title"] == multiplication_title
        assert multiplication_proof_entry["title"] == multiplication_proof_title
        assert multiplication_proof_entry["leanCodePreviewKeys"] == []
        assert "n * 1 = n" in typed_body(multiplication_entry)
        assert "Unfold the definition of multiplication" in typed_body(multiplication_proof_entry)
        for entry, token in [(multiplication_entry, "simp"), (collatz_entry, "collatzStep")]:
            code_key, = entry["leanCodePreviewKeys"]
            assert code_key.startswith("Informal.LeanCodePreview.Inline.")
            panel = previews[code_key]
            assert panel["targetKind"] == "inlineLeanCode"
            assert "leanCode" not in panel
            assert token in typed_body(panel)

        errors = record_runtime_errors(page)
        # A deck must initialize and hydrate without either public preview client.
        page.route("**/-verso-data/api/preview.mjs", lambda route: route.abort())
        page.route("**/-verso-data/api/data.mjs", lambda route: route.abort())
        page.goto(f"{slides_server}/")
        page.wait_for_function(
            """() => !!(window.VersoBlueprint && window.VersoBlueprint.slides && window.VersoBlueprint.slides.hydrate)"""
        )

        node = page.locator(".bp_slide_node").first
        expect(node).to_have_attribute("data-bp-rendered", "static")
        expect(node).to_have_attribute("data-bp-site-base", "blueprint")
        expect(node).to_contain_text("The Collatz step")
        expect(node).to_contain_text("n / 2")
        expect(node).to_contain_text("3 * n + 1")
        expect(node).not_to_contain_text("Loading Blueprint node")
        expect(node.locator(".bp_content .bp_math.inline")).to_have_count(3)
        expect(node.locator(".bp_extra_slot_group .bp_relation_chip")).to_have_text("Collatz iteration")
        expect(node.locator(".bp_extra_slot_uses .bp_relation_chip")).to_have_text("uses 2")
        expect(node.locator(".bp_extra_slot_code .bp_code_link")).to_have_count(1)
        expect(node.locator(".bp_extra_slot_used_by .bp_relation_chip")).to_have_text("used by 1")
        # Typed popups read the deck's own copy of the body chunks, and the slides
        # hydrator sends their links to the Blueprint site.
        body_requests: list[str] = []
        page.on("request", lambda req: body_requests.append(req.url) if "/bodies/" in req.url else None)
        node.locator(
            '.bp_content .bp_inline_preview_ref[data-bp-preview-key="multiplication_spec--statement"]'
        ).first.hover()
        popup_body = page.locator("#bp-inline-preview-panel .bp_preview_panel_body")
        expect(popup_body).to_contain_text("repeated addition")
        popup_link = popup_body.locator("a[href*='addition_spec']").first
        expect(popup_link).to_have_attribute("data-bp-slide-link", "blueprint")
        expect(popup_link).to_have_attribute("target", "bp-slide-blueprint")
        assert body_requests and all(url.startswith(slides_server) for url in body_requests)
        page.mouse.move(1, 1)
        expect(page.locator("#bp-inline-preview-panel")).to_be_hidden()
        assert node.locator(".bp_extras > .bp_extra_slot").evaluate_all(
            """slots => slots.map(slot => {
              if (slot.classList.contains("bp_extra_slot_group")) return "group";
              if (slot.classList.contains("bp_extra_slot_uses")) return "uses";
              if (slot.classList.contains("bp_extra_slot_used_by")) return "used-by";
              if (slot.classList.contains("bp_extra_slot_code")) return "code";
              return "unknown";
            })"""
        ) == ["group", "uses", "used-by", "code"]
        assert node.locator(".bp_extras").evaluate(
            """extras => getComputedStyle(extras).gridTemplateAreas"""
        ) == '"source group uses used markup code"'
        chip_boxes = node.locator(
            ".bp_extra_slot_group .bp_relation_chip,"
            ".bp_extra_slot_uses .bp_relation_chip,"
            ".bp_extra_slot_used_by .bp_relation_chip,"
            ".bp_extra_slot_code .bp_code_link"
        ).evaluate_all(
            """chips => chips.map(chip => {
              const box = chip.getBoundingClientRect();
              return { top: box.top, height: box.height };
            })"""
        )
        assert max(box["top"] for box in chip_boxes) - min(box["top"] for box in chip_boxes) < 1
        assert max(box["height"] for box in chip_boxes) - min(box["height"] for box in chip_boxes) < 1
        code_chip = node.locator(".bp_extra_slot_code .bp_code_summary_preview_wrap")
        expect(code_chip).to_have_count(1)
        code_chip.hover()
        code_panel = page.locator(".bp_code_summary_preview_panel").first
        expect(code_panel).to_be_visible()
        expect(code_panel.locator(".bp_preview_panel_eyebrow")).to_have_text("Lean code")
        expect(code_panel.locator(".bp_code_decl_list")).to_have_count(1)
        expect(code_panel.locator(".bp_code_decl_item")).to_have_count(2)
        decl_items = code_panel.locator(".bp_code_decl_item").all_inner_texts()
        # A complete row's ✓ says so, without a word.
        assert not any("complete" in item for item in decl_items)
        assert any("collatzStep" in item and "✓" in item for item in decl_items)
        assert any(
            "collatzTerminatesAtOne" in item and "✓" in item
            for item in decl_items
        )
        code_panel_metrics = code_panel.evaluate(
            """panel => {
              const panelBox = panel.getBoundingClientRect();
              const bodyBox = panel.querySelector(".bp_preview_panel_body").getBoundingClientRect();
              const item = panel.querySelector(".bp_code_decl_item");
              const itemBox = item.getBoundingClientRect();
              const code = item.querySelector("code");
              return {
                panelRight: panelBox.right,
                viewportWidth: window.innerWidth,
                itemLeft: itemBox.left,
                itemRight: itemBox.right,
                bodyLeft: bodyBox.left,
                bodyRight: bodyBox.right,
                codeFontSize: parseFloat(getComputedStyle(code).fontSize)
              };
            }"""
        )
        assert code_panel_metrics["panelRight"] <= code_panel_metrics["viewportWidth"] - 8
        assert code_panel_metrics["itemLeft"] >= code_panel_metrics["bodyLeft"]
        assert code_panel_metrics["itemRight"] <= code_panel_metrics["bodyRight"] + 1
        assert code_panel_metrics["codeFontSize"] >= 12
        expect(page.locator("#bp-inline-preview-panel")).to_be_hidden()
        expect(
            node.locator(".bp_code_panel_wrapper .bp_code_panel_decls code")
        ).to_have_count(2)
        expect(
            node.locator(
                ".bp_code_panel_wrapper .bp_code_panel_status.bp_code_link_status_proved"
            )
        ).to_contain_text("complete")
        expect(node.locator(".bp_slide_code_body code.hl.lean.block")).to_have_count(1)
        # Native replay registers code hovers in the destination deck.
        hover_ids = node.locator(".bp_slide_code_body [data-verso-hover]").evaluate_all(
            "tokens => tokens.map(token => token.dataset.versoHover)"
        )
        assert hover_ids and all(key in verso_docs for key in hover_ids)
        assert node.locator(".bp_slide_code_body .keyword.token").count() >= 2
        expect(node.locator(".bp_slide_code_body")).to_contain_text("collatzStep")
        lean_token = (
            node.locator(".bp_slide_code_body .const.token")
            .filter(has_text="collatzStep")
            .first
        )
        lean_token.hover()
        lean_hover = page.locator(".tippy-box[data-theme~='lean'][data-state='visible']")
        expect(lean_hover).to_be_visible()
        expect(lean_hover).not_to_contain_text("Failed to load")
        expect(lean_hover).to_contain_text("collatzStep")

        expect_slide_link(
            page,
            ".bp_slide_node_heading_link",
            COLLATZ_STEP_HREF,
            COLLATZ_STEP_REWRITTEN,
        )
        expect_slide_link(
            page,
            ".bp_slide_node .bp_content a[title='multiplication_spec']",
            "Multiplication/#--informal-preview-multiplication_spec--statement",
            "/blueprint/Multiplication/#--informal-preview-multiplication_spec--statement",
        )
        node.locator(".bp_extra_slot_group .bp_relation_chip").click()
        # The group lists the block itself too, as "this block", without a link.
        expect_slide_link(
            page,
            ".bp_extra_slot_group .bp_relation_item:not(.bp_relation_item_current) .bp_relation_target",
            COLLATZ_CONJECTURE_HREF,
            COLLATZ_CONJECTURE_REWRITTEN,
        )
        # A two-member group keeps its list: the block itself and its one peer.
        expect(node.locator(".bp_extra_slot_group .bp_relation_item_current")).to_be_visible()
        expect(
            node.locator(".bp_extra_slot_group .bp_relation_item:not(.bp_relation_item_current)")
        ).to_be_visible()
        node.locator(".bp_extra_slot_used_by .bp_relation_chip").click()
        expect_slide_link(
            page,
            ".bp_extra_slot_used_by .bp_relation_target",
            COLLATZ_CONJECTURE_HREF,
            COLLATZ_CONJECTURE_REWRITTEN,
        )
        # A single-row popup hides its list, so the link a reader can click is the
        # preview heading's: it must go where the row's rewritten link goes.
        used_by_heading_link = node.locator(
            ".bp_extra_slot_used_by .bp_relation_preview_label"
        )
        expect(used_by_heading_link).to_be_visible()
        page.wait_for_function(
            """
            ([selector, rewrittenSuffix]) => {
              const link = document.querySelector(selector);
              return link instanceof HTMLAnchorElement &&
                link.href.endsWith(rewrittenSuffix) &&
                link.target === "bp-slide-blueprint" &&
                link.rel === "noopener";
            }
            """,
            arg=[
                ".bp_extra_slot_used_by .bp_relation_preview_label",
                COLLATZ_CONJECTURE_REWRITTEN,
            ],
        )
        # Rehydrating the slide leaves the heading link exactly where the row links:
        # it must not be rewritten a second time.
        page.evaluate("window.VersoBlueprint.slides.hydrate(document)")
        assert page.evaluate(
            """
            () => {
              const scope = document.querySelector(".bp_extra_slot_used_by");
              const heading = scope.querySelector(".bp_relation_preview_label");
              const row = scope.querySelector("a.bp_relation_target");
              return heading.href === row.href &&
                heading.getAttribute("data-bp-slide-href") === row.getAttribute("data-bp-slide-href");
            }
            """
        )

        page.evaluate("window.Reveal.slide(1)")
        page.wait_for_function("() => window.Reveal.getIndices().h === 1")
        current_slide = page.locator(".reveal .slides section.present").first
        theorem_node = current_slide.locator(
            ".bp_slide_node[data-bp-label='multiplication_one_right']"
            "[data-bp-facet='statement']"
        )
        proof_node = current_slide.locator(
            ".bp_slide_node[data-bp-label='multiplication_one_right']"
            "[data-bp-facet='proof']"
        )
        expect(theorem_node).to_be_visible()
        expect(proof_node).to_be_visible()
        expect(
            theorem_node.locator(".bp_kind_theorem_heading .bp_heading_title_row > .bp_caption")
        ).to_have_text("Theorem")
        expect(
            theorem_node.locator(".bp_kind_theorem_heading .bp_heading_title_row > .bp_label")
        ).to_have_text(multiplication_label)
        expect(theorem_node).to_contain_text("multiplying by one on the right")
        expect(theorem_node.locator(".bp_content .bp_math.inline")).to_have_count(2)
        expect(theorem_node.locator(".bp_slide_code_body code.hl.lean.block")).to_have_count(
            1
        )
        expect(theorem_node.locator(".bp_slide_code_body")).to_contain_text(
            "theorem multiplication_one_right"
        )
        expect(theorem_node.locator(".bp_slide_code_body")).to_contain_text("simp")
        expect(proof_node).to_contain_text(multiplication_proof_title)
        expect(proof_node).to_contain_text("Unfold the definition of multiplication")
        expect(proof_node.locator(".bp_code_panel_wrapper")).to_have_count(0)
        theorem_code_chip = theorem_node.locator(
            ".bp_extra_slot_code .bp_code_summary_preview_wrap"
        )
        expect(theorem_code_chip).to_have_count(1)
        theorem_code_chip.hover()
        theorem_code_panel = page.locator(".bp_code_summary_preview_panel:not([hidden])")
        expect(theorem_code_panel).to_be_visible()
        expect(theorem_code_panel.locator(".bp_code_decl_item")).to_have_count(1)
        expect(theorem_code_panel.locator(".bp_code_decl_item")).to_contain_text(
            "multiplication_one_right"
        )
        page.mouse.move(20, 20)
        expect(theorem_code_panel).to_be_hidden()
        theorem_lean_token = (
            theorem_node.locator(".bp_slide_code_body .const.token")
            .filter(has_text="multiplication_one_right")
            .first
        )
        theorem_lean_token.hover()
        theorem_lean_hover = page.locator(
            ".tippy-box[data-theme~='lean'][data-state='visible']"
        )
        expect(theorem_lean_hover).to_be_visible()
        expect(theorem_lean_hover).not_to_contain_text("Failed to load")
        expect(theorem_lean_hover).to_contain_text("multiplication_one_right")
        expect_slide_link(
            page,
            ".bp_slide_node[data-bp-label='multiplication_one_right']"
            "[data-bp-facet='statement'] .bp_slide_node_heading_link",
            "Multiplication/#--informal-preview-multiplication_one_right--statement",
            "/blueprint/Multiplication/#--informal-preview-multiplication_one_right--statement",
        )
        expect_slide_link(
            page,
            ".bp_slide_node[data-bp-label='multiplication_one_right']"
            "[data-bp-facet='proof'] .bp_slide_node_heading_link",
            "Multiplication/#--informal-preview-multiplication_one_right--proof",
            "/blueprint/Multiplication/#--informal-preview-multiplication_one_right--proof",
        )

        page.evaluate("window.Reveal.slide(2)")
        page.wait_for_function("() => window.Reveal.getIndices().h === 2")
        current_slide = page.locator(".reveal .slides section.present").first
        graft_grid = current_slide.locator(".bp_slide_side_by_side").first
        expect(graft_grid).to_be_visible()
        assert graft_grid.evaluate(
            """grid => grid.classList.contains("bp_slide_side_by_side_boxed")"""
        )
        expect(graft_grid.locator(".bp_slide_node")).to_have_count(2)
        expect(graft_grid.locator(".bp_heading")).to_have_count(0)
        expect(graft_grid.locator(".bp_code_panel_wrapper")).to_have_count(0)
        expect(
            graft_grid.locator(".bp_slide_node[data-bp-label='collatz_step']")
        ).to_contain_text("n / 2")
        expect(
            graft_grid.locator(
                ".bp_slide_node[data-bp-label='multiplication_one_right']"
                "[data-bp-facet='proof']"
            )
        ).to_contain_text("Unfold the definition of multiplication")
        assert graft_grid.evaluate(
            """grid => getComputedStyle(grid).display"""
        ) == "grid"
        expect_slide_link(
            page,
            ".bp_slide_side_by_side "
            ".bp_slide_node[data-bp-label='collatz_step'] .bp_content a[title='multiplication_spec']",
            "Multiplication/#--informal-preview-multiplication_spec--statement",
            "/blueprint/Multiplication/#--informal-preview-multiplication_spec--statement",
        )

        page.evaluate("window.Reveal.slide(3)")
        page.wait_for_function("() => window.Reveal.getIndices().h === 3")
        current_slide = page.locator(".reveal .slides section.present").first
        full_grid = current_slide.locator(".bp_slide_side_by_side").first
        expect(full_grid).to_be_visible()
        assert not full_grid.evaluate(
            """grid => grid.classList.contains("bp_slide_side_by_side_boxed")"""
        )
        full_statement = full_grid.locator(
            ".bp_slide_node[data-bp-label='addition_right_identity']"
            "[data-bp-facet='statement']"
        )
        full_proof = full_grid.locator(
            ".bp_slide_node[data-bp-label='addition_right_identity']"
            "[data-bp-facet='proof']"
        )
        expect(full_grid.locator(".bp_slide_node")).to_have_count(2)
        expect(full_statement).to_have_attribute(
            "data-bp-display-label", "Addition identity"
        )
        expect(full_statement).to_have_attribute("data-bp-show-header", "true")
        expect(full_statement).to_contain_text("adding zero on the right")
        expect(full_proof).to_have_attribute("data-bp-display-label", "Proof sketch")
        expect(full_proof).to_contain_text("Induct on")
        expect(full_statement.locator(".bp_kind_theorem_heading")).to_have_count(1)
        expect(full_proof.locator(".bp_kind_proof_heading")).to_have_count(1)

        page.evaluate("window.Reveal.slide(4)")
        page.wait_for_function("() => window.Reveal.getIndices().h === 4")
        current_slide = page.locator(".reveal .slides section.present").first
        compact_grid = current_slide.locator(".bp_slide_side_by_side").first
        expect(compact_grid).to_be_visible()
        assert compact_grid.evaluate(
            """grid => grid.classList.contains("bp_slide_side_by_side_boxed")"""
        )
        expect(compact_grid.locator(".bp_slide_node")).to_have_count(2)
        expect(compact_grid.locator(".bp_heading")).to_have_count(0)
        for label, display_label in [
            ("addition_spec", "Addition"),
            ("multiplication_spec", "Multiplication"),
        ]:
            compact_node = compact_grid.locator(
                f".bp_slide_node[data-bp-label='{label}']"
            )
            expect(compact_node).to_have_attribute("data-bp-compact", "true")
            expect(compact_node).to_have_attribute("data-bp-show-header", "false")
            expect(compact_node).to_have_attribute("data-bp-display-label", display_label)

        page.evaluate("window.Reveal.slide(5)")
        page.wait_for_function("() => window.Reveal.getIndices().h === 5")
        current_slide = page.locator(".reveal .slides section.present").first
        four_up_grid = current_slide.locator(".bp_slide_side_by_side").first
        expect(four_up_grid).to_be_visible()
        expect(four_up_grid.locator(".bp_slide_node")).to_have_count(4)
        expect(four_up_grid.locator(".bp_heading")).to_have_count(0)
        expect(
            four_up_grid.locator(
                ".bp_slide_node[data-bp-label='collatz_conjecture']"
                "[data-bp-facet='proof']"
            )
        ).to_contain_text("No proof is currently known")
        expect(
            four_up_grid.locator(
                ".bp_slide_node[data-bp-label='multiplication_assoc']"
                "[data-bp-display-label='Mul assoc']"
            )
        ).to_contain_text("multiplication is associative")
        four_up_metrics = four_up_grid.evaluate(
            """grid => {
              const boxes = [...grid.querySelectorAll(".bp_slide_node")].map(node =>
                node.getBoundingClientRect()
              );
              const content = grid.querySelector(".bp_content");
              return {
                maxBottom: Math.max(...boxes.map(box => box.bottom)),
                viewportHeight: window.innerHeight,
                contentFontSize: parseFloat(getComputedStyle(content).fontSize)
              };
            }"""
        )
        assert four_up_metrics["maxBottom"] <= four_up_metrics["viewportHeight"] - 24
        assert four_up_metrics["contentFontSize"] >= 12

        page.evaluate("window.VersoBlueprint.slides.hydrate(document)")
        expect_slide_link(
            page,
            ".bp_slide_node_heading_link",
            COLLATZ_STEP_HREF,
            COLLATZ_STEP_REWRITTEN,
        )

        assert_no_runtime_errors(errors)


def test_slide_restart_uses_current_preview_context(slides_server, page: Page):
    page.route("**/empty.html", lambda route: route.fulfill(
        content_type="text/html", body="<!doctype html><body></body>",
    ))
    page.goto(f"{slides_server}/empty.html")
    errors = record_runtime_errors(page)
    vir_requests = []
    page.on("request", lambda request: vir_requests.append(request.url) if "/vir/" in request.url else None)
    result = page.evaluate("""async () => {
        const {start} = await import('./-verso-data/Slides/blueprint-slides.mjs');
        const {createPagePreview, startPageUi, disposePageUi} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const listeners = {ready: new Set(), slidechanged: new Set()};
        window.Reveal = {
            on(name, fn) { listeners[name].add(fn); },
            off(name, fn) { listeners[name].delete(fn); }
        };
        const first = createPagePreview();
        const results = [];
        let retired = [];
        for (const [preview, base] of [[first, '/first'], [createPagePreview(), ''], [first, '/again']]) {
            document.body.innerHTML = '<section><div class="bp_slide_node"><a href="chapter/">Chapter</a></div></section>';
            const node = document.querySelector('.bp_slide_node');
            if (base) node.dataset.bpSiteBase = base;
            startPageUi(preview);
            let calls = 0;
            preview.registerPreviewHydrator('count', () => calls++);
            start(preview);
            start(preview);
            const event = {currentSlide: node.parentElement};
            for (const callback of retired) callback(event);
            const popup = document.createElement('div');
            popup.innerHTML = '<a href="other/">Other</a>';
            preview.hydrate(popup);
            const callbacks = [...listeners.ready, ...listeners.slidechanged];
            for (const callback of callbacks) callback(event);
            results.push([node.firstChild.pathname, popup.firstChild.pathname, calls,
                          listeners.ready.size, listeners.slidechanged.size]);
            disposePageUi();
            for (const callback of callbacks) callback(event);
            if (listeners.ready.size || listeners.slidechanged.size) throw new Error('Reveal listeners leaked');
            retired = callbacks;
        }
        return results;
    }""")
    # Startup, the popup, ready and slidechanged each hydrate once without loading VIR.
    assert vir_requests == []
    assert result == [
        ["/first/chapter/", "/first/other/", 4, 1, 1],
        ["/chapter/", "/other/", 4, 1, 1],
        ["/again/chapter/", "/again/other/", 4, 1, 1],
    ]
    assert_no_runtime_errors(errors)


def test_single_page_reference_and_popup_heading_use_the_site_base(slides_server, page: Page):
    page.goto(f"{slides_server}/single/")
    node = page.locator(".bp_slide_node").first
    source = "#--informal-preview-nested_outer--statement"
    destination = "#--informal-preview-nested_inner--statement"
    expect_slide_link(page, ".bp_slide_node_heading_link", source, f"/blueprint/{source}")
    trigger = node.locator('.bp_content [data-bp-preview-key="nested_inner--statement"]').first
    link = trigger.locator("a")
    expect(link).to_have_attribute("href", f"blueprint/{destination}")
    trigger.evaluate("""trigger => {
        const local = document.createElement("a");
        local.href = "#deck";
        local.id = "deck-anchor";
        trigger.after(local);
    }""")

    def check_rebasing(root, *anchors):
        for base in ["blueprint", "other", "", "blueprint"]:
            root.evaluate("""async (root, base) => {
                const {prepareBlueprintLinks} = await import('./-verso-data/Slides/blueprint-slides.mjs');
                prepareBlueprintLinks(root, base);
            }""", base)
            for anchor in anchors:
                expect(anchor).to_have_attribute("href", f"{base}/{destination}" if base else destination)
                if base:
                    expect(anchor).to_have_attribute("target", "bp-slide-blueprint")
                    expect(anchor).to_have_attribute("rel", "noopener")
                else:
                    for attr in ("target", "rel", "data-bp-slide-link", "data-bp-slide-href"):
                        assert anchor.get_attribute(attr) is None

    check_rebasing(node, link)
    expect(page.locator("#deck-anchor")).to_have_attribute("href", "#deck")
    link.focus()
    heading = page.locator("#bp-inline-preview-panel .bp_preview_panel_title a")
    for el in (heading, link):
        expect(el).to_have_attribute("href", f"blueprint/{destination}")
        expect(el).to_have_attribute("target", "bp-slide-blueprint")
        expect(el).to_have_attribute("rel", "noopener")
    page.keyboard.press("Escape")
    node.locator(".bp_extra_slot_uses .bp_relation_chip").click()
    relation = node.locator(".bp_extra_slot_uses")
    label = relation.locator(".bp_relation_preview_label").first
    expect(label).to_have_attribute("href", f"blueprint/{destination}")
    check_rebasing(relation, relation.locator(".bp_relation_target").first, label)


def test_slide_links_do_not_depend_on_graft_order(slides_server, page: Page):
    page.route("**/empty.html", lambda route: route.fulfill(
        content_type="text/html", body="<!doctype html><body></body>",
    ))
    page.goto(f"{slides_server}/empty.html")
    links = page.evaluate("""async () => {
        const {start} = await import('./-verso-data/Slides/blueprint-slides.mjs');
        const {createPagePreview, startPageUi} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        document.body.innerHTML = `
            <div class="bp_slide_node" data-bp-site-base="/a"><a href="x">A</a></div>
            <div class="bp_slide_node"><a href="x">Default</a></div>
            <div class="bp_slide_node" data-bp-site-base="/b"><a href="x">B</a></div>`;
        const preview = createPagePreview();
        startPageUi(preview);
        const deck = start(preview);
        const popup = document.createElement('div');
        popup.innerHTML = '<a href="x">Outside</a>';
        const paths = [];
        for (let i = 0; i < 2; i++) {
            await deck.hydrate(document);
            preview.hydrate(popup);
            paths.push([...document.links, popup.firstChild].map(a => a.pathname));
            document.body.replaceChildren(...Array.from(document.body.children).reverse());
        }
        return paths;
    }""")
    assert links == [["/a/x", "/x", "/b/x", "/x"], ["/b/x", "/x", "/a/x", "/x"]]


def test_slide_hydration_propagates_graph_mount_failure(slides_server, page: Page):
    """Awaited hydration rejects. Reveal callbacks report failures locally."""
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.route("**/empty.html", lambda route: route.fulfill(
        content_type="text/html", body="<!doctype html><body></body>",
    ))
    page.goto(f"{slides_server}/empty.html")
    with page.expect_console_message(lambda msg: "Blueprint slide hydration failed" in msg.text) as logged:
        result = page.evaluate("""async () => {
            const {start} = await import('./-verso-data/Slides/blueprint-slides.mjs');
            const events = {};
            window.Reveal = {on(name, callback) { events[name] = callback; }};
            window.d3 = {select: () => ({graphviz() {}})};
            const graph = document.createElement('div');
            graph.className = 'bp_graph_fullwidth';
            let rejectMount;
            const runtime = start({
                pageSignal: () => new AbortController().signal,
                hydrate() {}, registerPreviewHydrator() {},
                mountPageUi() { return new Promise((_, reject) => { rejectMount = reject; }); }
            });
            let state = 'pending';
            const done = runtime.hydrate(graph).then(() => { state = 'done'; },
                                                    error => { state = error.message; });
            await new Promise(resolve => setTimeout(resolve, 0));
            const before = state;
            rejectMount(new Error('explicit mount failed'));
            await done;
            events.ready({currentSlide: graph});
            await new Promise(resolve => setTimeout(resolve, 0));
            rejectMount(new Error('event mount failed'));
            return {before, after: state};
        }""")
    assert logged.value.type == "error"
    assert logged.value.args[1].evaluate("error => error.message") == "event mount failed"
    assert result == {"before": "pending", "after": "explicit mount failed"}
    assert not errors
