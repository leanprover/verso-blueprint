import { readHtml } from "./preview-runtime-base.mjs";
import { hydrateRenderedPreview } from "./preview-runtime-hydration.mjs";

// The caller has already selected a fragment from a manifest entry. Only
// report what the cache supplied. A failed fetch can be retried on demand.
export async function resolveBlueprintPreview(previewKey, dataApi) {
  const html = readHtml(await dataApi.loadHtmlCacheEntry(previewKey));
  if (html) return { html };
  return {
    html: "",
    missing: dataApi.readHtmlCacheStatus().state === "ready",
    diagnosticHtml: dataApi.htmlCacheDiagnosticHtml(previewKey)
  };
}

export function renderHtmlInto(target, html, options) {
  if (!(target instanceof Element)) return false;
  const safeHtml = typeof html === "string" ? html : "";
  if (safeHtml.length === 0) {
    target.replaceChildren();
    return true;
  }
  target.innerHTML = safeHtml;
  hydrateRenderedPreview(target, options);
  return true;
}
