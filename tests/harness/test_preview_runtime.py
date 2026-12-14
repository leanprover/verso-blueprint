from pathlib import Path
import unittest

PACKAGE_ROOT = Path(__file__).resolve().parents[2]
BLUEPRINT_SRC = PACKAGE_ROOT / "src" / "VersoBlueprint"

GRAPH_CORE_HELPERS = {
    "dataUrl",
    "graphCanvasFor",
    "readGraphJsonScript",
    "decodeGraphData",
    "graphsFromManifest",
    "getGraphData",
    "getGraphVariants",
    "loadJson",
    "loadManifestGraphs",
    "loadGraphs",
}
GRAPH_CORE_IMPLEMENTATION_HELPERS = {
    "dataUrl",
    "graphCanvasFor",
    "readGraphJsonScript",
    "decodeGraphData",
    "graphsFromManifest",
    "getGraphData",
    "getGraphVariants",
    "loadJson",
}
GRAPH_RUNTIME_CORE_HELPERS = {
    "debounce",
    "normalizeGraphOptions",
    "graphPackAttr",
    "graphOptionsKey",
    "graphLayoutMode",
    "readPreviewBehaviorDefaults",
    "layoutGraphCanvas",
    "load",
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
        for name in ("blueprint-preview-api.mjs", "blueprint-api-common.mjs", "blueprint-data-api.mjs"):
            self.assertFalse((BLUEPRINT_SRC / name).exists())
        for entry in ("blueprint-page-runtime.mjs", "Slides/blueprint-slide-runtime.mjs"):
            runtime = (BLUEPRINT_SRC / entry).read_text(encoding="utf-8")
            self.assertIn("createPagePreview(", runtime)
            self.assertNotIn('from "./api/', runtime)

    def test_template_preview_descriptors_are_runtime_bound(self) -> None:
        runtime = blueprint_js_source()
        template_lean = (
            BLUEPRINT_SRC.parent / "VersoBlueprintVir" / "PageUi" / "Template.lean"
        ).read_text(encoding="utf-8")

        self.assertIn("export function bindTemplatePreviewDescriptorsViaVir(root)", runtime)
        self.assertIn(
            "setTemplatePreviewDescriptorBinder(bindTemplatePreviewDescriptorsViaVir);",
            runtime,
        )
        self.assertIn("def bindTemplatePreviewRoot", template_lean)
        self.assertIn("def bindTemplatePreviewDescriptors", template_lean)
        self.assertIn('"[data-bp-template-preview-root]"', template_lean)
        self.assertNotIn("bindTemplatePreviewRoots", runtime)

    def test_preview_runtime_state_stays_runtime_local(self) -> None:
        runtime = blueprint_js_source()

        self.assertIn("const localPreviewHydrators = new Map();", runtime)
        self.assertNotIn("window.bpPreviewHydrators", runtime)
        self.assertNotIn("window.bpPreviewTrace", runtime)

    def test_preview_runtime_helpers_live_in_private_chunks(self) -> None:
        common = (BLUEPRINT_SRC / "Commands" / "Common.lean").read_text(
            encoding="utf-8"
        )
        slide_assets = (BLUEPRINT_SRC / "Slides" / "Assets.lean").read_text(
            encoding="utf-8"
        )
        base = (BLUEPRINT_SRC / "Commands" / "preview-runtime-base.mjs").read_text(
            encoding="utf-8"
        )
        data = (BLUEPRINT_SRC / "Commands" / "preview-runtime-data.mjs").read_text(
            encoding="utf-8"
        )
        render = (BLUEPRINT_SRC / "Commands" / "preview-runtime-render.mjs").read_text(
            encoding="utf-8"
        )
        source_metadata = (
            BLUEPRINT_SRC / "Commands" / "preview-runtime-source-metadata.mjs"
        ).read_text(encoding="utf-8")
        hydration = (
            BLUEPRINT_SRC / "Commands" / "preview-runtime-hydration.mjs"
        ).read_text(encoding="utf-8")
        page_ui_vir = (BLUEPRINT_SRC / "Commands" / "page-ui-vir.mjs").read_text(
            encoding="utf-8"
        )
        api = (BLUEPRINT_SRC / "Commands" / "preview-runtime-api.mjs").read_text(
            encoding="utf-8"
        )

        for old_common_include_path in (
            "preview-runtime-base.mjs",
            "preview-runtime-data.mjs",
            "preview-runtime-render.mjs",
            "preview-runtime-source-metadata.mjs",
            "preview-runtime-hydration.mjs",
            "preview-runtime-lifecycle.mjs",
            "preview-runtime-surface.mjs",
            "preview-runtime-template.mjs",
            "preview-runtime-api.mjs",
            "blueprint-graph-core.mjs",
            "blueprint-preview-core.mjs",
            "inline-preview.mjs",
        ):
            self.assertNotIn(f'include_str "{old_common_include_path}"', common)
        self.assertIn('include_str "blueprint-slide-runtime.mjs"', slide_assets)
        self.assertIn('include_str "blueprint-slides.mjs"', slide_assets)
        self.assertNotIn("ClassicPreviewAdapter", slide_assets)
        self.assertNotIn("import VersoBlueprint.BrowserAsset", common)
        self.assertNotIn("BrowserAsset", slide_assets)
        self.assertIn("function readHtml(entry)", base)
        self.assertIn("function escapeHtml(text)", base)
        self.assertIn("export function createBlueprintDataApi(options)", data)
        self.assertIn("function loadBlueprintStoreForApi(store, options)", data)
        self.assertIn("function setBlueprintFetchJsonForApi(fetchJson)", data)
        self.assertIn("function previewKey(label, facet)", data)
        self.assertNotIn("function blueprintGraphApi()", data)
        self.assertNotIn("function callBlueprintGraphCore(name, args, fallback)", data)
        self.assertNotIn("function callRuntimeGraphCore(name, args, fallback)", common)
        self.assertIn("function readBlueprintManifestStatusForApi()", data)
        self.assertNotIn("function loadBlueprintStore(store, options)", data)
        self.assertNotIn("function setBlueprintFetchJson(fetchJson)", data)
        self.assertNotIn("function readBlueprintManifestStatus()", data)
        self.assertIn("async function resolveBlueprintPreview(previewKey, options)", render)
        self.assertIn("function renderHtmlInto(target, html, options)", render)
        self.assertIn("async function resolveSourceMetadata(source, options)", source_metadata)
        self.assertNotIn("function renderSourceMetadataInto", source_metadata)
        self.assertNotIn("function sourceMetadataHtml", source_metadata)
        self.assertNotIn("function sourceMetadataHtml(result, options)", render)
        self.assertNotIn('from "./preview-runtime-source-metadata.mjs";', api)
        self.assertIn("function hydrateRenderedPreview(root, options)", hydration)
        self.assertIn("function renderBlueprintMath(root, options)", hydration)
        self.assertIn("function registerPreviewHydrator(name, fn)", hydration)
        self.assertIn("function setTemplatePreviewDescriptorBinder(fn)", hydration)
        self.assertIn("async function resolvePreviewHtml(previewKey, options)", render)
        self.assertIn("export function startPageUi(preview)", page_ui_vir)
        self.assertIn("export function createPreviewSurfaceViaVir(options)", page_ui_vir)
        self.assertIn("export function bindAnchoredPopoverViaVir(options)", page_ui_vir)
        self.assertIn("export function previewMessageHtmlViaVir(options)", page_ui_vir)
        self.assertIn("VersoBlueprint.PageUi.mountPage", page_ui_vir)
        self.assertIn(
            "setTemplatePreviewDescriptorBinder(bindTemplatePreviewDescriptorsViaVir);",
            page_ui_vir,
        )
        for deleted_js in (
            BLUEPRINT_SRC / "Commands" / "block-parts.mjs",
            BLUEPRINT_SRC / "Commands" / "open-target-details.mjs",
            BLUEPRINT_SRC / "Commands" / "inline-preview.mjs",
            BLUEPRINT_SRC / "Commands" / "preview-runtime-template.mjs",
            BLUEPRINT_SRC / "Commands" / "preview-runtime-lifecycle.mjs",
            BLUEPRINT_SRC / "Commands" / "preview-runtime-surface.mjs",
            BLUEPRINT_SRC / "Informal" / "Block" / "relation-panel.mjs",
        ):
            self.assertFalse(deleted_js.exists(), f"{deleted_js} should be retired by VIR PageUi")
        for helper in (
            "function loadBlueprintStoreForApi(store, options)",
            "function previewKey(label, facet)",
            "async function resolveBlueprintPreview(previewKey, options)",
            "function renderBlueprintMath(root)",
            "function createPreviewSurface(options)",
            "function bindTemplatePreview(options)",
        ):
            self.assertNotIn(helper, api)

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

    def test_graph_runtime_has_no_legacy_variant_path(self) -> None:
        runtime = (BLUEPRINT_SRC / "Commands" / "graph.mjs").read_text(
            encoding="utf-8"
        )

        self.assertNotIn("readPublicGraphVariants", runtime)
        self.assertNotIn("coreGetGraphVariants", runtime)
        self.assertIn("export function startGraphRuntime(previewUtils, options)", runtime)
        self.assertNotIn("legacyGraphVariants", runtime)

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
        self.assertIn('from "./Commands/preview-runtime-api.mjs";', page_runtime)
        self.assertIn('from "./Commands/page-ui-vir.mjs";', page_runtime)
        self.assertIn('from "./Commands/graph.mjs";', page_runtime)
        self.assertNotIn('from "./Commands/inline-preview.mjs";', page_runtime)
        self.assertNotIn('from "./Informal/Block/relation-panel.mjs";', page_runtime)
        self.assertNotIn("window.VersoBlueprint", page_runtime)

    def test_graph_helpers_are_owned_by_graph_core(self) -> None:
        core = (BLUEPRINT_SRC / "blueprint-graph-core.mjs").read_text(encoding="utf-8")
        graph_esm = (BLUEPRINT_SRC / "blueprint-graph-api.mjs").read_text(encoding="utf-8")
        graph_runtime = (BLUEPRINT_SRC / "Commands" / "graph.mjs").read_text(
            encoding="utf-8"
        )
        runtime_data = (
            BLUEPRINT_SRC / "Commands" / "preview-runtime-data.mjs"
        ).read_text(encoding="utf-8")
        common = (BLUEPRINT_SRC / "Commands" / "Common.lean").read_text(
            encoding="utf-8"
        )
        runtime = (BLUEPRINT_SRC / "Commands" / "preview-runtime-api.mjs").read_text(
            encoding="utf-8"
        )

        self.assertIn('from "./blueprint-graph-core.mjs";', graph_esm)
        self.assertIn('from "../blueprint-graph-core.mjs";', graph_runtime)
        self.assertIn(
            'throw new Error("Blueprint graph rendering requires the page preview context.");',
            graph_esm,
        )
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
        for helper in GRAPH_CORE_HELPERS - {"getGraphData", "getGraphVariants"}:
            self.assertNotIn(f"function {helper}", graph_esm)
        for helper in GRAPH_CORE_IMPLEMENTATION_HELPERS:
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

        self.assertNotIn('include_str "graph-runtime-core.mjs"', graph_lean)
        self.assertNotIn('include_str "graph.mjs"', graph_lean)
        self.assertIn('include_str "Commands/graph-runtime-core.mjs"', preview_manifest)
        self.assertIn('include_str "Commands/graph.mjs"', preview_manifest)
        self.assertIn("export function startGraphRuntime(previewUtils, options)", graph_runtime)
        self.assertIn("installGraphRenderApi(previewUtils, options);", graph_runtime)
        self.assertIn("export const graphRuntimeCore = {", graph_core)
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
