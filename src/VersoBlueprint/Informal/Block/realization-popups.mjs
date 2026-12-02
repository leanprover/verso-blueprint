// Realization popups on a card's realizations section, in the shared preview panel
// shell: a status opens its realization (content, requirements, links), and a link
// opens its comparison (claims, then the realizations it relates, side by side).
//
// Lean renders each popup into a <template data-bp-popup-template> right after its
// `button[data-bp-popup]` (`RealizationsSection`). The page builds the panel the
// first time it opens and fills each `data-bp-preview-slot` from the preview cache,
// and each document from its node's manifest row.
// An open popup is addressed as `#bp-<kind>=<node>/<name>`, so it can be linked to;
// opening a page at that address opens it. A button inside a popup with
// `data-bp-popup-opens="<kind> <address>"` opens another popup in its place.

const popups = new Map();

function popupId(kind, address) {
  return kind + " " + address;
}

function addressHash(kind, address) {
  return "#bp-" + kind + "=" + encodeURIComponent(address);
}

function hashPopup() {
  const match = /^#bp-([a-z]+)=(.*)$/.exec(window.location.hash || "");
  if (!match) return "";
  try {
    return popupId(match[1], decodeURIComponent(match[2]));
  } catch (_err) {
    return "";
  }
}

function setHash(hash) {
  if (!window.history || typeof window.history.replaceState !== "function") return;
  const base = window.location.pathname + window.location.search;
  window.history.replaceState(window.history.state, "", base + hash);
}

function fillPreviews(previewUtils, root) {
  root.querySelectorAll("[data-bp-preview-slot]").forEach(function (slot) {
    const key = slot.getAttribute("data-bp-preview-slot") || "";
    slot.innerHTML = previewUtils.previewMessageHtml({ kind: "loading", title: "Loading preview" });
    Promise.resolve(previewUtils.renderPreviewInto(slot, key, {})).catch(function () {
      slot.innerHTML = previewUtils.previewMessageHtml({
        kind: "error",
        title: "Preview unavailable",
        detail: "The preview cache content could not be loaded."
      });
    });
  });
}

// A realization's document text, from its node's manifest row.
async function documentText(previewUtils, node, slug, index) {
  const row = await previewUtils.loadManifestNode(node);
  const display = row && row.realizations;
  const realization = display && Array.isArray(display.realizations)
    ? display.realizations.find(function (candidate) { return candidate.slug === slug; })
    : null;
  const selected = realization && Array.isArray(realization.documents) ? realization.documents[index] : null;
  return selected && typeof selected.text === "string" ? selected.text : null;
}

function fillDocuments(previewUtils, root) {
  root.querySelectorAll("pre[data-bp-document-slug]").forEach(function (pre) {
    pre.textContent = "Loading…";
    const index = Number(pre.getAttribute("data-bp-document-index") || "0");
    documentText(
      previewUtils,
      pre.getAttribute("data-bp-document-node") || "",
      pre.getAttribute("data-bp-document-slug") || "",
      index
    ).then(function (text) {
      const code = document.createElement("code");
      code.textContent = text === null ? "The document text could not be loaded." : text;
      pre.replaceChildren(code);
    }, function () {
      pre.textContent = "The document text could not be loaded.";
    });
  });
}

/** Fill the previews and documents a popup or a card's view part holds. */
export function fillRealizationContent(previewUtils, root) {
  fillPreviews(previewUtils, root);
  fillDocuments(previewUtils, root);
}

export function bindRealizationPopup(previewUtils, button) {
  if (!(button instanceof HTMLButtonElement)) return null;
  if (button.getAttribute("data-bp-bound") === "1") return null;
  const template = button.nextElementSibling;
  if (!(template instanceof HTMLTemplateElement) || !template.hasAttribute("data-bp-popup-template")) {
    return null;
  }
  button.setAttribute("data-bp-bound", "1");
  const kind = button.getAttribute("data-bp-popup") || "";
  const address = button.getAttribute("data-bp-popup-address") || "";
  const hash = addressHash(kind, address);
  let view = null;

  function isOpen() {
    return !!view && !view.panel.hidden;
  }

  function buildView() {
    const eyebrow = button.getAttribute("data-bp-popup-eyebrow") || "";
    const title = button.getAttribute("data-bp-popup-title") || (button.textContent || "").trim();
    const panel = previewUtils.createPreviewPanel({
      roleClass: "bp_realization_popup_panel bp_realization_popup_" + kind,
      eyebrow: eyebrow,
      mode: "pinned",
      placement: "anchored",
      closeLabel: "Close " + (eyebrow.split(" · ")[0] || "popup").toLowerCase(),
      parent: document.body
    });
    panel.setAttribute("role", "dialog");
    panel.setAttribute("aria-label", [eyebrow, title].filter(Boolean).join(": "));
    const titleSlot = panel.querySelector(".bp_preview_panel_title");
    if (titleSlot) titleSlot.textContent = title;
    const body = panel.querySelector(".bp_preview_panel_body");
    body.appendChild(template.content.cloneNode(true));
    fillRealizationContent(previewUtils, body);
    body.querySelectorAll("button[data-bp-popup-opens]").forEach(function (link) {
      link.addEventListener("click", function () {
        const next = popups.get(link.getAttribute("data-bp-popup-opens") || "");
        if (!next) return;
        close();
        next.open(openedBy);
      });
    });
    const surface = previewUtils.createPreviewSurface({
      panel: panel,
      defaults: { mode: "pinned", placement: "anchored" },
      onClose: close
    });
    return { panel: panel, surface: surface };
  }

  let openedBy = button;

  function onOutsidePointer(ev) {
    const target = ev.target;
    if (!(target instanceof Node)) return;
    if (openedBy.contains(target) || view.panel.contains(target)) return;
    // A reference previewed from inside the popup opens its own popup.
    if (target instanceof Element && target.closest(".bp_inline_preview_panel")) return;
    close();
  }

  function onKeydown(ev) {
    if (ev.key !== "Escape") return;
    const hadFocus = view.panel.contains(document.activeElement);
    const returnTo = openedBy;
    close();
    if (hadFocus && returnTo instanceof HTMLElement) returnTo.focus();
  }

  // `anchor` places the popup by another control that opens it, such as a link in
  // a card's view of another realization, while its own button may be hidden.
  function open(anchor) {
    if (!view) view = buildView();
    if (isOpen()) return;
    const at = anchor instanceof Element ? anchor : button;
    openedBy = at;
    view.surface.setBehavior({ mode: "pinned", placement: "anchored" });
    view.panel.hidden = false;
    view.surface.position(at);
    button.setAttribute("aria-expanded", "true");
    document.addEventListener("pointerdown", onOutsidePointer, true);
    document.addEventListener("keydown", onKeydown);
    setHash(hash);
  }

  function close() {
    if (!isOpen()) return;
    view.panel.hidden = true;
    view.surface.position(null);
    button.setAttribute("aria-expanded", "false");
    document.removeEventListener("pointerdown", onOutsidePointer, true);
    document.removeEventListener("keydown", onKeydown);
    if (window.location.hash === hash) setHash("");
  }

  button.addEventListener("click", function (ev) {
    ev.preventDefault();
    if (isOpen()) close(); else open(button);
  });
  const popup = { button: button, open: open, close: close };
  // The first rendering of a node owns its address.
  const id = popupId(kind, address);
  if (!popups.has(id)) popups.set(id, popup);
  return popup;
}

/**
 * Open the popup a `data-bp-popup-opens` value names, placed by `anchor`.
 * Returns whether such a popup exists on the page.
 */
export function openRealizationPopup(id, anchor) {
  const popup = popups.get(id);
  if (!popup) return false;
  popup.open(anchor);
  return true;
}

export function bindAllRealizationPopups(previewUtils, root) {
  if (!(root instanceof Element || root instanceof Document)) return;
  root.querySelectorAll("button[data-bp-popup]").forEach(function (button) {
    bindRealizationPopup(previewUtils, button);
  });
}

function openAddressed() {
  const popup = popups.get(hashPopup());
  if (!popup) return;
  popup.button.scrollIntoView({ block: "center" });
  popup.open();
}

export function startRealizationPopups(previewUtils) {
  function start() {
    bindAllRealizationPopups(previewUtils, document);
    openAddressed();
    // A link to another popup's address, such as a requirement's subject in an
    // explanation, opens that popup in place of the current one.
    window.addEventListener("hashchange", function () {
      if (!hashPopup()) return;
      popups.forEach(function (popup) { popup.close(); });
      openAddressed();
    });
  }
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start);
  } else {
    start();
  }
}

export default {
  openRealizationPopup,
  fillRealizationContent,
  bindRealizationPopup,
  bindAllRealizationPopups,
  startRealizationPopups
};
