import { createBlueprintDataApi } from "./preview-runtime-data.mjs";
import { createPreviewHydration } from "./preview-runtime-hydration.mjs";
import {
  pageUiSignal,
  bindAnchoredPopoverViaVir,
  bindTemplatePreviewDescriptorsViaVir,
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
  const { hydrate, registerPreviewHydrator } = createPreviewHydration(dataApi, bindTemplatePreviewDescriptorsViaVir);
  const onPage = fn => (...args) => {
    pageUiSignal(preview);
    return fn(...args);
  };
  const preview = Object.freeze({
    dataApi,
    pageSignal: () => pageUiSignal(preview),
    mountPageUi: () => ensurePageUiMounted(preview),
    hydrate: onPage(hydrate),
    registerPreviewHydrator: onPage(registerPreviewHydrator),
    createPreviewSurface: onPage(createPreviewSurfaceViaVir),
    createPreviewPanel: onPage(createPreviewPanelViaVir),
    bindAnchoredPopover: onPage(bindAnchoredPopoverViaVir),
    placeAnchoredPanel: onPage(placeAnchoredPanelViaVir),
    hidePreviewSurfaces: onPage(hidePreviewSurfacesViaVir)
  });
  return preview;
}
