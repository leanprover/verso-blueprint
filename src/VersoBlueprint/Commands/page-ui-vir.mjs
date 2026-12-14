import { ensureBlueprintReactHost, getBlueprintProgram, registerBeforeProgramDispose } from "./blueprint-vir-client.mjs";
import { escapeHtml, getRegisteredPreviewDataApi, loadManifestEntry, previewDebug } from "./preview-runtime-base.mjs";
import { hydrateRenderedPreview, setTemplatePreviewDescriptorBinder } from "./preview-runtime-hydration.mjs";
import { renderHtmlInto, resolveBlueprintPreview } from "./preview-runtime-render.mjs";
import { createDeclSnippetChunkCache } from "./preview-runtime-snippets.mjs";

// Thin Option A lazy bootstrap for the Lean VIR Page UI engine (`VersoBlueprintVir.PageUi`).
// Zero `/vir/` network requests are fired on initial static page load or `#fragment`
// navigation; the Lean `DomM` controller mounts only on first popup/relation/template
// interaction (or explicit ready call), and delegates `pagehide` teardown to
// `blueprint-vir-client.mjs` so controllers always dispose before `program.dispose()`.

let activePreview = null;
let mountPromise = null;
let mountGeneration = 0;
let mountedController = null;
let mountedProgram = null;
let mountedCreateMathComponent = null;
let bootstrapBound = false;
let cleanupBootstrap = null;
let hashListenerBound = false;
let unregisterBeforeDispose = null;
// Bounded LRU cache for decoded VIR `JSL ManualDeclChunk` handles.
// VIR handles are GC-managed via FinalizationRegistry + program.dispose();
// the LRU caps retained strong references and drops stale pre-clear writes.
const declSnippetCache = createDeclSnippetChunkCache({
  maxEntries: 8
});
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

function resolveProjectTexPrelude(preview) {
  const dataApi = getRegisteredPreviewDataApi(preview);
  if (dataApi && typeof dataApi.readManifestTexPrelude === "function") {
    const prelude = dataApi.readManifestTexPrelude();
    if (typeof prelude === "string" && prelude.length > 0) return prelude;
  }
  if (dataApi && typeof dataApi.readHtmlCacheTexPrelude === "function") {
    const prelude = dataApi.readHtmlCacheTexPrelude();
    if (typeof prelude === "string" && prelude.length > 0) return prelude;
  }
  if (typeof window !== "undefined" && window.bpTexPreludeTable && typeof window.bpTexPreludeTable.default === "string") {
    return window.bpTexPreludeTable.default;
  }
  return "";
}

function resolveMathComponentForPrelude(preview, explicitPrelude) {
  if (typeof mountedCreateMathComponent !== "function") return null;
  if (typeof katex !== "object" || katex === null || typeof katex.renderToString !== "function") {
    return null;
  }
  const prelude = typeof explicitPrelude === "string" ? explicitPrelude : resolveProjectTexPrelude(preview);
  if (cachedMathComponent && cachedMathPrelude === prelude) {
    return cachedMathComponent;
  }
  cachedMathPrelude = prelude;
  cachedMathComponent = mountedCreateMathComponent(katex, { prelude });
  return cachedMathComponent;
}

function buildHostBridge(preview, expectedGen) {
  const dataApi = getRegisteredPreviewDataApi(preview);
  const resolveOpts = dataApi ? { dataApi } : {};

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
    async loadManifestEntry(key, opts) {
      let entry;
      if (preview && typeof preview.loadManifestEntry === "function") {
        entry = await preview.loadManifestEntry(key, opts);
      } else if (dataApi && typeof dataApi.loadManifestEntry === "function") {
        entry = await dataApi.loadManifestEntry(key, opts);
      } else {
        entry = await loadManifestEntry(key, Object.assign({}, resolveOpts, opts || {}));
      }
      if (
        entry &&
        typeof entry === "object" &&
        Array.isArray(entry.declPopupItems) &&
        entry.declPopupItems.length > 0
      ) {
        await ensureReactHostReady();
      }
      return entry;
    },
    resolveLabel(label, opts) {
      if (preview && typeof preview.resolveLabel === "function") {
        return preview.resolveLabel(label, opts);
      }
      if (dataApi && typeof dataApi.resolveLabel === "function") {
        return dataApi.resolveLabel(label, opts);
      }
      return Promise.resolve(null);
    },
    resolvePreview(key, opts) {
      if (preview && typeof preview.resolvePreview === "function") {
        return preview.resolvePreview(key, opts);
      }
      return resolveBlueprintPreview(key, Object.assign({}, resolveOpts, opts || {}));
    },
    async loadDeclSnippetChunk(locator, opts) {
      const urlResolver =
        opts && opts.baseUrl !== undefined
          ? undefined
          : (dataApi && typeof dataApi.dataUrl === "function"
              ? (chunkName) => dataApi.dataUrl("snippets/" + chunkName)
              : undefined);
      const fetchJson =
        opts && typeof opts.fetchJson === "function"
          ? opts.fetchJson
          : (dataApi && typeof dataApi.fetchJson === "function"
              ? (url) => dataApi.fetchJson(url)
              : undefined);
      const decode =
        opts && typeof opts.decode === "function"
          ? opts.decode
          : (rawJson) => {
              if (expectedGen !== mountGeneration || !mountedProgram) {
                throw new Error("Blueprint VIR program is not mounted");
              }
              return mountedProgram.callWith(
                { argumentRepresentation: "json-safe-v1" },
                "VersoBlueprint.DeclSnippet.decodeChunk",
                rawJson
              );
            };
      const result = await declSnippetCache.load(locator, {
        baseUrl: opts && opts.baseUrl !== undefined ? opts.baseUrl : undefined,
        urlResolver,
        fetchJson,
        decode
      });
      if (!result.ok) {
        previewDebug("declSnippet.loadFailed", {
          url: result.url,
          error: result.error
        });
      }
      return result;
    },
    resolveMathComponent(explicitPrelude) {
      return resolveMathComponentForPrelude(preview, explicitPrelude);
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
    const gen = mountGeneration;
    bindPageLifecycle();
    mountPromise = (async () => {
      const ready = await getBlueprintProgram();
      if (gen !== mountGeneration) return null;
      if (cleanupBootstrap) {
        cleanupBootstrap();
        cleanupBootstrap = null;
      }
      mountedProgram = ready.program;
      mountedController = ready.program.call(
        "VersoBlueprint.PageUi.mountPage",
        buildHostBridge(activePreview, gen)
      );
      return mountedController;
    })().catch(error => {
      if (gen === mountGeneration) mountPromise = null;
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
  bindPageLifecycle();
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
    ensurePageUiMounted(preview).then(ctrl => {
      fn(ctrl);
    }).catch((error) => {
      previewDebug("pageUi.bootstrapFailed", {
        error: error instanceof Error ? error.message : String(error)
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
      if (preview && typeof preview.loadManifest === "function") {
        preview.loadManifest().catch(() => {});
      }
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
  if (preview) activePreview = preview;
  if (typeof document === "undefined") return;
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", () => installLazyBootstrap(preview), { once: true });
  } else {
    installLazyBootstrap(preview);
  }
}

export function disposePageUi() {
  mountGeneration += 1;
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
  // Strict LIFO teardown: unmount React roots and cancel controller state
  // before releasing cached JSL snippet chunk handles.
  if (mountedController) {
    const ctrl = mountedController;
    mountedController = null;
    mountedProgram = null;
    try { ctrl.dispose(); } catch (_err) {}
  }
  declSnippetCache.clear();
  cachedMathPrelude = null;
  cachedMathComponent = null;
  mountedCreateMathComponent = null;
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
