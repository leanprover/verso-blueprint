export { dataUrl, graphApiModuleUrl } from "./blueprint-graph-core.mjs";
import { dataUrl } from "./blueprint-graph-core.mjs";

export function manifestUrl(baseUrl) {
  return dataUrl("blueprint-manifest.json", baseUrl);
}

export function htmlCacheUrl(baseUrl) {
  return dataUrl("blueprint-html-cache.json", baseUrl);
}

export function previewKey(label, facet) {
  const trimmedLabel = typeof label === "string" ? label.trim() : "";
  if (!trimmedLabel) return "";
  const trimmedFacet =
    typeof facet === "string" && facet.trim() ? facet.trim() : "statement";
  return trimmedLabel + "--" + trimmedFacet;
}

export function statementPreviewKey(label) {
  return previewKey(label, "statement");
}
