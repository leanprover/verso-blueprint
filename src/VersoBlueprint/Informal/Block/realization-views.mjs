// Realization views: a card shows the realizations of one language at a time.
//
// Lean renders every view (`RealizationsSection.switcher` and `viewPanels`): the
// heading's switcher holds a mark per other view and a menu template, and each other
// view has a hidden part after the card. This module only shows and hides them.
//
// The default view is the document's (Lean): the card exactly as without views.
// Another view keeps the block's prose, hides the Lean code and the realizations
// table, shows that view's part, names the view in the heading, and adds a banner
// leading back. A card switches alone from its menu; the page control, or "Use this
// view on every card", switches every card, and the browser remembers that choice.
// On a narrow screen the menu gives way to a row of the card's views under its
// heading, each with its status, so the choice and its consequence read together.
//
// A node without a realization in the page's view says so instead of falling back,
// except under an informal view (prose): every block is its own text, so a card
// without a linked prose realization shows its text and hides only its Lean code.

import { fillRealizationContent, openRealizationPopup } from "./realization-popups.mjs";
import { rejoinBlockParts } from "./block-parts.mjs";

const storageKey = "verso-blueprint:realization-view";
const partSelector = ".bp_wrapper[data-bp-owner]";
const viewHidden = "data-bp-view-hidden";

let defaultView = "";
let defaultName = "";
let pageView = "";
const overrides = new Map();
const cards = new Map();
const names = new Map();
let bar = null;
let previews = null;
const informal = new Set();

function readStored() {
  try {
    return window.localStorage.getItem(storageKey) || "";
  } catch (_err) {
    return "";
  }
}

function writeStored(view) {
  try {
    if (view) window.localStorage.setItem(storageKey, view);
    else window.localStorage.removeItem(storageKey);
  } catch (_err) {
    // A page without storage still switches; it just forgets.
  }
}

function outsidePanels(element) {
  return !element.closest(".bp_preview_panel");
}

function isStatement(part) {
  return !part.matches(".bp_kind_proof_wrapper, .bp_code_panel_wrapper, .bp_realizations_wrapper, " +
    ".bp_realization_view_wrapper, .bp_view_missing_wrapper") &&
    !!part.querySelector(":scope > .bp_heading, :scope > summary.bp_heading");
}

function readChoices(switcher) {
  const template = switcher && switcher.querySelector("template[data-bp-view-menu]");
  if (!(template instanceof HTMLTemplateElement)) return [];
  return Array.from(template.content.querySelectorAll("[data-bp-view-choice]")).map(function (item) {
    return {
      language: item.getAttribute("data-bp-view-choice") || "",
      name: item.getAttribute("data-bp-view-name") || "",
      symbol: item.getAttribute("data-bp-view-symbol") || "",
      status: item.getAttribute("data-bp-view-status") || "",
      statusText: item.getAttribute("data-bp-view-status-text") || "",
      informal: item.hasAttribute("data-bp-view-informal")
    };
  });
}

function viewName(language) {
  return names.get(language) || language;
}

function cardView(card) {
  return overrides.get(card.owner) || pageView || defaultView;
}

function cardParts(card) {
  return Array.from(document.querySelectorAll(partSelector)).filter(function (part) {
    return part.getAttribute("data-bp-owner") === card.owner && outsidePanels(part);
  });
}

function setViewHidden(element, hidden) {
  if (!(element instanceof Element)) return;
  if (hidden) element.setAttribute(viewHidden, "");
  else element.removeAttribute(viewHidden);
}

function extrasOf(card) {
  return card.statement.querySelector(":scope > .bp_heading .bp_extras");
}

function setMissingMark(card, view) {
  const extras = extrasOf(card);
  let mark = card.statement.querySelector(".bp_view_mark_missing");
  if (!view) {
    if (mark) mark.remove();
    return;
  }
  if (!mark) {
    mark = document.createElement("span");
    mark.className = "bp_view_mark bp_view_mark_missing";
    // Where the Lean mark sits, which the view hides.
    const codeSlot = extras && extras.querySelector(":scope > .bp_extra_slot_code");
    if (card.switcher) card.switcher.prepend(mark);
    else if (codeSlot) codeSlot.append(mark);
    else if (extras) extras.append(mark);
    else card.statement.querySelector(".bp_heading").append(mark);
  }
  mark.title = "This node has no " + viewName(view) + " realization";
  mark.replaceChildren();
  const symbol = document.createElement("span");
  symbol.className = "bp_view_mark_symbol";
  symbol.setAttribute("aria-hidden", "true");
  symbol.textContent = "–";
  mark.append(symbol, document.createTextNode(" no " + viewName(view)));
}

function backButton(card, label) {
  const button = document.createElement("button");
  button.type = "button";
  button.className = "bp_view_back";
  button.textContent = label;
  button.addEventListener("click", function () { chooseCardView(card, defaultView); });
  return button;
}

function setBanner(card, view) {
  let banner = card.statement.querySelector(":scope > .bp_view_banner");
  if (!view) {
    if (banner) banner.remove();
    return;
  }
  if (!banner) {
    banner = document.createElement("div");
    banner.className = "bp_view_banner";
    banner.setAttribute("role", "status");
    const above = card.segments ||
      card.statement.querySelector(":scope > .bp_heading, :scope > summary.bp_heading");
    if (above) above.after(banner); else card.statement.prepend(banner);
  }
  const text = document.createElement("span");
  text.textContent = "Viewing the " + viewName(view) + " realization. This document shows " +
    defaultName + " by default.";
  banner.replaceChildren(text, backButton(card, "Back to " + defaultName));
}

function setMissingNotice(card, parts, view) {
  let notice = parts.find(function (part) { return part.classList.contains("bp_view_missing_wrapper"); });
  if (!view) {
    if (notice) notice.remove();
    return;
  }
  if (!notice) {
    notice = document.createElement("div");
    notice.className = "bp_wrapper bp_view_missing_wrapper";
    notice.setAttribute("data-bp-owner", card.owner);
    const shownParts = parts.filter(function (part) { return !part.hidden; });
    (shownParts[shownParts.length - 1] || card.statement).after(notice);
  }
  const text = document.createElement("span");
  text.className = "bp_view_missing_text";
  text.textContent = "This node has no " + viewName(view) + " realization.";
  notice.replaceChildren(text, backButton(card, "Show " + defaultName + " here"));
}

function applyCard(card) {
  const view = cardView(card);
  const offered = view === defaultView || informal.has(view) ||
    card.choices.some(function (c) { return c.language === view; });
  const parts = cardParts(card);
  for (const part of parts) {
    if (part.classList.contains("bp_code_panel_wrapper")) setViewHidden(part, view !== "lean");
    if (part.classList.contains("bp_realizations_wrapper")) setViewHidden(part, view !== defaultView);
    if (part.hasAttribute("data-bp-view-panel")) {
      part.hidden = !(offered && part.getAttribute("data-bp-view-panel") === view);
      // Content loads the first time its view shows.
      if (!part.hidden && !part.hasAttribute("data-bp-view-filled")) {
        part.setAttribute("data-bp-view-filled", "");
        fillRealizationContent(previews, part);
      }
    }
  }
  setViewHidden(card.statement.querySelector(":scope > .bp_heading .bp_extra_slot_code > .bp_code_summary_preview_root"),
    view !== "lean");
  if (card.segments) {
    card.segments.querySelectorAll("[data-bp-view-choice]").forEach(function (segment) {
      segment.setAttribute("aria-checked", String(segment.getAttribute("data-bp-view-choice") === view));
    });
    syncRadioTabStops(card.segments);
  }
  if (card.switcher) {
    card.switcher.querySelectorAll("[data-bp-view-mark]").forEach(function (mark) {
      mark.hidden = mark.getAttribute("data-bp-view-mark") !== view;
    });
    card.switcher.toggleAttribute("data-bp-view-switched", view !== defaultView);
  }
  setMissingMark(card, offered ? "" : view);
  // The page control announces a page-wide view; a banner marks a card switched alone.
  setBanner(card, offered && view !== defaultView && view !== (pageView || defaultView) ? view : "");
  setMissingNotice(card, parts, offered ? "" : view);
  for (const part of cardParts(card)) {
    if (view === defaultView) part.removeAttribute("data-bp-view");
    else part.setAttribute("data-bp-view", view);
  }
}

function applyAll() {
  cards.forEach(applyCard);
  rejoinBlockParts(document);
  renderBar();
}

function chooseCardView(card, view) {
  if (view === (pageView || defaultView)) overrides.delete(card.owner);
  else overrides.set(card.owner, view);
  applyCard(card);
  rejoinBlockParts(document);
}

function setPageView(view) {
  pageView = view === defaultView ? "" : view;
  overrides.clear();
  writeStored(pageView);
  applyAll();
}

// The card's menu, in the shared preview panel shell.
function bindSwitcher(previewUtils, card) {
  const button = card.switcher.querySelector(".bp_view_switcher_button");
  const template = card.switcher.querySelector("template[data-bp-view-menu]");
  if (!(button instanceof HTMLButtonElement) || !(template instanceof HTMLTemplateElement)) return;
  let menu = null;

  function items() {
    return Array.from(menu.panel.querySelectorAll("[data-bp-view-choice]"));
  }

  function build() {
    const panel = previewUtils.createPreviewPanel({
      roleClass: "bp_view_menu_panel",
      eyebrow: "View this card as",
      mode: "pinned",
      placement: "anchored",
      closeLabel: "Close view menu",
      parent: document.body
    });
    const titleSlot = panel.querySelector(".bp_preview_panel_title");
    const titleRow = card.statement.querySelector(".bp_heading_title_row");
    if (titleSlot) {
      titleSlot.textContent = titleRow instanceof HTMLElement ? titleRow.innerText.trim() : card.owner;
    }
    const body = panel.querySelector(".bp_preview_panel_body");
    body.appendChild(template.content.cloneNode(true));
    const surface = previewUtils.createPreviewSurface({
      panel: panel,
      defaults: { mode: "pinned", placement: "anchored" },
      onClose: close
    });
    const built = { panel: panel, surface: surface };
    menu = built;
    items().forEach(function (item) {
      item.addEventListener("click", function () {
        const view = item.getAttribute("data-bp-view-choice") || defaultView;
        const everywhere = panel.querySelector("input[data-bp-view-everywhere]");
        close();
        if (everywhere instanceof HTMLInputElement && everywhere.checked) setPageView(view);
        else chooseCardView(card, view);
        button.focus();
      });
    });
    const everywhere = panel.querySelector("input[data-bp-view-everywhere]");
    if (everywhere instanceof HTMLInputElement) {
      everywhere.addEventListener("change", function () {
        setPageView(everywhere.checked ? cardView(card) : defaultView);
      });
    }
    panel.addEventListener("keydown", function (ev) {
      const list = items();
      const at = list.indexOf(document.activeElement);
      if (ev.key === "ArrowDown" || ev.key === "ArrowUp") {
        ev.preventDefault();
        const step = ev.key === "ArrowDown" ? 1 : -1;
        list[(at + step + list.length) % list.length].focus();
      }
    });
    return built;
  }

  function isOpen() {
    return !!menu && !menu.panel.hidden;
  }

  function onOutsidePointer(ev) {
    const target = ev.target;
    if (!(target instanceof Node)) return;
    if (button.contains(target) || menu.panel.contains(target)) return;
    close();
  }

  function onKeydown(ev) {
    if (ev.key !== "Escape") return;
    close();
    button.focus();
  }

  function open() {
    if (!menu) build();
    const view = cardView(card);
    items().forEach(function (item) {
      item.setAttribute("aria-checked", String(item.getAttribute("data-bp-view-choice") === view));
    });
    const everywhere = menu.panel.querySelector("input[data-bp-view-everywhere]");
    if (everywhere instanceof HTMLInputElement) everywhere.checked = !!pageView && pageView === view;
    menu.surface.setBehavior({ mode: "pinned", placement: "anchored" });
    menu.panel.hidden = false;
    menu.surface.position(button);
    button.setAttribute("aria-expanded", "true");
    document.addEventListener("pointerdown", onOutsidePointer, true);
    document.addEventListener("keydown", onKeydown);
    const current = items().find(function (item) { return item.getAttribute("aria-checked") === "true"; });
    (current || items()[0]).focus();
  }

  function close() {
    if (!isOpen()) return;
    menu.panel.hidden = true;
    menu.surface.position(null);
    button.setAttribute("aria-expanded", "false");
    document.removeEventListener("pointerdown", onOutsidePointer, true);
    document.removeEventListener("keydown", onKeydown);
  }

  button.addEventListener("click", function (ev) {
    ev.preventDefault();
    if (isOpen()) close(); else open();
  });
}

// A row of radio buttons: one tab stop, on the checked button, and arrow keys
// that choose the next or previous one, as a radio group does.
function syncRadioTabStops(group) {
  const radios = Array.from(group.querySelectorAll('[role="radio"]'));
  const checked = radios.find(function (radio) { return radio.getAttribute("aria-checked") === "true"; }) || radios[0];
  radios.forEach(function (radio) { radio.tabIndex = radio === checked ? 0 : -1; });
}

function bindRadioKeys(group) {
  group.addEventListener("keydown", function (ev) {
    const steps = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 };
    if (!(ev.key in steps) && ev.key !== "Home" && ev.key !== "End") return;
    const radios = Array.from(group.querySelectorAll('[role="radio"]'));
    const index = radios.findIndex(function (radio) { return radio === document.activeElement; });
    if (index < 0) return;
    ev.preventDefault();
    const next = ev.key === "Home" ? 0 : ev.key === "End" ? radios.length - 1
      : (index + steps[ev.key] + radios.length) % radios.length;
    radios[next].click();
    // Choosing can rebuild the buttons, so focus whichever is checked now.
    const checked = group.querySelector('[role="radio"][aria-checked="true"]');
    if (checked instanceof HTMLElement) checked.focus();
  });
}

// The narrow-screen row of views, built from the menu's choices; CSS shows it
// instead of the menu button below the narrow breakpoint.
function buildSegments(card) {
  const heading = card.statement.querySelector(":scope > .bp_heading, :scope > summary.bp_heading");
  if (!heading || card.choices.length < 2) return null;
  const titleRow = card.statement.querySelector(".bp_heading_title_row");
  const title = titleRow instanceof HTMLElement ? titleRow.innerText.trim() : card.owner;
  const row = document.createElement("div");
  row.className = "bp_view_segments";
  row.setAttribute("role", "radiogroup");
  row.setAttribute("aria-label", "View " + title + " as");
  for (const choice of card.choices) {
    const segment = document.createElement("button");
    segment.type = "button";
    segment.setAttribute("role", "radio");
    segment.setAttribute("aria-checked", "false");
    segment.setAttribute("data-bp-view-choice", choice.language);
    const name = document.createElement("span");
    name.className = "bp_view_segment_name";
    name.textContent = choice.name;
    const status = document.createElement("span");
    status.className = "bp_view_segment_status bp_realization_status_" + choice.status;
    status.textContent = choice.symbol + " " + choice.statusText;
    segment.append(name, status);
    segment.addEventListener("click", function () { chooseCardView(card, choice.language); });
    row.append(segment);
  }
  heading.after(row);
  bindRadioKeys(row);
  return row;
}

// Controls inside a card's view parts: other views, and links opening comparisons.
function bindViewParts(card) {
  for (const part of cardParts(card)) {
    if (!part.hasAttribute("data-bp-view-panel")) continue;
    part.querySelectorAll("button[data-bp-view-choice]").forEach(function (button) {
      button.addEventListener("click", function () {
        chooseCardView(card, button.getAttribute("data-bp-view-choice") || defaultView);
      });
    });
    part.querySelectorAll("button[data-bp-popup-opens]").forEach(function (button) {
      button.addEventListener("click", function () {
        openRealizationPopup(button.getAttribute("data-bp-popup-opens") || "", button);
      });
    });
  }
}

// Languages any card on the page offers, the default first.
function pageViews() {
  const views = [defaultView];
  cards.forEach(function (card) {
    for (const choice of card.choices) {
      if (!views.includes(choice.language)) views.push(choice.language);
    }
  });
  return views;
}

function summaryText(view) {
  const counts = new Map();
  let missing = 0;
  cards.forEach(function (card) {
    const choice = card.choices.find(function (c) { return c.language === view; });
    if (!choice) {
      if (!informal.has(view)) missing += 1;
      return;
    }
    const key = choice.symbol + " " + choice.statusText.replace(/^(statement|proof) /, "");
    counts.set(key, (counts.get(key) || 0) + 1);
  });
  const parts = [];
  counts.forEach(function (count, key) { parts.push(key.replace(" ", " " + count + " ")); });
  if (missing > 0) {
    parts.push("– " + missing + (missing === 1 ? " node" : " nodes") + " without a " + viewName(view) +
      " realization");
  }
  return parts;
}

function renderBar() {
  if (!bar) return;
  const views = pageViews();
  const current = pageView || defaultView;
  const control = bar.querySelector(".bp_view_bar_control");
  control.querySelectorAll("button").forEach(function (button) { button.remove(); });
  for (const view of views) {
    const button = document.createElement("button");
    button.type = "button";
    button.setAttribute("role", "radio");
    button.setAttribute("aria-checked", String(view === current));
    button.textContent = viewName(view);
    button.addEventListener("click", function () { setPageView(view); });
    control.append(button);
  }
  syncRadioTabStops(control);
  const summary = bar.querySelector(".bp_view_bar_summary");
  if (!pageView) {
    summary.hidden = true;
    summary.replaceChildren();
    return;
  }
  summary.hidden = false;
  const lead = document.createElement("strong");
  lead.textContent = "This page as its " + viewName(pageView) + " realizations";
  const items = summaryText(pageView).map(function (text) {
    const item = document.createElement("span");
    item.textContent = text;
    return item;
  });
  const note = document.createElement("span");
  note.className = "bp_view_bar_note";
  note.textContent = "Your choice. Default: " + defaultName + ".";
  const reset = document.createElement("button");
  reset.type = "button";
  reset.className = "bp_view_back";
  reset.textContent = "Reset";
  reset.addEventListener("click", function () { setPageView(defaultView); });
  summary.replaceChildren(lead, ...items, note, reset);
}

function buildBar() {
  const main = document.querySelector("main");
  if (!main) return null;
  const element = document.createElement("div");
  element.className = "bp_view_bar";
  element.setAttribute("role", "region");
  element.setAttribute("aria-label", "Realization view");
  const control = document.createElement("div");
  control.className = "bp_view_bar_control";
  control.setAttribute("role", "radiogroup");
  control.setAttribute("aria-label", "View this page as");
  const label = document.createElement("span");
  label.className = "bp_view_bar_label";
  label.textContent = "View as";
  control.append(label);
  bindRadioKeys(control);
  const summary = document.createElement("p");
  summary.className = "bp_view_bar_summary";
  summary.hidden = true;
  element.append(control, summary);
  const title = main.querySelector("section > h1");
  if (title) title.after(element);
  else main.prepend(element);
  return element;
}

export function startRealizationViews(previewUtils) {
  function start() {
    previews = previewUtils;
    const switchers = Array.from(document.querySelectorAll("[data-bp-view-switcher]")).filter(outsidePanels);
    if (switchers.length === 0) return;
    defaultView = switchers[0].getAttribute("data-bp-view-default") || "lean";
    defaultName = switchers[0].getAttribute("data-bp-view-default-name") || defaultView;
    names.set(defaultView, defaultName);
    document.querySelectorAll(partSelector).forEach(function (part) {
      if (!outsidePanels(part) || !isStatement(part)) return;
      const owner = part.getAttribute("data-bp-owner") || "";
      if (!owner || cards.has(owner)) return;
      const switcher = part.querySelector(":scope > .bp_heading [data-bp-view-switcher]");
      const choices = readChoices(switcher);
      for (const choice of choices) {
        names.set(choice.language, choice.name);
        if (choice.informal) informal.add(choice.language);
      }
      cards.set(owner, { owner: owner, statement: part, switcher: switcher, choices: choices, segments: null });
    });
    cards.forEach(function (card) {
      if (card.switcher) {
        bindSwitcher(previewUtils, card);
        card.segments = buildSegments(card);
      }
      bindViewParts(card);
    });
    bar = buildBar();
    const stored = readStored();
    if (stored && pageViews().includes(stored)) pageView = stored === defaultView ? "" : stored;
    applyAll();
  }
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start);
  } else {
    start();
  }
}

export default { startRealizationViews };
