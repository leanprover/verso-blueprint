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

from conftest import _shared_session_root, prebuilt_site_is_current
from scripts.blueprint_harness_utils import lean_low_priority_command
from support import (
    PACKAGE_ROOT,
    blueprint_render_api_script,
    find_free_port,
    project_generation_lock,
    wait_for_server,
)


SHOWCASE_SINGLE_REQUIRED_FILES = (
    "index.html",
    "-verso-data/blueprint-manifest.json",
    "-verso-data/blueprint-html-cache.json",
    "-verso-data/blueprint-page-runtime.mjs",
)


def _resolve_prebuilt_showcase_output(site_dir_opt: str | None) -> Path | None:
    if site_dir_opt is None:
        return None
    resolved = Path(site_dir_opt)
    if not resolved.is_absolute():
        resolved = (Path(__file__).parent / resolved).resolve()
    if resolved.name != "html-multi":
        return None
    candidate = resolved.parent
    if candidate.name != "preview_runtime_showcase":
        candidate = candidate.parent / "preview_runtime_showcase"
    single = candidate / "html-single"
    if prebuilt_site_is_current(single, SHOWCASE_SINGLE_REQUIRED_FILES):
        return candidate
    return None


def resolve_or_build_showcase_single_output(site_dir_opt: str | None, session_root: Path) -> Path:
    prebuilt = _resolve_prebuilt_showcase_output(site_dir_opt)
    if prebuilt is not None:
        return prebuilt
    destination = session_root / "session-single-preview_runtime_showcase"
    with project_generation_lock("preview_runtime_showcase"):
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
                    "lean",
                    "PreviewRuntimeShowcaseMain.lean",
                    "--",
                    "--run",
                    "PreviewRuntimeShowcaseMain.lean",
                    "--output",
                    str(staging_root),
                    "--with-html-single",
                    "--without-html-multi",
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
                state.renderFinalizedToken === state.renderToken
            );
        }""",
        arg=variant,
    )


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


class TestGraphLayoutRuntime:
    def test_public_graph_api_exposes_rendered_page_and_manifest_data(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")

        graph_data = page.evaluate(
            blueprint_render_api_script(
                """
                const block = document.querySelector(".bp_graph_fullwidth");
                const graphModule = await import(api.graphApiModuleUrl());
                const pageGraph = graphModule.getGraphData(block);
                const manifestGraphs = await graphModule.loadGraphs();
                const manifestGraph = manifestGraphs.find((graph) => graph.key === pageGraph.key) || null;
                const variants = graphModule.getGraphVariants(block);
                const sample = pageGraph.nodes.find((node) => node.label === "used_target") || null;
                const manifestSample = manifestGraph
                    ? manifestGraph.nodes.find((node) => node.label === "used_target") || null
                    : null;
                const rawManifest = await (await fetch(api.manifestUrl())).json();
                const manifestNodesByLabel = new Map(
                    (rawManifest.nodes || []).map((row) => [row.label, row])
                );
                const nativeAssessment = (label) => {
                    const node = pageGraph.nodes.find((candidate) => candidate.label === label) || null;
                    const assessment = node ? node.assessment : null;
                    const manifestRow = manifestNodesByLabel.get(label) || null;
                    const manifestDetails = manifestRow?.assessment?.details ?? null;
                    const diagnostics = manifestDetails?.sourceDiagnostics || [];
                    return assessment ? {
                        hasNativeDeclarations: assessment.hasNativeDeclarations,
                        nativeStatementComplete: assessment.nativeStatementComplete,
                        hasNativeBodyRequirement: assessment.hasNativeBodyRequirement,
                        proofRoleComplete: assessment.proofRoleComplete,
                        nativeBodyComplete: assessment.nativeBodyComplete,
                        requiredComplete: assessment.requiredComplete,
                        graphOmitsDetails: !Object.prototype.hasOwnProperty.call(assessment, "details"),
                        manifestDetailsPresent: manifestDetails !== null && typeof manifestDetails === "object",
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
                const topologySnapshot = (graph) => JSON.stringify({
                    nodes: graph.nodes.map((node) => ({
                        label: node.label,
                        parent: node.parent,
                        statementUses: node.statementUses,
                        proofUses: node.proofUses
                    })),
                    edges: graph.edges,
                    groups: graph.groups,
                    variants: graph.variants.map((variant) => ({
                        key: variant.key,
                        label: variant.label,
                        dot: variant.dot,
                        options: variant.options,
                        selectOnNodeId: variant.selectOnNodeId,
                        hoverOnNodeId: variant.hoverOnNodeId
                    }))
                });
                return {
                    hasLegacyGlobal: typeof window.bpGraphApi !== "undefined",
                    previewHasGraphData: typeof api.getGraphData === "function",
                    previewHasLoadGraphs: typeof api.loadGraphs === "function",
                    previewHasGraphApiModuleUrl: typeof api.graphApiModuleUrl === "function",
                    pageKey: pageGraph.key,
                    manifestGraphs: manifestGraphs.length,
                    manifestKey: manifestGraph ? manifestGraph.key : "",
                    pageNodes: pageGraph.nodes.length,
                    pageEdges: pageGraph.edges.length,
                    pageGroups: pageGraph.groups.length,
                    manifestNodes: manifestGraph ? manifestGraph.nodes.length : 0,
                    manifestEdges: manifestGraph ? manifestGraph.edges.length : 0,
                    manifestGroups: manifestGraph ? manifestGraph.groups.length : 0,
                    pageSchemaVersion: pageGraph.schemaVersion,
                    manifestSchemaVersion: manifestGraph ? manifestGraph.schemaVersion : 0,
                    sampleHasAssessment: !!sample && sample.assessment !== null && typeof sample.assessment === "object",
                    sampleHasActionableStage: !!sample &&
                        Object.prototype.hasOwnProperty.call(sample, "actionableStage") &&
                        (sample.actionableStage === null || ["statement", "proof"].includes(sample.actionableStage)),
                    dataMatches: manifestGraph
                        ? JSON.stringify(pageGraph) === JSON.stringify(manifestGraph)
                        : false,
                    topologyMatches: manifestGraph
                        ? topologySnapshot(pageGraph) === topologySnapshot(manifestGraph)
                        : false,
                    variantKeys: variants.map((variant) => variant.key),
                    sampleTitle: sample ? sample.title : "",
                    sampleHref: sample ? sample.href : "",
                    manifestSampleTitle: manifestSample ? manifestSample.title : "",
                    manifestSampleHref: manifestSample ? manifestSample.href : "",
                    fixtureAssessments
                };
                """
            )
        )

        assert graph_data["hasLegacyGlobal"] is False
        assert graph_data["previewHasGraphData"] is False
        assert graph_data["previewHasLoadGraphs"] is False
        assert graph_data["previewHasGraphApiModuleUrl"] is True
        assert graph_data["pageKey"].startswith("graph:#<")
        assert graph_data["manifestGraphs"] == 1
        assert graph_data["manifestKey"] == graph_data["pageKey"]
        assert graph_data["pageNodes"] >= 55
        assert graph_data["pageEdges"] >= 13
        assert graph_data["pageGroups"] >= 3
        assert graph_data["manifestNodes"] == graph_data["pageNodes"]
        assert graph_data["manifestEdges"] == graph_data["pageEdges"]
        assert graph_data["manifestGroups"] == graph_data["pageGroups"]
        assert graph_data["pageSchemaVersion"] == 9
        assert graph_data["manifestSchemaVersion"] == 9
        assert graph_data["sampleHasAssessment"]
        assert graph_data["sampleHasActionableStage"]
        assert graph_data["topologyMatches"]
        assert graph_data["dataMatches"], "page and manifest graph data must agree, including preview availability"
        assert {"full", "group"}.issubset(set(graph_data["variantKeys"]))
        assert graph_data["sampleTitle"].startswith("Definition")
        assert graph_data["sampleHref"] == "Preview-Relationships/#--informal-preview-used_target--statement"
        assert graph_data["manifestSampleTitle"] == graph_data["sampleTitle"]
        assert graph_data["manifestSampleHref"] == graph_data["sampleHref"]
        for label in ("panel_external_definition", "panel_external_theorem"):
            assessment = graph_data["fixtureAssessments"][label]
            assert assessment is not None, f"missing captured assessment for {label}"
            assert assessment["hasNativeDeclarations"] is True
            assert assessment["nativeStatementComplete"] is True
            assert assessment["hasNativeBodyRequirement"] is True
            assert assessment["nativeBodyComplete"] is True
            assert assessment["requiredComplete"] is True
            assert assessment["graphOmitsDetails"] is True
            assert assessment["manifestDetailsPresent"] is True
            assert assessment["sourceParseFailed"] is False

        admitted = graph_data["fixtureAssessments"]["panel_external_warning"]
        assert admitted is not None, "missing captured assessment for the admitted theorem"
        assert admitted["hasNativeDeclarations"] is True
        assert admitted["nativeStatementComplete"] is True
        assert admitted["hasNativeBodyRequirement"] is True
        assert admitted["nativeBodyComplete"] is False
        assert admitted["proofRoleComplete"] is False
        assert admitted["requiredComplete"] is False
        assert admitted["graphOmitsDetails"] is True
        assert admitted["manifestDetailsPresent"] is True
        assert admitted["proofStatus"] == "incomplete"
        assert admitted["actionableStage"] == "proof"
        assert admitted["sourceParseFailed"] is False

    def test_public_graph_api_rejects_obsolete_or_malformed_records(
        self, server: str, page: Page
    ):
        goto_graph_page(page, f"{server}/Dependency-Graph/")

        keys = page.evaluate(
            blueprint_render_api_script(
                """
                const graphModule = await import(api.graphApiModuleUrl());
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
                const schemaVersion = 9;
                const completeRecord = (key, variants) => ({
                    schemaVersion,
                    key,
                    nodes: [],
                    edges: [],
                    groups: [],
                    legends: [fullLegend],
                    variants
                });
                const assessment = {
                    hasNativeDeclarations: true,
                    hasAxiomLike: false,
                    nativeStatementComplete: true,
                    hasNativeBodyRequirement: true,
                    proofRoleComplete: false,
                    nativeBodyComplete: false,
                    requiredComplete: false,
                    selectedLeanUseCount: 0,
                    statementDependenciesComplete: true,
                    proofDependenciesComplete: true
                };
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
                    assessment,
                    actionableStage: "proof",
                    statementStatus: "formalized",
                    proofStatus: "incomplete",
                    warnings: { unknownRef: false },
                    visual: { shape: "ellipse", style: "filled", fillcolor: "#fff", color: "#000",
                        penwidth: "1", fontcolor: "#000", peripheries: 1 }
                };
                const graphs = await graphModule.loadManifestGraphs(
                    "https://example.invalid/blueprint-manifest.json",
                    {
                        fetchJson: () => ({
                            graphs: [
                                completeRecord("graph:current", [fullVariant]),
                                { ...completeRecord("graph:old-schema", [fullVariant]), schemaVersion: 8 },
                                {
                                    ...completeRecord("graph:null-assessment-details", [fullVariant]),
                                    nodes: [{
                                        ...node,
                                        assessment: {
                                            ...assessment,
                                            details: null
                                        }
                                    }]
                                },
                                {
                                    ...completeRecord("graph:non-null-assessment-details", [fullVariant]),
                                    nodes: [{
                                        ...node,
                                        assessment: {
                                            ...assessment,
                                            details: { assessment: {}, uses: [], sourceDiagnostics: [] }
                                        }
                                    }]
                                },
                                {
                                    ...completeRecord("graph:new-assessment", [fullVariant]),
                                    nodes: [node]
                                },
                                {
                                    ...completeRecord("graph:unassessed-null", [fullVariant]),
                                    nodes: [{
                                        ...node,
                                        assessment: null,
                                        actionableStage: null,
                                        statementStatus: "unassessed",
                                        proofStatus: "unassessed"
                                    }]
                                },
                                {
                                    ...completeRecord("graph:null-assessment-actionable", [fullVariant]),
                                    nodes: [{
                                        ...node,
                                        assessment: null,
                                        actionableStage: "statement",
                                        statementStatus: "unassessed",
                                        proofStatus: "unassessed"
                                    }]
                                },
                                {
                                    ...completeRecord("graph:null-assessment-formalized", [fullVariant]),
                                    nodes: [{
                                        ...node,
                                        assessment: null,
                                        actionableStage: null,
                                        statementStatus: "formalized",
                                        proofStatus: "unassessed"
                                    }]
                                },
                                {
                                    ...completeRecord("graph:mismatched-status", [fullVariant]),
                                    nodes: [{ ...node, proofStatus: "formalized" }]
                                },
                                {
                                    ...completeRecord("graph:mismatched-stage", [fullVariant]),
                                    nodes: [{ ...node, actionableStage: null }]
                                },
                                {
                                    ...completeRecord("graph:missing-assessment", [fullVariant]),
                                    nodes: [{ ...node, assessment: undefined }]
                                },
                                {
                                    ...completeRecord("graph:missing-proof-role", [fullVariant]),
                                    nodes: [{ ...node, assessment: { ...assessment, proofRoleComplete: undefined } }]
                                },
                                {
                                    ...completeRecord("graph:missing-body-requirement", [fullVariant]),
                                    nodes: [{ ...node, assessment: { ...assessment, hasNativeBodyRequirement: undefined } }]
                                },
                                {
                                    ...completeRecord("graph:missing-body-completion", [fullVariant]),
                                    nodes: [{ ...node, assessment: { ...assessment, nativeBodyComplete: undefined } }]
                                },
                                ...[undefined, -1, 0.5, "1"].map((count, index) => ({
                                    ...completeRecord(`graph:invalid-use-count-${index}`, [fullVariant]),
                                    nodes: [{ ...node, assessment: { ...assessment, selectedLeanUseCount: count } }]
                                })),
                                {
                                    ...completeRecord("graph:legacy-warning", [fullVariant]),
                                    nodes: [{ ...node, warnings: { unknownRef: false, missingExternalDecl: false } }]
                                },
                                {
                                    ...completeRecord("graph:invalid-actionable-stage", [fullVariant]),
                                    nodes: [{ ...node, actionableStage: "ready" }]
                                },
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
                            ]
                        })
                    }
                );
                return {
                    keys: graphs.map((graph) => graph.key),
                    actionableStage: graphs.find((graph) => graph.key === "graph:new-assessment")
                        .nodes[0].actionableStage
                };
                """
            )
        )

        assert keys["keys"] == ["graph:current", "graph:new-assessment", "graph:unassessed-null"]
        assert keys["actionableStage"] == "proof"

    def test_public_graph_api_can_render_copied_graph_block(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        result = page.evaluate(
            blueprint_render_api_script(
                """
                const source = document.querySelector(".bp_graph_fullwidth");
                if (!source) return { ok: false, reason: "missing source graph" };
                const clone = source.cloneNode(true);
                clone.querySelectorAll("svg").forEach((svg) => svg.remove());
                const host = document.createElement("section");
                host.id = "copied-graph-host";
                host.style.height = "520px";
                host.style.marginTop = "24px";
                host.appendChild(clone);
                document.body.appendChild(host);

                const graphModule = await import(api.graphApiModuleUrl());
                const controller = await graphModule.renderGraphBlock(clone, {
                    previewUtils: api,
                    layout: "fill"
                });
                await new Promise((resolve, reject) => {
                    const startedAt = performance.now();
                    const check = () => {
                        const canvas = clone.querySelector(".bp_graph_canvas");
                        const svg = canvas ? canvas.querySelector("svg") : null;
                        const state = clone.__bpGraphState || null;
                        if (
                            canvas &&
                            svg &&
                            state &&
                            state.renderFinalizedToken === state.renderToken
                        ) {
                            resolve();
                            return;
                        }
                        if (performance.now() - startedAt > 5000) {
                            reject(new Error("copied graph block did not render"));
                            return;
                        }
                        setTimeout(check, 50);
                    };
                    check();
                });
                const canvas = clone.querySelector(".bp_graph_canvas");
                const svg = canvas ? canvas.querySelector("svg") : null;
                return {
                    ok: true,
                    moduleRenderGraphBlock: typeof graphModule.renderGraphBlock === "function",
                    moduleRenderGraphs: typeof graphModule.renderGraphs === "function",
                    runtimeRenderGraphBlock: typeof api.renderGraphBlock === "function",
                    runtimeRenderGraphs: typeof api.renderGraphs === "function",
                    controller: !!controller && controller === clone.__bpGraphController,
                    layout: clone.getAttribute("data-bp-graph-layout") || "",
                    canvasLayout: canvas ? (canvas.getAttribute("data-bp-graph-layout") || "") : "",
                    canvasHeight: canvas ? canvas.getBoundingClientRect().height : 0,
                    hasSvg: !!svg,
                    activeVariant: clone.__bpGraphState ? clone.__bpGraphState.renderedVariantKey : ""
                };
                """
            )
        )

        assert result["ok"], result
        assert result["moduleRenderGraphBlock"]
        assert result["moduleRenderGraphs"]
        assert result["runtimeRenderGraphBlock"]
        assert result["runtimeRenderGraphs"]
        assert result["controller"]
        assert result["layout"] == "fill"
        assert result["canvasLayout"] == "fill"
        assert result["canvasHeight"] > 300
        assert result["hasSvg"]
        assert result["activeVariant"] == "full"

    def test_public_graph_api_can_render_manifest_graph_data(self, server: str, page: Page):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{server}/Dependency-Graph/")
        wait_for_graph(page)

        result = page.evaluate(
            blueprint_render_api_script(
                """
                const graphModule = await import(api.graphApiModuleUrl());
                const graphs = await graphModule.loadGraphs();
                const graph = graphs[0] || null;
                if (!graph) return { ok: false, reason: "missing manifest graph" };
                const manifestVariantKeys = Array.isArray(graph.variants)
                    ? graph.variants.map((variant) => variant.key)
                    : [];

                const detached = await graphModule.createGraphBlock(graph, {
                    layout: "fill",
                    graphOptions: { direction: "LR", pack: true }
                });
                const detachedData = graphModule.getGraphData(detached);
                const detachedVariants = graphModule.getGraphVariants(detached);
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
                const copiedLegend = structuredClone(graph);
                copiedLegend.legends[0].groups[0].items[0].label = "<img data-test-legend>";
                const escaped = await graphModule.createGraphBlock(copiedLegend);

                const host = document.createElement("section");
                host.id = "manifest-graph-host";
                host.style.height = "520px";
                host.style.marginTop = "24px";
                document.body.appendChild(host);

                const controller = await graphModule.renderGraphData(host, graph, {
                    previewUtils: api,
                    layout: "fill",
                    graphOptions: { direction: "LR", pack: true }
                });
                const block = host.querySelector(".bp_graph_fullwidth");
                await new Promise((resolve, reject) => {
                    const startedAt = performance.now();
                    const check = () => {
                        const canvas = block ? block.querySelector(".bp_graph_canvas") : null;
                        const svg = canvas ? canvas.querySelector("svg") : null;
                        const state = block ? block.__bpGraphState || null : null;
                        if (
                            canvas &&
                            svg &&
                            state &&
                            state.renderFinalizedToken === state.renderToken
                        ) {
                            resolve();
                            return;
                        }
                        if (performance.now() - startedAt > 5000) {
                            reject(new Error("manifest graph data did not render"));
                            return;
                        }
                        setTimeout(check, 50);
                    };
                    check();
                });
                const canvas = block ? block.querySelector(".bp_graph_canvas") : null;
                const svg = canvas ? canvas.querySelector("svg") : null;
                const state = block ? block.__bpGraphState || null : null;
                const select = block ? block.querySelector(".bp_graph_view_select") : null;
                const directionSelect = block ? block.querySelector(".bp_graph_direction_select") : null;
                const packInput = block ? block.querySelector(".bp_graph_pack_input") : null;
                return {
                    ok: true,
                    moduleCreateGraphBlock: typeof graphModule.createGraphBlock === "function",
                    moduleRenderGraphData: typeof graphModule.renderGraphData === "function",
                    runtimeCreateGraphBlock: typeof api.createGraphBlock === "function",
                    runtimeRenderGraphData: typeof api.renderGraphData === "function",
                    manifestVariantKeys,
                    detachedBlock: !!detached && detached.matches(".bp_graph_fullwidth"),
                    detachedKey: detachedData ? detachedData.key : "",
                    detachedVariantKeys: detachedVariants.map((variant) => variant.key),
                    detachedLegendMatches: legendMatches(detached),
                    pageLegendMatches: legendMatches(document.querySelector(".bp_graph_fullwidth")),
                    legendLiteralText: escaped?.querySelector(".bp_graph_legend_item")?.textContent,
                    legendInjectedMarkup: !!escaped?.querySelector("[data-test-legend]"),
                    hostChildCount: host.children.length,
                    controller: !!controller && !!block && controller === block.__bpGraphController,
                    layout: block ? (block.getAttribute("data-bp-graph-layout") || "") : "",
                    canvasLayout: canvas ? (canvas.getAttribute("data-bp-graph-layout") || "") : "",
                    hasSvg: !!svg,
                    activeVariant: state ? state.renderedVariantKey : "",
                    viewCount: select ? select.options.length : 0,
                    direction: directionSelect ? directionSelect.value : "",
                    pack: packInput ? packInput.checked : false
                };
                """
            )
        )

        assert result["ok"], result
        assert result["moduleCreateGraphBlock"]
        assert result["moduleRenderGraphData"]
        assert result["runtimeCreateGraphBlock"]
        assert result["runtimeRenderGraphData"]
        assert {"full", "group"}.issubset(set(result["manifestVariantKeys"]))
        assert result["detachedBlock"]
        assert result["detachedKey"].startswith("graph:#<")
        assert {"full", "group"}.issubset(set(result["detachedVariantKeys"]))
        assert result["detachedLegendMatches"]
        assert result["pageLegendMatches"]
        assert result["legendLiteralText"] == "<img data-test-legend>"
        assert result["legendInjectedMarkup"] is False
        assert result["hostChildCount"] == 1
        assert result["controller"]
        assert result["layout"] == "fill"
        assert result["canvasLayout"] == "fill"
        assert result["hasSvg"]
        assert result["activeVariant"] == "full"
        assert result["viewCount"] >= 2
        assert result["direction"] == "LR"
        assert result["pack"] is True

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
                    rendered: state.renderFinalizedToken === state.renderToken,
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

    def test_single_page_custom_graph_clients_use_generated_api_urls(
        self,
        preview_runtime_showcase_root_server: str,
        page: Page,
    ):
        page.set_viewport_size({"width": 1400, "height": 900})
        goto_graph_page(page, f"{preview_runtime_showcase_root_server}/html-single/")

        client = page.locator("#custom-render-client-example").first
        expect(client).to_have_attribute("data-bp-custom-client-status", "ready", timeout=15000)

        preview_module_card = page.locator("[data-bp-preview-module-example]").first
        expect(preview_module_card).to_have_attribute("data-bp-preview-module-ok", "true")
        expect(preview_module_card).to_have_attribute("data-bp-preview-module-render-api", "true")

        graph_card = page.locator("[data-bp-custom-client-graph]").first
        expect(graph_card).to_have_attribute("data-bp-graph-ok", "true")
        expect(graph_card).to_have_attribute("data-bp-graph-count", "1")
        expect(graph_card).to_have_attribute("data-bp-graph-module-ok", "true")
        expect(graph_card).to_have_attribute("data-bp-graph-module-count", "1")
        graph_data = page.locator(".bp_graph_fullwidth script.bp-graph-data").first
        graph_nodes = json.loads(graph_data.text_content())["nodes"]
        assert any(node["label"] == "used_target" for node in graph_nodes)
        expect(graph_card).to_have_attribute("data-bp-graph-node-count", str(len(graph_nodes)))
        expect(graph_card.locator("[data-bp-custom-client-graph-summary]").first).to_contain_text(
            f"Nodes {len(graph_nodes)}"
        )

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
                    state.renderFinalizedToken === state.renderToken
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
                    state.renderFinalizedToken === state.renderToken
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
                if (
                    typeof api.normalizePreviewMode !== "undefined" ||
                    typeof api.normalizePreviewPlacement !== "undefined" ||
                    typeof api.readPanelBehavior !== "undefined"
                ) {
                    return false;
                }
                const panel = document.createElement("aside");
                panel.innerHTML = [
                    '<div class="bp_test_title"></div>',
                    '<button class="bp_test_close" type="button">Close</button>',
                    '<div class="bp_test_body"></div>'
                ].join("");
                document.body.appendChild(panel);
                const surface = api.createPreviewSurface({
                    panel: panel,
                    titleSelector: ".bp_test_title",
                    bodySelector: ".bp_test_body",
                    closeSelector: ".bp_test_close",
                    defaults: { mode: "pinned", placement: "anchored" }
                });
                if (!surface) return false;
                const defaultBehavior = surface.behavior;
                const panelBehavior = surface.setBehavior({ mode: "hover", placement: "docked" });
                const fallbackBehavior = surface.setBehavior({ mode: "invalid", placement: "invalid" });
                const linkedTitleOk = surface.showContent({
                    heading: "Linked title",
                    headingHref: "Preview-Relationships/#--informal-preview-used_target--statement",
                    headingTitle: "Definition 6.1",
                    html: "<p>Preview body</p>",
                    allowEmpty: true
                }) && panel.querySelector(".bp_test_title a") &&
                    panel.querySelector(".bp_test_title a").getAttribute("href") ===
                        "Preview-Relationships/#--informal-preview-used_target--statement" &&
                    panel.querySelector(".bp_test_title a").getAttribute("title") === "Definition 6.1" &&
                    panel.querySelector(".bp_test_title a").textContent === "Linked title";
                panel.remove();
                return (
                    defaultBehavior.mode === "pinned" &&
                    defaultBehavior.placement === "anchored" &&
                    defaultBehavior.isPinned &&
                    defaultBehavior.isAnchored &&
                    panelBehavior.mode === "hover" &&
                    panelBehavior.placement === "docked" &&
                    panelBehavior.isHover &&
                    panelBehavior.isDocked &&
                    fallbackBehavior.mode === "hover" &&
                    fallbackBehavior.placement === "docked" &&
                    fallbackBehavior.isHover &&
                    fallbackBehavior.isDocked &&
                    linkedTitleOk
                );
                """
            )
        )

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
