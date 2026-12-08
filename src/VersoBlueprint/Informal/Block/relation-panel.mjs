// Relation popups: the blocks a block uses, the blocks that use it, and its group.
//
// Lean renders a chip and the rows as data (`RelatedPanel.renderPanel`). The popup
// is built from the shared preview panel shell the first time it opens: the header
// names the popup and its block, and the body lists the rows beside a preview of the
// selected one. `data-bp-preview-mode` chooses how it opens: `pinned` on click,
// `hover` on hover. A click pins it either way.

const hideDelay = 180;
let panelCount = 0;

export function relationPreviewDiagnosticOptions(detail) {
  return {
    kind: "error",
    title: "Preview unavailable",
    detail: detail || "The preview cache content could not be loaded."
  };
}

const relationBadges = {
  s: { className: "bp_relation_badge_axis bp_relation_badge_statement", title: "Declared in the statement", text: "statement" },
  p: { className: "bp_relation_badge_axis bp_relation_badge_proof", title: "Declared in the proof", text: "proof" },
  oa: { className: "bp_relation_badge_origin bp_relation_badge_origin_automatic", title: "Origin: automatic", text: "automatic" },
  ia: { className: "bp_relation_badge_intent bp_relation_badge_intent_auxiliary", title: "Intent: auxiliary", text: "auxiliary" },
  it: { className: "bp_relation_badge_intent bp_relation_badge_intent_technical", title: "Intent: technical", text: "technical" }
};

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (typeof text === "string") node.textContent = text;
  return node;
}

function readEntries(wrap) {
  const script = wrap.querySelector(":scope > script.bp-relation-entries");
  if (!(script instanceof Element)) return [];
  const raw = (script.textContent || "").trim();
  script.remove();
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed : [];
  } catch (_err) {
    return [];
  }
}

function statusMark(status) {
  const mark = element("span", "bp_relation_status");
  mark.setAttribute("aria-hidden", "true");
  if (Array.isArray(status) && typeof status[0] === "string" && typeof status[1] === "string") {
    mark.classList.add("bp_code_link_status_" + status[1]);
    mark.appendChild(element("span", "bp_code_status_symbol", status[0]));
    // What the mark means, from Lean's one table of marks.
    if (typeof status[2] === "string" && status[2]) mark.title = status[2];
  }
  return mark;
}

// Must match RelatedPanel.panelEntryDataHtml; positional because large blueprints
// can have thousands of relation rows:
// [title, previewKey?, label, href?, badgeCodes, active, status?, current].
function createRow(entry) {
  if (!Array.isArray(entry)) return null;
  const row = {
    title: typeof entry[0] === "string" ? entry[0] : "",
    previewKey: typeof entry[1] === "string" ? entry[1] : "",
    label: typeof entry[2] === "string" ? entry[2] : "",
    href: typeof entry[3] === "string" ? entry[3] : "",
    active: entry[5] === true,
    current: entry[7] === true,
    element: null
  };
  const item = element("li", "bp_relation_item");
  if (row.current) item.classList.add("bp_relation_item_current");
  if (row.previewKey) item.setAttribute("data-bp-relation-preview-key", row.previewKey);
  if (row.label) item.setAttribute("data-bp-preview-header-label", row.label);
  if (row.href) item.setAttribute("data-bp-preview-header-href", row.href);

  // One line per row: status mark, title, and badges. The label is in the row's
  // tooltip and in the preview heading of the selected row.
  const target = element(row.href && !row.current ? "a" : "span", "bp_relation_target");
  if (target instanceof HTMLAnchorElement) target.href = row.href;
  if (row.label) target.title = row.label;
  target.appendChild(statusMark(entry[6]));
  target.appendChild(element("span", "bp_relation_target_name", row.title || row.label));
  if (row.current) target.appendChild(element("span", "bp_relation_current_tag", "this block"));
  (Array.isArray(entry[4]) ? entry[4] : []).forEach(function (code) {
    const spec = relationBadges[code];
    if (!spec) return;
    const badge = element("span", "bp_relation_axis_badge " + spec.className, spec.text);
    badge.title = spec.title;
    target.appendChild(badge);
  });
  item.appendChild(target);
  row.element = item;
  return row;
}

export function bindRelationPanel(previewUtils, wrap) {
  if (!(wrap instanceof Element)) return;
  if (wrap.getAttribute("data-bp-bound") === "1") return;
  const chip = wrap.querySelector(":scope > button.bp_relation_chip");
  if (!(chip instanceof HTMLElement)) return;
  wrap.setAttribute("data-bp-bound", "1");

  const mode = wrap.getAttribute("data-bp-preview-mode") === "hover" ? "hover" : "pinned";
  // Slides lay their popups out inside the slide; elsewhere the popup is placed in
  // the viewport beside its chip.
  const inSlide = !!wrap.closest(".bp_slide_node");
  // Rows are parsed when the popup first opens: large blueprints have thousands.
  let rows = [];
  const loadingHtml = previewUtils.previewMessageHtml({ kind: "loading", title: "Loading preview" });
  let view = null;
  let pinned = false;
  let hideTimer = null;
  let requestToken = 0;

  function isOpen() {
    return !!view && !view.panel.hidden;
  }

  function withinPopup(node) {
    if (!(node instanceof Node)) return false;
    if (chip.contains(node)) return true;
    if (view && view.panel.contains(node)) return true;
    // A reference previewed from inside this popup opens its own inline popup.
    return node instanceof Element && !!node.closest(".bp_inline_preview_panel");
  }

  function cancelHide() {
    if (hideTimer !== null) window.clearTimeout(hideTimer);
    hideTimer = null;
  }

  function scheduleHide(ev) {
    if (pinned || withinPopup(ev && ev.relatedTarget)) return;
    cancelHide();
    hideTimer = window.setTimeout(close, hideDelay);
  }

  function buildView() {
    rows = readEntries(wrap).map(createRow).filter(Boolean);
    // One row shows only its preview. A group listing the block itself and one other
    // member keeps its list, so the reader still sees the block among its members.
    const single = rows.length === 1;
    const eyebrow = wrap.getAttribute("data-bp-relation-eyebrow") || "";
    const ownerTitle = wrap.getAttribute("data-bp-relation-title") || "";
    const ownerLabel = wrap.getAttribute("data-bp-relation-label") || "";
    const note = wrap.getAttribute("data-bp-relation-note") || "";
    const panel = previewUtils.createPreviewPanel({
      roleClass: "bp_relation_panel" +
        (inSlide ? "" : " bp_relation_panel_placed") +
        (single ? " bp_relation_panel_single" : ""),
      eyebrow: eyebrow,
      mode: mode,
      placement: "anchored",
      closeLabel: "Close " + (eyebrow || "popup").toLowerCase(),
      parent: inSlide ? wrap : document.body
    });
    panel.setAttribute("role", "dialog");
    panel.setAttribute("aria-label", [eyebrow, ownerTitle].filter(Boolean).join(": "));
    panel.id = "bp-relation-popup-" + (++panelCount);
    chip.setAttribute("aria-controls", panel.id);
    // The header names what the popup lists ("Used by · 6"); the block it belongs to
    // is the one whose chip opened it, so only its label stays, as a tooltip.
    const panelHeading = panel.querySelector(".bp_preview_panel_heading");
    if (panelHeading instanceof HTMLElement && ownerLabel) panelHeading.title = ownerLabel;

    const body = panel.querySelector(".bp_preview_panel_body");
    if (note) body.appendChild(element("div", "bp_relation_note", note));
    const list = element("ul", "bp_relation_list");
    rows.forEach(function (row) {
      list.appendChild(row.element);
      if (row.current) return;
      row.element.addEventListener("mouseenter", function () { activate(row); });
      row.element.addEventListener("focusin", function () { activate(row); });
    });
    const preview = element("section", "bp_relation_preview");
    const heading = element("div", "bp_relation_preview_heading");
    // A one-row popup hides its list, so the heading carries the row's status mark
    // and badges; with several rows, the rows show them.
    const headingStatus = element("span", "bp_relation_preview_status");
    const headingBadges = element("span", "bp_relation_preview_badges");
    if (single) heading.appendChild(headingStatus);
    heading.appendChild(element("span", "bp_relation_preview_title"));
    if (single) heading.appendChild(headingBadges);
    const previewLabel = element("a", "bp_relation_preview_label");
    previewLabel.hidden = true;
    heading.appendChild(previewLabel);
    preview.appendChild(heading);
    preview.appendChild(element("div", "bp_relation_preview_body"));
    body.appendChild(list);
    body.appendChild(preview);
    // The panel is built after page hydration, so its links (rewritten by Slides,
    // for example) need the page hydrators now.
    if (typeof previewUtils.hydrate === "function") {
      previewUtils.hydrate(panel, { renderMath: false });
    }

    const surface = previewUtils.createPreviewSurface({
      panel: panel,
      titleSelector: ".bp_relation_preview_title",
      headerLabelSelector: ".bp_relation_preview_label",
      bodySelector: ".bp_relation_preview_body",
      defaults: { mode: mode, placement: "anchored" },
      onClose: close
    });
    panel.addEventListener("mouseenter", cancelHide);
    if (mode === "hover") panel.addEventListener("mouseleave", scheduleHide);
    return {
      panel: panel,
      surface: surface,
      headingStatus: single ? headingStatus : null,
      headingBadges: single ? headingBadges : null
    };
  }

  function selectedRow() {
    return rows.find(function (row) { return row.active && !row.current; }) ||
      rows.find(function (row) { return !row.current; }) ||
      null;
  }

  // The preview heading links where the selected row links. Hydration may have
  // rewritten the row's link and recorded how (Slides point it at the Blueprint site
  // and keep the original href), so the heading takes the link's attributes, all but
  // its own class, title and visibility, rather than the href the row was built with.
  const ownLinkAttributes = new Set(["class", "title", "hidden"]);
  function followRowLink(row) {
    const label = view.panel.querySelector(".bp_relation_preview_label");
    const link = row.element.querySelector(":scope > a.bp_relation_target");
    if (!(label instanceof HTMLAnchorElement) || !(link instanceof HTMLAnchorElement)) return;
    Array.from(label.attributes).forEach(function (attribute) {
      if (!ownLinkAttributes.has(attribute.name) && !link.hasAttribute(attribute.name)) {
        label.removeAttribute(attribute.name);
      }
    });
    Array.from(link.attributes).forEach(function (attribute) {
      if (!ownLinkAttributes.has(attribute.name)) label.setAttribute(attribute.name, attribute.value);
    });
  }

  function showRowMarks(row) {
    if (!view.headingStatus || !view.headingBadges) return;
    const status = row.element.querySelector(".bp_relation_status");
    view.headingStatus.replaceChildren(...(status ? [status.cloneNode(true)] : []));
    view.headingBadges.replaceChildren(
      ...Array.from(row.element.querySelectorAll(".bp_relation_axis_badge"), function (badge) {
        return badge.cloneNode(true);
      })
    );
  }

  async function activate(row) {
    if (!view || !row || row.current) return;
    const token = ++requestToken;
    rows.forEach(function (other) {
      other.active = other === row;
      other.element.classList.toggle("bp_relation_item_active", other === row);
    });
    const renderOptions = { hydrate: false, renderMath: false };
    view.surface.replaceBody({
      heading: row.title,
      source: row.element,
      html: row.previewKey
        ? loadingHtml
        : previewUtils.previewMessageHtml(relationPreviewDiagnosticOptions(
            "This block has no rendered preview."
          )),
      renderOptions: renderOptions
    });
    followRowLink(row);
    showRowMarks(row);
    if (!row.previewKey) return;
    await previewUtils.renderPreviewIntoSurface(view.surface, row.previewKey, {
      heading: row.title,
      renderOptions: {},
      loadingRenderOptions: renderOptions,
      diagnosticRenderOptions: renderOptions,
      shouldRender: function () { return token === requestToken && isOpen(); },
      fallbackDiagnostic: relationPreviewDiagnosticOptions(),
      semanticOnlyDiagnostic: relationPreviewDiagnosticOptions(
        "This block has no rendered preview."
      ),
      exceptionDiagnostic: relationPreviewDiagnosticOptions(
        "The preview cache content could not be loaded. Refresh the page, or rebuild the site if this persists."
      )
    });
  }

  function onOutsidePointer(ev) {
    if (!withinPopup(ev.target)) close();
  }

  function onKeydown(ev) {
    if (ev.key === "Escape") close();
  }

  // The popup is placed outside the page flow, so a keyboard user is taken into it:
  // to its first listed row, or, when a one-row popup hides its list, to the preview
  // heading's link, or else to its close button.
  function focusPopup() {
    const target = [
      ".bp_relation_item:not(.bp_relation_item_current) > a.bp_relation_target",
      "a.bp_relation_preview_label[href]",
      ".bp_preview_panel_close"
    ].map(function (selector) { return view.panel.querySelector(selector); })
      .find(function (node) { return node instanceof HTMLElement && node.getClientRects().length > 0; });
    if (target) target.focus();
  }

  // A popup listing rows fits its rows and its first preview, then keeps that height
  // while open: hovering a row swaps the preview, and a panel opened above its chip
  // that resized with it would move every row under the pointer. A taller preview
  // scrolls instead.
  async function fitHeight(rendered) {
    if (rows.length < 2) return rendered;
    view.panel.style.height = "";
    await rendered;
    if (!isOpen() || view.panel.style.height) return;
    view.panel.style.height = view.panel.getBoundingClientRect().height + "px";
    if (!inSlide) view.surface.position(chip);
  }

  function open(pin) {
    cancelHide();
    if (!view) view = buildView();
    if (pin) pinned = true;
    view.surface.setBehavior({ mode: pinned ? "pinned" : mode, placement: "anchored" });
    if (isOpen()) return;
    view.panel.hidden = false;
    if (!inSlide) view.surface.position(chip);
    chip.setAttribute("aria-expanded", "true");
    wrap.classList.add("bp_relation_wrap_open");
    document.addEventListener("pointerdown", onOutsidePointer, true);
    document.addEventListener("keydown", onKeydown);
    fitHeight(activate(selectedRow()));
  }

  function close() {
    cancelHide();
    pinned = false;
    requestToken += 1;
    if (!isOpen()) return;
    // Closing with focus inside the popup returns focus to its chip.
    const hadFocus = view.panel.contains(document.activeElement);
    view.panel.hidden = true;
    view.surface.setBehavior({ mode: mode, placement: "anchored" });
    if (!inSlide) view.surface.position(null);
    chip.setAttribute("aria-expanded", "false");
    wrap.classList.remove("bp_relation_wrap_open");
    document.removeEventListener("pointerdown", onOutsidePointer, true);
    document.removeEventListener("keydown", onKeydown);
    if (hadFocus) chip.focus();
  }

  chip.addEventListener("click", function (ev) {
    ev.preventDefault();
    if (isOpen() && pinned) {
      close();
    } else {
      open(true);
      // A click from Enter or Space has no pointer position: `detail` is 0.
      if (ev.detail === 0) focusPopup();
    }
  });
  if (mode === "hover") {
    chip.addEventListener("mouseenter", function () { open(false); });
    chip.addEventListener("mouseleave", scheduleHide);
  }
}

export function bindAllRelationPanels(previewUtils, root) {
  if (!(root instanceof Element || root instanceof Document)) return;
  root.querySelectorAll(".bp_relation_wrap").forEach(function (wrap) {
    bindRelationPanel(previewUtils, wrap);
  });
}

export function startRelationPanels(previewUtils) {
  previewUtils.registerPreviewHydrator("relationPanel", function (root) {
    bindAllRelationPanels(previewUtils, root);
  });
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", function () {
      bindAllRelationPanels(previewUtils, document);
    });
  } else {
    bindAllRelationPanels(previewUtils, document);
  }
}

export const relationPanelRuntime = {
  relationPreviewDiagnosticOptions,
  bindRelationPanel,
  bindAllRelationPanels,
  startRelationPanels
};

export default relationPanelRuntime;
