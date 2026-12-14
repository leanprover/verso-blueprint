"""Replay editor events against the generated graph host in the VIR Client job."""
import subprocess
from pathlib import Path

from playwright.sync_api import expect


ROOT = Path(__file__).resolve().parents[2]


def test_widget_graph(page):
    script = subprocess.check_output(
        ["node", "tests/widget_graph_fixture.mjs"],
        cwd=ROOT, text=True,
    )
    page.route("http://localhost/**", lambda route: route.fulfill(body="<main></main>", content_type="text/html"))
    page.goto("http://localhost/")
    page.add_script_tag(content=script)
    run = page.evaluate
    graph = page.locator("#graph")
    chip = page.locator(".vbp-live-graph-focus")
    panel = page.locator(".vbp-live-graph-panel")

    run("ide.enabled = false; ide.move(0)")
    assert run("[ide.requests, ide.bundles]") == [0, 0]
    run("ide.enabled = true; ide.move(1)")
    expect(graph).to_have_text("graph 1")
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

    # Only the declaration under the cursor should acquire the separate Cast program.
    assert run("[ide.statements, ide.statementBundles]") == [0, 0]
    run("ide.enabled = true; ide.label = 'sum_even'; ide.declaration = 'Example.«sum.even»'; ide.move(11)")
    statement = page.get_by_role("region", name="Statement Preview")
    expect(statement).to_contain_text("A sum in")
    expect(statement.locator("math")).to_have_count(1)
    page.set_viewport_size({"width": 280, "height": 800})
    assert statement.evaluate("el => el.scrollWidth <= el.clientWidth")
    decl = statement.get_by_role("button", name="Example.«sum.even» — Proved")
    decl.press("Enter")
    assert run("ide.lastTarget.range.line") == 42
    run("ide.move(12)")
    expect(statement).to_have_attribute("aria-busy", "false")
    assert run("[ide.statements, ide.statementBundles]") == [1, 1]

    # Different declarations may share a label. Ignore stale navigation and
    # keep the previous graph focus when the cursor moves onto whitespace.
    run("ide.holdStatement = true; ide.declaration = 'Other.sum'; ide.move(13)")
    expect(decl).to_be_disabled()
    page.wait_for_function("() => typeof ide.resumeStatement === 'function'")
    run("ide.remote = true; ide.resumeStatement()")
    statement.get_by_role("button", name="Open statement").click()
    assert run("ide.lastTarget.uri") == "file:///Other.lean"
    run("ide.declaration = null; ide.label = null; ide.move(14)")
    expect(statement).to_have_count(0)
    expect(chip).to_contain_text("sum_even")
    assert run("[ide.statements, ide.statementBundles]") == [2, 1]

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
    assert run("[ide.bundles, ide.statementBundles]") == [1, 1]
