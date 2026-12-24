import { hydrateRenderedPreview } from "./preview-runtime-hydration.mjs";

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
