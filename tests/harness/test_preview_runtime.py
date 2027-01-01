from pathlib import Path
import unittest

PACKAGE_ROOT = Path(__file__).resolve().parents[2]
BLUEPRINT_SRC = PACKAGE_ROOT / "src" / "VersoBlueprint"

GRAPH_CORE_HELPERS = {
    "dataUrl",
    "graphCanvasFor",
    "readGraphJsonScript",
    "decodeGraphData",
    "getGraphData",
    "getGraphVariants",
}
GRAPH_RUNTIME_CORE_HELPERS = {
    "normalizeGraphOptions",
    "graphPackAttr",
    "graphOptionsKey",
    "graphLayoutMode",
    "readPreviewBehaviorDefaults",
    "layoutGraphCanvas",
    "graphNodeLabel",
    "graphNodeId",
    "ensureGraphBlockState",
    "rememberGraphLayoutMeasurements",
    "resizeRenderedGraphToCanvas",
    "resetGraphvizForVariant",
}


def blueprint_js_files() -> list[Path]:
    return sorted([*BLUEPRINT_SRC.rglob("*.js"), *BLUEPRINT_SRC.rglob("*.mjs")])


def blueprint_js_source() -> str:
    return "\n\n".join(
        path.read_text(encoding="utf-8")
        for path in blueprint_js_files()
    )


class PreviewRuntimeTests(unittest.TestCase):
    def test_browser_modules_are_private(self) -> None:
        for name in ("blueprint-preview-api.mjs", "blueprint-api-common.mjs", "blueprint-data-api.mjs", "blueprint-graph-api.mjs"):
            self.assertFalse((BLUEPRINT_SRC / name).exists())
        for entry in ("blueprint-page-runtime.mjs", "Slides/blueprint-slide-runtime.mjs"):
            runtime = (BLUEPRINT_SRC / entry).read_text(encoding="utf-8")
            self.assertNotIn('from "./api/', runtime)

    def test_preview_runtime_state_stays_runtime_local(self) -> None:
        runtime = blueprint_js_source()

        self.assertNotIn("window.bpPreviewHydrators", runtime)
        self.assertNotIn("window.bpPreviewTrace", runtime)

    def test_slide_scripts_are_embedded_only_by_site_assets(self) -> None:
        slide_assets = (BLUEPRINT_SRC / "Slides" / "Assets.lean").read_text(
            encoding="utf-8"
        )
        embedded_assets = (BLUEPRINT_SRC / "Site" / "EmbeddedAssets.lean").read_text(
            encoding="utf-8"
        )
        self.assertIn('include_str "../Slides/blueprint-slide-runtime.mjs"', embedded_assets)
        self.assertIn('include_str "../Slides/blueprint-slides.mjs"', embedded_assets)
        self.assertNotIn("include_str", slide_assets)

    def test_slide_runtime_uses_verso_blueprint_namespace(self) -> None:
        runtime = (BLUEPRINT_SRC / "Slides" / "blueprint-slides.mjs").read_text(
            encoding="utf-8"
        )

        self.assertIn("namespace.slides = slideRuntime", runtime)
        self.assertIn("runtime.hydrate = function (root)", runtime)
        self.assertIn("export function installBlueprintSlides(previewUtils", runtime)
        self.assertNotIn("window.VersoBlueprint.onRenderReady", runtime)
        self.assertNotIn("window.bpSlideNodeRuntime", runtime)
        self.assertNotIn("window.bpSlideNodeRuntimeConfig", runtime)

    def test_regular_page_feature_js_uses_page_runtime_instead_of_window_bridge(self) -> None:
        direct_runtime_reads: list[str] = []
        regular_feature_window_reads: list[str] = []

        for path in blueprint_js_files():
            relative_path = path.relative_to(BLUEPRINT_SRC)
            if relative_path == Path("Slides/blueprint-slides.mjs"):
                continue
            source = path.read_text(encoding="utf-8")
            display_path = relative_path.as_posix()
            if "window.VersoBlueprint.render" in source:
                direct_runtime_reads.append(display_path)
            if "window.VersoBlueprint" in source:
                regular_feature_window_reads.append(display_path)

        self.assertEqual([], direct_runtime_reads)
        self.assertEqual([], regular_feature_window_reads)

        page_runtime = (BLUEPRINT_SRC / "blueprint-page-runtime.mjs").read_text(
            encoding="utf-8"
        )
        self.assertNotIn('from "./api/', page_runtime)
        self.assertIn('from "./Commands/page-ui-vir.mjs";', page_runtime)
        self.assertIn('from "./Commands/graph.mjs";', page_runtime)
        self.assertNotIn('from "./Commands/inline-preview.mjs";', page_runtime)
        self.assertNotIn('from "./Informal/Block/relation-panel.mjs";', page_runtime)
        self.assertNotIn("window.VersoBlueprint", page_runtime)

    def test_graph_helpers_are_owned_by_graph_core(self) -> None:
        core = (BLUEPRINT_SRC / "blueprint-graph-core.mjs").read_text(encoding="utf-8")
        graph_runtime = (BLUEPRINT_SRC / "Commands" / "graph.mjs").read_text(
            encoding="utf-8"
        )
        runtime_data = (
            BLUEPRINT_SRC / "Commands" / "preview-runtime-data.mjs"
        ).read_text(encoding="utf-8")
        common = (BLUEPRINT_SRC / "Commands" / "Common.lean").read_text(
            encoding="utf-8"
        )
        runtime = (BLUEPRINT_SRC / "Commands" / "page-ui-vir.mjs").read_text(
            encoding="utf-8"
        )

        self.assertIn('from "../blueprint-graph-core.mjs";', graph_runtime)
        self.assertNotIn("callRuntimeGraphCore", common)
        self.assertNotIn("VersoBlueprint.__private", common)
        self.assertNotIn("VersoBlueprintGraphCore", common)
        self.assertNotIn("namespace.graphCore = existingCore", core)
        self.assertNotIn("VersoBlueprint.__private", core)
        self.assertNotIn("VersoBlueprintGraphCore", core)
        self.assertNotIn("callBlueprintGraphCore", runtime_data)
        self.assertNotIn("callBlueprintGraphApi", runtime_data)
        self.assertNotIn("window.bpGraphApi", runtime_data)
        for helper in GRAPH_CORE_HELPERS:
            self.assertIn(f"function {helper}", core)
            self.assertNotIn(f"function {helper}", graph_runtime)
            self.assertNotIn(f"function {helper}", runtime)

    def test_graph_runtime_helpers_live_in_private_graph_chunk(self) -> None:
        graph_core = (BLUEPRINT_SRC / "Commands" / "graph-runtime-core.mjs").read_text(
            encoding="utf-8"
        )
        graph_runtime = (BLUEPRINT_SRC / "Commands" / "graph.mjs").read_text(
            encoding="utf-8"
        )
        graph_lean = (BLUEPRINT_SRC / "Commands" / "Graph.lean").read_text(
            encoding="utf-8"
        )
        preview_manifest = (BLUEPRINT_SRC / "PreviewManifest.lean").read_text(
            encoding="utf-8"
        )
        browser_assets = (BLUEPRINT_SRC / "Site" / "BrowserAssets.lean").read_text(
            encoding="utf-8"
        )

        self.assertNotIn('include_str "graph-runtime-core.mjs"', graph_lean)
        self.assertNotIn('include_str "graph.mjs"', graph_lean)
        self.assertNotIn('include_str "Commands/graph-runtime-core.mjs"', preview_manifest)
        self.assertNotIn('include_str "Commands/graph.mjs"', preview_manifest)
        self.assertIn('include_str "../Commands/graph-runtime-core.mjs"', browser_assets)
        self.assertIn('include_str "../Commands/graph.mjs"', browser_assets)
        self.assertIn("export async function renderGraphs(", graph_runtime)
        self.assertNotIn("globalScope.VersoBlueprintGraphRuntimeCore", graph_core)
        self.assertNotIn("globalScope.VersoBlueprintGraphRuntimeCore", graph_lean)
        self.assertNotIn("privateNamespace.graphRuntimeCore = existingCore", graph_lean)
        self.assertIn('from "./graph-runtime-core.mjs";', graph_runtime)
        for helper in GRAPH_RUNTIME_CORE_HELPERS:
            self.assertIn(f"function {helper}", graph_core)
            self.assertNotIn(f"function {helper}", graph_runtime)
        self.assertNotIn("VersoBlueprintGraphRuntimeCore", graph_runtime)


if __name__ == "__main__":
    unittest.main()
