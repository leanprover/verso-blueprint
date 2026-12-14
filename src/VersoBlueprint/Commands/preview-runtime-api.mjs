import { createBlueprintDataApi } from "./preview-runtime-data.mjs";
import { resolvePreviewHtml } from "./preview-runtime-render.mjs";
import { hydrateRenderedPreview, registerPreviewHydrator } from "./preview-runtime-hydration.mjs";
import {
  assertPageOwner,
  bindAnchoredPopoverViaVir,
  createPreviewPanelViaVir,
  createPreviewSurfaceViaVir,
  hidePreviewSurfacesViaVir,
  placeAnchoredPanelViaVir,
  ensurePageUiMounted
} from "./page-ui-vir.mjs";

// Constructing a site only prepares its stores. Document operations belong to
// the site selected by startPageUi (or the first explicit mount).
export function createPagePreview(options = {}) {
  const dataApi = createBlueprintDataApi(options);
  const onPage = fn => (...args) => {
    assertPageOwner(preview);
    return fn(...args);
  };
  const preview = Object.freeze({
    dataApi,
    resolvePreviewHtml: key => resolvePreviewHtml(key, dataApi),
    mountPageUi: () => ensurePageUiMounted(preview),
    hydrate: onPage((root, opts) => hydrateRenderedPreview(root, { ...opts, dataApi })),
    registerPreviewHydrator: onPage(registerPreviewHydrator),
    createPreviewSurface: onPage(createPreviewSurfaceViaVir),
    createPreviewPanel: onPage(createPreviewPanelViaVir),
    bindAnchoredPopover: onPage(bindAnchoredPopoverViaVir),
    placeAnchoredPanel: onPage(placeAnchoredPanelViaVir),
    hidePreviewSurfaces: onPage(hidePreviewSurfacesViaVir)
  });
  return preview;
}
