"""Replay editor events against the generated graph host in the VIR Client job."""
import json
import subprocess
from functools import cache
from pathlib import Path
from urllib.parse import unquote, urlsplit

import pytest
from playwright.sync_api import expect


ROOT = Path(__file__).resolve().parents[2]
PROVED_DECLARATION = "Example.«sum.even» — complete: the Lean code checks, and so does everything it relies on"


@cache
def widget_script():
    return subprocess.check_output(
        ["node", "tests/widget_graph_fixture.mjs"],
        cwd=ROOT, text=True,
    )


def mount_widget(page):
    page.route("http://localhost/**", lambda route: route.fulfill(body="<main></main>", content_type="text/html"))
    page.goto("http://localhost/")
    page.add_script_tag(content=widget_script())


def test_widget_recovers_from_arbitrary_thrown_values(page):
    mount_widget(page)
    page.evaluate("""() => {
        sessionStorage.setItem("vbp.view", "graph");
        ide.manual = true;
        ide.failures = [null, undefined, false, 0, "", Object.create(null),
            { get message() { throw Error("bad getter"); } }, Error("ordinary failure")];
        ide.graphFailure = ide.failures.shift();
        return ide.move(22);
    }""")
    alert = page.get_by_role("alert")
    for message in ("Unknown error", "Unknown error", "false", "0", "Unknown error",
                    "Unknown error", "Unknown error", "ordinary failure"):
        expect(alert).to_contain_text("Blueprint graph: " + message)
        page.evaluate("""() => {
            if (ide.failures.length) ide.graphFailure = ide.failures.shift();
            else delete ide.graphFailure;
        }""")
        alert.get_by_role("button", name="Retry").click()
    expect(page.locator("#graph")).to_be_visible()
    expect(alert).to_have_count(0)


def test_saved_graph_and_cold_link(page):
    mount_widget(page)
    run = page.evaluate
    run('sessionStorage.setItem("vbp.view", "graph"); ide.hold = true; ide.manual = true; ide.move(22)')
    panel = page.locator(".vbp-live-graph-panel")
    graph = page.locator("#graph")
    expect(panel).to_have_attribute("aria-busy", "true")
    expect(panel.get_by_text("Loading graph…")).to_be_visible()
    assert run("[ide.requests, ide.documents]") == [1, 0]
    run("ide.hold = false; ide.finish()")
    expect(graph).to_be_visible()
    page.add_style_tag(content=""":root {--vscode-button-foreground:white;
      --vscode-button-background:#005fb8;--vscode-list-hoverBackground:#f2f2f2}""")
    selected = page.get_by_role("radio", name="Graph")
    selected.hover()
    expect(selected.locator("+ span")).to_have_css("background-color", "rgb(0, 95, 184)")
    run("ide.change(2)")
    run("ide.progress(2, [])")
    expect(graph).to_have_text("graph 2")
    assert run("[ide.documents, ide.previewBundles]") == [0, 0]
    run("ide.holdDocument = true")
    graph.click()
    page.wait_for_function("() => typeof ide.resumeDocument === 'function'")
    run("ide.change(3)")
    run("ide.progress(3, [])")
    run("ide.holdDocument = false; ide.resumeDocument()")
    expect(graph).to_have_text("graph 3")
    expect(selected).to_be_checked()
    # A slow link must not steal focus after the reader moves elsewhere.
    run("ide.holdDocument = true; ide.resumeDocument = null")
    graph.click()
    expect(panel.get_by_text("Opening preview…")).to_be_visible()
    expect(panel.locator(".vbp-live-graph-summary")).to_have_accessible_name("Blueprint (3 / 10 nodes)")
    run("ide.move(26)")
    run("ide.holdDocument = false; ide.resumeDocument()")
    expect(panel.get_by_text("Opening preview…")).to_have_count(0)
    expect(selected).to_be_checked()
    graph.click()
    expect(page.locator(".vbp-card-statement")).to_be_focused()
    assert run("[ide.documents, ide.jumps]") == [3, 3]


def test_collapsed_availability(page):
    mount_widget(page)
    run = page.evaluate
    run('sessionStorage.setItem("vbp.panel", "closed"); ide.empty = true; ide.move(1)')
    panel = page.locator(".vbp-live-graph-panel")
    expect(panel).to_have_count(0)
    run("ide.empty = false; ide.change(2)")
    run("ide.progress(2, [])")
    expect(panel).to_be_visible()
    run("ide.move(2)")
    assert run("[ide.probes, ide.requests, ide.bundles]") == [2, 0, 0]
    summary = panel.locator(".vbp-live-graph-summary")
    run("ide.hold = true")
    summary.focus()
    summary.press("Enter")
    expect(panel.get_by_text("Loading graph…")).to_be_visible()
    expect(summary).to_be_focused()
    run("ide.hold = false; ide.finish()")
    expect(page.locator("#graph")).to_be_visible()
    summary.click()
    expect(page.locator("#graph")).to_have_count(0)
    run("ide.empty = true; ide.change(3)")
    run("ide.progress(3, [])")
    expect(panel).to_have_count(0)
    assert run("[ide.probes, ide.requests, ide.bundles]") == [3, 1, 1]


def test_split_layout_and_navigation(page):
    mount_widget(page)
    run = page.evaluate
    run("ide.manual = true; ide.move(22)")
    doc = page.get_by_role("region", name="Document Preview")
    graph = page.get_by_role("region", name="Dependency graph")
    split = page.get_by_role("radio", name="Split")
    preview = page.get_by_role("radio", name="Preview")
    proof = doc.locator("details.vbp-card-proof")
    expect(preview).to_be_checked()
    proof.get_by_text("Proof", exact=True).click()
    preview.press("ArrowRight")
    expect(split).to_be_checked()
    expect(split).to_be_focused()
    expect(graph.locator("#graph")).to_be_visible()
    for width in (240, 315, 385, 800):
        page.set_viewport_size({"width": width, "height": 800})
        a = doc.bounding_box()
        b = graph.bounding_box()
        if width < 600:
            assert a["y"] + a["height"] <= b["y"]
        else:
            assert a["x"] + a["width"] <= b["x"]
        assert run("document.documentElement.scrollWidth <= innerWidth")
    for count in (1, 2):
        graph.locator("#graph").click()
        expect(split).to_be_checked()
        expect(doc.locator(".vbp-card-statement")).to_be_focused()
        expect(proof).to_have_attribute("open", "")
        assert run("[ide.documents, ide.requests, ide.jumps]") == [1, 1, count]
    run("ide.label = 'other'; ide.move(24)")
    expect(proof).to_have_attribute("aria-current", "location")
    expect(graph.locator(".vbp-live-graph-focus")).to_contain_text("other")
    assert run("[ide.documents, ide.requests]") == [1, 2]
    run("ide.holdDocument = true; ide.change(2)")
    run("ide.progress(2, [])")
    expect(graph.locator("#graph")).to_have_text("graph 2")
    expect(doc.get_by_role("button", name=PROVED_DECLARATION)).to_be_disabled()
    run("ide.holdDocument = false; ide.resumeDocument()")
    expect(proof).to_have_attribute("open", "")
    run("ide.restart()")
    expect(split).to_be_checked()
    expect(graph.locator("#graph")).to_be_visible()
    expect(doc).to_be_visible()
    assert run("[ide.documents, ide.requests]") == [3, 4]
    run("ide.empty = true; ide.change(3)")
    run("ide.progress(3, [])")
    expect(split).to_have_count(0)
    expect(doc).to_be_visible()
    expect(graph).not_to_be_visible()


def test_widget_graph(page):
    mount_widget(page)
    run = page.evaluate
    graph = page.locator("#graph")
    chip = page.locator(".vbp-live-graph-focus")
    panel = page.locator(".vbp-live-graph-panel")

    run("ide.enabled = false; ide.move(0)")
    assert run("[ide.requests, ide.bundles]") == [0, 0]
    run("ide.enabled = true; ide.move(1)")
    expect(graph).to_have_text("graph 1")
    summary = panel.locator(".vbp-live-graph-summary")
    expect(summary).to_have_text("Blueprint (3 / 10 nodes)")
    expect(summary).to_have_accessible_name("Blueprint (3 / 10 nodes)")
    expect(page.get_by_role("radiogroup")).to_have_count(0)
    legend = page.locator(".vbp-live-graph-legend")
    legend.locator("summary").click()
    expect(legend).to_contain_text("Statement border")
    expect(legend.locator("strong").first).to_be_visible()
    for width in (240, 280, 320, 420):
        page.set_viewport_size({"width": width, "height": 800})
        assert panel.evaluate("el => el.scrollWidth <= el.clientWidth")
    legend.locator("summary").click()
    expect(graph).to_be_visible()
    assert run("ide.requests") == 1

    # Changing editor tokens should restyle the same SVG and swatches in place.
    run("ide.original = document.querySelector('#graph svg')")
    for background, foreground in [("#ffffff", "#111827"), ("#1e1e1e", "#d4d4d4"),
                                   ("#000000", "#ffffff"), ("#ffffff", "#000000")]:
        result = run("""([paper, ink]) => {
          document.body.style.setProperty("--vscode-editor-background", paper);
          document.body.style.setProperty("--vscode-editor-foreground", ink);
          return ide.measureTheme();
        }""", [background, foreground])
        assert result["same"] and result["matches"]
        assert result["contrast"] >= 4.5
    assert run("[ide.requests, ide.bundles]") == [1, 1]
    run("ide.label = null; ide.move(2)")
    expect(chip).to_contain_text("seed")
    assert run("ide.requests") == 1

    # A slow projection survives another verified position within the same label.
    run("ide.hold = true; ide.label = 'next'; ide.move(3)")
    expect(panel).to_have_attribute("aria-busy", "true")
    graph.click()
    for line in (4, 5, 6):
        run(f"ide.move({line})")
    assert run("[ide.requests, ide.aborts, ide.jumps]") == [2, 0, 0]
    run("ide.hold = false; ide.finish()")
    expect(chip).to_contain_text("next")

    run("ide.label = null; ide.removed = true; ide.change(2)")
    before = run("ide.cursors")
    run("ide.progress(1, [])")
    assert run("ide.cursors") == before
    run("ide.progress(2, [])")
    expect(graph).to_have_text("graph 2")
    expect(chip).to_have_count(0)
    assert graph.get_attribute("data-center") is None

    panel.locator(".vbp-live-graph-summary").click()
    expect(graph).to_have_count(0)
    expect(summary).to_have_accessible_name("Blueprint")
    run("ide.change(3)")
    run("ide.progress(3, [])")
    assert run("ide.requests") == 3
    panel.locator(".vbp-live-graph-summary").click()
    expect(graph).to_have_text("graph 3")

    run("ide.progress(3, [{kind: 2}])")
    expect(panel).to_have_count(0)
    page.get_by_role("button", name="Retry").click()
    expect(graph).to_have_text("graph 3")
    run("ide.restart()")
    expect(graph).to_have_text("graph 3")
    assert run("ide.bundles") == 1

    run("ide.removed = false; ide.label = 'point'; ide.move(7)")
    expect(chip).to_contain_text("point")
    page.get_by_role("button", name="All", exact=True).click()
    expect(chip).to_have_count(0)
    expect(graph).to_have_attribute("data-center", "point")
    expect(page.get_by_role("button", name="Both")).to_be_disabled()
    page.get_by_role("button", name="2", exact=True).click()
    expect(chip).to_contain_text("point")

    run("ide.hold = true; ide.label = 'pending'; ide.move(9)")
    expect(panel).to_have_attribute("aria-busy", "true")
    panel.locator(".vbp-live-graph-summary").click()
    expect(graph).to_have_count(0)
    assert run("ide.aborts") == 1
    run("ide.hold = false")
    panel.locator(".vbp-live-graph-summary").click()
    expect(chip).to_contain_text("pending")

    # The option can change between cursorInfo and graphView. The newer empty
    # reply must recheck the option and quietly unmount, without an error.
    before = run("ide.cursors")
    run("ide.disableDuringRequest = true; ide.label = 'optOut'; ide.move(8)")
    expect(panel).to_have_count(0)
    expect(page.get_by_role("alert")).to_have_count(0)
    assert run("ide.cursors") == before + 2

    # The first preview acquires the Cast program shared by both views.
    assert run("[ide.statements, ide.previewBundles]") == [0, 0]
    run("ide.enabled = true; ide.label = 'sum_even'; ide.declaration = 'Example.«sum.even»'; ide.move(11)")
    statement = page.get_by_role("region", name="Lemma sum_even", exact=True)
    expect(statement).to_contain_text("A sum in")
    expect(statement.locator("math")).to_have_count(1)
    page.set_viewport_size({"width": 280, "height": 800})
    assert statement.evaluate("el => el.scrollWidth <= el.clientWidth")
    decl = statement.get_by_role("button", name=PROVED_DECLARATION)
    decl.press("Enter")
    assert run("ide.lastTarget.range.line") == 42
    run("ide.move(12)")
    expect(statement).to_have_attribute("aria-busy", "false")
    assert run("[ide.statements, ide.previewBundles]") == [1, 1]

    # Different declarations may share a label. Ignore stale navigation and
    # keep the previous graph focus when the cursor moves onto whitespace.
    run("ide.holdStatement = true; ide.declaration = 'Other.sum'; ide.move(13)")
    expect(decl).to_be_disabled()
    page.wait_for_function("() => typeof ide.resumeStatement === 'function'")
    run("ide.remote = true; ide.resumeStatement()")
    statement.get_by_role("button", name="Open statement").click()
    expect(statement.locator("header strong")).to_have_text("Lemma sum_even")
    expect(statement.locator("header code")).to_have_count(0)
    assert run("ide.lastTarget.uri") == "file:///Other.lean"
    run("ide.declaration = null; ide.label = null; ide.move(14)")
    expect(statement).to_have_count(0)
    expect(chip).to_contain_text("sum_even")
    assert run("[ide.statements, ide.previewBundles]") == [2, 1]

    # A late reply cannot resurrect a disabled panel. Both programs should
    # still be warm when the user returns to the declaration.
    run("ide.resumeStatement = null; ide.label = 'sum_even'; ide.declaration = 'Other.sum'; ide.move(15)")
    page.wait_for_function("() => typeof ide.resumeStatement === 'function'")
    run("ide.enabled = false; ide.move(16)")
    expect(panel).to_have_count(0)
    run("ide.resumeStatement(); ide.move(17)")
    expect(statement).to_have_count(0)
    run("ide.holdStatement = false; ide.enabled = true; ide.remote = false; ide.move(18)")
    expect(statement).to_contain_text("A sum in")
    expect(chip).to_contain_text("sum_even")
    assert run("[ide.bundles, ide.previewBundles]") == [1, 1]

    # A Manual replaces the single statement. The cursor moves locally,
    # including inside a transparent concat and at adjacent range boundaries.
    run("ide.manual = true; ide.declaration = null; ide.move(22)")
    doc = page.get_by_role("region", name="Document Preview")
    expect(statement).to_have_count(0)
    expect(doc).to_contain_text("Parity")
    preview_mode = page.get_by_role("radio", name="Preview")
    graph_mode = page.get_by_role("radio", name="Graph")
    expect(preview_mode).to_be_checked()
    expect(graph).to_have_count(0)
    expect(page.get_by_role("region", name="Dependency graph")).to_have_count(0)
    expect(panel.locator("summary.vbp-live-graph-summary")).to_have_count(1)
    assert panel.evaluate("el => el.scrollWidth <= el.clientWidth")
    current = doc.locator('[aria-current="location"]')
    expect(current).to_have_count(1)
    expect(current).to_contain_text("A sum in")
    sibling = doc.get_by_text("Same source range.")
    expect(doc.locator(".vbp-current")).to_have_count(2)
    expect(doc.locator("math")).to_have_count(1)
    expect(doc.locator('[data-verso-kind="unsupported-extension"]')).to_have_count(0)
    assert doc.evaluate("el => el.scrollWidth <= el.clientWidth")
    doc.get_by_role("button", name=PROVED_DECLARATION).press("Enter")
    assert run("ide.lastTarget.range.line") == 42
    doc.get_by_text("A sum in", exact=False).last.dblclick()
    assert run("ide.lastTarget.range.start.line") == 22
    proof = doc.locator("details.vbp-card-proof")
    for key, line in [("ArrowDown", 24), ("ArrowUp", 20)]:
        sibling.click()
        page.keyboard.press(key)
        page.keyboard.press("Enter")
        assert run("ide.lastTarget.range.start.line") == line
    for text in ["Included chapter", "Imported paragraph."]:
        before = run("ide.jumps")
        doc.get_by_text(text).dblclick()
        assert run("ide.jumps") == before + 1
        assert run("ide.lastTarget.range.start.line") == 26
    run("ide.move(26)")
    expect(current).to_have_text("Included chapter")
    proof_link = proof.get_by_role("button", name="Example.proof — Status unknown")
    before = run("ide.jumps")
    proof_link.click()
    assert not proof.evaluate("el => el.open")
    proof_link.press("Enter")
    assert run("ide.jumps") == before + 2
    assert run("ide.lastTarget.range.line") == 43
    assert not proof.evaluate("el => el.open")
    proof.get_by_text("Proof", exact=True).click()
    before = run("ide.requests")
    run("ide.label = 'other'; ide.move(24)")
    assert run("ide.requests") == before
    expect(proof).to_have_attribute("open", "")
    expect(proof).to_have_attribute("aria-current", "location")
    preview_mode.press("ArrowLeft")
    expect(graph_mode).to_be_focused()
    expect(chip).to_contain_text("other")
    graph_mode.press("ArrowRight")
    expect(preview_mode).to_be_focused()
    expect(graph).to_have_count(0)
    preview_mode.press("End")
    expect(graph).to_be_visible()
    graph_mode.press("Home")
    expect(preview_mode).to_be_focused()
    graph_mode.click()
    before = run("ide.jumps")
    graph.click()
    expect(preview_mode).to_be_checked()
    expect(doc.locator(".vbp-card-statement")).to_be_focused()
    expect(proof).to_have_attribute("open", "")
    assert run("ide.jumps") == before + 1
    assert run("ide.lastTarget.range.start.line") == 22
    assert run("[ide.documents, ide.previewBundles]") == [1, 1]

    doc.focus()
    before = run("ide.jumps")
    page.keyboard.press("ArrowUp")
    page.keyboard.press("Enter")
    assert run("ide.jumps") == before + 1
    assert run("ide.lastTarget.range.start.line") == 22

    # Keep focus and the reader's scroll offset inside a tall proof across an edit.
    doc.focus()
    page.add_style_tag(content=".vbp-card-proof { min-height: 1000px }")
    offset = doc.evaluate("""port => {
      const proof = port.querySelector(".vbp-card-proof");
      port.scrollTop += proof.getBoundingClientRect().top - port.getBoundingClientRect().top + 150;
      return port.scrollTop;
    }""")
    assert offset > 100
    top = doc.bounding_box()["y"]
    run("ide.change(7)")
    assert abs(doc.bounding_box()["y"] - top) <= 1
    expect(doc).to_be_focused()
    expect(doc.get_by_role("button", name=PROVED_DECLARATION)).to_be_disabled()
    before = run("ide.jumps")
    page.keyboard.press("Enter")
    assert run("ide.jumps") == before
    run("ide.warning = 'Blueprint validation failed.'; ide.progress(7, [])")
    expect(page.get_by_text("Blueprint validation failed.")).to_be_visible()
    expect(doc).to_contain_text("Parity")
    expect(proof).to_have_attribute("open", "")
    assert abs(doc.evaluate("el => el.scrollTop") - offset) <= 1
    assert run("[ide.documents, ide.previewBundles]") == [2, 1]

    # Insert two lines before the same proof. The new cursor points at the
    # inclusion in the old map until the delayed page catches up.
    top = doc.bounding_box()["y"]
    run("ide.holdDocument = true; ide.sourceOffset = 2; ide.change(8)")
    run("ide.move(26)")
    run("ide.progress(8, [])")
    page.wait_for_function("() => typeof ide.resumeDocument === 'function'")
    expect(panel.get_by_text("Checking…")).to_be_visible()
    assert abs(doc.bounding_box()["y"] - top) <= 1
    expect(current).to_have_count(0)
    assert abs(doc.evaluate("el => el.scrollTop") - offset) <= 1
    run("ide.resumeDocument()")
    expect(proof).to_have_attribute("aria-current", "location")
    expect(panel.get_by_text("Checking…")).to_have_count(0)
    assert abs(doc.evaluate("el => el.scrollTop") - offset) <= 1

    # A cursor move on Graph must scroll the newly visible document on return.
    graph_mode.click()
    run("ide.move(28)")
    preview_mode.click()
    expect(current).to_have_text("Included chapter")
    assert current.evaluate("""el => {
      const bounds = el.getBoundingClientRect();
      const panel = el.closest(".vbp-document-body").getBoundingClientRect();
      return bounds.top >= panel.top && bounds.bottom <= panel.bottom;
    }""")
    before = run("[ide.documents, ide.requests]")
    panel.locator(".vbp-live-graph-summary").click()
    expect(doc).not_to_be_visible()
    run("ide.move(24)")
    assert run("[ide.documents, ide.requests]") == before
    panel.locator(".vbp-live-graph-summary").click()
    expect(doc).to_be_visible()
    expect(proof).to_have_attribute("open", "")

    # Remote navigation must stay on Graph, even with a matching label here.
    run("ide.linkUri = 'file:///Other.lean'; ide.label = 'external'; ide.move(27)")
    graph_mode.click()
    expect(chip).to_contain_text("external")
    graph.click()
    assert run("ide.lastTarget.uri") == "file:///Other.lean"
    expect(graph_mode).to_be_checked()
    run("ide.linkUri = null; ide.linkLine = 10; ide.label = 'before'; ide.move(26)")
    expect(chip).to_contain_text("before")
    graph.click()
    assert run("ide.lastTarget.range.start.line") == 10
    expect(graph_mode).to_be_checked()
    run("ide.holdDocument = false; ide.restart()")
    expect(graph_mode).to_be_checked()
    expect(graph).to_be_visible()
    run("ide.empty = true; ide.warningOnly = true; ide.change(9)")
    run("ide.progress(9, [])")
    expect(panel.get_by_text("sample warning")).to_be_visible()
    expect(graph).to_have_count(0)
    run("ide.warningOnly = false; ide.change(10)")
    run("ide.progress(10, [])")
    expect(page.get_by_role("radiogroup")).to_have_count(0)
    expect(doc).to_be_visible()
    panel.locator(".vbp-live-graph-summary").click()
    run("ide.manual = false; ide.restart()")
    expect(panel).to_have_count(0)
    run("ide.enabled = false; ide.move(28)")
    expect(doc).to_have_count(0)
    expect(panel).to_have_count(0)


@pytest.fixture(scope="session")
def statement_site(tmp_path_factory):
    root = tmp_path_factory.mktemp("statement") / "site"
    fixture = json.loads(subprocess.check_output(
        ["node", "tests/integration/render_statement.mjs", str(root)], cwd=ROOT, text=True,
    ))
    return root / "html-single", fixture


def test_statement_ssr_and_hydration(page, browser, statement_site):
    """The typed statement produces usable HTML before the browser opens VIR."""
    _, fixture = statement_site
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.on("console", lambda message: errors.append(message.text) if message.type == "error" else None)
    html = f'<!doctype html><meta charset="utf-8"><main>{fixture["html"]}</main>'

    def check_static_facets(view):
        theorem = view.get_by_role("region", name="Theorem 2 zero_add", exact=True)
        proof = view.get_by_role("region", name="Proof of Theorem 2 zero_add", exact=True)
        expect(theorem.locator(".vbp-authored-title")).to_have_text("Additive identity")
        expect(proof.locator(".vbp-authored-title")).to_have_count(0)
        expect(theorem).to_contain_text("For every natural number")
        expect(theorem.locator("math")).to_have_count(2)
        expect(theorem.locator(".decl")).to_have_text("✓ Nat.zero_add")
        expect(theorem.get_by_role("img", name="complete: the Lean code checks")).to_have_count(1)
        expect(theorem.get_by_role("button")).to_have_count(0)
        expect(proof).to_contain_text("Induct on the argument")
        expect(proof.locator(".decl")).to_have_count(0)
        reference = proof.locator('[data-bp-preview-key="neutral_element--statement"]')
        expect(reference).to_have_text("neutral element")
        expect(view.locator('style[data-precedence^="vbp-statement-"]')).to_have_count(1)
        return reference

    # The server output must stand on its own if the runtime never loads.
    with browser.new_context(java_script_enabled=False) as context:
        static = context.new_page()
        static.set_content(html)
        check_static_facets(static)

    # Localhost gives the VIR loader a secure context for resource checks.
    page.route("http://localhost/", lambda route: route.fulfill(body=html, content_type="text/html"))
    page.goto("http://localhost/")
    # The first panel comes from the editor fixture. The remaining pair comes
    # from the generated site with the same label and different facets.
    statement = page.get_by_role("region", name="Lemma sum_even", exact=True)
    reference = check_static_facets(page)
    original_ref = reference.element_handle()
    expect(statement).to_contain_text("A sum in")
    expect(statement.locator("math")).to_have_count(1)
    button = statement.get_by_role("button")
    expect(button).to_contain_text("Example.«sum.even»")
    original = button.element_handle()
    page.add_script_tag(content=fixture["script"])
    page.evaluate("window.hydrate", {"input": fixture["input"]})
    try:
        expect(page.locator("main")).to_have_attribute("data-hydrated", "true")
        button.click()
        page.wait_for_function("window.revealed === '0'")
        assert original.evaluate("node => node === document.querySelector('main button')")
        assert original_ref.evaluate("node => node.isConnected")
        check_static_facets(page)
        assert page.evaluate("window.recovery") is None
    finally:
        page.evaluate("window.release()")
    # React retains Cast's shared stylesheet resource across unmounts.
    expect(page.locator("main > :not(style[data-precedence])")).to_have_count(0)
    expect(page.locator('style[data-precedence^="vir-verso-cast-"]')).to_have_count(1)
    assert not original.evaluate("node => node.isConnected")
    assert not errors


def test_generated_site_blocks(page, browser, statement_site):
    """Hydrate two Cast statements while the native page retains its controls and anchors."""
    site, fixture = statement_site
    selector = "#--informal-preview-zero_add--statement"
    # Use the browser's detached HTML parser as the fixture builder. No page
    # scripts run here. Both readers below receive the same final HTML bytes.
    html = page.evaluate("""([source, blocks]) => {
        const doc = new DOMParser().parseFromString(source, "text/html");
        for (const {selector, html} of blocks) {
            const wrapper = doc.querySelector(selector);
            const heading = wrapper.querySelector(":scope > .bp_heading");
            const extras = heading.querySelector(".bp_extras");
            const mount = doc.createElement("div");
            mount.dataset.siteStatement = "";
            mount.innerHTML = html;
            // Preserve metadata, extras and siblings outside the hydrated subtree.
            wrapper.querySelector(":scope > .bp_content").remove();
            heading.replaceWith(mount);
            if (extras) mount.after(extras);
        }
        return "<!doctype html>" + doc.documentElement.outerHTML;
    }""", [(site / "index.html").read_text(), fixture["siteHtml"]])

    cache_requests = []

    def serve(route):
        path = unquote(urlsplit(route.request.url).path)
        if path == "/":
            route.fulfill(body=html, content_type="text/html")
        elif path == "/hydrate.js":
            route.fulfill(body=fixture["script"], content_type="text/javascript")
        else:
            asset = (site / path.lstrip("/")).resolve()
            assert asset.is_relative_to(site)
            if asset.name == "blueprint-html-cache.json":
                cache_requests.append(path)
            if asset.is_file():
                route.fulfill(path=asset)
            else:
                route.fulfill(status=404)

    def open_statement(view):
        view.route("http://localhost/**", serve)
        view.goto("http://localhost/" + selector)
        statement = view.locator(selector)
        expect(statement).to_have_count(1)
        expect(statement.get_by_role("region", name="Theorem 2 zero_add")).to_be_visible()
        expect(statement.locator("math")).to_have_count(2)
        expect(statement.locator(".decl")).to_have_text("✓ Nat.zero_add")
        expect(statement.locator(".bp_extras")).to_have_count(1)
        expect(statement.locator(".bp_source_ref_chip")).to_have_text("source: Lemma 5")
        expect(view.locator("[data-site-statement]")).to_have_count(2)
        definition = view.locator("#--informal-preview-neutral_element--statement")
        expect(definition.locator("[data-site-statement]")).to_contain_text("A neutral element preserves")
        expect(definition.get_by_role("link", name="addition", exact=True)).to_have_attribute(
            "href", "#--informal-preview-addition--statement"
        )
        expect(view.locator("#--informal-preview-zero_add--proof")).to_have_count(1)
        link = statement.get_by_role("link", name="neutral element")
        expect(link).to_have_attribute("href", "#--informal-preview-neutral_element--statement")
        expect(view.locator(link.get_attribute("href"))).to_have_count(1)
        return link

    with browser.new_context(java_script_enabled=False) as context:
        static = context.new_page()
        open_statement(static).click()
        expect(static).to_have_url("http://localhost/#--informal-preview-neutral_element--statement")

    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    link = open_statement(page)
    original = link.element_handle()
    second = page.locator("#--informal-preview-neutral_element--statement [data-site-statement] a").first.element_handle()
    chip = page.locator(selector + " .bp_source_ref_chip")
    original_chip = chip.element_handle()
    link.focus()
    page.add_script_tag(url="/hydrate.js")
    page.evaluate("window.hydrate", {"input": fixture["input"], "site": True})
    try:
        expect(page.locator('[data-site-statement][data-hydrated="true"]')).to_have_count(2)
        assert second.evaluate("node => node.isConnected")
        assert original.evaluate("node => node === document.activeElement")
        assert page.evaluate("window.recovery") is None
        link.hover()
        panel = page.locator("#bp-inline-preview-panel")
        expect(panel).to_contain_text("A neutral element preserves its argument", timeout=15000)
        panel.locator('[data-bp-preview-key="addition--statement"]').hover()
        child = page.locator("#bp-inline-preview-child-panel")
        expect(child).to_contain_text("Addition combines two natural numbers")
        page.keyboard.press("Escape")
        expect(child).not_to_be_visible()
        expect(panel).to_be_visible()
        page.keyboard.press("Escape")
        expect(panel).not_to_be_visible()
        chip.hover()
        source = page.locator(".bp_source_ref_panel:not([hidden])")
        expect(source).to_contain_text("Elementary Arithmetic")
        expect(source).to_contain_text("anchor zero-add")
        page.mouse.move(1, 1)
        expect(source).not_to_be_visible()
        token = page.locator('.bp_code_panel .token[data-binding="const-Nat.zero_add"]:visible').first
        token.hover()
        expect(page.locator(".tippy-box").last).to_contain_text("zero_add")
        link.click()
        expect(page).to_have_url("http://localhost/#--informal-preview-neutral_element--statement")
    finally:
        page.evaluate("window.release()")
    assert not original.evaluate("node => node.isConnected")
    assert not second.evaluate("node => node.isConnected")
    assert original_chip.evaluate("node => node.isConnected")
    assert not errors
    assert not cache_requests
