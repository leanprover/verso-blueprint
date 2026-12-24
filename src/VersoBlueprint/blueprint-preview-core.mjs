export { dataUrl } from "./blueprint-graph-core.mjs";
import { dataUrl } from "./blueprint-graph-core.mjs";

export function manifestUrl(baseUrl) {
  return dataUrl("blueprint-manifest.json", baseUrl);
}

export function htmlCacheUrl(baseUrl) {
  return dataUrl("blueprint-html-cache.json", baseUrl);
}
