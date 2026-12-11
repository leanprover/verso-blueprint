import {
  dataUrl as coreDataUrl,
  getGraphData as coreGetGraphData,
  graphApiModuleUrl as coreGraphApiModuleUrl,
  version as coreVersion
} from "./blueprint-graph-core.mjs";

/**
 * Graph-only Blueprint browser API.
 *
 * This module is emitted as `-verso-data/api/graph.mjs` in generated sites. It
 * exposes URL helpers, an embedded graph-block payload reader, and graph-block
 * render helpers for pages that contain generated `{blueprint_graph}` markup.
 * Data-only calls do not load the interactive graph renderer; render helpers
 * lazy-load it when called.
 *
 * For site-wide topology, statuses, and frontier diagnostics independent of
 * rendered graph pages, fetch `blueprint-manifest.json` via `manifestUrl()` from
 * `api/data.mjs` (`manifest.nodes`, `manifest.groups`, and `manifest.frontier`),
 * or use `loadManifest()` / `loadManifestNode()` / `loadGroups()`.
 *
 * Rendering graph blocks requires an explicit preview renderer from `api/preview.mjs`
 * so graph popovers and nested previews use the same manifest/cache loader and
 * hydration path as the rest of the page.
 *
 * @module blueprint-graph-api
 */

/** @import { BlueprintGraphController, BlueprintGraphData, BlueprintGraphRenderOptions } from "./blueprint-api-types.mjs" */

/** Browser graph API module version; distinct from `BlueprintGraphData.schemaVersion`. */
export const version = coreVersion;
const moduleUrl = import.meta.url;

/**
 * Resolve a generated data filename under `-verso-data/`.
 *
 * @param {string} filename Generated data filename.
 * @param {string} [baseUrl] Base URL. Defaults to this module URL.
 * @returns {string}
 */
export const dataUrl = (filename, baseUrl = moduleUrl) => coreDataUrl(filename, baseUrl);

/**
 * Resolve the generated graph API module URL.
 *
 * @param {string} [baseUrl] Base URL. Defaults to this module URL.
 * @returns {string}
 */
export const graphApiModuleUrl = (baseUrl = moduleUrl) => coreGraphApiModuleUrl(baseUrl);

/**
 * Read embedded graph data from a generated graph block in the current document
 * or supplied root.
 *
 * This is for pages that already contain generated `{blueprint_graph}` markup.
 * Returns `null` when no embedded graph payload is present or when its schema
 * marker does not match the current runtime.
 *
 * @param {ParentNode | Element | Document | DocumentFragment} [root] Search root.
 * @returns {BlueprintGraphData | null}
 */
export function getGraphData(root) {
  return coreGetGraphData(root);
}

let graphRuntimeModulePromise = null;

function graphRuntimeModuleUrl() {
  return new URL("./Commands/graph.mjs", moduleUrl).href;
}

function loadGraphRuntimeModule() {
  if (!graphRuntimeModulePromise) {
    graphRuntimeModulePromise = import(graphRuntimeModuleUrl()).catch(function (err) {
      graphRuntimeModulePromise = null;
      throw err;
    });
  }
  return graphRuntimeModulePromise;
}

function hasSearchRootShape(value) {
  return !!(
    value &&
    typeof value === "object" &&
    typeof value.querySelectorAll === "function"
  );
}

function readGraphRenderOptions(root, options) {
  if (options && typeof options === "object") return options;
  if (root && typeof root === "object" && !hasSearchRootShape(root)) return root;
  return {};
}

function requirePreviewUtils(options) {
  const opts = options && typeof options === "object" ? options : {};
  if (!opts.previewUtils || typeof opts.previewUtils !== "object") {
    throw new Error("Blueprint graph rendering requires options.previewUtils from createPreview().");
  }
  return opts;
}

/**
 * Render one standard `.bp_graph_fullwidth` graph block.
 *
 * The block must be generated Blueprint graph markup. Pass `previewUtils` from
 * `createPreview()` so node preview panels use the same renderer as the rest
 * of the client.
 *
 * @param {Element} graphBlock Standard graph block.
 * @param {BlueprintGraphRenderOptions} [options] Graph render options.
 * @returns {Promise<BlueprintGraphController | null>}
 *
 * @example
 * // Graph rendering needs a preview renderer for popovers and hydration.
 * import { createPreview } from "./-verso-data/api/preview.mjs";
 * import { renderGraphBlock } from "./-verso-data/api/graph.mjs";
 *
 * // Create one preview renderer for graph node previews.
 * const previewUtils = createPreview();
 *
 * // Initialize one generated graph block and force an immediate render.
 * await renderGraphBlock(document.querySelector(".bp_graph_fullwidth"), {
 *   previewUtils,
 *   refresh: true
 * });
 */
export async function renderGraphBlock(graphBlock, options) {
  const runtime = await loadGraphRuntimeModule();
  return runtime.renderGraphBlock(graphBlock, requirePreviewUtils(options));
}

/**
 * Render every standard graph block under a document, element, or fragment.
 *
 * This initializes the same interactive graph UI used by generated Blueprint
 * pages. It does not create graph markup from raw graph data; the root must
 * already contain generated `.bp_graph_fullwidth` blocks.
 *
 * @param {ParentNode | Element | Document | DocumentFragment} [root] Search root.
 * @param {BlueprintGraphRenderOptions} [options] Graph render options.
 * @returns {Promise<BlueprintGraphController[]>}
 *
 * @example
 * // Graph rendering needs a preview renderer for popovers and hydration.
 * import { createPreview } from "./-verso-data/api/preview.mjs";
 * import { renderGraphs } from "./-verso-data/api/graph.mjs";
 *
 * // Create one preview renderer and initialize every graph under a custom root.
 * const previewUtils = createPreview();
 * await renderGraphs(document.querySelector("#slide"), {
 *   previewUtils,
 *   layout: "fill",
 *   refresh: true
 * });
 */
export async function renderGraphs(root, options) {
  const runtime = await loadGraphRuntimeModule();
  const renderOptions = requirePreviewUtils(readGraphRenderOptions(root, options));
  if (!options && renderOptions === root) {
    return runtime.renderGraphs(renderOptions);
  }
  return runtime.renderGraphs(root, renderOptions);
}

const graphApi = {
  version,
  dataUrl,
  graphApiModuleUrl,
  getGraphData,
  renderGraphBlock,
  renderGraphs
};

export default graphApi;
