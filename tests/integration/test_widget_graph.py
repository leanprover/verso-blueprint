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
    panel = page.locator("details")

    run("ide.enabled = false; ide.move(0)")
    assert run("[ide.requests, ide.bundles]") == [0, 0]
    run("ide.enabled = true; ide.move(1)")
    expect(graph).to_have_text("graph 1")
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

    page.locator("summary").click()
    expect(graph).to_have_count(0)
    run("ide.change(3)")
    run("ide.progress(3, [])")
    assert run("ide.requests") == 3
    page.locator("summary").click()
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

    # The option can change between cursorInfo and graphView. The newer empty
    # reply must recheck the option and quietly unmount, without an error.
    before = run("ide.cursors")
    run("ide.disableDuringRequest = true; ide.label = 'optOut'; ide.move(8)")
    expect(panel).to_have_count(0)
    expect(page.get_by_role("alert")).to_have_count(0)
    assert run("ide.cursors") == before + 2
