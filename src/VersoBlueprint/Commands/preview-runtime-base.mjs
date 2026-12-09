  // Runtime-local diagnostics and page-local template capture.

  export function previewDebugEnabled() {
    try {
      return window.localStorage.getItem("bp-debug-preview") === "1";
    } catch (_err) {
      return false;
    }
  }

  export function previewDebugLabel(node) {
    if (!(node instanceof Element)) return String(node);
    const parts = [node.tagName.toLowerCase()];
    const cls = (node.getAttribute("class") || "").trim();
    const pid = (node.getAttribute("data-bp-preview-id") || "").trim();
    const pkey = (node.getAttribute("data-bp-preview-key") || "").trim();
    const title = (node.getAttribute("data-bp-preview-title") || "").trim();
    if (cls) parts.push("." + cls.replaceAll(" ", "."));
    if (pid) parts.push("pid=" + pid);
    if (pkey) parts.push("pkey=" + pkey);
    if (title) parts.push("title=" + title);
    return parts.join(" ");
  }

  export function previewDebug(eventName, payload) {
    if (!previewDebugEnabled()) return;
    try {
      console.log("[bp-preview]", eventName, payload || {});
    } catch (_err) {}
  }

  export function collectPreviewTemplates(root, selector, keyAttr) {
    const map = new Map();
    if (!(root instanceof Element || root instanceof Document)) return map;
    if (typeof selector !== "string" || selector.length === 0) return map;
    const keyName =
      typeof keyAttr === "string" && keyAttr.length > 0
        ? keyAttr
        : "data-bp-preview-label";
    root.querySelectorAll(selector).forEach(function (tpl) {
      if (!(tpl instanceof Element)) return;
      const label = tpl.getAttribute(keyName) || "";
      let html = "";
      if (tpl instanceof HTMLTemplateElement) {
        const content = tpl.content.cloneNode(true);
        if (content instanceof DocumentFragment) {
          const wrapper = document.createElement("div");
          wrapper.appendChild(content);
          html = (wrapper.innerHTML || "").trim();
        }
      }
      if (!html) {
        html = (tpl.innerHTML || "").trim();
      }
      if (label && html) {
        map.set(label, html);
      }
    });
    return map;
  }

  export function escapeHtmlText(text) {
    return String(text || "")
      .replaceAll("&", "&amp;")
      .replaceAll("<", "&lt;")
      .replaceAll(">", "&gt;");
  }

  export function escapeHtml(text) {
    return String(text || "")
      .replaceAll("&", "&amp;")
      .replaceAll("<", "&lt;")
      .replaceAll(">", "&gt;")
      .replaceAll('"', "&quot;")
      .replaceAll("'", "&#39;");
  }

  function escapeExternalDeclAttr(text) {
    return String(text || "")
      .replaceAll("&", "&amp;")
      .replaceAll('"', "&quot;");
  }

  function isPlainObject(value) {
    return !!value && typeof value === "object" && !Array.isArray(value);
  }

  function isValidExternalDeclHeaderBadge(badge) {
    return (
      isPlainObject(badge) &&
      typeof badge.className === "string" &&
      typeof badge.markSuffix === "string" &&
      typeof badge.symbol === "string" &&
      typeof badge.title === "string"
    );
  }

  function isValidExternalDeclHeaderSource(source) {
    return (
      isPlainObject(source) &&
      typeof source.origin === "string" &&
      typeof source.text === "string" &&
      (source.href === undefined || source.href === null || typeof source.href === "string")
    );
  }

  function isValidExternalDeclDocstringView(doc) {
    return (
      isPlainObject(doc) &&
      (doc.format === "markdown" || doc.format === "verso") &&
      typeof doc.html === "string"
    );
  }

  function isValidExternalDeclSectionView(sec) {
    return (
      isPlainObject(sec) &&
      typeof sec.id === "string" &&
      typeof sec.label === "string" &&
      typeof sec.bodyHtml === "string"
    );
  }

  function isValidCanonicalExternalDeclView(view) {
    return (
      isPlainObject(view) &&
      typeof view.decl === "string" &&
      typeof view.kindClass === "string" &&
      typeof view.kindMarker === "string" &&
      typeof view.signatureWideHtml === "string" &&
      typeof view.signatureNarrowHtml === "string" &&
      (view.docstring === undefined ||
        view.docstring === null ||
        isValidExternalDeclDocstringView(view.docstring)) &&
      (view.sections === undefined ||
        (Array.isArray(view.sections) && view.sections.every(isValidExternalDeclSectionView)))
    );
  }

  function isValidExternalDeclOccurrenceView(occ) {
    return (
      isPlainObject(occ) &&
      typeof occ.written === "string" &&
      (occ.kind === "ok" || occ.kind === "missing" || occ.kind === "renderError") &&
      isValidExternalDeclHeaderBadge(occ.badge) &&
      (occ.panelText === undefined || typeof occ.panelText === "string") &&
      (occ.renderError === undefined || occ.renderError === null || typeof occ.renderError === "string") &&
      (occ.origin === undefined || occ.origin === null || isValidExternalDeclHeaderSource(occ.origin)) &&
      (occ.openSourceHref === undefined ||
        occ.openSourceHref === null ||
        typeof occ.openSourceHref === "string") &&
      (occ.adoptedDocstring === undefined || typeof occ.adoptedDocstring === "boolean")
    );
  }

  function renderExternalDeclHeaderBadgeHtml(badge) {
    if (!isPlainObject(badge)) return "";
    return (
      "<span class=\"bp_external_status_badge bp_external_decl_header_status " +
      escapeExternalDeclAttr(badge.className) +
      " bp_code_link_status_" + escapeExternalDeclAttr(badge.markSuffix) +
      "\" title=\"" + escapeExternalDeclAttr(badge.title) +
      "\"><span class=\"bp_code_status_symbol\">" +
      escapeHtmlText(badge.symbol) +
      "</span></span>"
    );
  }

  function renderExternalDeclHeaderOriginHtml(source) {
    if (!isPlainObject(source)) return "";
    const origin = typeof source.origin === "string" ? source.origin : "source";
    const text = typeof source.text === "string" ? source.text : "";
    if (typeof source.href === "string") {
      return (
        "<a class=\"bp_code_origin\" href=\"" + escapeExternalDeclAttr(source.href) +
        "\" title=\"" + escapeExternalDeclAttr(text) + "\">" + escapeHtmlText(origin) + "</a>"
      );
    }
    return (
      "<span class=\"bp_code_origin\" title=\"" + escapeExternalDeclAttr(text) + "\">" +
      escapeHtmlText(origin) + "</span>"
    );
  }

  function renderExternalDeclSectionHtml(sec) {
    if (!isPlainObject(sec)) return "";
    const id = typeof sec.id === "string" ? sec.id : "";
    const label = typeof sec.label === "string" ? sec.label : "";
    const bodyHtml = typeof sec.bodyHtml === "string" ? sec.bodyHtml : "";
    return (
      "<div class=\"bp_external_decl_section\" role=\"group\" aria-labelledby=\"" +
      escapeExternalDeclAttr(id) +
      "\"><p class=\"bp_external_decl_section_label\" id=\"" +
      escapeExternalDeclAttr(id) + "\">" + escapeHtmlText(label) + "</p>" +
      bodyHtml + "</div>"
    );
  }

  export function renderExternalDeclCardHtml(view, badge, origin, omitDocstring) {
    if (!isPlainObject(view)) return "";
    const badgeHtml = badge ? renderExternalDeclHeaderBadgeHtml(badge) : "";
    const originHtml = origin ? renderExternalDeclHeaderOriginHtml(origin) : "";
    const docHtml =
      omitDocstring
        ? ""
        : (isPlainObject(view.docstring) && typeof view.docstring.html === "string"
            ? view.docstring.html
            : "");
    const sections = Array.isArray(view.sections) ? view.sections : [];
    const sectionsHtml = sections.map(renderExternalDeclSectionHtml).join("");
    const signatureWide = typeof view.signatureWideHtml === "string" ? view.signatureWideHtml : "";
    const signatureNarrow = typeof view.signatureNarrowHtml === "string" ? view.signatureNarrowHtml : "";
    return (
      "<div class=\"declaration decl " + escapeExternalDeclAttr(view.kindClass) +
      "\" data-decl=\"" + escapeExternalDeclAttr(view.decl) +
      "\" data-kind=\"" + escapeExternalDeclAttr(view.kindMarker) +
      "\"><div class=\"bp_external_decl_line\">" +
      "<div class=\"bp_external_decl_signature_wrap\">" +
      "<div class=\"wide-only\">" + signatureWide + "</div>" +
      "<div class=\"narrow-only\">" + signatureNarrow + "</div>" +
      "</div><span class=\"bp_external_decl_end\">" +
      badgeHtml + originHtml +
      "</span></div><div class=\"bp_external_decl_body\">" +
      docHtml + sectionsHtml + "</div></div>"
    );
  }

  function renderFailedExternalDeclRowHtml(occ, message) {
    const written = typeof occ.written === "string" ? occ.written : "";
    const openSourceHtml =
      typeof occ.openSourceHref === "string"
        ? "<span class=\"bp_external_decl_rendered_source\"><a class=\"bp_code_link\" href=\"" +
          escapeExternalDeclAttr(occ.openSourceHref) + "\">open source</a></span>"
        : "";
    return (
      "<li class=\"bp_external_decl_item\">" +
      "<div class=\"bp_external_decl_head\"><code>" + escapeHtmlText(written) + "</code>" +
      "<span class=\"bp_external_decl_error\">render failed</span></div>" +
      "<pre class=\"bp_external_decl_stmt bp_external_decl_render_error\">Render failed: " +
      escapeHtmlText(message) + "</pre>" +
      "<div class=\"bp_external_decl_meta bp_external_decl_rendered_meta\">" +
      "<span class=\"bp_external_status_badge bp_external_decl_footer_status bp_external_decl_error\">render failed</span>" +
      openSourceHtml + "</div></li>"
    );
  }

  export function renderExternalDeclRowHtml(occ, view) {
    if (!isPlainObject(occ)) return "";
    const written = typeof occ.written === "string" ? occ.written : "";
    if (occ.kind === "missing") {
      const badgeClass =
        isPlainObject(occ.badge) && typeof occ.badge.className === "string"
          ? occ.badge.className
          : "bp_external_decl_missing";
      const panelText =
        typeof occ.panelText === "string" && occ.panelText
          ? occ.panelText
          : "missing declaration";
      return (
        "<li class=\"bp_external_decl_item\">" +
        "<div class=\"bp_external_decl_head\"><code>" + escapeHtmlText(written) + "</code>" +
        "<span class=\"" + escapeExternalDeclAttr(badgeClass) + "\">" + escapeHtmlText(panelText) + "</span></div>" +
        "<pre class=\"bp_external_decl_stmt bp_code_hover_none\">" +
        "declaration not found (not present in Lean environment at registration)</pre></li>"
      );
    }
    if (occ.kind === "renderError") {
      const msg =
        typeof occ.renderError === "string"
          ? occ.renderError
          : "render failed";
      return renderFailedExternalDeclRowHtml(occ, msg);
    }
    if (!isPlainObject(view)) {
      const msg =
        typeof occ.renderError === "string"
          ? occ.renderError
          : ("module unavailable for " + written);
      return renderFailedExternalDeclRowHtml(occ, msg);
    }
    const adopted = occ.adoptedDocstring === true;
    const cardHtml = renderExternalDeclCardHtml(view, occ.badge || null, occ.origin || null, adopted);
    if (adopted) {
      return (
        "<li class=\"bp_external_decl_item bp_external_decl_item_rendered bp_external_decl_docstring_adopted\">" +
        "<div class=\"bp_external_decl_rendered\">" + cardHtml + "</div>" +
        "<p class=\"bp_external_decl_adopted_note\">Its docstring is the statement above.</p></li>"
      );
    }
    return (
      "<li class=\"bp_external_decl_item bp_external_decl_item_rendered\">" +
      "<div class=\"bp_external_decl_rendered\">" + cardHtml + "</div></li>"
    );
  }

  export function renderExternalDeclListHtml(rows) {
    if (!Array.isArray(rows) || rows.length === 0) return "";
    return "<ul class=\"bp_code_hover_list bp_external_decl_list\">" + rows.join("") + "</ul>";
  }

  export function hasHtmlCacheEntryBody(entry) {
    if (typeof entry === "string") {
      return entry.trim().length > 0;
    }
    if (!isPlainObject(entry)) {
      return false;
    }
    const hasHtmlField = entry.html !== undefined && entry.html !== null;
    const hasOccField = entry.defaultOccurrence !== undefined && entry.defaultOccurrence !== null;
    const hasViewField = entry.externalDeclView !== undefined && entry.externalDeclView !== null;
    if (hasHtmlField) {
      if (hasOccField || hasViewField) {
        return false;
      }
      return typeof entry.html === "string" && entry.html.trim().length > 0;
    }
    if (!hasOccField || !isValidExternalDeclOccurrenceView(entry.defaultOccurrence)) {
      return false;
    }
    if (hasViewField && !isValidCanonicalExternalDeclView(entry.externalDeclView)) {
      return false;
    }
    if (entry.defaultOccurrence.kind === "ok") {
      return hasViewField;
    }
    return true;
  }

  export function readHtml(entry) {
    if (typeof entry === "string") {
      return entry;
    }
    if (isPlainObject(entry)) {
      if (isPlainObject(entry.defaultOccurrence)) {
        return renderExternalDeclListHtml([
          renderExternalDeclRowHtml(entry.defaultOccurrence, entry.externalDeclView || null)
        ]);
      }
      if (typeof entry.html === "string") {
        return entry.html;
      }
    }
    return "";
  }

  export function normalizePreviewMode(rawMode, fallback) {
    const defaultMode = fallback === "hover" || fallback === "pinned" ? fallback : "hover";
    const mode = String(rawMode || "").trim().toLowerCase();
    if (mode === "hover") return "hover";
    if (mode === "pinned") return "pinned";
    return defaultMode;
  }

  export function normalizePreviewPlacement(rawPlacement, fallback) {
    const defaultPlacement =
      fallback === "anchored" || fallback === "docked" ? fallback : "anchored";
    const placement = String(rawPlacement || "").trim().toLowerCase();
    if (placement === "anchored") return "anchored";
    if (placement === "docked") return "docked";
    return defaultPlacement;
  }

  export function readPanelBehavior(panel, defaults) {
    const defaultMode = normalizePreviewMode(defaults && defaults.mode, "hover");
    const defaultPlacement = normalizePreviewPlacement(defaults && defaults.placement, "anchored");
    if (!(panel instanceof Element)) {
      return {
        mode: defaultMode,
        placement: defaultPlacement,
        isPinned: defaultMode === "pinned",
        isHover: defaultMode === "hover",
        isAnchored: defaultPlacement === "anchored",
        isDocked: defaultPlacement === "docked"
      };
    }
    const rawMode = (panel.getAttribute("data-bp-preview-mode") || "").trim();
    const rawPlacement = (panel.getAttribute("data-bp-preview-placement") || "").trim();
    const mode = normalizePreviewMode(rawMode, defaultMode);
    const placement = normalizePreviewPlacement(rawPlacement, defaultPlacement);
    return {
      mode: mode,
      placement: placement,
      isPinned: mode === "pinned",
      isHover: mode === "hover",
      isAnchored: placement === "anchored",
      isDocked: placement === "docked"
    };
  }

  export function normalizePanelBehavior(panel, defaults, nextBehavior) {
    const fallback = readPanelBehavior(panel, defaults);
    if (!nextBehavior || typeof nextBehavior !== "object") return fallback;
    const mode = normalizePreviewMode(nextBehavior.mode, fallback.mode);
    const placement = normalizePreviewPlacement(nextBehavior.placement, fallback.placement);
    return {
      mode: mode,
      placement: placement,
      isPinned: mode === "pinned",
      isHover: mode === "hover",
      isAnchored: placement === "anchored",
      isDocked: placement === "docked"
    };
  }

  export function readStringOption(options, name, fallback) {
    return options && typeof options[name] === "string" && options[name].length > 0
      ? options[name]
      : fallback;
  }

  export function readObjectOption(options, name, fallback) {
    return options && options[name] && typeof options[name] === "object"
      ? options[name]
      : fallback;
  }

  export function readNumberOption(options, name, fallback) {
    return options && Number.isFinite(options[name])
      ? options[name]
      : fallback;
  }

  export function readFunctionOption(options, name, fallback) {
    return options && typeof options[name] === "function"
      ? options[name]
      : fallback;
  }

  export function readElementOption(options, name, fallback) {
    return options && options[name] instanceof Element
      ? options[name]
      : fallback;
  }

  export function readRootOption(options, name, fallback) {
    return options && (options[name] instanceof Element || options[name] instanceof Document)
      ? options[name]
      : fallback;
  }

  export const previewRuntimeBase = {
    previewDebugEnabled,
    previewDebugLabel,
    previewDebug,
    collectPreviewTemplates,
    readHtml,
    hasHtmlCacheEntryBody,
    renderExternalDeclCardHtml,
    renderExternalDeclRowHtml,
    renderExternalDeclListHtml,
    escapeHtmlText,
    escapeHtml,
    normalizePreviewMode,
    normalizePreviewPlacement,
    readPanelBehavior,
    normalizePanelBehavior,
    readStringOption,
    readObjectOption,
    readNumberOption,
    readFunctionOption,
    readElementOption,
    readRootOption
  };

function blueprintDataApi(options) {
  const opts = options && typeof options === "object" ? options : {};
  return opts.dataApi && typeof opts.dataApi === "object" ? opts.dataApi : null;
}

export function requireBlueprintDataApi(options) {
  const dataApi = blueprintDataApi(options);
  if (!dataApi) {
    throw new Error("Blueprint data API missing; call through createPreview() or createBlueprintDataApi()");
  }
  return dataApi;
}

export function loadManifestEntry(previewKey, options) {
  const dataApi = requireBlueprintDataApi(options);
  return dataApi.loadManifestEntry(previewKey, options);
}
