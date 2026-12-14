import { createBlueprintDataApi } from "./preview-runtime-data.mjs";
import { resolvePreviewHtml } from "./preview-runtime-render.mjs";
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
