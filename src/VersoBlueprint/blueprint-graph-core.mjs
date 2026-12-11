const version = 1;

/** @import { BlueprintGraphData } from "./blueprint-api-types.mjs" */

function defaultGlobalScope() {
  return typeof globalThis !== "undefined" ? globalThis : {};
}

function currentHref(globalScope = defaultGlobalScope()) {
  const windowObj = globalScope && globalScope.window;
  return windowObj && windowObj.location ? windowObj.location.href : "";
}

function currentDocument(globalScope = defaultGlobalScope()) {
  return globalScope && globalScope.document ? globalScope.document : null;
}

/**
 * @param {unknown} node
 * @param {Record<string, unknown>} [globalScope]
 * @returns {boolean}
 */
function isElement(node, globalScope = defaultGlobalScope()) {
  const ElementCtor = /** @type {Function | undefined} */ (
    globalScope && globalScope.Element
  );
  return typeof ElementCtor !== "undefined" && node instanceof ElementCtor;
}

/**
 * @param {unknown} node
 * @param {Record<string, unknown>} [globalScope]
 * @returns {boolean}
 */
function isDocumentLike(node, globalScope = defaultGlobalScope()) {
  const DocumentCtor = /** @type {Function | undefined} */ (
    globalScope && globalScope.Document
  );
  const DocumentFragmentCtor = /** @type {Function | undefined} */ (
    globalScope && globalScope.DocumentFragment
  );
  return (
    (typeof DocumentCtor !== "undefined" && node instanceof DocumentCtor) ||
    (typeof DocumentFragmentCtor !== "undefined" && node instanceof DocumentFragmentCtor)
  );
}

/**
 * @param {unknown} node
 * @returns {boolean}
 */
function isScriptElement(node) {
  const candidate = /** @type {Object.<string, unknown>} */ (
    node && typeof node === "object" ? node : {}
  );
  return typeof candidate.tagName === "string" && candidate.tagName.toLowerCase() === "script";
}

/**
 * Resolve a generated data filename under `-verso-data/`.
 *
 * @param {string} filename Generated data filename.
 * @param {string} [baseUrl] Base URL to resolve from. Defaults to the current page URL.
 * @returns {string}
 */
export function dataUrl(filename, baseUrl) {
  const safeFilename = String(filename || "").trim();
  const sourceUrl =
    typeof baseUrl === "string" && baseUrl.length > 0 ? baseUrl : currentHref();
  try {
    const url = new URL(sourceUrl);
    const dataMarker = "/-verso-data/";
    const dataIdx = url.pathname.indexOf(dataMarker);
    if (dataIdx >= 0) {
      const rootPath = url.pathname.slice(0, dataIdx + dataMarker.length);
      return rootPath + safeFilename;
    }
    const markers = ["/html-multi/", "/html-single/"];
    for (const marker of markers) {
      const idx = url.pathname.indexOf(marker);
      if (idx >= 0) {
        const rootPath = url.pathname.slice(0, idx + marker.length);
        return rootPath + "-verso-data/" + safeFilename;
      }
    }
  } catch (_err) {}
  return safeFilename ? "-verso-data/" + safeFilename : "-verso-data/";
}

/**
 * Resolve the generated graph API module URL.
 *
 * @param {string} [baseUrl] Base URL to resolve from.
 * @returns {string}
 */
export function graphApiModuleUrl(baseUrl) {
  return dataUrl("api/graph.mjs", baseUrl);
}

/**
 * Find the graph canvas associated with a root node.
 *
 * @param {ParentNode | Element | Document | DocumentFragment | null} [root] Search root. Defaults to `document`.
 * @returns {Element | null}
 */
export function graphCanvasFor(root) {
  const globalScope = defaultGlobalScope();
  const node = root || currentDocument(globalScope);
  if (!node) return null;
  if (isElement(node, globalScope)) {
    if (node.matches(".bp_graph_canvas")) return node;
    const ownCanvas = node.querySelector(".bp_graph_canvas");
    if (isElement(ownCanvas, globalScope)) return ownCanvas;
    const block = node.closest(".bp_graph_fullwidth");
    if (isElement(block, globalScope)) {
      const blockCanvas = block.querySelector(".bp_graph_canvas");
      if (isElement(blockCanvas, globalScope)) return blockCanvas;
    }
    return null;
  }
  if (isDocumentLike(node, globalScope)) {
    const canvas = node.querySelector(".bp_graph_canvas");
    return isElement(canvas, globalScope) ? canvas : null;
  }
  return null;
}

/**
 * Read and parse a graph JSON script embedded in a graph canvas.
 *
 * @param {ParentNode | Element | Document | DocumentFragment | null} root Search root.
 * @param {string} selector Script selector inside the graph canvas.
 * @returns {unknown | null}
 */
export function readGraphJsonScript(root, selector) {
  const container = graphCanvasFor(root);
  if (!container) return null;
  const payloadNode = container.querySelector(selector);
  if (!isScriptElement(payloadNode)) return null;
  const scriptNode = /** @type {HTMLScriptElement} */ (payloadNode);
  try {
    return JSON.parse((scriptNode.textContent || "").trim());
  } catch (_err) {
    return null;
  }
}

const graphDataSchemaVersion = 12;

/**
 * Read embedded graph data from a generated graph page, returning `null` when
 * the payload is missing or does not match the current schema marker.
 *
 * @param {ParentNode | Element | Document | DocumentFragment | null} [root] Search root. Defaults to `document`.
 * @returns {BlueprintGraphData | null}
 */
export function getGraphData(root) {
  const data = readGraphJsonScript(root || currentDocument(), "script.bp-graph-data");
  if (!data || typeof data !== "object" || Array.isArray(data)) return null;
  const record = /** @type {Record<string, unknown>} */ (data);
  if (
    record.schemaVersion !== graphDataSchemaVersion ||
    typeof record.key !== "string" ||
    !record.key.trim() ||
    !Array.isArray(record.nodes) ||
    !Array.isArray(record.variants) ||
    record.variants.length === 0
  ) {
    return null;
  }
  return /** @type {BlueprintGraphData} */ (data);
}

export const graphCore = {
  version,
  dataUrl,
  graphApiModuleUrl,
  graphCanvasFor,
  readGraphJsonScript,
  getGraphData
};

export {
  version, graphDataSchemaVersion
};

export default graphCore;
