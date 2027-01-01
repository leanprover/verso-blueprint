import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import pytest
from playwright.sync_api import Page, expect

from conftest import _shared_session_root, prebuilt_site_is_current, resolve_prebuilt_showcase_dir
from scripts.blueprint_harness_utils import lean_low_priority_command
from support import (
    PACKAGE_ROOT,
    assert_no_runtime_errors,
    blueprint_render_api_script,
    find_free_port,
    hold_preview_response,
    lake_build_lock,
    record_runtime_errors,
    wait_for_server,
)


SHOWCASE_SINGLE_REQUIRED_FILES = (
    "index.html",
    "-verso-data/blueprint-manifest.json",
    "-verso-data/blueprint-html-cache.json",
    "-verso-data/blueprint-page-runtime.mjs",
)


def _resolve_prebuilt_showcase_output(site_dir_opt: str | None) -> Path | None:
    candidate = resolve_prebuilt_showcase_dir(site_dir_opt)
    if candidate is None:
        return None
    single = candidate / "html-single"
    if prebuilt_site_is_current(single, SHOWCASE_SINGLE_REQUIRED_FILES):
        return candidate
    return None


def resolve_or_build_showcase_single_output(site_dir_opt: str | None, session_root: Path) -> Path:
    prebuilt = _resolve_prebuilt_showcase_output(site_dir_opt)
    if prebuilt is not None:
        return prebuilt
    destination = session_root / "session-single-preview_runtime_showcase"
    with lake_build_lock():
        if destination.is_dir() and all(
            (destination / "html-single" / rel).is_file() for rel in SHOWCASE_SINGLE_REQUIRED_FILES
        ):
            return destination
        project_dir = PACKAGE_ROOT / "tests" / "test_blueprints" / "preview_runtime_showcase"
        subprocess.run(
            lean_low_priority_command(PACKAGE_ROOT, "lake", "build", "PreviewRuntimeShowcase"),
            cwd=project_dir,
            check=True,
        )
        staging_root = Path(tempfile.mkdtemp(prefix=".staging-single-", dir=session_root))
        try:
            subprocess.run(
                lean_low_priority_command(
                    PACKAGE_ROOT,
                    "lake",
                    "exe",
                    "vbp",
                    "build",
                    "--site",
                    "PreviewRuntimeShowcase.Site:PreviewRuntimeShowcase.siteSingle",
                    "--output",
                    str(staging_root),
                ),
                cwd=project_dir,
                check=True,
            )
            staged_single = staging_root / "html-single"
            if not all((staged_single / rel).is_file() for rel in SHOWCASE_SINGLE_REQUIRED_FILES):
                raise RuntimeError(f"Incomplete staged single-page showcase at {staged_single}")
            os.replace(staging_root, destination)
        finally:
            if staging_root.exists():
                shutil.rmtree(staging_root, ignore_errors=True)
    return destination


@pytest.fixture(scope="session")
def preview_runtime_showcase_output_dir(request, tmp_path_factory) -> Path:
    return resolve_or_build_showcase_single_output(
        request.config.getoption("--site-dir"),
        _shared_session_root(tmp_path_factory),
    )


@pytest.fixture(scope="session")
def preview_runtime_showcase_root_server(preview_runtime_showcase_output_dir: Path):
    port = find_free_port()
    proc = subprocess.Popen(
        [sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1"],
        cwd=preview_runtime_showcase_output_dir,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    server_url = f"http://127.0.0.1:{port}"
    wait_for_server(server_url, proc)
    yield server_url
    proc.terminate()
    proc.wait()


def wait_for_graph(page: Page):
    page.wait_for_function(
        """() => {
            const canvas = document.querySelector(".bp_graph_canvas");
            const svg = canvas ? canvas.querySelector("svg") : null;
            return !!canvas && !!svg;
        }"""
    )


def goto_graph_page(page: Page, url: str):
    page.goto(url, wait_until="domcontentloaded", timeout=60000)


def wait_for_rendered_variant(page: Page, variant: str):
    page.wait_for_function(
        """(expectedVariant) => {
            const block = document.querySelector(".bp_graph_fullwidth");
            const canvas = document.querySelector(".bp_graph_canvas");
            const select = document.querySelector(".bp_graph_view_select");
            const svg = canvas ? canvas.querySelector("svg") : null;
            const state = block ? block.__bpGraphState : null;
            return (
                !!select &&
                !!svg &&
                !!state &&
                select.value === expectedVariant &&
                state.renderedVariantKey === expectedVariant &&
                canvas.dataset.bpGraphRender === String(state.renderToken)
            );
        }""",
        arg=variant,
    )


def hold_graph_layout(page: Page, *, action: str = "direction"):
    """Run a real layout but hold the callback that commits its SVG."""
    block = page.locator(".bp_graph_fullwidth").first
    pending = block.evaluate_handle("""(block, action) => {
        const proto = Object.getPrototypeOf(block.__bpGraphState.graphviz);
        const dot = proto.dot;
        const pending = {};
        proto.dot = function (source, commit) {
            // Graphviz can queue another call to this.dot during initialization.
            proto.dot = dot;
            return dot.call(this, source, () => {
                pending.resume = () => {
                    let rendered = false;
                    this.on("renderStart.test", () => { rendered = true; });
                    commit.call(this);
                    this.on("renderStart.test", null);
                    return rendered;
                };
            });
        };
        try {
            if (action === "refresh") {
                block.__bpGraphState.render();
            } else if (action === "group-preview") {
                const svg = block.querySelector(".bp_graph_canvas svg");
                const data = JSON.parse(block.querySelector(".bp-graph-data").textContent);
                const targets = new Map(data.variants.find(v => v.key === "group").hoverOnNodeId);
                const node = [...svg.querySelectorAll("g.node")].find(n => targets.has(n.id));
                node.dispatchEvent(new MouseEvent("mouseover", {bubbles: true}));
            } else {
                const direction = block.querySelector(".bp_graph_direction_select");
                direction.value = direction.value === "LR" ? "TB" : "LR";
                direction.dispatchEvent(new Event("change", {bubbles: true}));
            }
            return pending;
        } finally {
            proto.dot = dot;
        }
    }""", action)
    try:
        return page.wait_for_function("pending => pending.resume", arg=pending)
    finally:
        pending.dispose()


def graph_transform(page: Page):
    return page.evaluate(
        """() => {
            const canvas = document.querySelector(".bp_graph_canvas");
            const svg = canvas ? canvas.querySelector("svg") : null;
            const graph = svg ? (svg.querySelector("g.graph") || svg.querySelector("g")) : null;
            return graph ? graph.getAttribute("transform") : null;
        }"""
    )


def assert_graph_has_zoom_handlers(page: Page):
    assert page.evaluate(
        """() => {
            const svg = document.querySelector(".bp_graph_canvas svg");
            if (!svg || !Array.isArray(svg.__on) || !svg.__zoom) return false;
            return svg.__on.some((entry) => entry.type === "mousedown" && entry.name === "zoom");
        }"""
    )


def assert_graph_can_be_dragged(page: Page):
    svg = page.locator(".bp_graph_canvas svg").first
    svg.scroll_into_view_if_needed()
    drag_x, drag_y = 90, 36
    # Group nodes can open a hover preview over the canvas. Start the drag
    # over the SVG background so the SVG receives the mouse press.
    start = svg.evaluate(
        """(svg, [dx, dy]) => {
            const rect = svg.getBoundingClientRect();
            const background = svg.querySelector("g.graph > polygon");
            const left = Math.max(0, rect.left);
            const right = Math.min(window.innerWidth, rect.right) - dx;
            const top = Math.max(0, rect.top);
            const bottom = Math.min(window.innerHeight, rect.bottom) - dy;
            for (const row of [0.3, 0.5, 0.7, 0.1, 0.9]) {
                for (const column of [0.25, 0.5, 0.75, 0.1, 0.9]) {
                    const x = left + (right - left) * column;
                    const y = top + (bottom - top) * row;
                    const hit = document.elementFromPoint(x, y);
                    if (hit === svg || (background && hit === background)) return [x, y];
                }
            }
            return null;
        }""",
        [drag_x, drag_y],
    )
    assert start is not None, "Expected an unobstructed graph background for panning"
    start_x, start_y = start
    page.mouse.move(start_x, start_y)
    before = graph_transform(page)
    assert before is not None
    page.mouse.down()
    page.mouse.move(start_x + drag_x, start_y + drag_y, steps=6)
    page.mouse.up()
    page.wait_for_function(
        """(previousTransform) => {
            const canvas = document.querySelector(".bp_graph_canvas");
            const svg = canvas ? canvas.querySelector("svg") : null;
            const graph = svg ? (svg.querySelector("g.graph") || svg.querySelector("g")) : null;
            return !!graph && graph.getAttribute("transform") !== previousTransform;
        }""",
        arg=before,
    )


def graph_visibility_metrics(page: Page):
    return page.evaluate(
        """() => {
            const canvas = document.querySelector(".bp_graph_canvas");
            const svg = canvas ? canvas.querySelector("svg") : null;
            const graph = svg ? (svg.querySelector("g.graph") || svg.querySelector("g")) : null;
            if (!canvas || !svg || !graph) return null;
            const canvasRect = canvas.getBoundingClientRect();
            const graphRect = graph.getBoundingClientRect();
            return {
                canvasTop: canvasRect.top,
                canvasHeight: canvasRect.height,
                graphTop: graphRect.top,
                graphBottom: graphRect.bottom,
            };
        }"""
    )


def graph_dimensions(page: Page):
    return page.evaluate(
        """() => {
            const canvas = document.querySelector(".bp_graph_canvas");
            const svg = canvas ? canvas.querySelector("svg") : null;
            const graph = svg ? (svg.querySelector("g.graph") || svg.querySelector("g")) : null;
            if (!canvas || !svg || !graph) return null;
            const graphRect = graph.getBoundingClientRect();
            return {
                width: graphRect.width,
                height: graphRect.height,
                activeDirection: canvas.getAttribute("data-bp-active-direction") || "",
                activePack: canvas.getAttribute("data-bp-active-pack") || "",
            };
        }"""
    )


def assert_graph_is_well_placed(page: Page):
    metrics = graph_visibility_metrics(page)
    assert metrics is not None
    assert metrics["graphTop"] < metrics["canvasTop"] + 0.35 * metrics["canvasHeight"]
    assert metrics["graphBottom"] > metrics["canvasTop"] + 0.5 * metrics["canvasHeight"]


def first_preview_node(page: Page):
    """The first previewable node inside the visible canvas; large graphs open zoomed in."""
    page.locator(".bp_graph_canvas svg g.node[tabindex='0']").first.wait_for()
    index = page.evaluate(
        """() => {
          const canvas = document.querySelector(".bp_graph_canvas").getBoundingClientRect();
          const nodes = [...document.querySelectorAll(".bp_graph_canvas svg g.node[tabindex='0']")];
          return nodes.findIndex((node) => {
            const box = node.getBoundingClientRect();
            return box.left >= canvas.left && box.right <= canvas.right &&
              box.top >= canvas.top && box.bottom <= canvas.bottom;
          });
        }"""
    )
    assert index >= 0, "no previewable graph node is visible in the canvas"
    return page.locator(".bp_graph_canvas svg g.node[tabindex='0']").nth(index)


def preview_node_by_label(page: Page, label: str):
    node = page.locator(".bp_graph_canvas svg g.node[tabindex='0']").filter(has_text=label).first
    node.wait_for()
    return node


def open_group_view(server: str, page: Page):
    """Read the generated group destinations independently of the runtime bindings."""
    goto_graph_page(page, f"{server}/Dependency-Graph/")
    wait_for_rendered_variant(page, "full")
    block = page.locator(".bp_graph_fullwidth").first
    block.locator(".bp_graph_view_select").select_option("group")
    wait_for_rendered_variant(page, "group")
    data = json.loads(block.locator("script.bp-graph-data").text_content())
    return block, next(v for v in data["variants"] if v["key"] == "group")


class TestGraphLayoutRuntime:
    def test_graph_adapter_exposes_rendered_page_and_manifest_data(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")

        graph_data = page.evaluate(
            blueprint_render_api_script(
                """
                const block = document.querySelector(".bp_graph_fullwidth");
                const graphModule = await import(new URL("-verso-data/blueprint-graph-core.mjs", document.baseURI));
                const pageGraph = graphModule.getGraphData(block);
                const variants = graphModule.getGraphVariants(block);
                const sample = pageGraph.nodes.find((node) => node.label === "used_target") || null;
                const rawManifest = await (await fetch(new URL("-verso-data/blueprint-manifest.json", document.baseURI))).json();
                const manifestNodesByLabel = new Map(
                    (rawManifest.nodes || []).map((row) => [row.label, row])
                );
                const frontierDiagnostics = rawManifest.frontier?.sourceDiagnostics || [];
                const nativeAssessment = (label) => {
                    const node = pageGraph.nodes.find((candidate) => candidate.label === label) || null;
                    const assessment = manifestNodesByLabel.get(label)?.assessment;
                    const diagnostics = frontierDiagnostics
                        .filter((entry) => entry.node === label)
                        .map((entry) => entry.diagnostic);
                    return node && assessment ? {
                        statement: assessment.statement,
                        implementation: assessment.implementation,
                        proof: assessment.proof,
                        graphOmitsAssessment: !Object.hasOwn(node, "assessment"),
                        manifestOmitsDetails: !Object.hasOwn(assessment, "details"),
                        proofStatus: node.proofStatus,
                        actionableStage: node.actionableStage,
                        sourceParseFailed: diagnostics.some((diagnostic) => diagnostic.code === "source-parse-failed")
                    } : null;
                };
                const fixtureAssessments = Object.fromEntries([
                    "panel_external_definition",
                    "panel_external_theorem",
                    "panel_external_warning"
                ].map((label) => [label, nativeAssessment(label)]));
                return {
                    hasLegacyGlobal: typeof window.bpGraphApi !== "undefined",
                    previewHasGraphData: typeof api.getGraphData === "function",
                    previewHasLoadGraphs: typeof api.loadGraphs === "function",
                    pageKey: pageGraph.key,
                    pageNodes: pageGraph.nodes.length,
                    pageEdges: pageGraph.edges.length,
                    pageGroups: pageGraph.groups.length,
                    pageSchemaVersion: pageGraph.schemaVersion,
                    sampleOmitsAssessment: !!sample && !Object.hasOwn(sample, "assessment"),
                    sampleHasActionableStage: !!sample &&
                        Object.prototype.hasOwnProperty.call(sample, "actionableStage") &&
                        (sample.actionableStage === null || ["statement", "implementation", "proof"].includes(sample.actionableStage)),
                    variantKeys: variants.map((variant) => variant.key),
                    sampleTitle: sample ? sample.title : "",
                    sampleHref: sample ? sample.href : "",
                    fixtureAssessments
                };
                """
            )
        )

        assert graph_data["hasLegacyGlobal"] is False
        assert graph_data["previewHasGraphData"] is False
        assert graph_data["previewHasLoadGraphs"] is False
        assert graph_data["pageKey"].startswith("graph:#<")
        assert graph_data["pageNodes"] >= 55
        assert graph_data["pageEdges"] >= 13
        assert graph_data["pageGroups"] >= 3
        assert graph_data["pageSchemaVersion"] == 12
        assert graph_data["sampleOmitsAssessment"]
        assert graph_data["sampleHasActionableStage"]
        assert {"full", "group"}.issubset(set(graph_data["variantKeys"]))
        assert graph_data["sampleTitle"].startswith("Definition")
        assert graph_data["sampleHref"] == "Preview-Relationships/#--informal-preview-used_target--statement"
        for label in ("panel_external_definition", "panel_external_theorem"):
            assessment = graph_data["fixtureAssessments"][label]
            assert assessment is not None, f"missing captured assessment for {label}"
            assert assessment["statement"] == "complete"
            body_role = "implementation" if label.endswith("definition") else "proof"
            assert assessment[body_role] == "complete"
            assert assessment["graphOmitsAssessment"] is True
            assert assessment["manifestOmitsDetails"] is True
            assert assessment["sourceParseFailed"] is False

        admitted = graph_data["fixtureAssessments"]["panel_external_warning"]
        assert admitted is not None, "missing captured assessment for the admitted theorem"
        assert admitted["statement"] == "complete"
        assert admitted["proof"] == "unfinished"
        assert admitted["graphOmitsAssessment"] is True
        assert admitted["manifestOmitsDetails"] is True
        assert admitted["proofStatus"] == "incomplete"
        assert admitted["actionableStage"] == "proof"
        assert admitted["sourceParseFailed"] is False

    def test_graph_adapter_rejects_obsolete_or_malformed_records(
        self, server: str, page: Page
    ):
        goto_graph_page(page, f"{server}/Dependency-Graph/")

        keys = page.evaluate(
            blueprint_render_api_script(
                """
                const graphModule = await import(new URL("-verso-data/blueprint-graph-core.mjs", document.baseURI));
                const fullLegend = graphModule.getGraphData(document).legends[0];
                const fullVariant = {
                    key: "full",
                    label: "Full Graph",
                    dot: "strict digraph {}",
                    options: { direction: "TB", pack: false },
                    selectOnNodeId: [],
                    hoverOnNodeId: [],
                    previewKeyByNodeId: []
                };
                const schemaVersion = 12;
                const completeRecord = (key, variants) => ({
                    schemaVersion,
                    key,
                    nodes: [],
                    edges: [],
                    groups: [],
                    legends: [fullLegend],
                    variants
                });
                const node = {
                    label: "node",
                    title: "Node",
                    displayLabel: "Node",
                    kind: "theorem",
                    parent: null,
                    href: null,
                    previewKey: null,
                    statementUses: [],
                    proofUses: [],
                    actionableStage: "proof",
                    statementStatus: "formalized",
                    proofStatus: "incomplete",
                    warnings: { unknownRef: false },
                    visual: { shape: "ellipse", style: "filled", fillcolor: "#fff", color: "#000",
                        penwidth: "1", fontcolor: "#000", peripheries: 1 }
                };
                const withNode = (key, changes = {}) => ({
                    ...completeRecord(key, [fullVariant]), nodes: [{ ...node, ...changes }]
                });
                const records = [
                    completeRecord("graph:current", [fullVariant]),
                    { ...completeRecord("graph:old-schema", [fullVariant]), schemaVersion: 11 },
                    withNode("graph:finalized-status"),
                    withNode("graph:unassessed", {
                        actionableStage: null, statementStatus: "unassessed", proofStatus: "unassessed"
                    }),
                    withNode("graph:unassessed-actionable", {
                        statementStatus: "unassessed", proofStatus: "unassessed"
                    }),
                    withNode("graph:unassessed-with-proof", {
                        statementStatus: "unassessed", actionableStage: null
                    }),
                    withNode("graph:mixed-role-proof", { statementStatus: "blocked" }),
                    withNode("graph:implementation", { statementStatus: "ready", actionableStage: "implementation", proofStatus: "none" }),
                    withNode("graph:proof-already-complete", { proofStatus: "formalized" }),
                    withNode("graph:statement-already-complete", { actionableStage: "statement" }),
                    withNode("graph:legacy-warning", {
                        warnings: { unknownRef: false, missingExternalDecl: false }
                    }),
                    withNode("graph:invalid-actionable-stage", { actionableStage: "ready" }),
                    withNode("graph:missing-actionable-stage", { actionableStage: undefined }),
                    ...[
                        { label: undefined },
                        { statementStatus: undefined },
                        { statementStatus: { toString: () => "formalized" } },
                        { proofStatus: "invalid" },
                        { kind: "invalid" },
                        { proofUses: [{ label: "other", origin: "manual", intent: 3 }] },
                        { visual: { ...node.visual, gradientangle: 90 } },
                        { visual: { ...node.visual, peripheries: -1 } }
                    ].map((change, index) => ({
                        ...completeRecord(`graph:invalid-node-${index}`, [fullVariant]),
                        nodes: [{ ...node, ...change }]
                    })),
                    {
                        ...completeRecord("graph:invalid-edge", [fullVariant]),
                        edges: [{ source: "a", target: "b", axes: ["implementation"] }]
                    },
                    {
                        ...completeRecord("graph:invalid-group", [fullVariant]),
                        groups: [{ label: "group", title: "Group", declared: true, children: [0] }]
                    },
                    {
                        ...completeRecord("graph:invalid-legend", [fullVariant]),
                        legends: [{ ...fullLegend, groups: [] }]
                    },
                    completeRecord("graph:no-variants", []),
                    completeRecord("graph:blank-dot", [
                        { ...fullVariant, dot: " " }
                    ]),
                    completeRecord("graph:invalid-options", [
                        { ...fullVariant, options: { direction: "sideways", pack: false } }
                    ]),
                    completeRecord("graph:invalid-pair", [
                        { ...fullVariant, previewKeyByNodeId: [["node-only"]] }
                    ]),
                    completeRecord("graph:duplicate-variant", [
                        fullVariant,
                        { ...fullVariant, label: "Duplicate Full Graph" }
                    ]),
                    completeRecord("graph:missing-full", [
                        { ...fullVariant, key: "group", label: "Group View" }
                    ]),
                    completeRecord("graph:unknown-variant-target", [
                        { ...fullVariant, selectOnNodeId: [["node-id", "missing"]] }
                    ]),
                    completeRecord("graph:duplicate-node-mapping", [
                        {
                            ...fullVariant,
                            previewKeyByNodeId: [
                                ["node-id", "preview:first"],
                                ["node-id", "preview:second"]
                            ]
                        }
                    ]),
                    {
                        schemaVersion,
                        key: "graph:incomplete-record",
                        nodes: [],
                        edges: [],
                        groups: []
                    }
                ];
                const graphs = records.map(graphModule.decodeGraphData).filter(Boolean);
                return {
                    keys: graphs.map((graph) => graph.key),
                    actionableStage: graphs.find((graph) => graph.key === "graph:finalized-status")
                        .nodes[0].actionableStage
                };
                """
            )
        )

        assert keys["keys"] == [
            "graph:current", "graph:finalized-status", "graph:unassessed",
            "graph:mixed-role-proof", "graph:implementation",
        ]
        assert keys["actionableStage"] == "proof"

    def test_graph_can_hydrate_a_generated_block_again(self, server: str, page: Page):
        """A slide can insert a generated graph after the initial document scan."""
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_rendered_variant(page, "full")
        page.evaluate(blueprint_render_api_script("""
            const {renderGraphs} = await import('/-verso-data/Commands/graph.mjs');
            const html = await (await fetch(location.href)).text();
            const fragment = new DOMParser().parseFromString(html, 'text/html');
            const block = fragment.querySelector('.bp_graph_fullwidth');
            block.dataset.bpGraphLayout = 'fill';
            const host = document.createElement('section');
            host.style.height = '520px';
            host.appendChild(block);
            document.querySelector('.bp_graph_fullwidth').replaceWith(host);
            await renderGraphs(api, {root: host, refresh: true});
        """))
        wait_for_rendered_variant(page, "full")
        canvas = page.locator(".bp_graph_canvas")
        assert canvas.bounding_box()["height"] > 300
        first_preview_node(page).press("Enter")
        expect(page.locator(".bp_graph_preview")).to_be_visible()

    def test_generated_graph_exposes_embedded_graph_data_and_matching_legend(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        result = page.evaluate(
            blueprint_render_api_script(
                """
                const graphModule = await import(new URL("-verso-data/blueprint-graph-core.mjs", document.baseURI));
                const block = document.querySelector(".bp_graph_fullwidth");
                const graph = graphModule.getGraphData(document);
                if (!block || !graph) return { ok: false, reason: "missing embedded graph" };
                const sourceVariantKeys = Array.isArray(graph.variants)
                    ? graph.variants.map((variant) => variant.key)
                    : [];
                const legendMatches = (root) => graph.legends.every((legend) => {
                    const section = root?.querySelector(`.bp_graph_legend[data-bp-legend-kind="${legend.kind}"]`);
                    const note = section?.querySelector(".bp_graph_legend_note")?.textContent.trim();
                    const groups = Array.from(section?.querySelectorAll(".bp_graph_legend_group") ?? []);
                    return note === legend.note && groups.length === legend.groups.length &&
                        groups.every((group, i) =>
                            group.querySelector(".bp_graph_legend_group_title")?.textContent.trim() ===
                                legend.groups[i].title &&
                            JSON.stringify(Array.from(group.querySelectorAll(".bp_graph_legend_item"),
                                (item) => item.textContent.trim())) ===
                                JSON.stringify(legend.groups[i].items.map((item) => item.label)));
                });
                const controlIds = Array.from(block.querySelectorAll("[id]"), (node) => node.id);
                const associations = Array.from(block.querySelectorAll("[for], [aria-controls]")).every((node) => {
                    const id = node.getAttribute("for") || node.getAttribute("aria-controls");
                    return controlIds.includes(id);
                });
                const select = block.querySelector(".bp_graph_view_select");
                const directionSelect = block.querySelector(".bp_graph_direction_select");
                const packInput = block.querySelector(".bp_graph_pack_input");
                return {
                    ok: true,
                    sourceVariantKeys,
                    graphKey: graph.key,
                    pageLegendMatches: legendMatches(block),
                    uniqueControlIds: controlIds.length > 0 && controlIds.length === new Set(controlIds).size,
                    associations,
                    viewCount: select ? select.options.length : 0,
                    direction: directionSelect ? directionSelect.value : "",
                    pack: packInput ? packInput.checked : false,
                    expectedDirection: graph.variants[0]?.options?.direction || "TB",
                    expectedPack: !!graph.variants[0]?.options?.pack
                };
                """
            )
        )

        assert result["ok"], result
        assert {"full", "group"}.issubset(set(result["sourceVariantKeys"]))
        assert result["graphKey"].startswith("graph:#<")
        assert result["pageLegendMatches"]
        assert result["uniqueControlIds"]
        assert result["associations"]
        assert result["viewCount"] >= 2
        assert result["direction"] == result["expectedDirection"]
        assert result["pack"] is result["expectedPack"]

    def test_single_page_graph_canvas_does_not_collapse(
        self,
        preview_runtime_showcase_root_server: str,
        page: Page,
    ):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{preview_runtime_showcase_root_server}/html-single/")
        wait_for_graph(page)

        metrics = page.evaluate(
            """() => {
                const block = document.querySelector(".bp_graph_fullwidth");
                const canvas = document.querySelector(".bp_graph_canvas");
                const svg = canvas ? canvas.querySelector("svg") : null;
                const state = block ? block.__bpGraphState : null;
                if (!block || !canvas || !svg || !state) return null;
                const canvasRect = canvas.getBoundingClientRect();
                const svgRect = svg.getBoundingClientRect();
                return {
                    canvasHeight: canvasRect.height,
                    svgHeight: svgRect.height,
                    rendered: canvas.dataset.bpGraphRender === String(state.renderToken),
                    layout: canvas.getAttribute("data-bp-graph-layout") || "",
                    path: window.location.pathname,
                };
            }"""
        )

        assert metrics is not None
        assert metrics["path"].endswith("/html-single/")
        assert metrics["rendered"]
        assert metrics["layout"] == ""
        assert metrics["canvasHeight"] > 240
        assert metrics["svgHeight"] > 200

    def test_single_page_graph_decodes_embedded_nodes(
        self,
        preview_runtime_showcase_root_server: str,
        page: Page,
    ):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{preview_runtime_showcase_root_server}/html-single/")

        graph_data = page.locator(".bp_graph_fullwidth script.bp-graph-data").first
        graph_nodes = json.loads(graph_data.text_content())["nodes"]
        assert any(node["label"] == "used_target" for node in graph_nodes)
        decoded_nodes = page.evaluate(blueprint_render_api_script("""
            const graph = await import(new URL("-verso-data/blueprint-graph-core.mjs", document.baseURI));
            return graph.getGraphData(document.querySelector(".bp_graph_fullwidth")).nodes;
        """))
        assert decoded_nodes == graph_nodes

    def test_graph_legend_is_collapsed_by_default_and_tracks_variant_switch(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        button = page.locator(".bp_graph_legend_button").first
        panel = page.locator(".bp_graph_legend_popover").first
        selector = page.locator(".bp_graph_view_select").first

        assert button.get_attribute("aria-expanded") == "false"
        assert panel.evaluate("el => el.hidden") is True

        button.click()
        page.wait_for_function(
            """() => {
                const button = document.querySelector(".bp_graph_legend_button");
                const panel = document.querySelector(".bp_graph_legend_popover");
                const fullLegend = document.querySelector('.bp_graph_legend[data-bp-legend-kind="full"]');
                return (
                    !!button &&
                    !!panel &&
                    button.getAttribute("aria-expanded") === "true" &&
                    !panel.hidden &&
                    !!fullLegend &&
                    !fullLegend.hidden
                );
            }"""
        )

        selector.select_option("group")
        page.wait_for_function(
            """() => {
                const select = document.querySelector(".bp_graph_view_select");
                const fullLegend = document.querySelector('.bp_graph_legend[data-bp-legend-kind="full"]');
                const groupLegend = document.querySelector('.bp_graph_legend[data-bp-legend-kind="group"]');
                return (
                    !!select &&
                    !!fullLegend &&
                    !!groupLegend &&
                    select.value === "group" &&
                    fullLegend.hidden &&
                    !groupLegend.hidden
                );
            }"""
        )

    def test_graph_popovers_stay_within_the_toolbar_width(self, server: str, page: Page):
        """Neither the leftmost control nor a wrapped toolbar pushes its popup off the graph."""
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)
        block = page.locator(".bp_graph_fullwidth").first
        for kind in ("legend", "options"):
            block.locator(f".bp_graph_{kind}_button").click()
            panel = block.locator(f".bp_graph_{kind}_popover")
            expect(panel).to_be_visible()
            for width in (1400, 630, 1400):
                page.set_viewport_size({"width": width, "height": 900})
                assert panel.evaluate("""panel => {
                    const bar = panel.closest('.bp_graph_fullwidth').querySelector('.bp_graph_controls');
                    const {left, right, bottom} = bar.getBoundingClientRect();
                    const box = panel.getBoundingClientRect();
                    return box.top >= bottom && box.left >= left - 1 && box.right <= right + 1;
                }"""), (kind, width)
            page.keyboard.press("Escape")
            expect(panel).to_be_hidden()

    def test_graph_options_popover_switches_direction(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        options_button = page.locator(".bp_graph_options_button").first
        options_panel = page.locator(".bp_graph_options_popover").first
        direction_selector = page.locator(".bp_graph_direction_select").first
        pack_input = page.locator(".bp_graph_pack_input").first

        initial = graph_dimensions(page)
        assert initial is not None
        assert initial["activeDirection"] == "TB"
        assert initial["activePack"] == "true"

        options_button.click()
        page.wait_for_function(
            """() => {
                const button = document.querySelector(".bp_graph_options_button");
                const panel = document.querySelector(".bp_graph_options_popover");
                const select = document.querySelector(".bp_graph_direction_select");
                const pack = document.querySelector(".bp_graph_pack_input");
                return (
                    !!button &&
                    !!panel &&
                    !!select &&
                    !!pack &&
                    button.getAttribute("aria-expanded") === "true" &&
                    !panel.hidden &&
                    select.value === "TB" &&
                    pack.checked
                );
            }"""
        )

        direction_selector.select_option("LR")
        page.wait_for_function(
            """() => {
                const canvas = document.querySelector(".bp_graph_canvas");
                const select = document.querySelector(".bp_graph_direction_select");
                const panel = document.querySelector(".bp_graph_options_popover");
                return (
                    !!canvas &&
                    !!select &&
                    !!panel &&
                    select.value === "LR" &&
                    canvas.getAttribute("data-bp-active-direction") === "LR" &&
                    panel.hidden
                );
            }"""
        )

        options_button.click()
        page.wait_for_function(
            """() => {
                const panel = document.querySelector(".bp_graph_options_popover");
                const pack = document.querySelector(".bp_graph_pack_input");
                return !!panel && !!pack && !panel.hidden && pack.checked;
            }"""
        )
        pack_input.uncheck()
        page.wait_for_function(
            """() => {
                const block = document.querySelector(".bp_graph_fullwidth");
                const canvas = document.querySelector(".bp_graph_canvas");
                const pack = document.querySelector(".bp_graph_pack_input");
                const state = block ? block.__bpGraphState : null;
                return (
                    !!canvas &&
                    !!pack &&
                    !!state &&
                    !pack.checked &&
                    canvas.getAttribute("data-bp-active-pack") === "false" &&
                    canvas.dataset.bpGraphRender === String(state.renderToken)
                );
            }"""
        )
        pack_input.check()
        page.wait_for_function(
            """() => {
                const block = document.querySelector(".bp_graph_fullwidth");
                const canvas = document.querySelector(".bp_graph_canvas");
                const pack = document.querySelector(".bp_graph_pack_input");
                const state = block ? block.__bpGraphState : null;
                return (
                    !!canvas &&
                    !!pack &&
                    !!state &&
                    pack.checked &&
                    canvas.getAttribute("data-bp-active-pack") === "true" &&
                    canvas.dataset.bpGraphRender === String(state.renderToken)
                );
            }"""
        )

        switched = graph_dimensions(page)
        assert switched is not None
        assert switched["activeDirection"] == "LR"
        assert switched["activePack"] == "true"
        assert switched["width"] > switched["height"]
        assert_graph_is_well_placed(page)

    def test_graph_options_popover_uses_readable_mobile_width(self, server: str, page: Page):
        page.set_viewport_size({"width": 390, "height": 844})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        page.locator(".bp_graph_options_button").first.click()
        metrics = page.evaluate(
            """() => {
                const block = document.querySelector(".bp_graph_fullwidth");
                const panel = document.querySelector(".bp_graph_options_popover");
                if (!block || !panel) return null;
                const blockRect = block.getBoundingClientRect();
                const panelRect = panel.getBoundingClientRect();
                return {
                    hidden: panel.hidden,
                    blockWidth: blockRect.width,
                    panelWidth: panelRect.width,
                    leftDelta: Math.abs(panelRect.left - blockRect.left),
                    rightDelta: Math.abs(panelRect.right - blockRect.right)
                };
            }"""
        )

        assert metrics is not None
        assert metrics["hidden"] is False
        assert metrics["panelWidth"] >= min(280, metrics["blockWidth"] * 0.75)
        assert metrics["leftDelta"] <= 1

    def test_graph_preview_uses_the_node_key_when_labels_coincide(self, server: str, page: Page):
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_rendered_variant(page, "full")
        # Give two nodes the same visible caption. The SVG id and the generated
        # variant still identify the selected node unambiguously.
        node = preview_node_by_label(page, "group_peer_one")
        node.evaluate("""node => {
            node.querySelector("text").textContent = "used_target";
            node.focus();
        }""")
        page.keyboard.press("Enter")
        panel = page.locator(".bp_graph_preview").first
        expect(panel).to_contain_text("First peer in the same group.")
        link = panel.locator(".bp_preview_panel_title a")
        expect(link).to_have_attribute("title", "group_peer_one")
        expect(link).to_contain_text("Lemma")
        expect(link).to_have_attribute("href", re.compile(r"#--informal-preview-group_peer_one--statement$"))

    def test_graph_popup_links_to_the_selected_proof(self, server: str, page: Page):
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_rendered_variant(page, "full")
        block = page.locator(".bp_graph_fullwidth").first
        data = json.loads(block.locator("script.bp-graph-data").text_content())
        node = next(n for n in data["nodes"] if n["label"] == "panel_proof_default")
        assert node["href"].endswith("#--informal-preview-panel_proof_default--statement")
        preview_node_by_label(page, node["label"]).press("Enter")
        panel = block.locator(".bp_graph_preview")
        expect(panel).to_contain_text("Only the proof has visible content.")
        link = panel.locator(".bp_preview_panel_title a")
        expect(link).to_contain_text("Proof of " + node["title"])
        expect(link).to_have_attribute("href", re.compile(r"#--informal-preview-panel_proof_default--proof$"))

    def test_group_activation_belongs_to_the_current_canvas(self, server: str, page: Page):
        block, group = open_group_view(server, page)
        selector = block.locator(".bp_graph_view_select")
        node_id, destination = group["selectOnNodeId"][0]
        node = block.locator(f".bp_graph_canvas g.node[id='{node_id}']")
        retired = node.element_handle()
        assert node.evaluate("""node => {
            const press = (options, handled = false) => {
                const ev = new KeyboardEvent('keydown', {
                    key: 'Enter', bubbles: true, cancelable: true, ...options
                });
                if (handled) ev.preventDefault();
                node.dispatchEvent(ev);
                return ev.defaultPrevented;
            };
            return [press({repeat: true}), press({isComposing: true}), press({}, true)];
        }""") == [False, False, True]
        expect(selector).to_have_value("group")
        selector.select_option("full")
        wait_for_rendered_variant(page, "full")
        assert not retired.evaluate("node => node.isConnected")
        retired.dispatch_event("click")
        expect(selector).to_have_value("full")
        selector.select_option("group")
        wait_for_rendered_variant(page, "group")
        node.press("Enter")
        expect(selector).to_have_value(destination)

    def test_dismissed_group_reopens_only_on_a_new_visit(self, server: str, page: Page):
        block, group = open_group_view(server, page)
        node_id, _ = group["hoverOnNodeId"][0]
        node = block.locator(f".bp_graph_canvas g.node[id='{node_id}']")
        panel = block.locator(".bp_group_hover_preview")
        node.dispatch_event("mouseover")
        expect(panel).to_be_visible()
        page.keyboard.press("Escape")
        expect(panel).to_be_hidden()
        node.evaluate("""node => {
            const text = node.querySelector("text");
            const shape = node.querySelector("polygon, path, ellipse");
            if (!shape) throw Error("No group shape");
            text.dispatchEvent(new MouseEvent("mouseover", {bubbles: true, relatedTarget: shape}));
        }""")
        expect(panel).to_be_hidden()
        node.dispatch_event("mouseout")
        node.dispatch_event("mouseover")
        expect(panel).to_be_visible()
        block.locator(".bp_graph_options_button").click()
        block.locator(".bp_graph_preview_placement_select").select_option("anchored")
        expect(panel).to_be_hidden()
        block.locator(".bp_graph_options_popover_close").click()
        node.dispatch_event("mouseover")
        expect(panel).to_be_visible()
        expect(panel).to_have_attribute("data-bp-preview-placement", "anchored")

    def test_graph_node_keyboard_dismissal_returns_focus_to_the_svg(self, server: str, page: Page):
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)
        node = first_preview_node(page)
        panel = page.locator(".bp_graph_preview").first
        node.focus()
        assert node.evaluate("""node => {
            const press = (options, handled = false) => {
                const event = new KeyboardEvent('keydown', {
                    key: 'Enter', bubbles: true, cancelable: true, ...options
                });
                if (handled) event.preventDefault();
                node.dispatchEvent(event);
                return event.defaultPrevented;
            };
            // Even a pending selection owns Escape. All three Enter presses
            // should leave Escape available to the containing page.
            return [press({repeat: true}), press({isComposing: true}), press({}, true),
                    press({key: 'Escape'})];
        }""") == [False, False, True, False]
        expect(panel).to_be_hidden()
        node.press("Space")
        expect(panel).to_be_visible()
        panel.locator(".bp_preview_panel_close").focus()
        page.keyboard.press("Escape")
        expect(panel).to_be_hidden()
        expect(node).to_be_focused()

    def test_graph_preview_defaults_to_pinned(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        panel = page.locator(".bp_graph_preview").first
        node = preview_node_by_label(page, "used_target")

        assert panel.get_attribute("data-bp-preview-mode") == "pinned"
        assert panel.get_attribute("data-bp-preview-placement") == "docked"

        node.hover()
        page.wait_for_timeout(250)
        assert panel.evaluate("el => el.hidden") is True

        node.click()
        page.wait_for_function(
            """() => {
                const panel = document.querySelector(".bp_graph_preview");
                return !!panel && !panel.hidden && panel.getAttribute("data-bp-preview-mode") === "pinned";
            }"""
        )
        title_link = panel.locator(".bp_preview_panel_title a").first
        expect(title_link).to_contain_text("Definition")
        expect(title_link).to_have_attribute(
            "href", re.compile(r"Preview-Relationships/#--informal-preview-used_target--statement$")
        )
        expect(title_link).to_have_attribute("title", "used_target")
        options_button = page.locator(".bp_graph_options_button").first
        options_button.click()
        page.wait_for_function(
            """() => {
                const button = document.querySelector(".bp_graph_options_button");
                const panel = document.querySelector(".bp_graph_options_popover");
                const preview = document.querySelector(".bp_graph_preview");
                return (
                    !!button &&
                    !!panel &&
                    !!preview &&
                    !preview.hidden &&
                    !panel.hidden &&
                    button.getAttribute("aria-expanded") === "true"
                );
            }"""
        )
        page.locator(".bp_graph_options_popover_close").first.click()
        page.wait_for_function(
            """() => {
                const button = document.querySelector(".bp_graph_options_button");
                const panel = document.querySelector(".bp_graph_options_popover");
                return !!button && !!panel && panel.hidden && button.getAttribute("aria-expanded") === "false";
            }"""
        )
        page.mouse.move(20, 20)
        page.wait_for_timeout(250)
        assert panel.evaluate("el => el.hidden") is False

        title_link.click()
        page.wait_for_url(re.compile(r".*/Preview-Relationships/#--informal-preview-used_target--statement$"))
        page.go_back()
        wait_for_graph(page)
        panel = page.locator(".bp_graph_preview").first
        node = preview_node_by_label(page, "used_target")
        node.click()
        page.wait_for_function(
            """() => {
                const panel = document.querySelector(".bp_graph_preview");
                return !!panel && !panel.hidden && panel.getAttribute("data-bp-preview-mode") === "pinned";
            }"""
        )

        page.locator(".bp_preview_panel_close").first.click()
        page.wait_for_function(
            """() => {
                const panel = document.querySelector(".bp_graph_preview");
                return !!panel && panel.hidden;
            }"""
        )

    def test_render_api_surface_normalizes_graph_preview_behavior(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        assert page.evaluate(
            blueprint_render_api_script(
                """
                const surface = api.createPreviewSurface({mode: "pinned", placement: "anchored"});
                const {panel} = surface;
                const readBehavior = () => [
                    panel.dataset.bpPreviewMode, panel.dataset.bpPreviewPlacement,
                    panel.querySelector(".bp_preview_panel_close").hidden
                ];
                const initial = readBehavior();
                surface.setBehavior({mode: "hover", placement: "docked"});
                const changed = readBehavior();
                surface.setBehavior({mode: "invalid", placement: "invalid"});
                const fallback = readBehavior();
                await new Promise(resolve => surface.showPreview({
                    previewKey: "group_peer_one--statement",
                    onShown: resolve
                }));
                const link = panel.querySelector(".bp_preview_panel_title a");
                const linkedTitleOk = !!link &&
                    link.getAttribute("href").endsWith("#--informal-preview-group_peer_one--statement") &&
                    link.getAttribute("title") === "group_peer_one" &&
                    link.textContent.includes("Lemma");
                return (
                    initial.join() === "pinned,anchored,false" &&
                    changed.join() === "hover,docked,true" &&
                    fallback.join() === changed.join() &&
                    linkedTitleOk
                );
                """
            )
        )

    def test_graph_preview_renders_typed_prose_without_the_html_cache(self, server: str, page: Page):
        """A graph node preview reads typed prose, never cached HTML."""
        errors = record_runtime_errors(page)
        requests: list[str] = []
        page.on("request", lambda req: requests.append(req.url))
        page.route("**/blueprint-html-cache.json", lambda route: route.fulfill(status=404, body="unused"))
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        # The node can sit under the page's table of contents at this viewport.
        preview_node_by_label(page, "nested_inner").dispatch_event("click")
        panel = page.locator(".bp_graph_preview").first
        expect(panel).to_be_visible()
        expect(panel.locator(".bp_preview_panel_body")).to_contain_text("Nested inner preview definition.")
        expect(panel.locator(".bp_preview_panel_title a").first).to_have_attribute(
            "href", re.compile(r"nested_inner--statement$")
        )
        assert any("/bodies/" in u for u in requests), requests
        assert not any("blueprint-html-cache.json" in u for u in requests), requests
        assert_no_runtime_errors(errors)

    def test_graph_escape_cancels_the_first_request(self, server: str, page: Page):
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)
        node = preview_node_by_label(page, "nested_inner")
        panel = page.locator(".bp_graph_preview").first
        with hold_preview_response(page, "/bodies/", lambda: node.dispatch_event("click")):
            expect(panel).to_be_hidden()
            page.keyboard.press("Escape")
        expect(panel).to_be_hidden()
        node.dispatch_event("click")
        expect(panel).to_contain_text("Nested inner preview definition.")

    def test_graph_reselecting_visible_node_supersedes_pending_preview(self, server: str, page: Page):
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)
        inner = preview_node_by_label(page, "nested_inner")
        inner.dispatch_event("click")
        body = page.locator(".bp_graph_preview .bp_preview_panel_body").first
        expect(body).to_contain_text("Nested inner preview definition.")

        # Reselect the visible typed preview before the native fragment arrives.
        other = preview_node_by_label(page, "typed_native_only")
        with hold_preview_response(page, "/blueprint-html-cache.json", lambda: other.dispatch_event("click")):
            inner.dispatch_event("click")
        expect(body).to_contain_text("Nested inner preview definition.")

    def test_rejected_graph_mount_leaves_current_graph_untouched(self, server: str, page: Page):
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_rendered_variant(page, "full")
        block = page.locator(".bp_graph_fullwidth").first
        rejection = block.evaluate("""async root => {
            const {createPagePreview} = await import('/-verso-data/Commands/page-ui-vir.mjs');
            const {renderGraphs} = await import('/-verso-data/Commands/graph.mjs');
            try { await renderGraphs(createPagePreview(), {root}); }
            catch (error) { return error.message; }
        }""")
        assert "another preview context" in rejection
        expect(block.locator(".bp_graph_load_error")).to_have_count(0)
        first_preview_node(page).press("Enter")
        expect(block.locator(".bp_graph_preview")).to_be_visible()

    def test_disposal_retires_graph_renders_before_first_await(self, server: str, page: Page):
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_rendered_variant(page, "full")
        block = page.locator(".bp_graph_fullwidth").first
        result = block.evaluate("""async block => {
            const {blueprintPageRuntime: previewUtils} = await import('/-verso-data/blueprint-page-runtime.mjs');
            const {disposePageUi} = await import('/-verso-data/Commands/page-ui-vir.mjs');
            const {renderGraphs} = await import('/-verso-data/Commands/graph.mjs');
            const pending = renderGraphs(previewUtils, {root: block, refresh: true});
            disposePageUi();
            await pending;
            return !block.__bpGraphState && !block.querySelector('[data-bp-graph-render]');
        }""")
        assert result

    @pytest.mark.parametrize("view", ["full", "group"])
    def test_incomplete_redraw_cannot_activate_the_previous_svg(self, server: str, page: Page, view: str):
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_rendered_variant(page, "full")
        block = page.locator(".bp_graph_fullwidth").first
        selector = block.locator(".bp_graph_view_select")
        if view == "group":
            selector.select_option(view)
            wait_for_rendered_variant(page, view)
        node = block.locator(".bp_graph_canvas g.node[tabindex='0']").first
        resume = hold_graph_layout(page, action="refresh")
        try:
            assert node.evaluate("""node => {
                const ev = new KeyboardEvent("keydown", {key: "Enter", cancelable: true, bubbles: true});
                node.dispatchEvent(ev);
                return ev.defaultPrevented;
            }""") is False
            expect(selector).to_have_value(view)
            expect(block.locator(".bp_graph_preview")).to_be_hidden()
            assert resume.evaluate("resume => resume()")
        finally:
            resume.dispose()
        wait_for_rendered_variant(page, view)
        node.press("Enter")
        if view == "group":
            expect(selector).not_to_have_value(view)
        else:
            expect(block.locator(".bp_graph_preview")).to_be_visible()

    def test_slow_graph_layout_still_binds_keyboard_previews(self, server: str, page: Page):
        """A view that has no SVG yet cannot have finished binding its nodes."""
        page.clock.install()
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_rendered_variant(page, "full")
        block = page.locator(".bp_graph_fullwidth").first
        resume = hold_graph_layout(page)
        page.clock.fast_forward(500)
        canvas = block.locator(".bp_graph_canvas")
        expect(canvas.locator("svg")).to_have_count(0)
        assert canvas.get_attribute("data-bp-graph-render") is None
        assert resume.evaluate("resume => resume()")
        resume.dispose()
        wait_for_rendered_variant(page, "full")
        node = block.locator(".bp_graph_canvas svg g.node[tabindex='0']").first
        expect(node).to_be_visible()
        node.press("Enter")
        expect(block.locator(".bp_graph_preview")).to_be_visible()

    @pytest.mark.parametrize("action", ["dispose", "remount", "supersede", "dispose-group", "hide-group"])
    def test_retired_layout_cannot_write_svg(self, server: str, page: Page, action: str):
        errors = record_runtime_errors(page)
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_rendered_variant(page, "full")
        block = page.locator(".bp_graph_fullwidth").first
        group = action in ("dispose-group", "hide-group")
        if group:
            block.locator(".bp_graph_view_select").select_option("group")
            wait_for_rendered_variant(page, "group")
        resume = hold_graph_layout(page, action="group-preview" if group else "direction")
        if action == "hide-group":
            page.keyboard.press("Escape")
            expect(block.locator(".bp_group_hover_preview")).to_be_hidden()
        elif action != "supersede":
            page.evaluate("""async () => {
                const {disposePageUi} = await import('/-verso-data/Commands/page-ui-vir.mjs');
                disposePageUi();
            }""")
        replaced = action in ("remount", "supersede")
        if replaced:
            block.evaluate("""async block => {
                const {blueprintPageRuntime} = await import('/-verso-data/blueprint-page-runtime.mjs');
                const {renderGraphs} = await import('/-verso-data/Commands/graph.mjs');
                await renderGraphs(blueprintPageRuntime, {root: block, refresh: true});
            }""")
            wait_for_rendered_variant(page, "full")
        assert not resume.evaluate("resume => resume()")
        resume.dispose()
        if replaced:
            first_preview_node(page).press("Enter")
            expect(block.locator(".bp_graph_preview")).to_be_visible()
        else:
            container = ".bp_group_hover_preview .bp_preview_panel_body" if group else ".bp_graph_canvas"
            expect(block.locator(f"{container} svg")).to_have_count(0)
        assert not errors, errors

    def test_retained_graph_follows_page_mount(self, server: str, page: Page):
        errors = record_runtime_errors(page)
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_rendered_variant(page, "full")
        block = page.locator(".bp_graph_fullwidth").first
        panel = block.locator(".bp_graph_preview")
        first_preview_node(page).press("Enter")
        expect(panel).to_be_visible()

        # Reuse the actual block. Exercise both a new site context and a second
        # mount of that context on the same document.
        mounts = block.evaluate_handle("""async block => {
            const {blueprintPageRuntime} = await import('/-verso-data/blueprint-page-runtime.mjs');
            const {createPagePreview, disposePageUi} = await import('/-verso-data/Commands/page-ui-vir.mjs');
            const {renderGraphs} = await import('/-verso-data/Commands/graph.mjs');
            const mount = async preview => {
                await renderGraphs(preview, {root: block});
                return block.__bpGraphState;
            };
            let graph = await mount(blueprintPageRuntime);
            const next = createPagePreview({dataBaseUrl: new URL('/-verso-data/', location.href).href});
            const retired = [];
            for (let i = 0; i < 2; i++) {
                retired.push({graph, token: graph.renderToken});
                window.dispatchEvent(new Event('resize'));
                disposePageUi();
                graph = await mount(next);
                if (graph !== await mount(next)) throw new Error("Duplicate graph controller");
            }
            return {retired, graph};
        }""")
        wait_for_rendered_variant(page, "full")
        expect(panel).to_be_hidden()
        first_preview_node(page).press("Enter")
        expect(panel).to_be_visible()
        page.keyboard.press("Escape")
        expect(panel).to_be_hidden()
        block.locator(".bp_graph_options_button").click()
        expect(block.locator(".bp_graph_options_popover")).to_be_visible()
        block.locator(".bp_graph_options_popover_close").click()
        block.locator(".bp_graph_view_select").select_option("parent:preview_core")
        wait_for_rendered_variant(page, "parent:preview_core")
        # A real view change on the same controls must reach the live owner only.
        assert mounts.evaluate("""({retired, graph}) => retired.every(old =>
            old.graph !== graph && !old.graph.render && old.graph.renderToken === old.token)""")
        mounts.dispose()
        assert not errors, errors

    def test_escape_closes_graph_options_before_the_pinned_preview(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_rendered_variant(page, "full")
        block = page.locator(".bp_graph_fullwidth").first
        preview = block.locator(".bp_graph_preview")
        options = block.locator(".bp_graph_options_popover")
        button = block.locator(".bp_graph_options_button")
        first_preview_node(page).press("Enter")
        expect(preview).to_be_visible()
        button.click()
        expect(options).to_be_visible()
        options.locator(".bp_graph_direction_select").focus()
        page.keyboard.press("Escape")
        expect(options).to_be_hidden()
        expect(button).to_be_focused()
        expect(preview).to_be_visible()
        page.keyboard.press("Escape")
        expect(preview).to_be_hidden()

    def test_graph_hover_survives_travel_to_panel_after_variant_switch(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        page.clock.install()
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_rendered_variant(page, "full")
        page.locator(".bp_graph_options_button").first.click()
        page.locator(".bp_graph_preview_mode_select").first.select_option("hover")
        page.locator(".bp_graph_options_popover_close").first.click()

        # Switching variants replaces the SVG but keeps the docked panel.
        for variant in ("parent:preview_core", "full"):
            page.locator(".bp_graph_view_select").first.select_option(variant)
            wait_for_rendered_variant(page, variant)

        first_preview_node(page).hover()
        panel = page.locator(".bp_graph_preview").first
        expect(panel).to_be_visible()
        # Freeze the hide delay while Playwright waits for the docked panel to
        # settle. Only advance it after the pointer reaches its destination.
        page.clock.pause_at(page.evaluate("new Date(Date.now() + 1000).toISOString()"))
        page.mouse.move(1390, 890)  # Cross the gap, starting the hide delay.
        panel.hover()
        page.clock.fast_forward(500)
        expect(panel).to_be_visible()
        page.mouse.move(1390, 890)
        page.clock.fast_forward(500)
        expect(panel).to_be_hidden()

    def test_graph_preview_can_switch_to_hover_autohide(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        options_button = page.locator(".bp_graph_options_button").first
        preview_selector = page.locator(".bp_graph_preview_mode_select").first
        placement_selector = page.locator(".bp_graph_preview_placement_select").first
        panel = page.locator(".bp_graph_preview").first
        node = first_preview_node(page)

        options_button.click()
        expect(placement_selector).to_have_value("docked")
        preview_selector.select_option("hover")
        page.locator(".bp_graph_options_popover_close").first.click()

        page.wait_for_function(
            """() => {
                const panel = document.querySelector(".bp_graph_preview");
                const selector = document.querySelector(".bp_graph_preview_mode_select");
                return (
                    !!panel &&
                    !!selector &&
                    panel.hidden &&
                    selector.value === "hover" &&
                    panel.getAttribute("data-bp-preview-mode") === "hover" &&
                    panel.getAttribute("data-bp-preview-placement") === "docked"
                );
            }"""
        )

        node.hover()
        page.wait_for_function(
            """() => {
                const panel = document.querySelector(".bp_graph_preview");
                return !!panel && !panel.hidden;
            }"""
        )
        page.mouse.move(1390, 890)
        page.wait_for_function(
            """() => {
                const panel = document.querySelector(".bp_graph_preview");
                return !!panel && panel.hidden;
            }"""
        )

        options_button.click()
        placement_selector.select_option("anchored")
        page.locator(".bp_graph_options_popover_close").first.click()
        page.wait_for_function(
            """() => {
                const panel = document.querySelector(".bp_graph_preview");
                const selector = document.querySelector(".bp_graph_preview_placement_select");
                return (
                    !!panel &&
                    !!selector &&
                    panel.hidden &&
                    selector.value === "anchored" &&
                    panel.getAttribute("data-bp-preview-mode") === "hover" &&
                    panel.getAttribute("data-bp-preview-placement") === "anchored"
                );
            }"""
        )

    def test_anchored_group_preview_sits_beside_its_node_inside_the_graph(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)
        page.locator(".bp_graph_view_select").first.select_option("group")
        wait_for_rendered_variant(page, "group")

        group_panel = page.locator(".bp_group_hover_preview").first
        options = page.locator(".bp_graph_options_button").first
        placement = page.locator(".bp_graph_preview_placement_select").first
        options.click()
        expect(group_panel).to_have_attribute("data-bp-preview-placement", "docked")
        placement.select_option("anchored")
        expect(group_panel).to_have_attribute("data-bp-preview-placement", "anchored")
        page.locator(".bp_graph_options_popover_close").first.click()

        index = page.evaluate(
            """() => {
                const canvas = document.querySelector(".bp_graph_canvas").getBoundingClientRect();
                const svg = document.querySelector(".bp_graph_canvas svg");
                const data = JSON.parse(svg.closest(".bp_graph_fullwidth").querySelector(".bp-graph-data").textContent);
                const hoverTargets = new Map(data.variants.find(v => v.key === "group").hoverOnNodeId);
                const nodes = [...svg.querySelectorAll("g.node")];
                return nodes.findIndex((node) => {
                    const box = node.getBoundingClientRect();
                    return hoverTargets.has(node.id) &&
                        box.left >= canvas.left && box.right <= canvas.right &&
                        box.top >= canvas.top && box.bottom <= canvas.bottom;
                });
            }"""
        )
        assert index >= 0, "the group view should show a node with a hover preview"
        node = page.locator(".bp_graph_canvas svg g.node").nth(index)
        node.hover()
        expect(page.locator(".bp_group_hover_preview svg g.node").first).to_be_visible()

        page.wait_for_function(
            """() => {
                const panel = document.querySelector(".bp_group_hover_preview");
                return !!panel && !panel.hidden && panel.getAttribute("data-bp-placed") === "1";
            }"""
        )
        geometry = page.evaluate(
            """(index) => {
                const rect = (el) => {
                    const r = el.getBoundingClientRect();
                    return { left: r.left, right: r.right, top: r.top, bottom: r.bottom };
                };
                return {
                    placement: document.querySelector(".bp_group_hover_preview")
                        .getAttribute("data-bp-preview-placement"),
                    panel: rect(document.querySelector(".bp_group_hover_preview")),
                    node: rect(document.querySelectorAll(".bp_graph_canvas svg g.node")[index]),
                    block: rect(document.querySelector(".bp_graph_fullwidth"))
                };
            }""",
            index,
        )
        panel, node_box, block = geometry["panel"], geometry["node"], geometry["block"]
        assert geometry["placement"] == "anchored"
        # The graph places the group preview to the side of its node, `offset` 10px away ...
        assert panel["left"] >= node_box["right"] + 9 or panel["right"] <= node_box["left"] - 9, geometry
        assert panel["top"] < node_box["bottom"] and panel["bottom"] > node_box["top"], geometry
        # ... and keeps it `margin` 10px inside the graph block.
        assert panel["left"] >= block["left"] + 9 and panel["right"] <= block["right"] - 9, geometry
        assert panel["top"] >= block["top"] + 9 and panel["bottom"] <= block["bottom"] - 9, geometry

        options.click()
        placement.select_option("docked")
        expect(group_panel).to_be_hidden()
        expect(group_panel).to_have_attribute("data-bp-preview-placement", "docked")

    def test_graph_page_does_not_force_extra_vertical_scroll(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        metrics = page.evaluate(
            """() => ({
                scrollHeight: document.documentElement.scrollHeight,
                viewportHeight: window.innerHeight,
            })"""
        )

        assert metrics["scrollHeight"] - metrics["viewportHeight"] <= 2

    def test_graph_aligns_with_local_content_frame(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        metrics = page.evaluate(
            """() => {
                const graph = document.querySelector(".bp_graph_fullwidth");
                const wrapper = document.querySelector(".content-wrapper");
                const section = document.querySelector("main > .content-wrapper > section");
                if (!graph || !wrapper || !section) return null;
                const graphRect = graph.getBoundingClientRect();
                const wrapperRect = wrapper.getBoundingClientRect();
                const sectionRect = section.getBoundingClientRect();
                const wrapperStyle = getComputedStyle(wrapper);
                const paddingRight = parseFloat(wrapperStyle.paddingRight) || 0;
                return {
                    graphLeft: graphRect.left,
                    graphRight: graphRect.right,
                    sectionLeft: sectionRect.left,
                    wrapperRight: wrapperRect.right,
                    paddingRight,
                };
            }"""
        )

        assert metrics is not None
        assert abs(metrics["graphLeft"] - metrics["sectionLeft"]) < 4
        assert abs(metrics["graphRight"] - (metrics["wrapperRight"] - metrics["paddingRight"])) < 4
        assert metrics["graphRight"] - metrics["graphLeft"] > 950

    def test_graph_content_is_visible_near_top_of_canvas(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        assert_graph_is_well_placed(page)

    def test_graph_remains_well_placed_after_variant_switch(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        selector = page.locator(".bp_graph_view_select").first

        assert_graph_is_well_placed(page)

        for variant in ["group", "parent:preview_core", "parent:preview_group", "full"]:
            selector.select_option(variant)
            page.wait_for_function(
                """(expectedValue) => {
                    const select = document.querySelector(".bp_graph_view_select");
                    const canvas = document.querySelector(".bp_graph_canvas");
                    const svg = canvas ? canvas.querySelector("svg") : null;
                    return !!select && !!svg && select.value === expectedValue;
                }""",
                arg=variant,
            )
            assert_graph_is_well_placed(page)

    def test_graph_remains_interactive_after_variant_switch(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        selector = page.locator(".bp_graph_view_select").first

        assert_graph_has_zoom_handlers(page)
        assert_graph_can_be_dragged(page)

        for variant in ["group", "parent:preview_core", "full"]:
            selector.select_option(variant)
            wait_for_rendered_variant(page, variant)
            assert_graph_has_zoom_handlers(page)
            assert_graph_can_be_dragged(page)

    def test_graph_width_is_css_driven_without_inline_offsets(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        graph = page.locator(".bp_graph_fullwidth").first

        def style_snapshot():
            return graph.evaluate(
                """(el) => ({
                    left: el.style.left || "",
                    width: el.style.width || "",
                    maxWidth: el.style.maxWidth || "",
                })"""
            )

        initial_style = style_snapshot()
        assert initial_style == {"left": "", "width": "", "maxWidth": ""}

        initial_width = graph.evaluate("el => el.getBoundingClientRect().width")
        page.set_viewport_size({"width": 1180, "height": 900})
        page.wait_for_function(
            """(previousWidth) => {
                const graph = document.querySelector(".bp_graph_fullwidth");
                return !!graph && graph.getBoundingClientRect().width < previousWidth - 100;
            }""",
            arg=initial_width,
        )
        resized_style = style_snapshot()
        assert resized_style == {"left": "", "width": "", "maxWidth": ""}

    def test_graph_reflows_with_viewport_width_change(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        graph = page.locator(".bp_graph_fullwidth").first

        width_wide = graph.evaluate("el => el.getBoundingClientRect().width")
        page.set_viewport_size({"width": 1180, "height": 900})
        page.wait_for_function(
            """(previousWidth) => {
                const graph = document.querySelector(".bp_graph_fullwidth");
                return !!graph && graph.getBoundingClientRect().width < previousWidth - 100;
            }""",
            arg=width_wide,
        )
        width_narrow = graph.evaluate("el => el.getBoundingClientRect().width")

        assert width_narrow < width_wide - 100

        page.set_viewport_size({"width": 1400, "height": 900})
        page.wait_for_function(
            """(expectedWidth) => {
                const graph = document.querySelector(".bp_graph_fullwidth");
                if (!graph) return false;
                return Math.abs(graph.getBoundingClientRect().width - expectedWidth) < 8;
            }""",
            arg=width_wide,
        )

    def test_manual_canvas_height_survives_variant_switch(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        canvas = page.locator(".bp_graph_canvas").first
        selector = page.locator(".bp_graph_view_select").first

        desired_height = canvas.evaluate(
            """(el) => {
                const style = getComputedStyle(el);
                const currentHeight = el.getBoundingClientRect().height;
                const maxHeight = parseFloat(style.maxHeight) || currentHeight;
                const desired = Math.max(300, Math.min(maxHeight - 10, currentHeight + 40));
                el.style.height = `${desired}px`;
                return desired;
            }"""
        )
        page.wait_for_function(
            """(desiredHeight) => {
                const canvas = document.querySelector(".bp_graph_canvas");
                if (!canvas) return false;
                return Math.abs(canvas.getBoundingClientRect().height - desiredHeight) < 3;
            }""",
            arg=desired_height,
        )

        selector.select_option("group")
        page.wait_for_function(
            """(desiredHeight) => {
                const canvas = document.querySelector(".bp_graph_canvas");
                const select = document.querySelector(".bp_graph_view_select");
                if (!canvas || !select) return false;
                return select.value === "group" && Math.abs(canvas.getBoundingClientRect().height - desiredHeight) < 3;
            }""",
            arg=desired_height,
        )

        selector.select_option("full")
        page.wait_for_function(
            """(desiredHeight) => {
                const canvas = document.querySelector(".bp_graph_canvas");
                const select = document.querySelector(".bp_graph_view_select");
                if (!canvas || !select) return false;
                return select.value === "full" && Math.abs(canvas.getBoundingClientRect().height - desiredHeight) < 3;
            }""",
            arg=desired_height,
        )
