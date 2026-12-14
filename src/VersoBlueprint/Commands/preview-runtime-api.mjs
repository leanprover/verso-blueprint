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

export function createPagePreview(options = {}) {
  const dataApi = createBlueprintDataApi(options);
  const context = Object.freeze({ ...options, dataApi });
  if (typeof document !== "undefined") {
    const bind = () => bindTemplatePreviewDescriptorsViaVir(document);
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", bind, { once: true });
    else bind();
  }
  return Object.freeze({
    dataApi,
    hydrate: (root, opts) => hydrateRenderedPreview(root, { ...context, ...opts, dataApi }),
    createPreviewSurface: createPreviewSurfaceViaVir,
    registerPreviewHydrator: registerPreviewHydrator,
    createPreviewPanel: createPreviewPanelViaVir,
    resolvePreviewHtml: key => resolvePreviewHtml(key, context),
    bindAnchoredPopover: bindAnchoredPopoverViaVir,
    placeAnchoredPanel: placeAnchoredPanelViaVir,
    hidePreviewSurfaces: hidePreviewSurfacesViaVir,
    mountPageUi: () => ensurePageUiMounted(context)
  });
}
