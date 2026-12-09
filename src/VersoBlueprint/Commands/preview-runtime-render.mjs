import { escapeHtml, readHtml, requireBlueprintDataApi, loadManifestEntry } from "./preview-runtime-base.mjs";
import { missingPreviewKeyDiagnosticHtml, previewKey } from "./preview-runtime-data.mjs";
import { hydrateRenderedPreview } from "./preview-runtime-hydration.mjs";
import { normalizeExternalMarkupPreferences, externalMarkupPreferenceDisplay, selectExternalMarkup } from "./preview-runtime-external-markup.mjs";

  // Preview resolution joins semantic manifest entries with opaque body fragments.
  //
  // The HTML cache is presentation data. Runtime code may insert and hydrate
  // its fragments, but semantic facts must come from the manifest entry. If a
  // future client needs another fact, add it to the manifest instead of parsing
  // cached HTML.

  function errorMessage(err) {
    return err instanceof Error && typeof err.message === "string" && err.message.length > 0
      ? err.message
      : String(err);
  }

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

  function htmlCacheReady(options) {
    const dataApi = requireBlueprintDataApi(options);
    if (typeof dataApi.readHtmlCacheStatus !== "function") return false;
    const status = dataApi.readHtmlCacheStatus();
    return !!(status && status.state === "ready");
  }

  function semanticOnlyPreviewBodyMissing(entry, options) {
    if (!entry || typeof entry !== "object" || !htmlCacheReady(options)) return false;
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

  function externalDeclRenderErrorMessage(renderError, canonical) {
    if (typeof renderError === "string") return renderError;
    if (renderError && typeof renderError === "object") {
      if (typeof renderError.moduleUnavailable === "string") {
        return "module unavailable for " + renderError.moduleUnavailable;
      }
      if (renderError.moduleUnavailable && typeof renderError.moduleUnavailable === "object" &&
          typeof renderError.moduleUnavailable.decl === "string") {
        return "module unavailable for " + renderError.moduleUnavailable.decl;
      }
      if (renderError.exception && typeof renderError.exception === "object") {
        const decl = typeof renderError.exception.decl === "string"
          ? renderError.exception.decl
          : (canonical || "");
        const message = typeof renderError.exception.message === "string"
          ? renderError.exception.message
          : "";
        return decl ? decl + ": " + message : message;
      }
    }
    return canonical ? "module unavailable for " + canonical : "render failed";
  }

  function mergeProvedStatusConservative(left, right) {
    if (left == null) return right;
    if (right == null) return left;
    if (left === "missing" || right === "missing") return "missing";
    if (left === "axiomLike" || right === "axiomLike") return "axiomLike";
    if (left === "proved") return right;
    if (right === "proved") return left;
    const leftInfo = left && typeof left === "object" && left.incomplete ? left.incomplete : {};
    const rightInfo = right && typeof right === "object" && right.incomplete ? right.incomplete : {};
    const leftSorry = Array.isArray(leftInfo.knownSorry) ? leftInfo.knownSorry : [];
    const rightSorry = Array.isArray(rightInfo.knownSorry) ? rightInfo.knownSorry : [];
    const leftUnverified = Array.isArray(leftInfo.unverified) ? leftInfo.unverified : [];
    const rightUnverified = Array.isArray(rightInfo.unverified) ? rightInfo.unverified : [];
    return {
      incomplete: {
        knownSorry: leftSorry.concat(rightSorry),
        unverified: leftUnverified.concat(rightUnverified)
      }
    };
  }

  function effectiveExternalDeclStatus(manifestEntry, facetDecl) {
    if (!facetDecl || facetDecl.present === false) return "missing";
    const checks =
      manifestEntry &&
      manifestEntry.codeData &&
      Array.isArray(manifestEntry.codeData.externalChecks)
        ? manifestEntry.codeData.externalChecks
        : [];
    let hasCheck = false;
    /** @type {any} */
    let mergedCheck = null;
    for (let i = 0; i < checks.length; i += 1) {
      const entry = checks[i];
      if (!Array.isArray(entry) || entry.length < 2) continue;
      if (entry[0] !== facetDecl.canonical) continue;
      hasCheck = true;
      mergedCheck = mergeProvedStatusConservative(mergedCheck, entry[1]);
    }
    if (hasCheck) {
      return mergedCheck == null ? { incomplete: { knownSorry: [], unverified: [] } } : mergedCheck;
    }
    return facetDecl.provedStatus === undefined ? null : facetDecl.provedStatus;
  }

  function headerBadgeForExternalDecl(present, status) {
    if (present === false || status === "missing") {
      return {
        className: "bp_external_decl_missing",
        markSuffix: "missing",
        symbol: "!",
        title: "a Lean declaration named here was not found"
      };
    }
    if (status == null) {
      return {
        className: "bp_external_decl_awaiting",
        markSuffix: "awaiting",
        symbol: "…",
        title: "the declaration awaits capture"
      };
    }
    if (status === "proved") {
      return {
        className: "bp_external_decl_ok",
        markSuffix: "proved",
        symbol: "✓",
        title: "complete: the Lean code checks, and so does everything it relies on"
      };
    }
    if (status === "axiomLike") {
      return {
        className: "bp_external_decl_sorry",
        markSuffix: "axiom",
        symbol: "A",
        title: "relies on an axiom-like declaration, so it is assumed rather than proved"
      };
    }
    const info = status && typeof status === "object" && status.incomplete ? status.incomplete : {};
    const knownSorry = Array.isArray(info.knownSorry) ? info.knownSorry : [];
    const direct = knownSorry.some(function (item) {
      return item && typeof item === "object" && item.origin === "direct";
    });
    const dependency = knownSorry.some(function (item) {
      return item && typeof item === "object" && item.origin === "dependency";
    });
    const headerText = direct
      ? "contains sorry"
      : (dependency ? "depends on sorry" : (knownSorry.length > 0 ? "sorry detected" : "unverified"));
    return {
      className: "bp_external_decl_sorry",
      markSuffix: "warning",
      symbol: "⚠",
      title: "the Lean code is unfinished (" + headerText + ")"
    };
  }

  function replaceExternalDeclHeaderBadge(html, badge) {
    const startNeedle = "<span class=\"bp_external_status_badge bp_external_decl_header_status ";
    const innerSpan = "<span class=\"bp_code_status_symbol\">";
    const closeSpan = "</span>";
    const startIdx = html.indexOf(startNeedle);
    if (startIdx < 0) return html;
    const innerIdx = html.indexOf(innerSpan, startIdx + startNeedle.length);
    if (innerIdx < 0) return html;
    const close1Idx = html.indexOf(closeSpan, innerIdx + innerSpan.length);
    if (close1Idx < 0) return html;
    const close2Idx = html.indexOf(closeSpan, close1Idx + closeSpan.length);
    if (close2Idx < 0) return html;
    const replacement =
      "<span class=\"bp_external_status_badge bp_external_decl_header_status " +
      escapeHtml(badge.className) + " bp_code_link_status_" + escapeHtml(badge.markSuffix) +
      "\" title=\"" + escapeHtml(badge.title) +
      "\"><span class=\"bp_code_status_symbol\">" + escapeHtml(badge.symbol) + "</span></span>";
    return html.slice(0, startIdx) + replacement + html.slice(close2Idx + closeSpan.length);
  }

  function applyOccurrenceExternalDeclOverride(manifestEntry, codeEntry, cachedHtml) {
    if (!codeEntry || codeEntry.targetKind !== "leanDecl") return cachedHtml;
    const decls =
      manifestEntry &&
      manifestEntry.codeData &&
      Array.isArray(manifestEntry.codeData.externalDecls)
        ? manifestEntry.codeData.externalDecls
        : [];
    const facetDecl = decls.find(function (decl) {
      return decl && typeof decl === "object" && decl.canonical === codeEntry.label;
    });
    if (!facetDecl) return cachedHtml;
    const written =
      typeof facetDecl.written === "string" && facetDecl.written
        ? facetDecl.written
        : (typeof facetDecl.canonical === "string" ? facetDecl.canonical : String(codeEntry.label || ""));
    if (facetDecl.present === false) {
      return (
        "<ul class=\"bp_code_hover_list bp_external_decl_list\">" +
        "<li class=\"bp_external_decl_item\">" +
        "<div class=\"bp_external_decl_head\"><code>" + escapeHtml(written) + "</code>" +
        "<span class=\"bp_external_decl_missing\">not found</span></div>" +
        "<pre class=\"bp_external_decl_stmt bp_code_hover_none\">" +
        "declaration not found (not present in Lean environment at registration)</pre>" +
        "</li></ul>"
      );
    }
    const renderError =
      Object.prototype.hasOwnProperty.call(facetDecl, "renderError?")
        ? facetDecl["renderError?"]
        : facetDecl.renderError;
    if (renderError !== undefined && renderError !== null) {
      const message = externalDeclRenderErrorMessage(renderError, facetDecl.canonical);
      const rawHref =
        Object.prototype.hasOwnProperty.call(facetDecl, "sourceHref?")
          ? facetDecl["sourceHref?"]
          : facetDecl.sourceHref;
      const sourceHtml =
        typeof rawHref === "string" && rawHref
          ? "<span class=\"bp_external_decl_rendered_source\"><a class=\"bp_code_link\" href=\"" +
            escapeHtml(rawHref) + "\">open source</a></span>"
          : "";
      return (
        "<ul class=\"bp_code_hover_list bp_external_decl_list\">" +
        "<li class=\"bp_external_decl_item\">" +
        "<div class=\"bp_external_decl_head\"><code>" + escapeHtml(written) + "</code>" +
        "<span class=\"bp_external_decl_error\">render failed</span></div>" +
        "<pre class=\"bp_external_decl_stmt bp_external_decl_render_error\">Render failed: " +
        escapeHtml(message) + "</pre>" +
        "<div class=\"bp_external_decl_meta bp_external_decl_rendered_meta\">" +
        "<span class=\"bp_external_status_badge bp_external_decl_footer_status bp_external_decl_error\">render failed</span>" +
        sourceHtml + "</div></li></ul>"
      );
    }
    const status = effectiveExternalDeclStatus(manifestEntry, facetDecl);
    const badge = headerBadgeForExternalDecl(facetDecl.present !== false, status);
    return replaceExternalDeclHeaderBadge(cachedHtml, badge);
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
    let html = readHtml(htmlCacheEntry);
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
      const keys = Array.isArray(manifestEntry.leanCodePreviewKeys)
        ? manifestEntry.leanCodePreviewKeys : [];
      const fragments = await Promise.all(keys.map(async (codeKey) => {
        if (codeKey === key) return "";
        const codeEntry = await loadManifestEntry(codeKey, options);
        if (!codeEntry ||
            (codeEntry.targetKind !== "leanDecl" && codeEntry.targetKind !== "inlineLeanCode")) {
          return "";
        }
        const cachedHtml = readHtml(await loadHtmlCacheEntry(codeKey, options));
        if (!cachedHtml) {
          return "";
        }
        return applyOccurrenceExternalDeclOverride(manifestEntry, codeEntry, cachedHtml);
      }));
      html = fragments.length > 0 && fragments.every(body => body.length > 0)
        ? fragments.join("\n") : "";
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

  export async function renderBlueprintPreviewInto(target, previewKey, options) {
    if (!(target instanceof Element)) {
      throw new Error("renderBlueprintPreviewInto target must be a DOM Element");
    }
    const opts = options && typeof options === "object" ? options : {};
    const result = await resolveBlueprintPreview(previewKey, opts);
    const html = result.ok ? result.html : (opts.diagnostics === false ? "" : result.diagnosticHtml);
    renderHtmlInto(target, html, opts);
    return result;
  }

  // Label-oriented node rendering.
  //
  // `renderPreviewInto` renders an exact manifest/cache key. `renderNode`
  // starts from a Blueprint label, tries the native rendered preview first, and
  // can fall back to call-scoped external-markup renderers for labels whose
  // only portable body is TeX or Markdown source.

  export function renderNodeDiagnosticHtml(title, detail, fields) {
    const data = fields && typeof fields === "object" ? fields : {};
    const parts = [
      "<p><strong>" + escapeHtml(title) + "</strong></p>",
      "<p>" + escapeHtml(detail) + "</p>"
    ];
    if (data.label) {
      parts.push("<p>Requested label: <code>" + escapeHtml(data.label) + "</code></p>");
    }
    if (data.key) {
      parts.push("<p>Requested preview: <code>" + escapeHtml(data.key) + "</code></p>");
    }
    if (data.language || data.slot) {
      const language = data.language || "any";
      const slot = data.slot || "any";
      parts.push(
        "<p>Requested external markup: <code>" +
          escapeHtml(language) +
          "</code> / <code>" +
          escapeHtml(slot) +
          "</code></p>"
      );
    }
    return "<div class=\"bp_html_cache_preview_notice\">" + parts.join("") + "</div>";
  }

  export function normalizeRenderNodeRequest(request) {
    if (typeof request === "string") {
      return {
        label: request.trim(),
        facet: "statement",
        explicitFacet: false,
        externalMarkup: null
      };
    }
    const opts = request && typeof request === "object" ? request : {};
    const label = typeof opts.label === "string" ? opts.label.trim() : "";
    const explicitFacet = typeof opts.facet === "string" && opts.facet.trim().length > 0;
    const facet = explicitFacet ? opts.facet.trim() : "statement";
    const externalMarkup =
      opts.externalMarkup && typeof opts.externalMarkup === "object"
        ? opts.externalMarkup
        : (opts.preferredExternalMarkup && typeof opts.preferredExternalMarkup === "object"
            ? opts.preferredExternalMarkup
            : null);
    return {
      label,
      facet,
      explicitFacet,
      externalMarkup
    };
  }

  export function renderNodePreviewResult(result, fields) {
    return Object.assign(
      {},
      {
        renderMode: "",
        label: "",
        facet: "",
        externalMarkup: null,
        nativePreview: null
      },
      result || {},
      fields || {}
    );
  }

  export function externalMarkupEntryKey(label) {
    const trimmedLabel = typeof label === "string" ? label.trim() : "";
    return trimmedLabel ? "externalMarkup:" + trimmedLabel : "";
  }

  export async function loadExternalMarkupNodeEntry(label, options) {
    const key = externalMarkupEntryKey(label);
    if (!key) return null;
    return loadManifestEntry(key, options);
  }

  export function renderExternalMarkupSource(target, markup) {
    const pre = document.createElement("pre");
    pre.className = "bp_external_markup_source";
    const code = document.createElement("code");
    code.textContent = markup && typeof markup.raw === "string" ? markup.raw : "";
    pre.appendChild(code);
    target.replaceChildren(pre);
  }

  export async function renderExternalMarkupSelectionInto(target, selection, payload) {
    const preference = selection.preference || {};
    if (externalMarkupPreferenceDisplay(preference) === "source") {
      renderExternalMarkupSource(target, selection.markup);
      return;
    }
    const renderer = preference.render;
    if (typeof renderer !== "function") {
      throw new Error("External markup renderer missing");
    }
    target.replaceChildren();
    const rendered = await renderer(payload, target);
    if (rendered instanceof Node) {
      target.replaceChildren(rendered);
    } else if (typeof rendered === "string") {
      target.innerHTML = rendered;
    }
  }

  export async function callExternalMarkupRenderer(target, selection, payload, options) {
    await renderExternalMarkupSelectionInto(target, selection, payload);
    hydrateRenderedPreview(target, options);
  }

  export function externalMarkupRendererPayload(request, manifestEntry, selection, nativeResult) {
    const markup = selection.markup || {};
    return {
      raw: typeof markup.raw === "string" ? markup.raw : "",
      language: typeof markup.language === "string" ? markup.language : "",
      slot: typeof markup.slot === "string" ? markup.slot : "",
      location: markup.location || null,
      node: manifestEntry || null,
      manifestEntry: manifestEntry || null,
      label: request.label,
      facet: request.facet,
      nativePreview: nativeResult || null,
      externalMarkup: markup
    };
  }

  export function blueprintContentTargetForNode(node) {
    if (!(node instanceof Element)) return null;
    const direct = Array.from(node.children).find(function (child) {
      return child instanceof Element && child.classList.contains("bp_content");
    });
    if (direct instanceof Element) return direct;
    return node.querySelector(".bp_content");
  }

  export async function loadCanonicalPreviewNode(entry, result, options) {
    const url = canonicalPreviewUrl(entry, options);
    if (!url) {
      return {
        ok: false,
        reason: "canonical-href-missing",
        detail: "The manifest entry did not include a generated-page link for this preview.",
        node: null,
        canonicalHtml: "",
        canonicalSourceHref: ""
      };
    }
    try {
      const doc = await loadCanonicalPreviewDocument(url, options);
      const id = canonicalPreviewId(url, result);
      const node = id ? doc.getElementById(id) : null;
      if (!(node instanceof Element)) {
        return {
          ok: false,
          reason: "canonical-preview-node-missing",
          detail: "The generated page loaded, but the linked Blueprint node was not present.",
          node: null,
          canonicalHtml: "",
          canonicalSourceHref: url.href
        };
      }
      const clone = node.cloneNode(true);
      if (!(clone instanceof Element)) {
        return {
          ok: false,
          reason: "canonical-preview-node-missing",
          detail: "The generated page loaded, but the linked Blueprint node clone was not an element.",
          node: null,
          canonicalHtml: "",
          canonicalSourceHref: url.href
        };
      }
      rebaseCanonicalPreviewLinks(clone, canonicalPreviewDocumentBaseUrl(doc, url));
      resetClonedPreviewBindingState(clone);
      return {
        ok: true,
        reason: "",
        detail: "",
        node: clone,
        canonicalHtml: clone.outerHTML,
        canonicalSourceHref: url.href
      };
    } catch (err) {
      const message = errorMessage(err);
      return {
        ok: false,
        reason: "canonical-preview-load-failed",
        detail: message,
        node: null,
        canonicalHtml: "",
        canonicalSourceHref: url.href
      };
    }
  }

  export async function renderExternalMarkupNodeInto(target, result, selection, payload, options) {
    const loaded = await loadCanonicalPreviewNode(result.manifestEntry, result, options);
    if (!loaded.ok) {
      return {
        ok: false,
        reason: loaded.reason === "canonical-preview-load-failed"
          ? "external-markup-node-shell-load-failed"
          : "external-markup-node-shell-missing",
        detail: loaded.detail,
        node: null,
        canonicalHtml: "",
        canonicalSourceHref: loaded.canonicalSourceHref
      };
    }
    const loadedNode = loaded.node;
    if (!(loadedNode instanceof Element)) {
      return {
        ok: false,
        reason: "external-markup-node-shell-missing",
        detail: "The generated Blueprint node shell was not an element.",
        node: null,
        canonicalHtml: "",
        canonicalSourceHref: loaded.canonicalSourceHref
      };
    }
    const contentTarget = blueprintContentTargetForNode(loadedNode);
    if (!(contentTarget instanceof Element)) {
      return {
        ok: false,
        reason: "external-markup-node-shell-missing",
        detail: "The generated Blueprint node shell did not include a content slot.",
        node: null,
        canonicalHtml: "",
        canonicalSourceHref: loaded.canonicalSourceHref
      };
    }
    await renderExternalMarkupSelectionInto(contentTarget, selection, payload);
    target.replaceChildren(loadedNode);
    hydrateRenderedPreview(target, options);
    return {
      ok: true,
      reason: "",
      detail: "",
      node: loadedNode,
      canonicalHtml: loadedNode.outerHTML,
      canonicalSourceHref: loaded.canonicalSourceHref
    };
  }

  export async function renderBlueprintNodeInto(target, request, options) {
    if (!(target instanceof Element)) {
      throw new Error("renderBlueprintNodeInto target must be a DOM Element");
    }
    const opts = options && typeof options === "object" ? options : {};
    const normalized = normalizeRenderNodeRequest(request);
    if (!normalized.label) {
      const result = renderNodePreviewResult({
        ok: false,
        key: "",
        reason: "missing-label",
        manifestEntry: null,
        htmlCacheEntry: null,
        html: "",
        diagnosticHtml: renderNodeDiagnosticHtml(
          "Blueprint label missing.",
          "Provide a Blueprint node label to render.",
          {}
        )
      }, normalized);
      if (opts.diagnostics !== false) renderHtmlInto(target, result.diagnosticHtml, opts);
      else target.replaceChildren();
      return result;
    }

    const preferences = normalizeExternalMarkupPreferences(normalized.externalMarkup);
    const dataApi = requireBlueprintDataApi(opts);
    const publishedDefaultEntry =
      !normalized.explicitFacet && typeof dataApi.loadDefaultPreviewEntry === "function"
        ? await dataApi.loadDefaultPreviewEntry(normalized.label, opts)
        : null;
    const directKey =
      publishedDefaultEntry && typeof publishedDefaultEntry.key === "string" && publishedDefaultEntry.key
        ? publishedDefaultEntry.key
        : previewKey(normalized.label, normalized.facet);
    const directResult = await resolveBlueprintPreview(directKey, opts);
    const directEntry = directResult.manifestEntry;
    const directMatchesLabel = !!(
      directEntry &&
      (directEntry.label === normalized.label || directEntry.authoredLabel === normalized.label)
    );
    const directResolvesWithoutVir = normalized.explicitFacet
      ? !!(directMatchesLabel && directEntry.targetKind === "block")
      : !!(
          directMatchesLabel &&
          directEntry.defaultPreview === true &&
          (directEntry.targetKind === "block" || directEntry.targetKind === "externalMarkup")
        );

    let resolvedEntry = directResolvesWithoutVir ? directEntry : null;
    let selectedDefault = null;
    let nativeKey = directKey;
    let nativeResult = directResult;

    if (directResolvesWithoutVir) {
      if (!normalized.explicitFacet &&
          directEntry.defaultPreview === true &&
          ((directEntry.targetKind === "block" &&
            directEntry.sourceBackedPreview !== true) || preferences.length === 0)) {
        selectedDefault = {
          key: directEntry.key || directKey,
          facet: typeof directEntry.facet === "string" ? directEntry.facet : normalized.facet
        };
      }
    } else {
      let labelResult;
      try {
        labelResult = await requireBlueprintDataApi(opts).resolveLabel(
          normalized.label,
          normalized.explicitFacet ? Object.assign({}, opts, { facet: normalized.facet }) : opts
        );
      } catch (error) {
        const result = renderNodePreviewResult({
          ok: false,
          key: directKey,
          reason: "label-resolution-failed",
          manifestEntry: null,
          htmlCacheEntry: directResult.htmlCacheEntry || null,
          html: "",
          diagnosticHtml: renderNodeDiagnosticHtml(
            "Blueprint label resolution failed.", errorMessage(error),
            { label: normalized.label, key: directKey }
          )
        }, {
          renderMode: "diagnostic",
          label: normalized.label,
          facet: normalized.facet,
          nativePreview: directResult
        });
        renderHtmlInto(target, opts.diagnostics === false ? "" : result.diagnosticHtml, opts);
        return result;
      }
      resolvedEntry = labelResult && labelResult.ok ? labelResult.manifestEntry : null;
      selectedDefault = !normalized.explicitFacet &&
        resolvedEntry?.defaultPreview === true &&
        ((resolvedEntry.targetKind === "block" &&
          resolvedEntry.sourceBackedPreview !== true) || preferences.length === 0)
        ? labelResult : null;
      nativeKey = selectedDefault?.key ||
        (normalized.explicitFacet && resolvedEntry ? labelResult.key : null) ||
        directKey;
      nativeResult = nativeKey === directKey
        ? directResult
        : await resolveBlueprintPreview(nativeKey, opts);
    }
    const isExternalFallback = !!(
      nativeResult.manifestEntry &&
      (nativeResult.manifestEntry.targetKind === "externalMarkup" ||
        nativeResult.manifestEntry.sourceBackedPreview === true)
    );
    if (nativeResult.ok && !(isExternalFallback && preferences.length > 0)) {
      if (nativeResult.manifestEntry?.targetKind === "externalMarkup") {
        const result = renderNodePreviewResult(nativeResult, {
          renderMode: "external-markup",
          label: normalized.label,
          facet: selectedDefault?.facet || normalized.facet,
          nativePreview: nativeResult,
          canonicalHtml: nativeResult.html
        });
        renderHtmlInto(target, result.html, opts);
        return result;
      }
      const canonicalResult = await resolveCanonicalBlueprintPreview(nativeKey, opts);
      const result = renderNodePreviewResult(canonicalResult, {
        renderMode: canonicalResult.ok ? "native" : "diagnostic",
        label: normalized.label,
        facet: selectedDefault?.facet || normalized.facet,
        nativePreview: nativeResult
      });
      const html = result.ok
        ? result.canonicalHtml
        : (opts.diagnostics === false ? "" : result.diagnosticHtml);
      renderHtmlInto(target, html, opts);
      return result;
    }

    if (preferences.length === 0) {
      const result = renderNodePreviewResult(nativeResult, {
        renderMode: "diagnostic",
        label: normalized.label,
        facet: normalized.facet,
        nativePreview: nativeResult
      });
      const html = opts.diagnostics === false ? "" : result.diagnosticHtml;
      renderHtmlInto(target, html, opts);
      return result;
    }

    const manifestEntry =
      nativeResult.manifestEntry ||
      (normalized.facet === "statement"
        ? (resolvedEntry?.targetKind === "externalMarkup"
            ? resolvedEntry
            : await loadExternalMarkupNodeEntry(normalized.label, opts))
        : null);
    if (!manifestEntry) {
      const result = renderNodePreviewResult({
        ok: false,
        key: nativeKey,
        reason: "external-markup-entry-missing",
        manifestEntry: null,
        htmlCacheEntry: nativeResult.htmlCacheEntry || null,
        html: "",
        diagnosticHtml: renderNodeDiagnosticHtml(
          "External markup entry missing.",
          "The manifest has no native preview or external-markup entry for this label.",
          { label: normalized.label, key: nativeKey }
        )
      }, {
        renderMode: "diagnostic",
        label: normalized.label,
        facet: normalized.facet,
        nativePreview: nativeResult
      });
      const html = opts.diagnostics === false ? "" : result.diagnosticHtml;
      renderHtmlInto(target, html, opts);
      return result;
    }

    let selection;
    try {
      selection = await selectExternalMarkup(manifestEntry, preferences, normalized.facet);
    } catch (error) {
      const result = renderNodePreviewResult({
        ok: false,
        key: manifestEntry.key || nativeKey,
        reason: "external-markup-selection-failed",
        manifestEntry,
        htmlCacheEntry: nativeResult.htmlCacheEntry || null,
        html: "",
        diagnosticHtml: renderNodeDiagnosticHtml(
          "External markup selection failed.", errorMessage(error),
          { label: normalized.label, key: manifestEntry.key || nativeKey }
        )
      }, {
        renderMode: "diagnostic", label: normalized.label,
        facet: normalized.facet, nativePreview: nativeResult
      });
      renderHtmlInto(target, opts.diagnostics === false ? "" : result.diagnosticHtml, opts);
      return result;
    }
    if (!selection.ok) {
      const preference = selection.preference || {};
      const result = renderNodePreviewResult({
        ok: false,
        key: manifestEntry.key || nativeKey,
        reason: selection.reason,
        manifestEntry,
        htmlCacheEntry: nativeResult.htmlCacheEntry || null,
        html: "",
        diagnosticHtml: renderNodeDiagnosticHtml(
          selection.reason === "external-markup-renderer-missing"
            ? "External markup renderer missing."
            : "External markup missing.",
          selection.reason === "external-markup-renderer-missing"
            ? "The requested external markup exists, but this render call did not provide a renderer or source display fallback."
            : "The manifest entry did not include external markup matching this render call.",
          {
            label: normalized.label,
            key: manifestEntry.key || nativeKey,
            language: preference.language,
            slot: preference.slot
          }
        )
      }, {
        renderMode: "diagnostic",
        label: normalized.label,
        facet: normalized.facet,
        externalMarkup: selection.markup || null,
        nativePreview: nativeResult
      });
      const html = opts.diagnostics === false ? "" : result.diagnosticHtml;
      renderHtmlInto(target, html, opts);
      return result;
    }

    const result = renderNodePreviewResult({
      ok: true,
      key: manifestEntry.key || nativeKey,
      reason: "",
      manifestEntry,
      htmlCacheEntry: nativeResult.htmlCacheEntry || null,
      html: "",
      diagnosticHtml: ""
    }, {
      renderMode: "external-markup",
      label: normalized.label,
      facet: normalized.facet,
      externalMarkup: selection.markup,
      nativePreview: nativeResult
    });
    const payload = externalMarkupRendererPayload(normalized, manifestEntry, selection, nativeResult);
    try {
      const rendered = await renderExternalMarkupNodeInto(target, result, selection, payload, opts);
      if (rendered.ok) {
        return renderNodePreviewResult(result, {
          canonicalHtml: rendered.canonicalHtml,
          canonicalSourceHref: rendered.canonicalSourceHref
        });
      }
      const failed = renderNodePreviewResult(result, {
        ok: false,
        reason: rendered.reason,
        diagnosticHtml: renderNodeDiagnosticHtml(
          rendered.reason === "external-markup-node-shell-load-failed"
            ? "External markup node shell unavailable."
            : "External markup node shell missing.",
          rendered.detail,
          {
            label: normalized.label,
            key: result.key,
            language: selection.markup.language,
            slot: selection.markup.slot
          }
        ),
        canonicalSourceHref: rendered.canonicalSourceHref || ""
      });
      const html = opts.diagnostics === false ? "" : failed.diagnosticHtml;
      renderHtmlInto(target, html, opts);
      return failed;
    } catch (err) {
      const message = errorMessage(err);
      const failed = renderNodePreviewResult(result, {
        ok: false,
        reason: "external-markup-render-failed",
        diagnosticHtml: renderNodeDiagnosticHtml(
          "External markup renderer failed.",
          message,
          {
            label: normalized.label,
            key: result.key,
            language: selection.markup.language,
            slot: selection.markup.slot
          }
        )
      });
      const html = opts.diagnostics === false ? "" : failed.diagnosticHtml;
      renderHtmlInto(target, html, opts);
      return failed;
    }
  }

  export const canonicalPreviewDocuments = new Map();
  export const canonicalPreviewHtmlByKey = new Map();

  // Canonical generated-node rendering.
  //
  // The HTML cache intentionally carries reusable body fragments, not full
  // Blueprint node wrappers. To render the exact Lean-generated shell without
  // duplicating wrapper semantics in JavaScript or emitting a second wrapper
  // cache, follow the manifest href, clone the canonical node, and rebase its
  // links for insertion into the current page.

  export function urlWithoutHash(url) {
    const clone = new URL(url.href);
    clone.hash = "";
    return clone.href;
  }

  export function canonicalPreviewDocumentCache(options) {
    const opts = options && typeof options === "object" ? options : {};
    return opts.canonicalPreviewDocuments instanceof Map
      ? opts.canonicalPreviewDocuments
      : canonicalPreviewDocuments;
  }

  export function canonicalPreviewHtmlCache(options) {
    const opts = options && typeof options === "object" ? options : {};
    return opts.canonicalPreviewHtmlByKey instanceof Map
      ? opts.canonicalPreviewHtmlByKey
      : canonicalPreviewHtmlByKey;
  }

  export function canonicalPreviewBaseUrl(options) {
    const opts = options && typeof options === "object" ? options : {};
    if (typeof opts.canonicalBaseUrl === "string" && opts.canonicalBaseUrl.trim()) {
      return opts.canonicalBaseUrl.trim();
    }
    if (typeof document !== "undefined" && document.baseURI) return document.baseURI;
    if (typeof window !== "undefined" && window.location) return window.location.href;
    return "";
  }

  export function canonicalPreviewUrl(entry, options) {
    if (!entry || typeof entry !== "object" || typeof entry.href !== "string") return null;
    const href = entry.href.trim();
    if (!href) return null;
    try {
      const baseUrl = canonicalPreviewBaseUrl(options);
      return baseUrl ? new URL(href, baseUrl) : new URL(href);
    } catch (_err) {
      return null;
    }
  }

  export function canonicalPreviewId(url, result) {
    if (url && typeof url.hash === "string" && url.hash.length > 1) {
      const raw = url.hash.slice(1);
      try {
        return decodeURIComponent(raw);
      } catch (_err) {
        return raw;
      }
    }
    if (result && typeof result.key === "string" && result.key) {
      return "--informal-preview-" + result.key;
    }
    return "";
  }

  export function canonicalPreviewDiagnosticHtml(title, detail, previewKey) {
    const keyHtml = previewKey ? "<p>Requested preview: <code>" + escapeHtml(previewKey) + "</code></p>" : "";
    return (
      "<div class=\"bp_html_cache_preview_notice\">" +
      "<p><strong>" + escapeHtml(title) + "</strong></p>" +
      "<p>" + escapeHtml(detail) + "</p>" +
      keyHtml +
      "</div>"
    );
  }

  export function canonicalPreviewResult(result, fields) {
    return Object.assign(
      {},
      result || {},
      {
        canonicalHtml: "",
        canonicalSourceHref: ""
      },
      fields || {}
    );
  }

  export function parseCanonicalPreviewHtml(html) {
    if (typeof DOMParser === "undefined") {
      throw new Error("Canonical preview loading requires DOMParser or options.loadDocument");
    }
    return new DOMParser().parseFromString(String(html || ""), "text/html");
  }

  function defaultCanonicalPreviewFetchText(pageUrl, options) {
    const opts = options && typeof options === "object" ? options : {};
    if (typeof opts.fetchText === "function") {
      return Promise.resolve(opts.fetchText(pageUrl, opts));
    }
    const globalScope = typeof globalThis !== "undefined" ? globalThis : {};
    const fetchFn = globalScope && globalScope.fetch;
    if (typeof fetchFn !== "function") {
      return Promise.reject(
        new Error("Canonical preview loading requires fetch, options.fetchText, or options.loadDocument")
      );
    }
    const fetchOptions =
      opts.fetchOptions && typeof opts.fetchOptions === "object"
        ? opts.fetchOptions
        : undefined;
    return fetchFn.call(globalScope, pageUrl, fetchOptions).then(function (resp) {
      if (!resp.ok) {
        throw new Error("HTTP " + resp.status + " while loading " + pageUrl);
      }
      return resp.text();
    });
  }

  function normalizeCanonicalPreviewDocument(loaded) {
    if (typeof loaded === "string") return parseCanonicalPreviewHtml(loaded);
    if (loaded && typeof loaded.getElementById === "function") return loaded;
    throw new Error("Canonical preview loader did not return a Document");
  }

  export async function loadCanonicalPreviewDocument(url, options) {
    const pageUrl = urlWithoutHash(url);
    const cache = canonicalPreviewDocumentCache(options);
    const existing = cache.get(pageUrl);
    if (existing) return existing;
    // Do not shortcut same-page URLs to `document`: hydration mutates the live
    // DOM by moving local panels to body and adding binding state.
    const opts = options && typeof options === "object" ? options : {};
    const promise =
      typeof opts.loadDocument === "function"
        ? Promise.resolve(opts.loadDocument({ url: pageUrl, sourceUrl: url.href, options: opts }))
            .then(normalizeCanonicalPreviewDocument)
        : defaultCanonicalPreviewFetchText(pageUrl, opts)
            .then(parseCanonicalPreviewHtml);
    cache.set(pageUrl, promise);
    return promise;
  }

  export function rebaseUrlAttribute(node, attrName, baseUrl) {
    const value = node.getAttribute(attrName);
    if (typeof value !== "string" || !value.trim()) return;
    const trimmed = value.trim();
    const lower = trimmed.toLowerCase();
    if (
      lower.startsWith("javascript:") ||
      lower.startsWith("mailto:") ||
      lower.startsWith("tel:") ||
      lower.startsWith("data:")
    ) return;
    try {
      node.setAttribute(attrName, new URL(trimmed, baseUrl).href);
    } catch (_err) {}
  }

  export function forEachMatchingElement(root, selector, callback) {
    if (!(root instanceof Element)) return;
    if (root.matches(selector)) callback(root);
    root.querySelectorAll(selector).forEach(function (node) {
      callback(node);
    });
  }

  export function canonicalPreviewDocumentBaseUrl(doc, sourceUrl) {
    const pageUrl = urlWithoutHash(sourceUrl);
    const base =
      doc && typeof doc.querySelector === "function"
        ? doc.querySelector("base[href]")
        : null;
    const href = base instanceof Element ? (base.getAttribute("href") || "").trim() : "";
    if (href.length > 0) {
      try {
        return new URL(href, pageUrl).href;
      } catch (_err) {}
    }
    return pageUrl;
  }

  export function rebaseCanonicalPreviewLinks(root, baseUrl) {
    forEachMatchingElement(root, "[href]", function (node) {
      rebaseUrlAttribute(node, "href", baseUrl);
    });
    forEachMatchingElement(root, "[src]", function (node) {
      rebaseUrlAttribute(node, "src", baseUrl);
    });
    forEachMatchingElement(root, "[data-bp-preview-header-href]", function (node) {
      rebaseUrlAttribute(node, "data-bp-preview-header-href", baseUrl);
    });
  }

  export const clonedPreviewBindingStateAttributes = Object.freeze([
    "data-bp-bound",
    "data-bp-dismiss-bound",
    "data-bp-popover-bound",
    "data-bp-panel-reposition-bound",
    "data-bp-preview-trigger-bound",
    "data-bp-preview-events-bound",
    "data-bp-preview-panel-lifetime-bound",
    "data-bp-template-preview-bound",
    "data-bp-inline-main-bound",
    "data-bp-inline-child-bound",
    "data-bp-inline-panel-reposition-bound",
    "data-bp-relation-chip-bound",
    "data-bp-relation-panel-lifetime-bound",
    "data-bp-relation-dismiss-bound",
    "data-bp-preview-bound",
    "data-bp-variant-bound",
    "data-bp-legend-bound",
    "data-bp-options-bound",
    "data-bp-group-hover-bound",
    "data-bp-graph-panel-dismiss-bound",
    "data-bp-graph-panel-reposition-bound"
  ]);

  export function resetClonedPreviewBindingState(root) {
    if (!(root instanceof Element)) return;
    const selector = clonedPreviewBindingStateAttributes.map(function (attr) {
      return "[" + attr + "]";
    }).join(",");
    const reset = function (node) {
      clonedPreviewBindingStateAttributes.forEach(function (attr) {
        node.removeAttribute(attr);
      });
    };
    reset(root);
    root.querySelectorAll(selector).forEach(reset);
  }

  export async function resolveCanonicalBlueprintPreview(previewKey, options) {
    const opts = options && typeof options === "object" ? options : {};
    const result = await resolveBlueprintPreview(previewKey, opts);
    if (!result.ok) {
      return canonicalPreviewResult(result);
    }
    const cache = canonicalPreviewHtmlCache(opts);
    const cached = cache.get(result.key);
    if (cached) {
      return canonicalPreviewResult(result, {
        canonicalHtml: cached.html,
        canonicalSourceHref: cached.href
      });
    }
    const loaded = await loadCanonicalPreviewNode(result.manifestEntry, result, opts);
    if (!loaded.ok) {
      const title =
        loaded.reason === "canonical-href-missing"
          ? "Canonical preview link missing."
          : loaded.reason === "canonical-preview-node-missing"
            ? "Canonical preview node missing."
            : "Canonical preview page unavailable.";
      return canonicalPreviewResult(result, {
        ok: false,
        reason: loaded.reason,
        canonicalSourceHref: loaded.canonicalSourceHref,
        diagnosticHtml: canonicalPreviewDiagnosticHtml(
          title,
          loaded.detail,
          result.key
        )
      });
    }
    const canonical = {
      html: loaded.canonicalHtml,
      href: loaded.canonicalSourceHref
    };
    cache.set(result.key, canonical);
    return canonicalPreviewResult(result, {
      canonicalHtml: canonical.html,
      canonicalSourceHref: canonical.href
    });
  }

  export async function renderCanonicalBlueprintPreviewInto(target, previewKey, options) {
    if (!(target instanceof Element)) {
      throw new Error("renderCanonicalBlueprintPreviewInto target must be a DOM Element");
    }
    const opts = options && typeof options === "object" ? options : {};
    const result = await resolveCanonicalBlueprintPreview(previewKey, opts);
    const html = result.ok
      ? result.canonicalHtml
      : (opts.diagnostics === false ? "" : result.diagnosticHtml);
    renderHtmlInto(target, html, opts);
    return result;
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

  export const previewRuntimeRender = {
    resolveBlueprintPreview,
    resolvePreviewHtml,
    renderHtmlInto,
    renderBlueprintPreviewInto,
    renderNodeDiagnosticHtml,
    normalizeRenderNodeRequest,
    renderNodePreviewResult,
    externalMarkupEntryKey,
    loadExternalMarkupNodeEntry,
    renderExternalMarkupSource,
    renderExternalMarkupSelectionInto,
    callExternalMarkupRenderer,
    externalMarkupRendererPayload,
    blueprintContentTargetForNode,
    loadCanonicalPreviewNode,
    renderExternalMarkupNodeInto,
    renderBlueprintNodeInto,
    canonicalPreviewDocuments,
    canonicalPreviewHtmlByKey,
    urlWithoutHash,
    canonicalPreviewDocumentCache,
    canonicalPreviewHtmlCache,
    canonicalPreviewBaseUrl,
    canonicalPreviewUrl,
    canonicalPreviewId,
    canonicalPreviewDiagnosticHtml,
    canonicalPreviewResult,
    parseCanonicalPreviewHtml,
    loadCanonicalPreviewDocument,
    rebaseUrlAttribute,
    forEachMatchingElement,
    canonicalPreviewDocumentBaseUrl,
    rebaseCanonicalPreviewLinks,
    clonedPreviewBindingStateAttributes,
    resetClonedPreviewBindingState,
    resolveCanonicalBlueprintPreview,
    renderCanonicalBlueprintPreviewInto
  };

export default previewRuntimeRender;
