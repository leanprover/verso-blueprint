import { getBlueprintProgram } from "./blueprint-vir-client.mjs";
import { escapeHtml } from "./preview-runtime-base.mjs";
import { hydrateRenderedPreview, setTemplatePreviewDescriptorBinder } from "./preview-runtime-hydration.mjs";
import { renderHtmlInto, resolveBlueprintPreview } from "./preview-runtime-render.mjs";

// Thin Option A lazy bootstrap for the Lean VIR Page UI engine (`VersoBlueprintVir.PageUi`).
// Zero `/vir/` network requests are fired on initial static page load; the Lean `DomM`
// controller mounts on first popup/relation/hash/template interaction (or explicit ready call).

let activePreview = null;
let mountPromise = null;
let mountedController = null;
let mountedProgram = null;
let bootstrapBound = false;
let cleanupBootstrap = null;

function buildHostBridge(preview) {
  const resolveOpts = preview && preview.dataApi ? { dataApi: preview.dataApi } : {};
  return {
    resolvePreview(key, opts) {
      if (preview && typeof preview.resolvePreview === "function") {
        return preview.resolvePreview(key, opts);
      }
      return resolveBlueprintPreview(key, Object.assign({}, resolveOpts, opts || {}));
    },
    renderHtmlInto(target, html, opts) {
      renderHtmlInto(target, html, opts);
    },
    hydrate(root, opts) {
      if (preview && typeof preview.hydrate === "function") {
        preview.hydrate(root, opts);
      } else {
        hydrateRenderedPreview(root, opts);
      }
    },
    parseJson(raw) {
      try {
        return JSON.parse(raw);
      } catch (_err) {
        return null;
      }
    }
  };
}

export function currentPageUi() {
  return mountedController && mountedProgram
    ? { controller: mountedController, program: mountedProgram }
    : null;
}

export async function ensurePageUiMounted(preview) {
  if (preview) activePreview = preview;
  if (mountedController) return mountedController;
  if (!mountPromise) {
    mountPromise = (async () => {
      const ready = await getBlueprintProgram();
      if (cleanupBootstrap) {
        cleanupBootstrap();
        cleanupBootstrap = null;
      }
      const ctrl = ready.program.call(
        "VersoBlueprint.PageUi.mountPage",
        buildHostBridge(activePreview)
      );
      mountedProgram = ready.program;
      mountedController = ctrl;
      return ctrl;
    })().catch(error => {
      mountPromise = null;
      throw error;
    });
  }
  return mountPromise;
}

function collectTemplatePreviewRoots(root) {
  const scope = root instanceof Element || root instanceof Document ? root : document;
  const roots = [];
  if (scope instanceof Element && scope.matches("[data-bp-template-preview-root]")) {
    roots.push(scope);
  }
  if (scope && typeof scope.querySelectorAll === "function") {
    scope.querySelectorAll("[data-bp-template-preview-root]").forEach(el => roots.push(el));
  }
  return roots;
}

export function bindTemplatePreviewDescriptorsViaVir(root) {
  if (mountedController) {
    mountedController.refreshTemplates(root instanceof Element ? root : null);
    return [];
  }
  // Option A: stay strictly lazy on static page load (zero `/vir/` requests).
  // Mark bindable template roots so tests waiting for readiness see them immediately;
  // Lean `PageUi` binds them on first interaction inside any `[data-bp-template-preview-root]`.
  for (const el of collectTemplatePreviewRoots(root)) {
    const triggerSel = (el.getAttribute("data-bp-template-preview-trigger-selector") || "").trim();
    if (triggerSel && el.querySelector(triggerSel)) {
      el.setAttribute("data-bp-template-preview-bound", "1");
    }
  }
  return [];
}

setTemplatePreviewDescriptorBinder(bindTemplatePreviewDescriptorsViaVir);

function installLazyBootstrap(preview) {
  if (typeof document === "undefined" || !(document.body instanceof Element)) return;
  document.body.setAttribute("data-bp-inline-preview-bound", "1");
  if (bootstrapBound || mountedController) return;
  bootstrapBound = true;

  const cleanup = () => {
    document.removeEventListener("mouseover", onPointerOrFocus);
    document.removeEventListener("focusin", onPointerOrFocus);
    document.removeEventListener("click", onClick);
    window.removeEventListener("hashchange", onHashChange);
  };
  cleanupBootstrap = cleanup;

  const wakeAnd = (fn) => {
    ensurePageUiMounted(preview).then(ctrl => {
      fn(ctrl);
    }).catch(() => {});
  };

  const onPointerOrFocus = (ev) => {
    if (mountedController) return;
    const target = ev.target;
    if (!(target instanceof Element)) return;
    const inlineTrigger = target.closest(".bp_inline_preview_ref[data-bp-preview-id]");
    if (inlineTrigger) {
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

  const onHashChange = () => {
    if (mountedController) return;
    wakeAnd(() => {
      if (mountedProgram) {
        mountedProgram.call("VersoBlueprint.PageUi.openTargetDetails", "");
      }
    });
  };

  document.addEventListener("mouseover", onPointerOrFocus);
  document.addEventListener("focusin", onPointerOrFocus);
  document.addEventListener("click", onClick);
  window.addEventListener("hashchange", onHashChange);

  if (window.location && window.location.hash && window.location.hash.length > 1) {
    wakeAnd(() => {});
  }
}

export function startPageUi(preview) {
  if (preview) activePreview = preview;
  if (typeof document === "undefined") return;
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", () => installLazyBootstrap(preview), { once: true });
  } else {
    installLazyBootstrap(preview);
  }
}

export function disposePageUi() {
  if (cleanupBootstrap) {
    cleanupBootstrap();
    cleanupBootstrap = null;
  }
  bootstrapBound = false;
  if (mountedController) {
    try { mountedController.dispose(); } catch (_err) {}
    mountedController = null;
    mountedProgram = null;
    mountPromise = null;
  }
}

if (typeof window !== "undefined") {
  window.addEventListener("pagehide", event => {
    if (!event.persisted) {
      disposePageUi();
    }
  });
}

export function previewMessageHtmlViaVir(options) {
  const opts = options && typeof options === "object" ? options : {};
  const kind = typeof opts.kind === "string" && opts.kind ? opts.kind : "info";
  const title = typeof opts.title === "string" && opts.title ? opts.title : "Preview unavailable";
  const detail = typeof opts.detail === "string" ? opts.detail : "";
  const rootClass = typeof opts.rootClass === "string" ? opts.rootClass : "";
  const titleClass = typeof opts.titleClass === "string" ? opts.titleClass : "";
  const detailClass = typeof opts.detailClass === "string" ? opts.detailClass : "";
  const kindAttr = typeof opts.kindAttr === "string" ? opts.kindAttr : "";
  if (mountedProgram) {
    return mountedProgram.call(
      "VersoBlueprint.PageUi.previewMessageHtml",
      kind, title, detail, rootClass, titleClass, detailClass, kindAttr
    );
  }
  const rc = rootClass || "bp_preview_message";
  const tc = titleClass || "bp_preview_message_title";
  const dc = detailClass || "bp_preview_message_detail";
  const ka = kindAttr || "data-bp-preview-message";
  return (
    `<div class="${escapeHtml(rc)}" ${escapeHtml(ka)}="${escapeHtml(kind)}">` +
    `<div class="${escapeHtml(tc)}">${escapeHtml(title)}</div>` +
    (detail ? `<div class="${escapeHtml(dc)}">${escapeHtml(detail)}</div>` : "") +
    "</div>"
  );
}

function requireMountedPageUi(name) {
  if (!mountedController || !mountedProgram) {
    throw new Error(`${name} requires VersoBlueprint PageUi to be mounted (await ensurePageUiMounted())`);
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
  previewMessageHtmlViaVir,
  createPreviewPanelViaVir,
  createPreviewSurfaceViaVir,
  bindAnchoredPopoverViaVir,
  placeAnchoredPanelViaVir,
  hidePreviewSurfacesViaVir
};
