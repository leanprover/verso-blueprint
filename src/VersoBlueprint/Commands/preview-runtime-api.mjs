import { createBlueprintDataApi } from "./preview-runtime-data.mjs";
import { renderBlueprintNodeInto, renderBlueprintPreviewInto, renderCanonicalBlueprintPreviewInto, resolveBlueprintPreview, resolveCanonicalBlueprintPreview, resolvePreviewHtml } from "./preview-runtime-render.mjs";
import { hydrateRenderedPreview, registerPreviewHydrator } from "./preview-runtime-hydration.mjs";
import {
  bindAnchoredPopoverViaVir,
  bindTemplatePreviewDescriptorsViaVir,
  createPreviewPanelViaVir,
  createPreviewSurfaceViaVir,
  hidePreviewSurfacesViaVir,
  placeAnchoredPanelViaVir,
  ensurePageUiMounted
} from "./page-ui-vir.mjs";

// API assembly and readiness synchronization.

function defaultTemplatePreviewRoot(options) {
  const opts = options && typeof options === "object" ? options : {};
  if (opts.root && typeof opts.root.querySelectorAll === "function") {
    return opts.root;
  }
  return typeof document !== "undefined" ? document : null;
}

function templatePreviewDescriptorBinder(options) {
  const opts = options && typeof options === "object" ? options : {};
  return typeof opts.templateBinder === "function"
    ? opts.templateBinder
    : bindTemplatePreviewDescriptorsViaVir;
}

function bindInitialTemplatePreviewDescriptors(options) {
  const opts = options && typeof options === "object" ? options : {};
  if (opts.bindTemplatePreviews === false) return;
  const root = defaultTemplatePreviewRoot(opts);
  if (!root || typeof root.querySelectorAll !== "function") return;
  const bindTemplatePreviews = templatePreviewDescriptorBinder(opts);
  if (
    typeof document !== "undefined" &&
    root === document &&
    document.readyState === "loading"
  ) {
    document.addEventListener("DOMContentLoaded", function () {
      bindTemplatePreviews(root, opts);
    }, { once: true });
    return;
  }
  bindTemplatePreviews(root, opts);
}

// A page and an embed each own their configured stores. Only the embedding
// client needs canonical document caches and the public rendering operations.
export function createPagePreview(options = {}) {
  const dataApi = createBlueprintDataApi(options);
  const context = { ...options, dataApi };
  const bundledFeatureRenderHelpers = {
    createPreviewSurface: createPreviewSurfaceViaVir,
    registerPreviewHydrator: registerPreviewHydrator,
    createPreviewPanel: createPreviewPanelViaVir,
    resolvePreviewHtml: (key, opts) => resolvePreviewHtml(key, { ...context, ...opts }),
    bindAnchoredPopover: bindAnchoredPopoverViaVir,
    placeAnchoredPanel: placeAnchoredPanelViaVir,
    hidePreviewSurfaces: hidePreviewSurfacesViaVir,
    mountPageUi: () => ensurePageUiMounted(context)
  };
  bindInitialTemplatePreviewDescriptors(context);
  return {
    context,
    features: bundledFeatureRenderHelpers,
    hydrate: (root, opts = {}) => hydrateRenderedPreview(root, { ...context, ...opts })
  };
}

export function createPreviewRuntimeApi(options) {
  const { context, features, hydrate } = createPagePreview(options);
  const { dataApi } = context;
  const defaults = {
    canonicalPreviewDocuments: new Map(),
    canonicalPreviewHtmlByKey: new Map(),
    ...context
  };
  const publicCustomClientApi = {
    dataUrl: dataApi.dataUrl,
    manifestUrl: dataApi.manifestUrl,
    htmlCacheUrl: dataApi.htmlCacheUrl,
    loadManifest: dataApi.loadManifest,
    readManifestStatus: dataApi.readManifestStatus,
    loadManifestEntry: dataApi.loadManifestEntry,
    loadManifestNode: dataApi.loadManifestNode,
    loadGroups: dataApi.loadGroups,
    loadGroup: dataApi.loadGroup,
    loadSourceDocuments: dataApi.loadSourceDocuments,
    loadSourceDocument: dataApi.loadSourceDocument,
    loadHtmlCache: dataApi.loadHtmlCache,
    readHtmlCacheStatus: dataApi.readHtmlCacheStatus,
    loadHtmlCacheEntry: dataApi.loadHtmlCacheEntry,
    previewApiModuleUrl: dataApi.previewApiModuleUrl,
    graphApiModuleUrl: dataApi.graphApiModuleUrl,
    previewKey: dataApi.previewKey,
    statementPreviewKey: dataApi.statementPreviewKey,
    resolveLabel: dataApi.resolveLabel,
    resolveDeclaration: dataApi.resolveDeclaration,
    resolvePreview: (key, opts) => resolveBlueprintPreview(key, { ...defaults, ...opts }),
    renderPreviewInto: (target, key, opts) => renderBlueprintPreviewInto(target, key, { ...defaults, ...opts }),
    resolveCanonicalPreview: (key, opts) => resolveCanonicalBlueprintPreview(key, { ...defaults, ...opts }),
    renderCanonicalPreviewInto: (target, key, opts) => renderCanonicalBlueprintPreviewInto(target, key, { ...defaults, ...opts }),
    renderNode: (target, request, opts) => renderBlueprintNodeInto(target, request, { ...defaults, ...opts }),
    resolveSourceMetadata: (source, opts) => dataApi.resolveSourceMetadata(source, { ...defaults, ...opts }),
    hydrate: hydrate
  };
  return { ...publicCustomClientApi, ...features };
}
