import { ensureBlueprintReactHost, getBlueprintProgram, programSignal } from "./blueprint-vir-client.mjs";
import { failureMessage, previewDebug } from "./preview-runtime-base.mjs";
import { createBlueprintDataApi } from "./preview-runtime-data.mjs";
import { createPreviewHydration, pageTexPrelude, projectTexPrelude } from "./preview-runtime-hydration.mjs";

// Lazy bootstrap for the Lean VIR Page UI engine (`VersoBlueprintVir.PageUi`).
// Zero `/vir/` network requests are fired on initial static page load or `#fragment`
// navigation; the Lean `DomM` controller mounts only on first popup/relation/template
// interaction or explicit mount. The shared program ends the page before disposal.

let pageOwner = null;

// Native preview-only actions start disabled. Real links never need the host.
function setPreviewButtonsEnabled(root, enabled) {
  for (const button of root.querySelectorAll("button.bp_preview_only")) {
    button.disabled = !enabled;
  }
}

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
    loadManifest: dataApi.loadManifest,
    loadFragments: dataApi.loadFragments,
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
    return page.controller;
  };
  const { hydrate, registerPreviewHydrator } = createPreviewHydration(dataApi);
  registerPreviewHydrator("previewButtons", root => setPreviewButtonsEnabled(root, true));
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
    createPreviewSurface: options => mounted().createSurface(options),
    bindAnchoredPopover: options => mounted().bindAnchoredPopover(options),
    hidePreviewSurfaces: () => owner().controller?.hideAll()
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
      if (!page.bootstrap) setPreviewButtonsEnabled(document, true);
      page.controller = controller;
      page.bootstrap?.abort();
      // Consumers can observe or await the mount. Only its document can dispose it.
      return controller.signal;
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

  // Escape cancels every replay from that interaction, including the
  // passive focus or hover that may have started loading before a click.
  let generation = 0;
  let activating = false;
  const cancel = () => {
    generation++;
    activating = false;
  };
  const wakeAnd = (fn) => {
    const current = generation;
    preview.mountPageUi().then(mountSignal => {
      if (current === generation && mountSignal && !mountSignal.aborted) fn();
    }).catch((error) => {
      if (current !== generation) return;
      cancel();
      previewDebug("pageUi.bootstrapFailed", {
        error: failureMessage(error)
      });
    });
  };

  const onPointerOrFocus = (ev) => {
    if (activating) return;
    const target = ev.target;
    if (!(target instanceof Element)) return;
    const trigger = target.closest(".bp_inline_preview_ref[data-bp-preview-key], [data-bp-template-preview]");
    const focus = ev.type === "focusin";
    if (trigger) {
      // Only a manifest-backed trigger needs data during cold VIR startup.
      if (trigger.hasAttribute("data-bp-preview-key")) preview.dataApi.loadManifest().catch(() => {});
      wakeAnd(() => {
        if (!trigger.isConnected || !trigger.matches(focus ? ":focus-within" : ":hover")) return;
        trigger.dispatchEvent(focus
          ? new FocusEvent("focusin", { bubbles: true })
          : new MouseEvent("mouseover", { bubbles: true }));
      });
      return;
    }
    const hoverChip = target.closest('.bp_relation_wrap[data-bp-preview-mode="hover"] > button.bp_relation_chip');
    if (!focus && hoverChip) {
      wakeAnd(() => {
        if (hoverChip.isConnected && hoverChip.matches(":hover")) {
          hoverChip.dispatchEvent(new MouseEvent("mouseover", { bubbles: true }));
        }
      });
    }
  };

  // Deliver one outstanding action to the mounted controller. A real focus
  // move cancels it, but a click need not have been preceded by focus.
  const activate = (ev, target) => {
    ev.preventDefault();
    generation++;
    activating = true;
    wakeAnd(() => {
      activating = false;
      if (target.isConnected) target.dispatchEvent(new Event("bp-activate-preview", { bubbles: true }));
    });
  };
  document.addEventListener("focusout", (ev) => {
    // Switching windows can blur a button without selecting another control.
    if (activating && (ev.relatedTarget || document.hasFocus())) cancel();
  }, { signal });
  document.addEventListener("keydown", (ev) => {
    if (ev.defaultPrevented || ev.repeat || ev.isComposing) return;
    if (ev.key === "Escape") return cancel(); // No layer yet. Leave Escape to the host.
    if (ev.key !== "ArrowDown") return;
    const target = ev.target;
    if (target instanceof Element && target.closest("[data-bp-template-preview]")) activate(ev, target);
  }, { signal });

  const onClick = (ev) => {
    const target = ev.target;
    if (!(target instanceof Element)) return;
    if (ev.defaultPrevented) return;
    const button = target.closest("button");
    if (button?.closest("[data-bp-template-preview]") || button?.matches(".bp_preview_only")) {
      return activate(ev, button);
    }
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
  setPreviewButtonsEnabled(document, true);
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
  if (typeof document !== "undefined") {
    document.body?.removeAttribute("data-bp-inline-preview-bound");
    setPreviewButtonsEnabled(document, false);
  }
  page.lifetime.abort();
  try { page.controller?.dispose(); } catch (error) {
    previewDebug("pageUi.disposeFailed", { error: failureMessage(error) });
  }
}
