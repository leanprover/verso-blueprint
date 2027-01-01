import { renderGraphs } from "../Commands/graph.mjs";

// Blueprint slide-node hydration.

function defaultWindow() {
  return typeof window !== "undefined" ? window : null;
}

function ensurePreviewUtils(previewUtils) {
  if (!previewUtils || typeof previewUtils !== "object") {
    throw new Error("Blueprint slide hydration requires a preview renderer.");
  }
  if (typeof previewUtils.hydrate !== "function") {
    throw new Error("Blueprint slide hydration requires previewUtils.hydrate().");
  }
  return previewUtils;
}

export function currentSlideRuntime(globalScope = defaultWindow()) {
  const windowObj = globalScope && globalScope.window ? globalScope.window : globalScope;
  if (!windowObj) return {};
  const namespace =
    windowObj.VersoBlueprint && typeof windowObj.VersoBlueprint === "object"
      ? windowObj.VersoBlueprint
      : {};
  const slideRuntime =
    namespace.slides && typeof namespace.slides === "object"
      ? namespace.slides
      : {};
  namespace.slides = slideRuntime;
  windowObj.VersoBlueprint = namespace;
  return slideRuntime;
}

export function trimSlashes(text, side) {
  let value = String(text || "");
  if (side === "left" || side === "both") value = value.replace(/^\/+/, "");
  if (side === "right" || side === "both") value = value.replace(/\/+$/, "");
  return value;
}

// Grafts use their own optional siteBase. A popup outside a graft can
// inherit an unambiguous deck base, never a previous deck's last visited URL.
export function readBlueprintBaseUrl(root) {
  const local = root.closest("[data-bp-site-base]");
  if (local) return local.dataset.bpSiteBase.trim();
  if (root.closest(".bp_slide_node")) return "";
  const bases = new Set();
  for (const node of root.ownerDocument.querySelectorAll(".bp_slide_node[data-bp-site-base]")) {
    const base = node.dataset.bpSiteBase.trim();
    if (base) bases.add(base);
  }
  return bases.size === 1 ? bases.values().next().value : "";
}

export function resolveBlueprintHref(href, baseUrl, siteFragment = false) {
  const raw = String(href || "").trim();
  if (!raw || (raw.startsWith("#") && !siteFragment)) return raw;
  if (/^[a-z][a-z0-9+.-]*:/i.test(raw) || raw.startsWith("//")) return raw;
  const base = String(baseUrl || "").trim();
  if (!base) return raw;
  return trimSlashes(base, "right") + "/" + trimSlashes(raw, "left");
}

export function prepareBlueprintLinks(root, baseUrl) {
  if (!(root instanceof Element)) return;
  root.querySelectorAll("a[href]").forEach(function (link) {
    if (!(link instanceof HTMLAnchorElement)) return;
    const raw = (
      link.getAttribute("data-bp-slide-href") ||
      link.getAttribute("href") ||
      ""
    ).trim();
    // A literal deck hash remains local. Resolved references from a
    // single-page Blueprint use its base just like multi-page links.
    const siteFragment = link.hasAttribute("data-bp-site-fragment");
    if (!raw || (raw.startsWith("#") && !siteFragment)) return;
    if (siteFragment && !String(baseUrl || "").trim()) {
      if (link.hasAttribute("data-bp-slide-href")) {
        link.setAttribute("href", raw);
        for (const attr of ["target", "rel", "data-bp-slide-link", "data-bp-slide-href"]) {
          link.removeAttribute(attr);
        }
      }
      return;
    }
    link.setAttribute("data-bp-slide-href", raw);
    link.href = resolveBlueprintHref(raw, baseUrl, siteFragment);
    link.target = "bp-slide-blueprint";
    link.rel = "noopener";
    link.setAttribute("data-bp-slide-link", "blueprint");
  });
}

export async function hydrate(root, previewUtils) {
  const preview = ensurePreviewUtils(previewUtils);
  const scope = root && typeof root.querySelectorAll === "function" ? root : document;
  scope.querySelectorAll(".bp_slide_node").forEach(function (node) {
    if (!(node instanceof Element)) return;
    preview.hydrate(node);
  });
  await renderGraphs(preview, { root: scope, refresh: true });
}

export function registerPreviewHydrator(previewUtils) {
  const preview = ensurePreviewUtils(previewUtils);
  preview.registerPreviewHydrator("slideBlueprintLinks", function (root) {
    if (!(root instanceof Element)) return;
    prepareBlueprintLinks(root, readBlueprintBaseUrl(root));
  });
}

export function start(previewUtils, options = {}) {
  const preview = ensurePreviewUtils(previewUtils);
  const runtime = currentSlideRuntime(options.globalScope);
  const signal = preview.pageSignal();
  if (runtime.hydrate) return runtime;
  registerPreviewHydrator(preview);
  runtime.hydrate = function (root) {
    return signal.aborted ? Promise.resolve() : hydrate(root, preview);
  };

  // Reveal can have queued a dispatch before off(). A captured callback must
  // never hydrate a later owner, even if the same context has been remounted.
  const hydrateRoot = root => {
    if (signal.aborted) return;
    runtime.hydrate(root || document).catch(error => {
      console.error("Blueprint slide hydration failed", error);
    });
  };
  const ready = event => hydrateRoot(event.currentSlide);
  const changed = event => {
    if (signal.aborted) return;
    preview.hidePreviewSurfaces();
    ready(event);
  };
  const reveal = window.Reveal;
  reveal?.on?.("slidechanged", changed);
  reveal?.on?.("ready", ready);
  signal.addEventListener("abort", () => {
    delete runtime.hydrate;
    reveal?.off?.("slidechanged", changed);
    reveal?.off?.("ready", ready);
  }, { once: true });

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", () => hydrateRoot(document), { once: true, signal });
  } else {
    hydrateRoot(document);
  }
  return runtime;
}

export function installBlueprintSlides(previewUtils, options = {}) {
  return start(previewUtils, options);
}

export const blueprintSlidesRuntime = {
  currentSlideRuntime,
  trimSlashes,
  readBlueprintBaseUrl,
  resolveBlueprintHref,
  prepareBlueprintLinks,
  hydrate,
  registerPreviewHydrator,
  start,
  installBlueprintSlides
};

export default blueprintSlidesRuntime;
