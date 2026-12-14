import { ensureBlueprintReactHost, getBlueprintProgram, registerBeforeProgramDispose } from "./blueprint-vir-client.mjs";
import { escapeHtml, previewDebug } from "./preview-runtime-base.mjs";
import { hydrateRenderedPreview, setTemplatePreviewDescriptorBinder } from "./preview-runtime-hydration.mjs";
import { renderHtmlInto, resolveBlueprintPreview } from "./preview-runtime-render.mjs";
import { createChunkCache } from "./preview-runtime-chunks.mjs";

// Lazy bootstrap for the Lean VIR Page UI engine (`VersoBlueprintVir.PageUi`).
// Zero `/vir/` network requests are fired on initial static page load or `#fragment`
// navigation; the Lean `DomM` controller mounts only on first popup/relation/template
// interaction (or explicit ready call), and delegates `pagehide` teardown to
// `blueprint-vir-client.mjs` so controllers always dispose before `program.dispose()`.

let pageOwner = null;
let mountPromise = null;
let mountGeneration = 0;
// Captured document text, one content-addressed file each (`RealizationsSection.documentsSubdir`).
const DOCUMENTS_DIR = "documents";
let mountedController = null;
let mountedProgram = null;
let mountedCreateMathComponent = null;
let bootstrapBound = false;
let cleanupBootstrap = null;
let hashListenerBound = false;
let unregisterBeforeDispose = null;
// One bounded LRU cache of decoded VIR `JSL` chunk handles per store directory.
// Lean names each store's directory and decoder (`VersoBlueprint.ChunkStore`) with
// every request; a store keeps the decoder it was first requested with.
// VIR handles are GC-managed via FinalizationRegistry + program.dispose();
// the LRU caps retained strong references and drops stale pre-clear writes.
/** @type {Map<string, { decoder: string, cache: ReturnType<typeof createChunkCache> }>} */
const chunkStores = new Map();

function chunkStore(directory, decoder) {
  let store = chunkStores.get(directory);
  if (!store) {
    store = { decoder, cache: createChunkCache({ directory, maxEntries: 8 }) };
    chunkStores.set(directory, store);
  }
  return store.decoder === decoder ? store : null;
}
let cachedMathPrelude = null;
/** @type {Map<string, Promise<string | null>>} */
const documentTexts = new Map();
/** A token for the last layer switch made before the page program mounted. */
let deferredLayerChoice = null;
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
  // A folded panel holding the target opens, so the target shows.
  for (let cur = target.closest("details"); cur; cur = cur.parentElement?.closest("details") ?? null) {
    cur.open = true;
  }
  // A layer's address shows that layer. The page UI loads its text: when it mounts,
  // or at once by the change event once it is mounted.
  if (target instanceof HTMLInputElement && target.matches(".bp_layer_choice > input")) {
    if (!target.checked) {
      target.checked = true;
      if (mountedController) target.dispatchEvent(new Event("change", { bubbles: true }));
    }
    if (!mountedController) ensurePageUiMounted(pageOwner).catch(() => {});
  }
  // A realization popup's address: the page UI opens it once mounted.
  if (target.matches("button[data-bp-popup]")) {
    if (!mountedController) ensurePageUiMounted(pageOwner).catch(() => {});
  }
}

// A link that opens its preview when pressed, such as the heading's Lean mark, still
// opens as a link on a modified click: stop the event before any handler pins.
let modifiedClickBound = false;
function bindModifiedClicks() {
  if (modifiedClickBound || typeof document === "undefined") return;
  modifiedClickBound = true;
  document.addEventListener("click", (ev) => {
    if (!(ev.ctrlKey || ev.metaKey || ev.shiftKey || ev.altKey)) return;
    if (ev.target instanceof Element && ev.target.closest("a[href][data-bp-pins-preview]")) ev.stopPropagation();
  }, true);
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
  const { dataApi } = preview;
  const prelude = dataApi.readManifestTexPrelude() || dataApi.readHtmlCacheTexPrelude();
  if (prelude) return prelude;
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
  const { dataApi } = preview;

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
    resolveLabel: dataApi.resolveLabel,
    resolvePreview(key) {
      return resolveBlueprintPreview(key, dataApi);
    },
    async loadChunk(directory, decoder, locator) {
      const store = chunkStore(directory, decoder);
      if (!store) {
        return { ok: false, url: "", error: "chunk store " + directory + " has another decoder" };
      }
      const result = await store.cache.load(locator, {
        urlResolver: name => dataApi.dataUrl(directory + "/" + name),
        fetchJson: dataApi.fetchJson,
        decode(rawJson) {
          if (expectedGen !== mountGeneration || !mountedProgram) {
            throw new Error("Blueprint VIR program is not mounted");
          }
          return mountedProgram.callWith(
            { argumentRepresentation: "json-safe-v1" },
            decoder,
            rawJson
          );
        }
      });
      if (!result.ok) {
        previewDebug("chunk.loadFailed", {
          directory,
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
      renderHtmlInto(target, html, { ...opts, dataApi });
    },
    hydrate(root, opts) {
      hydrateRenderedPreview(root, { ...opts, dataApi });
    },
    // One request per file, shared by every layer and popup that shows it. A failed
    // request is forgotten, so the next show tries again.
    loadDocumentText(file) {
      const known = documentTexts.get(file);
      if (known) return known;
      const url = new URL("../" + DOCUMENTS_DIR + "/" + encodeURIComponent(file), import.meta.url);
      const text = fetch(url).then(response => (response.ok ? response.text() : null)).catch(() => null)
        .then(found => {
          if (found === null) documentTexts.delete(file);
          return found;
        });
      documentTexts.set(file, text);
      return text;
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
  // Static page loads must issue no `/vir/` requests.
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
  bindTemplatePreviewDescriptorsViaVir(document);
  document.body.setAttribute("data-bp-inline-preview-bound", "1");
  openHashDetails();
  if (bootstrapBound || mountedController) return;
  bootstrapBound = true;

  const cleanup = () => {
    document.removeEventListener("mouseover", onPointerOrFocus);
    document.removeEventListener("focusin", onPointerOrFocus);
    document.removeEventListener("click", onClick);
    document.removeEventListener("change", onChange);
  };
  cleanupBootstrap = cleanup;

  const wakeAnd = (fn) => {
    preview.mountPageUi().then(ctrl => {
      if (ctrl) fn(ctrl);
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
    // Relation chips, realization popup openers and a card's layer and review
    // buttons act once the page UI mounts; links to popups change the hash, which
    // mounts it too.
    let chip = target.closest(
      ".bp_relation_wrap > button.bp_relation_chip, [data-bp-popup-opens], [data-bp-layer-show], [data-bp-link-review]"
    );
    // A template preview trigger pins its panel on click; a trigger that is a link
    // navigates instead.
    if (!chip) {
      const tplRoot = target.closest("[data-bp-template-preview-root]");
      const selector = tplRoot?.getAttribute("data-bp-template-preview-trigger-selector");
      const trigger = selector ? target.closest(selector) : null;
      if (trigger && tplRoot?.contains(trigger) && !target.closest("a[href]:not([data-bp-pins-preview])")) {
        chip = trigger;
      }
    }
    if (!chip) return;
    ev.preventDefault();
    const detail = ev.detail;
    wakeAnd(() => {
      if (chip.isConnected) {
        chip.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, detail }));
      }
    });
  };

  // A layer, or side by side, switches by CSS at once; its text loads once the page
  // UI mounts. A layer switch then names the layer in the URL, unless the reader has
  // since moved on.
  const onChange = (ev) => {
    if (mountedController) return;
    const target = ev.target;
    if (!(target instanceof HTMLInputElement) || !target.matches(".bp_layer_choice > input, .bp_side_by_side > input")) return;
    // Only the last layer switch replays: every earlier one is already shown by CSS,
    // and the page program fills every checked layer when it mounts. Each switch has
    // its own token, so choosing the same radio again still replays the latest.
    const isLayer = target.matches(".bp_layer_choice > input");
    const choice = {};
    if (isLayer) deferredLayerChoice = choice;
    const hash = window.location.hash;
    wakeAnd(() => {
      if (isLayer) {
        if (deferredLayerChoice !== choice) return;
        deferredLayerChoice = null;
      }
      const stillChosen = !isLayer || target.checked;
      if (target.isConnected && stillChosen && window.location.hash === hash) {
        target.dispatchEvent(new Event("change", { bubbles: true }));
      }
    });
  };

  document.addEventListener("mouseover", onPointerOrFocus);
  document.addEventListener("change", onChange);
  document.addEventListener("focusin", onPointerOrFocus);
  document.addEventListener("click", onClick);
}

export function startPageUi(preview) {
  if (typeof document === "undefined") return;
  claimPage(preview);
  bindPageLifecycle();
  bindModifiedClicks();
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
  // Strict LIFO teardown: unmount React roots and cancel controller state
  // before releasing cached JSL snippet chunk handles.
  if (mountedController) {
    const ctrl = mountedController;
    mountedController = null;
    mountedProgram = null;
    try { ctrl.dispose(); } catch (_err) {}
  }
  for (const { cache } of chunkStores.values()) cache.clear();
  chunkStores.clear();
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
  previewMessageHtmlViaVir,
  createPreviewPanelViaVir,
  createPreviewSurfaceViaVir,
  bindAnchoredPopoverViaVir,
  placeAnchoredPanelViaVir,
  hidePreviewSurfacesViaVir
};
