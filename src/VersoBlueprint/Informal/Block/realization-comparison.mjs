// Realization comparisons: a link on a card's realizations section opens its claims
// and the realizations it relates, side by side, in the shared preview panel shell.
//
// Lean renders the comparison into a <template> next to its button
// (`RealizationsSection.comparison`). The page builds the panel the first time it
// opens and fills each `data-bp-comparison-preview-key` slot from the preview cache.
// An open comparison is addressed as `#bp-compare=<node>/<link>`, so it can be
// linked to; opening a page at that address opens it.

const addressPrefix = "#bp-compare=";

function addressHash(address) {
  return addressPrefix + encodeURIComponent(address);
}

function hashAddress() {
  const hash = window.location.hash || "";
  if (!hash.startsWith(addressPrefix)) return "";
  try {
    return decodeURIComponent(hash.slice(addressPrefix.length));
  } catch (_err) {
    return "";
  }
}

function setAddress(address) {
  if (!window.history || typeof window.history.replaceState !== "function") return;
  const base = window.location.pathname + window.location.search;
  window.history.replaceState(window.history.state, "", address ? base + addressHash(address) : base);
}

export function bindRealizationComparison(previewUtils, button) {
  if (!(button instanceof HTMLButtonElement)) return;
  if (button.getAttribute("data-bp-bound") === "1") return;
  const template = button.parentElement &&
    button.parentElement.querySelector(":scope > template.bp_realization_comparison");
  if (!(template instanceof HTMLTemplateElement)) return;
  button.setAttribute("data-bp-bound", "1");
  const address = button.getAttribute("data-bp-comparison-address") || "";
  let view = null;

  function isOpen() {
    return !!view && !view.panel.hidden;
  }

  function buildView() {
    const eyebrow = button.getAttribute("data-bp-comparison-eyebrow") || "Compare";
    const panel = previewUtils.createPreviewPanel({
      roleClass: "bp_realization_comparison_panel",
      eyebrow: eyebrow,
      mode: "pinned",
      placement: "anchored",
      closeLabel: "Close comparison",
      parent: document.body
    });
    panel.setAttribute("role", "dialog");
    const title = (button.textContent || "").trim();
    panel.setAttribute("aria-label", eyebrow + ": " + title);
    const titleSlot = panel.querySelector(".bp_preview_panel_title");
    if (titleSlot) titleSlot.textContent = title;
    const body = panel.querySelector(".bp_preview_panel_body");
    body.appendChild(template.content.cloneNode(true));
    body.querySelectorAll("[data-bp-comparison-preview-key]").forEach(function (slot) {
      const key = slot.getAttribute("data-bp-comparison-preview-key") || "";
      slot.innerHTML = previewUtils.previewMessageHtml({ kind: "loading", title: "Loading preview" });
      Promise.resolve(previewUtils.renderPreviewInto(slot, key, {})).catch(function () {
        slot.innerHTML = previewUtils.previewMessageHtml({
          kind: "error",
          title: "Preview unavailable",
          detail: "The preview cache content could not be loaded."
        });
      });
    });
    const surface = previewUtils.createPreviewSurface({
      panel: panel,
      defaults: { mode: "pinned", placement: "anchored" },
      onClose: close
    });
    return { panel: panel, surface: surface };
  }

  function onOutsidePointer(ev) {
    const target = ev.target;
    if (!(target instanceof Node)) return;
    if (button.contains(target) || view.panel.contains(target)) return;
    // A reference previewed from inside the comparison opens its own popup.
    if (target instanceof Element && target.closest(".bp_inline_preview_panel")) return;
    close();
  }

  function onKeydown(ev) {
    if (ev.key !== "Escape") return;
    const hadFocus = view.panel.contains(document.activeElement);
    close();
    if (hadFocus) button.focus();
  }

  function open() {
    if (!view) view = buildView();
    if (isOpen()) return;
    view.surface.setBehavior({ mode: "pinned", placement: "anchored" });
    view.panel.hidden = false;
    view.surface.position(button);
    button.setAttribute("aria-expanded", "true");
    document.addEventListener("pointerdown", onOutsidePointer, true);
    document.addEventListener("keydown", onKeydown);
    setAddress(address);
  }

  function close() {
    if (!isOpen()) return;
    view.panel.hidden = true;
    view.surface.position(null);
    button.setAttribute("aria-expanded", "false");
    document.removeEventListener("pointerdown", onOutsidePointer, true);
    document.removeEventListener("keydown", onKeydown);
    if (hashAddress() === address) setAddress("");
  }

  button.addEventListener("click", function (ev) {
    ev.preventDefault();
    if (isOpen()) close(); else open();
  });
  return { address: address, open: open, close: close };
}

export function bindAllRealizationComparisons(previewUtils, root) {
  if (!(root instanceof Element || root instanceof Document)) return [];
  const bound = [];
  root.querySelectorAll("button.bp_realization_compare").forEach(function (button) {
    const comparison = bindRealizationComparison(previewUtils, button);
    if (comparison) bound.push(comparison);
  });
  return bound;
}

function openAddressed(comparisons) {
  const address = hashAddress();
  if (!address) return;
  const match = comparisons.find(function (comparison) { return comparison.address === address; });
  if (!match) return;
  const button = document.querySelector(
    'button.bp_realization_compare[data-bp-comparison-address="' + CSS.escape(address) + '"]'
  );
  if (button) button.scrollIntoView({ block: "center" });
  match.open();
}

export function startRealizationComparisons(previewUtils) {
  function start() {
    openAddressed(bindAllRealizationComparisons(previewUtils, document));
  }
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start);
  } else {
    start();
  }
}

export default {
  bindRealizationComparison,
  bindAllRealizationComparisons,
  startRealizationComparisons
};
