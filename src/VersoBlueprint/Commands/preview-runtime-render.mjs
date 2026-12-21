import { escapeHtml, readHtml } from "./preview-runtime-base.mjs";
import { missingPreviewKeyDiagnosticHtml } from "./preview-runtime-data.mjs";
import { hydrateRenderedPreview } from "./preview-runtime-hydration.mjs";

  // Preview resolution joins semantic manifest entries with opaque body fragments.
  //
  // The HTML cache is presentation data. Runtime code may insert and hydrate
  // its fragments, but semantic facts must come from the manifest entry. If a
  // future client needs another fact, add it to the manifest instead of parsing
  // cached HTML.

  function semanticOnlyPreviewBodyMissing(entry, dataApi) {
    if (!entry || typeof entry !== "object" || dataApi.readHtmlCacheStatus().state !== "ready") return false;
    if (entry.targetKind === "externalMarkup") return true;
    return (
      entry.codeOnlyPreview === true &&
      (!Array.isArray(entry.leanCodePreviewKeys) || entry.leanCodePreviewKeys.length === 0)
    );
  }

  function semanticOnlyPreviewDiagnosticHtml(previewKey) {
    const key = typeof previewKey === "string" ? previewKey.trim() : "";
    const keyHtml = key ? "<p>Requested preview: <code>" + escapeHtml(key) + "</code></p>" : "";
    return (
      "<div class=\"bp_html_cache_preview_notice\">" +
      "<p><strong>Preview body unavailable.</strong></p>" +
      "<p>This Blueprint entry is present in the manifest, but this generated artifact set " +
      "does not include a rendered preview body for it.</p>" +
      keyHtml +
      "</div>"
    );
  }

  export async function resolveBlueprintPreview(previewKey, dataApi) {
    const key = typeof previewKey === "string" ? previewKey.trim() : "";
    if (!key) {
      return {
        ok: false,
        key: "",
        reason: "missing-key",
        manifestEntry: null,
        htmlCacheEntry: null,
        html: "",
        diagnosticHtml: missingPreviewKeyDiagnosticHtml()
      };
    }
    const results = await Promise.all([
      dataApi.loadManifestEntry(key),
      dataApi.loadHtmlCacheEntry(key)
    ]);
    const manifestEntry = results[0] || null;
    const htmlCacheEntry = results[1] || null;
    const rawHtml = readHtml(htmlCacheEntry);
    const html = rawHtml.trim() ? rawHtml : "";
    if (!manifestEntry) {
      return {
        ok: false,
        key: key,
        reason: "manifest-entry-missing",
        manifestEntry: null,
        htmlCacheEntry: htmlCacheEntry,
        html: "",
        diagnosticHtml: dataApi.manifestDiagnosticHtml(key)
      };
    }
    if (!html) {
      if (semanticOnlyPreviewBodyMissing(manifestEntry, dataApi)) {
        return {
          ok: false,
          key: key,
          reason: "semantic-preview-body-missing",
          manifestEntry: manifestEntry,
          htmlCacheEntry: htmlCacheEntry,
          html: "",
          diagnosticHtml: semanticOnlyPreviewDiagnosticHtml(key)
        };
      }
      return {
        ok: false,
        key: key,
        reason: "html-cache-entry-missing",
        manifestEntry: manifestEntry,
        htmlCacheEntry: htmlCacheEntry,
        html: "",
        diagnosticHtml: dataApi.htmlCacheDiagnosticHtml(key)
      };
    }
    return {
      ok: true,
      key: key,
      reason: "",
      manifestEntry: manifestEntry,
      htmlCacheEntry: htmlCacheEntry,
      html: html,
      diagnosticHtml: ""
    };
  }

  // Rendered-fragment insertion.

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
