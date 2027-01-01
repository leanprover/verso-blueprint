import { ensureBlueprintReactHost, getBlueprintProgram, programSignal } from "./blueprint-vir-client.mjs";
import { failureMessage, previewDebug } from "./preview-runtime-base.mjs";
import { createBlueprintDataApi } from "./preview-runtime-data.mjs";
import { createPreviewHydration, pageTexPrelude, projectTexPrelude } from "./preview-runtime-hydration.mjs";

// Lazy bootstrap for the Lean VIR Page UI engine (`VersoBlueprintVir.PageUi`).
// Zero `/vir/` network requests are fired on initial static page load or `#fragment`
// navigation; the Lean `DomM` controller mounts only on first popup/relation/template
// interaction or explicit mount. The shared program ends the page before disposal.

let pageOwner = null;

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

function buildHostBridge(preview, pageSignal) {
  const { dataApi } = preview;
  let createMathComponent;
  let cachedMath;

  function reportChunkFailure(path, error) {
    previewDebug("chunk.loadFailed", { url: dataApi.dataUrl(path), error: failureMessage(error) });
  }

  return {
    async ensureReactHost() {
      pageSignal.throwIfAborted();
      const host = await ensureBlueprintReactHost();
      pageSignal.throwIfAborted();
      createMathComponent = host.createMathComponent;
    },
    loadManifestEntry: dataApi.loadManifestEntry,
    manifestEntry: dataApi.manifestEntry,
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
      if (!createMathComponent || typeof katex !== "object" || typeof katex?.renderToString !== "function") return null;
      const prelude = projectTexPrelude(dataApi, explicitPrelude) ?? pageTexPrelude() ?? "";
      if (cachedMath?.prelude !== prelude) {
        cachedMath = { prelude, component: createMathComponent(katex, { prelude }) };
      }
      return cachedMath.component;
    },
    hydrate: preview.hydrate
  };
}

function requirePage(preview) {
  if (!pageOwner || pageOwner.preview !== preview) {
    throw new Error("Blueprint document belongs to another preview context or has been disposed");
  }
  return pageOwner;
}

// A site can prepare its stores before it owns the document. Resolve the
// owner on each operation, since the same site may mount again later.
export function createPagePreview(options = {}) {
  const dataApi = createBlueprintDataApi(options);
  const owner = () => requirePage(preview);
  const mounted = () => {
    const page = owner();
    if (!page.controller) throw new Error("Blueprint preview requires a mounted page");
    return page;
  };
  const { hydrate, registerPreviewHydrator } = createPreviewHydration(dataApi, root => {
    // The controller scans the document on mount. Only later insertions need a refresh.
    owner().controller?.refreshTemplates(root instanceof Element ? root : null);
  });
  const preview = Object.freeze({
    dataApi,
    pageSignal: () => owner().lifetime.signal,
    mountPageUi: () => mountPageUi(claimPage(preview)),
    hydrate(...args) {
      owner();
      return hydrate(...args);
    },
    registerPreviewHydrator(...args) {
      owner();
      registerPreviewHydrator(...args);
    },
    createPreviewPanel: options => createPreviewPanel(mounted().program, options),
    createPreviewSurface: options => mounted().controller.createSurface(options),
    bindAnchoredPopover: options => mounted().controller.bindAnchoredPopover(options),
    hidePreviewSurfaces: root => owner().controller?.hideAll(root instanceof Element ? root : null)
  });
  return preview;
}

// The document lifetime starts before the lazy mount. Slides and bootstrap
// listeners also retire when no interaction ever demanded the VIR program.
function claimPage(preview) {
  programSignal.throwIfAborted();
  if (pageOwner) return requirePage(preview);
  const lifetime = new AbortController();
  const { signal } = lifetime;
  programSignal.addEventListener("abort", disposePageUi, { signal });
  if (typeof window !== "undefined") {
    window.addEventListener("hashchange", openHashDetails, { signal });
  }
  pageOwner = { preview, lifetime };
  return pageOwner;
}

function mountPageUi(page) {
  if (!page.pending) {
    page.pending = getBlueprintProgram().then(({ program }) => {
      const { signal } = page.lifetime;
      if (signal.aborted) return null;
      const controller = program.call(
        "VersoBlueprint.PageUi.mountPage",
        buildHostBridge(page.preview, signal)
      );
      if (signal.aborted) {
        controller.dispose();
        return null;
      }
      page.controller = controller;
      page.program = program;
      page.bootstrap?.abort();
      return controller;
    }).catch(error => {
      page.pending = null;
      throw error;
    });
  }
  return page.pending;
}

function installLazyBootstrap(page) {
  if (!(document.body instanceof Element)) return;
  document.body.setAttribute("data-bp-inline-preview-bound", "1");
  openHashDetails();
  if (page.bootstrap || page.controller || page.lifetime.signal.aborted) return;
  const { preview } = page;
  page.bootstrap = new AbortController();
  const signal = AbortSignal.any([page.lifetime.signal, page.bootstrap.signal]);

  const wakeAnd = (fn) => {
    preview.mountPageUi().then(ctrl => {
      if (ctrl && !ctrl.signal.aborted) fn(ctrl);
    }).catch((error) => {
      previewDebug("pageUi.bootstrapFailed", {
        error: failureMessage(error)
      });
    });
  };

  const onPointerOrFocus = (ev) => {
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

  document.addEventListener("mouseover", onPointerOrFocus, { signal });
  document.addEventListener("focusin", onPointerOrFocus, { signal });
  document.addEventListener("click", onClick, { signal });
}

export function startPageUi(preview, onReady) {
  if (typeof document === "undefined") return;
  const page = claimPage(preview);
  const { signal } = page.lifetime;
  const ready = () => {
    installLazyBootstrap(page);
    onReady?.();
  };
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", ready, { once: true, signal });
  } else {
    ready();
  }
}

export function disposePageUi() {
  const page = pageOwner;
  if (!page) return;
  // Abort listeners can synchronously claim a replacement. Finish tearing down
  // only the detached page, even if the replacement wraps the same site.
  pageOwner = null;
  if (typeof document !== "undefined") document.body?.removeAttribute("data-bp-inline-preview-bound");
  page.lifetime.abort();
  try { page.controller?.dispose(); } catch (error) {
    previewDebug("pageUi.disposeFailed", { error: failureMessage(error) });
  }
}

function createPreviewPanel(program, opts = {}) {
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
