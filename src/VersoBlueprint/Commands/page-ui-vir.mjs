import { ensureBlueprintReactHost, getBlueprintProgram, registerBeforeProgramDispose } from "./blueprint-vir-client.mjs";
import { failureMessage, previewDebug } from "./preview-runtime-base.mjs";
import { hydrateRenderedPreview, pageTexPrelude, projectTexPrelude, setTemplatePreviewDescriptorBinder } from "./preview-runtime-hydration.mjs";

// Lazy bootstrap for the Lean VIR Page UI engine (`VersoBlueprintVir.PageUi`).
// Zero `/vir/` network requests are fired on initial static page load or `#fragment`
// navigation; the Lean `DomM` controller mounts only on first popup/relation/template
// interaction (or explicit ready call), and delegates `pagehide` teardown to
// `blueprint-vir-client.mjs` so controllers always dispose before `program.dispose()`.

let pageOwner = null;
let mountPromise = null;
let mountGeneration = 0;
let mountedController = null;
let mountedProgram = null;
let mountedCreateMathComponent = null;
let bootstrapBound = false;
let cleanupBootstrap = null;
let hashListenerBound = false;
let unregisterBeforeDispose = null;
let cachedMathPrelude = null;
let cachedMathComponent = null;

function openHashDetails() {
  if (typeof document === "undefined" || typeof window === "undefined") return;
  const raw = window.location?.hash || "";
  const stripped = raw.startsWith("#") ? raw.slice(1) : raw;
  if (!stripped) return;
  let id = stripped;
  try { id = decodeURIComponent(stripped); } catch (_err) {}
  const target = document.getElementById(id);
  if (!(target instanceof Element)) return;
  for (let cur = target.closest("details"); cur; cur = cur.parentElement?.closest("details") ?? null) {
    cur.open = true;
  }
}

function bindPageLifecycle() {
  if (!unregisterBeforeDispose) {
    unregisterBeforeDispose = registerBeforeProgramDispose(disposePageUi);
  }
  if (!hashListenerBound && typeof window !== "undefined") {
    window.addEventListener("hashchange", openHashDetails);
    hashListenerBound = true;
  }
}

function resolveMathComponentForPrelude(preview, explicitPrelude) {
  if (typeof mountedCreateMathComponent !== "function") return null;
  if (typeof katex !== "object" || katex === null || typeof katex.renderToString !== "function") {
    return null;
  }
  const prelude = projectTexPrelude(preview.dataApi, explicitPrelude) ?? pageTexPrelude() ?? "";
  if (cachedMathComponent && cachedMathPrelude === prelude) {
    return cachedMathComponent;
  }
  cachedMathPrelude = prelude;
  cachedMathComponent = mountedCreateMathComponent(katex, { prelude });
  return cachedMathComponent;
}

function buildHostBridge(preview, expectedGen) {
  const { dataApi } = preview;

  function reportChunkFailure(path, error) {
    previewDebug("chunk.loadFailed", { url: dataApi.dataUrl(path), error: failureMessage(error) });
  }

  async function ensureReactHostReady() {
    if (expectedGen !== mountGeneration) {
      throw new Error("Blueprint PageUi generation superseded");
    }
    const host = await ensureBlueprintReactHost();
    if (expectedGen !== mountGeneration) {
      throw new Error("Blueprint PageUi generation superseded");
    }
    mountedCreateMathComponent = host && host.createMathComponent ? host.createMathComponent : null;
  }

  return {
    ensureReactHost: ensureReactHostReady,
    loadManifestEntry: dataApi.loadManifestEntry,
    manifestEntry: dataApi.manifestEntry,
    resolveLabel: dataApi.resolveLabel,
    readManifestStatus: dataApi.readManifestStatus,
    readHtmlCacheStatus: dataApi.readHtmlCacheStatus,
    loadFragment: dataApi.loadHtmlCacheEntry,
    reportChunkFailure,
    async fetchChunk(path, signal) {
      const url = dataApi.dataUrl(path);
      try {
        return await dataApi.fetchJson(url, signal);
      } catch (error) {
        if (!signal.aborted) reportChunkFailure(path, error);
        throw error;
      }
    },
    resolveMathComponent(explicitPrelude) {
      return resolveMathComponentForPrelude(preview, explicitPrelude);
    },
    hydrate(root, opts) {
      hydrateRenderedPreview(root, { ...opts, dataApi });
    }
  };
}

export function currentPageUi() {
  return mountedController && mountedProgram
    ? { controller: mountedController, program: mountedProgram }
    : null;
}

export function assertPageOwner(preview) {
  if (!preview?.dataApi || pageOwner !== preview) {
    throw new Error("Blueprint document belongs to another preview context or has been disposed");
  }
}

function claimPage(preview) {
  if (!preview?.dataApi) throw new Error("Missing Blueprint page context");
  if (pageOwner) assertPageOwner(preview);
  else pageOwner = preview;
}

export async function ensurePageUiMounted(preview) {
  claimPage(preview);
  if (mountedController) return mountedController;
  if (!mountPromise) {
    const gen = mountGeneration;
    bindPageLifecycle();
    mountPromise = (async () => {
      const ready = await getBlueprintProgram();
      if (gen !== mountGeneration) return null;
      mountedController = ready.program.call(
        "VersoBlueprint.PageUi.mountPage",
        buildHostBridge(preview, gen)
      );
      mountedProgram = ready.program;
      cleanupBootstrap?.();
      cleanupBootstrap = null;
      return mountedController;
    })().catch(error => {
      if (gen === mountGeneration) mountPromise = null;
      throw error;
    });
  }
  return mountPromise;
}

// The controller scans the document on mount. Only later insertions need
// an explicit refresh. Lean owns descriptor validation and binding lifetime.
export function bindTemplatePreviewDescriptorsViaVir(root) {
  mountedController?.refreshTemplates(root instanceof Element ? root : null);
}

setTemplatePreviewDescriptorBinder(bindTemplatePreviewDescriptorsViaVir);

function installLazyBootstrap(preview) {
  if (typeof document === "undefined" || !(document.body instanceof Element)) return;
  document.body.setAttribute("data-bp-inline-preview-bound", "1");
  openHashDetails();
  if (bootstrapBound || mountedController) return;
  bootstrapBound = true;

  const cleanup = () => {
    document.removeEventListener("mouseover", onPointerOrFocus);
    document.removeEventListener("focusin", onPointerOrFocus);
    document.removeEventListener("click", onClick);
  };
  cleanupBootstrap = cleanup;

  const wakeAnd = (fn) => {
    preview.mountPageUi().then(ctrl => {
      if (ctrl) fn(ctrl);
    }).catch((error) => {
      previewDebug("pageUi.bootstrapFailed", {
        error: failureMessage(error)
      });
    });
  };

  const onPointerOrFocus = (ev) => {
    if (mountedController) return;
    const target = ev.target;
    if (!(target instanceof Element)) return;
    const inlineTrigger = target.closest(".bp_inline_preview_ref[data-bp-preview-id]");
    if (inlineTrigger) {
      // Overlap manifest download with lazy VIR program boot on cold hover.
      preview.dataApi.loadManifest().catch(() => {});
      wakeAnd(() => {
        if (inlineTrigger.isConnected && (inlineTrigger.matches(":hover") || inlineTrigger.matches(":focus"))) {
          inlineTrigger.dispatchEvent(
            ev.type === "focusin"
              ? new FocusEvent("focusin", { bubbles: true })
              : new MouseEvent("mouseover", { bubbles: true })
          );
        }
      });
      return;
    }
    const hoverChip = target.closest('.bp_relation_wrap[data-bp-preview-mode="hover"] > button.bp_relation_chip');
    if (hoverChip) {
      wakeAnd(() => {
        if (hoverChip.isConnected && hoverChip.matches(":hover")) {
          hoverChip.dispatchEvent(new MouseEvent("mouseover", { bubbles: true }));
        }
      });
      return;
    }
    const tplRoot = target.closest("[data-bp-template-preview-root]");
    if (tplRoot) {
      wakeAnd(() => {
        if (
          target.isConnected &&
          (target.matches(":hover") || target.matches(":focus") || target.matches(":focus-within"))
        ) {
          target.dispatchEvent(
            ev.type === "focusin"
              ? new FocusEvent("focusin", { bubbles: true })
              : new MouseEvent("mouseover", { bubbles: true })
          );
        }
      });
    }
  };

  const onClick = (ev) => {
    if (mountedController) return;
    const target = ev.target;
    if (!(target instanceof Element)) return;
    const chip = target.closest(".bp_relation_wrap > button.bp_relation_chip");
    if (!chip) return;
    ev.preventDefault();
    const detail = ev.detail;
    wakeAnd(() => {
      if (chip.isConnected) {
        chip.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, detail }));
      }
    });
  };

  document.addEventListener("mouseover", onPointerOrFocus);
  document.addEventListener("focusin", onPointerOrFocus);
  document.addEventListener("click", onClick);
}

export function startPageUi(preview) {
  if (typeof document === "undefined") return;
  claimPage(preview);
  bindPageLifecycle();
  if (document.readyState === "loading") {
    const generation = mountGeneration;
    document.addEventListener("DOMContentLoaded", () => {
      if (generation === mountGeneration) installLazyBootstrap(preview);
    }, { once: true });
  } else {
    installLazyBootstrap(preview);
  }
}

export function disposePageUi() {
  mountGeneration += 1;
  pageOwner = null;
  mountPromise = null;
  if (unregisterBeforeDispose) {
    const unregister = unregisterBeforeDispose;
    unregisterBeforeDispose = null;
    unregister();
  }
  if (cleanupBootstrap) {
    cleanupBootstrap();
    cleanupBootstrap = null;
  }
  if (hashListenerBound && typeof window !== "undefined") {
    window.removeEventListener("hashchange", openHashDetails);
    hashListenerBound = false;
  }
  bootstrapBound = false;
  // The controller owns pending requests, typed caches and React roots.
  if (mountedController) {
    const ctrl = mountedController;
    mountedController = null;
    mountedProgram = null;
    try { ctrl.dispose(); } catch (_err) {}
  }
  cachedMathPrelude = null;
  cachedMathComponent = null;
  mountedCreateMathComponent = null;
}

function requireMountedPageUi(name) {
  if (!mountedController || !mountedProgram) {
    throw new Error(`${name} requires VersoBlueprint PageUi to be mounted (await preview.mountPageUi())`);
  }
  return { controller: mountedController, program: mountedProgram };
}

export function createPreviewPanelViaVir(options) {
  const opts = options && typeof options === "object" ? options : {};
  const { program } = requireMountedPageUi("createPreviewPanel");
  return program.call(
    "VersoBlueprint.PageUi.createPreviewPanel",
    typeof opts.id === "string" ? opts.id : "",
    typeof opts.roleClass === "string" ? opts.roleClass : "",
    typeof opts.eyebrow === "string" ? opts.eyebrow : "",
    typeof opts.closeLabel === "string" && opts.closeLabel ? opts.closeLabel : "Close preview",
    typeof opts.mode === "string" && opts.mode ? opts.mode : "hover",
    typeof opts.placement === "string" && opts.placement ? opts.placement : "anchored",
    opts.parent instanceof Element ? opts.parent : null,
    opts.append !== false
  );
}

export function createPreviewSurfaceViaVir(options) {
  const { controller } = requireMountedPageUi("createPreviewSurface");
  return controller.createSurface(options && typeof options === "object" ? options : {});
}

export function bindAnchoredPopoverViaVir(options) {
  const { controller } = requireMountedPageUi("bindAnchoredPopover");
  return controller.bindAnchoredPopover(options && typeof options === "object" ? options : {});
}

export function placeAnchoredPanelViaVir(panel, anchor, options) {
  const { controller } = requireMountedPageUi("placeAnchoredPanel");
  return controller.placeAnchoredPanel(panel, anchor ?? null, options ?? null);
}

export function hidePreviewSurfacesViaVir(root) {
  if (mountedController) {
    mountedController.hideAll(root instanceof Element ? root : null);
    return;
  }
  const scope = root instanceof Element || root instanceof Document ? root : document;
  if (scope instanceof Element && scope.matches(".bp_preview_panel")) {
    scope.setAttribute("hidden", "");
  }
  if (scope && typeof scope.querySelectorAll === "function") {
    scope.querySelectorAll(".bp_preview_panel").forEach(el => el.setAttribute("hidden", ""));
  }
}

export default {
  startPageUi,
  ensurePageUiMounted,
  currentPageUi,
  disposePageUi,
  bindTemplatePreviewDescriptorsViaVir,
  createPreviewPanelViaVir,
  createPreviewSurfaceViaVir,
  bindAnchoredPopoverViaVir,
  placeAnchoredPanelViaVir,
  hidePreviewSurfacesViaVir
};
