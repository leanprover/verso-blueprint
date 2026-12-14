import { escapeHtml, readHtml, requireBlueprintDataApi, loadManifestEntry } from "./preview-runtime-base.mjs";
import { missingPreviewKeyDiagnosticHtml } from "./preview-runtime-data.mjs";
import { hydrateRenderedPreview } from "./preview-runtime-hydration.mjs";

  // Preview resolution joins semantic manifest entries with opaque body fragments.
  //
  // The HTML cache is presentation data. Runtime code may insert and hydrate
  // its fragments, but semantic facts must come from the manifest entry. If a
  // future client needs another fact, add it to the manifest instead of parsing
  // cached HTML.

  function loadHtmlCacheEntry(previewKey, options) {
    const dataApi = requireBlueprintDataApi(options);
    return dataApi.loadHtmlCacheEntry(previewKey, options);
  }

  function manifestDiagnosticHtml(previewKey, options) {
    return requireBlueprintDataApi(options).manifestDiagnosticHtml(previewKey);
  }

  function htmlCacheDiagnosticHtml(previewKey, options) {
    return requireBlueprintDataApi(options).htmlCacheDiagnosticHtml(previewKey);
  }

  function semanticOnlyPreviewBodyMissing(entry, options) {
    if (!entry || typeof entry !== "object" || requireBlueprintDataApi(options).readHtmlCacheStatus?.()?.state !== "ready") return false;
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

  function codeOnlyGroupMemberDiagnosticHtml(parent, key, detail) {
    return (
      '<div class="bp_html_cache_preview_notice">' +
      "<p><strong>Code-only preview group incomplete.</strong></p>" +
      "<p>Requested preview: <code>" + escapeHtml(parent) + "</code></p>" +
      "<p>Affected code preview: <code>" + escapeHtml(String(key || "(empty)")) + "</code> (" +
      escapeHtml(detail) + ")</p>" +
      "<p>Rebuild the site so the manifest and HTML cache match.</p></div>"
    );
  }

  export async function resolveBlueprintPreview(previewKey, options) {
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
      loadManifestEntry(key, options),
      loadHtmlCacheEntry(key, options)
    ]);
    const manifestEntry = results[0] || null;
    const htmlCacheEntry = results[1] || null;
    const rawHtml = readHtml(htmlCacheEntry);
    let html = rawHtml.trim() ? rawHtml : "";
    if (!manifestEntry) {
      return {
        ok: false,
        key: key,
        reason: "manifest-entry-missing",
        manifestEntry: null,
        htmlCacheEntry: htmlCacheEntry,
        html: "",
        diagnosticHtml: manifestDiagnosticHtml(key, options)
      };
    }
    // Grafts render the node body and its code panels separately. Code-only
    // bodies therefore have an inert cache fragment; standalone hovers must
    // compose the associated Lean fragments using explicit manifest metadata.
    if (html && manifestEntry.codeOnlyPreview === true) {
      const data = requireBlueprintDataApi(options);
      const group = await data.resolveCodeGroup(key, manifestEntry, htmlCacheEntry);
      if (!group) return resolveBlueprintPreview(key, options);
      if (group.reason) {
        return {
          ok: false, key, manifestEntry, htmlCacheEntry, html: "",
          reason: group.reason,
          diagnosticHtml: codeOnlyGroupMemberDiagnosticHtml(key, group.key, group.detail)
        };
      }
      html = group.fragments.join("\n");
    }
    if (!html) {
      if (semanticOnlyPreviewBodyMissing(manifestEntry, options)) {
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
        diagnosticHtml: htmlCacheDiagnosticHtml(key, options)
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

  export async function resolvePreviewHtml(previewKey, options) {
    const opts = options && typeof options === "object" ? options : {};
    try {
      const result = await resolveBlueprintPreview(previewKey, opts);
      if (result && result.ok && typeof result.html === "string" && result.html.length > 0) {
        return {
          ok: true,
          key: result.key,
          html: result.html,
          result: result
        };
      }
      return {
        ok: false,
        key: result && typeof result.key === "string" ? result.key : previewKey,
        reason: result && typeof result.reason === "string" ? result.reason : "",
        html: result && typeof result.diagnosticHtml === "string" ? result.diagnosticHtml : "",
        result: result || null
      };
    } catch (_err) {
      return {
        ok: false,
        key: previewKey,
        reason: "preview-load-failed",
        html:
          '<div class="bp_preview_message" data-bp-preview-message="error">' +
          '<div class="bp_preview_message_title">Preview unavailable</div>' +
          '<div class="bp_preview_message_detail">The preview cache content could not be loaded. Refresh the page, or rebuild the site if this persists.</div>' +
          "</div>",
        result: null
      };
    }
  }
