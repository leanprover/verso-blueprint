import * as graphRuntimeCoreModule from "./graph-runtime-core.mjs";
import { encodeGraphKey } from "./graph-runtime-id.mjs";
import {
  getGraphData,
  decodeGraphData
} from "../blueprint-graph-core.mjs";

const {
  debounce,
  normalizeGraphOptions,
  graphBoolAttr,
  graphPackAttr,
  graphOptionsKey,
  graphLayoutMode,
  readPreviewBehaviorDefaults,
  layoutGraphCanvas,
  load,
  graphNodeLabel,
  graphNodeId,
  ensureGraphBlockState,
  rememberGraphLayoutMeasurements,
  resizeRenderedGraphToCanvas,
  resetGraphvizForVariant
} = graphRuntimeCoreModule;

function dotWithGraphAttribute(dot, name, value) {
  const source = String(dot || "");
  if (!source) return "";
  const attrPattern = new RegExp("(^\\s*" + name + "\\s*=\\s*)([^;]+)(\\s*;)", "mi");
  if (attrPattern.test(source)) {
    return source.replace(attrPattern, "$1" + value + "$3");
  }
  const openBrace = source.indexOf("{");
  if (openBrace < 0) return source;
  return source.slice(0, openBrace + 1) + "\n    " + name + "=" + value + ";" + source.slice(openBrace + 1);
}

function dotWithGraphOptions(dot, options) {
  const source = String(dot || "").trim();
  if (!source) return "";
  const normalized = normalizeGraphOptions(options);
  let updated = dotWithGraphAttribute(source, "rankdir", normalized.direction);
  updated = dotWithGraphAttribute(updated, "pack", graphPackAttr(normalized.pack));
  return updated;
}

function dotHasClusters(dot) {
  return /^\s*subgraph\s+"cluster_[^"]*"\s*\{/m.test(String(dot || ""));
}

function dotWithoutClusters(dot) {
  const lines = String(dot || "").split("\n");
  const out = [];
  let clusterDepth = 0;
  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    const trimmed = line.trim();
    if (/^subgraph\s+"cluster_[^"]*"\s*\{$/.test(trimmed)) {
      clusterDepth += 1;
      continue;
    }
    if (clusterDepth > 0) {
      if (trimmed === "}") {
        clusterDepth -= 1;
        continue;
      }
      if (/^(?:label|style|color|penwidth)=.*;$/.test(trimmed)) {
        continue;
      }
      out.push("  " + trimmed);
      continue;
    }
    out.push(line);
  }
  return out.join("\n");
}

function dotWithoutTransitiveEdges(dot) {
  return String(dot || "")
    .split("\n")
    .filter(function (line) { return !/\bclass="bp_graph_edge_transitive"/.test(line); })
    .join("\n");
}

function dotForVariantOptions(variant, options) {
  if (!variant || typeof variant !== "object") return "";
  const normalized = normalizeGraphOptions(options);
  let dot = dotWithGraphOptions(variant.dot, normalized);
  if (!normalized.cluster && dotHasClusters(dot)) {
    dot = dotWithoutClusters(dot);
  }
  if (normalized.transitiveReduction) {
    dot = dotWithoutTransitiveEdges(dot);
  }
  return dot;
}

// Runtime graph-data rendering consumes Lean-computed variants from public GraphData,
// then feeds the generated block into the same initializer used by page graphs.
let runtimeGraphIdCounter = 0;

function graphOptionsFromRenderOptions(options, variants) {
  const opts = options && typeof options === "object" ? options : {};
  const rawOptions =
    opts.graphOptions && typeof opts.graphOptions === "object"
      ? opts.graphOptions
      : variants[0] && variants[0].options;
  return normalizeGraphOptions(rawOptions);
}

function createEl(doc, tagName, attrs, text) {
  const el = doc.createElement(tagName);
  Object.entries(attrs || {}).forEach(function (entry) {
    const name = entry[0];
    const value = entry[1];
    if (value === null || typeof value === "undefined" || value === false) return;
    if (value === true) {
      el.setAttribute(name, name);
    } else {
      el.setAttribute(name, String(value));
    }
  });
  if (typeof text === "string") el.textContent = text;
  return el;
}

function appendSelectOption(doc, select, value, label, selected) {
  const option = createEl(doc, "option", { value: value }, label);
  if (selected) option.selected = true;
  select.appendChild(option);
  return option;
}

function appendJsonScript(doc, parent, className, value) {
  const script = createEl(doc, "script", {
    type: "application/json",
    class: className
  });
  script.textContent = JSON.stringify(value || null);
  parent.appendChild(script);
  return script;
}

function graphControlId(encodedKey, suffix) {
  runtimeGraphIdCounter += 1;
  // ASCII digits and the doubled hyphen compose with the encoded graph key.
  return "bp-runtime-graph-" + encodedKey + "--" + runtimeGraphIdCounter + suffix;
}

function createLegendSection(doc, legend) {
  const section = createEl(doc, "div", {
    class: "bp_graph_legend",
    "data-bp-legend-kind": legend.kind,
    hidden: legend.kind !== "full"
  });
  section.appendChild(createEl(doc, "p", { class: "bp_graph_legend_note" }, legend.note));
  for (const group of legend.groups) {
    const body = createEl(doc, "section", { class: "bp_graph_legend_group" });
    const header = createEl(doc, "div", { class: "bp_graph_legend_group_header" });
    header.appendChild(createEl(doc, "span", { class: "bp_graph_legend_group_title" }, group.title));
    if (group.summary != null) {
      header.appendChild(createEl(doc, "p", { class: "bp_graph_legend_group_summary" }, group.summary));
    }
    body.appendChild(header);
    const items = createEl(doc, "div", { class: "bp_graph_legend_items" });
    for (const item of group.items) {
      const label = createEl(doc, "span", { class: "bp_graph_legend_item" });
      if (item.swatch) {
        const swatch = createEl(doc, "span", { class: "bp_graph_legend_swatch" });
        swatch.style.backgroundColor = item.swatch.background;
        swatch.style.borderColor = item.swatch.borderColor;
        swatch.style.borderWidth = String(item.swatch.borderWidth) + "px";
        swatch.style.borderStyle = item.swatch.borderStyle;
        swatch.style.borderRadius = item.swatch.borderRadius;
        label.appendChild(swatch);
      }
      label.appendChild(doc.createTextNode(item.label));
      items.appendChild(label);
    }
    body.appendChild(items);
    section.appendChild(body);
  }
  return section;
}

export async function createGraphBlock(graphData, options) {
  const opts = options && typeof options === "object" ? options : {};
  const data = decodeGraphData(graphData);
  if (!data) return null;
  const encodedKey = await encodeGraphKey(data.key);
  const doc = opts.document && typeof opts.document.createElement === "function" ? opts.document : document;
  const variants = data.variants;
  const graphOptions = graphOptionsFromRenderOptions(opts, variants);
  const block = createEl(doc, "div", { class: "bp_graph_fullwidth", "data-bp-graph-source": "runtime" });
  if (opts.layout) block.setAttribute("data-bp-graph-layout", graphLayoutMode(block, opts));
  const graphViewSelectId = graphControlId(encodedKey, "--view");
  const graphDirectionSelectId = graphControlId(encodedKey, "--direction");
  const graphPackInputId = graphControlId(encodedKey, "--pack");
  const graphClusterInputId = graphControlId(encodedKey, "--cluster");
  const graphTransitiveReductionInputId = graphControlId(encodedKey, "--transitive-reduction");
  const graphPreviewModeSelectId = graphControlId(encodedKey, "--preview-mode");
  const graphPreviewPlacementSelectId = graphControlId(encodedKey, "--preview-placement");
  const graphLegendPanelId = graphControlId(encodedKey, "--legend");
  const graphOptionsPanelId = graphControlId(encodedKey, "--options");
  const previewMode = String(opts.previewMode || "pinned");
  const previewPlacement = String(opts.previewPlacement || "docked");

  const controls = createEl(doc, "div", { class: "bp_graph_controls" });
  const primary = createEl(doc, "div", { class: "bp_graph_controls_primary" });
  primary.appendChild(createEl(doc, "button", {
    type: "button",
    class: "bp_graph_controls_button bp_graph_legend_button",
    "aria-haspopup": "dialog",
    "aria-expanded": "false",
    "aria-controls": graphLegendPanelId
  }, "Legend"));
  primary.appendChild(createEl(doc, "label", { class: "bp_graph_controls_label", for: graphViewSelectId }, "View"));
  const viewSelect = createEl(doc, "select", { id: graphViewSelectId, class: "bp_graph_controls_select bp_graph_view_select" });
  variants.forEach(function (variant, index) {
    appendSelectOption(doc, viewSelect, variant.key, variant.label || variant.key, index === 0);
  });
  primary.appendChild(viewSelect);
  controls.appendChild(primary);
  const actions = createEl(doc, "div", { class: "bp_graph_controls_actions" });
  actions.appendChild(createEl(doc, "button", {
    type: "button",
    class: "bp_graph_controls_button bp_graph_options_button",
    "aria-haspopup": "dialog",
    "aria-expanded": "false",
    "aria-controls": graphOptionsPanelId
  }, "Graph options"));
  controls.appendChild(actions);
  block.appendChild(controls);

  const legendPopover = createEl(doc, "div", { id: graphLegendPanelId, class: "bp_graph_legend_popover", hidden: true });
  const legendHeader = createEl(doc, "div", { class: "bp_graph_legend_popover_header" });
  legendHeader.appendChild(createEl(doc, "span", { class: "bp_graph_legend_popover_title" }, "Legend"));
  legendHeader.appendChild(createEl(doc, "button", { type: "button", class: "bp_graph_legend_popover_close", "aria-label": "Close legend" }, "Close"));
  legendPopover.appendChild(legendHeader);
  const legendBody = createEl(doc, "div", { class: "bp_graph_legend_popover_body" });
  for (const legend of data.legends) {
    legendBody.appendChild(createLegendSection(doc, legend));
  }
  legendPopover.appendChild(legendBody);
  block.appendChild(legendPopover);

  const optionsPopover = createEl(doc, "div", { id: graphOptionsPanelId, class: "bp_graph_options_popover", hidden: true });
  const optionsHeader = createEl(doc, "div", { class: "bp_graph_options_popover_header" });
  optionsHeader.appendChild(createEl(doc, "span", { class: "bp_graph_options_popover_title" }, "Graph options"));
  optionsHeader.appendChild(createEl(doc, "button", { type: "button", class: "bp_graph_options_popover_close", "aria-label": "Close graph options" }, "Close"));
  optionsPopover.appendChild(optionsHeader);
  const optionsBody = createEl(doc, "div", { class: "bp_graph_options_popover_body" });
  optionsBody.appendChild(createEl(doc, "label", { class: "bp_graph_controls_label", for: graphDirectionSelectId }, "Direction"));
  const directionSelect = createEl(doc, "select", {
    id: graphDirectionSelectId,
    class: "bp_graph_controls_select bp_graph_direction_select",
    "data-bp-graph-default-direction": graphOptions.direction
  });
  ["TB", "LR", "RL", "BT"].forEach(function (direction) {
    appendSelectOption(doc, directionSelect, direction, direction, direction === graphOptions.direction);
  });
  optionsBody.appendChild(directionSelect);
  const packLabel = createEl(doc, "label", { class: "bp_graph_option_toggle", for: graphPackInputId });
  const packInput = createEl(doc, "input", {
    id: graphPackInputId,
    type: "checkbox",
    class: "bp_graph_pack_input",
    "data-bp-graph-default-pack": graphPackAttr(graphOptions.pack),
    checked: graphOptions.pack
  });
  packInput.checked = !!graphOptions.pack;
  packLabel.appendChild(packInput);
  packLabel.appendChild(createEl(doc, "span", {}, "Pack disconnected components"));
  optionsBody.appendChild(packLabel);
  const clusterLabel = createEl(doc, "label", {
    class: "bp_graph_option_toggle bp_graph_cluster_toggle",
    for: graphClusterInputId
  });
  const clusterInput = createEl(doc, "input", {
    id: graphClusterInputId,
    type: "checkbox",
    class: "bp_graph_cluster_input",
    "data-bp-graph-default-cluster": graphBoolAttr(graphOptions.cluster, true),
    checked: graphOptions.cluster
  });
  clusterInput.checked = !!graphOptions.cluster;
  clusterLabel.appendChild(clusterInput);
  clusterLabel.appendChild(createEl(doc, "span", {}, "Group nodes in clusters"));
  optionsBody.appendChild(clusterLabel);
  const trLabel = createEl(doc, "label", {
    class: "bp_graph_option_toggle",
    for: graphTransitiveReductionInputId
  });
  const trInput = createEl(doc, "input", {
    id: graphTransitiveReductionInputId,
    type: "checkbox",
    class: "bp_graph_transitive_reduction_input",
    "data-bp-graph-default-transitive-reduction": graphBoolAttr(graphOptions.transitiveReduction, false),
    checked: graphOptions.transitiveReduction
  });
  trInput.checked = !!graphOptions.transitiveReduction;
  trLabel.appendChild(trInput);
  trLabel.appendChild(createEl(doc, "span", {}, "Hide transitive edges"));
  optionsBody.appendChild(trLabel);
  optionsBody.appendChild(createEl(doc, "label", { class: "bp_graph_controls_label", for: graphPreviewModeSelectId }, "Preview"));
  const previewModeSelect = createEl(doc, "select", {
    id: graphPreviewModeSelectId,
    class: "bp_graph_controls_select bp_graph_preview_mode_select",
    "data-bp-graph-default-preview-mode": previewMode
  });
  appendSelectOption(doc, previewModeSelect, "pinned", "Click to pin", previewMode !== "hover");
  appendSelectOption(doc, previewModeSelect, "hover", "Hover", previewMode === "hover");
  optionsBody.appendChild(previewModeSelect);
  optionsBody.appendChild(createEl(doc, "label", { class: "bp_graph_controls_label", for: graphPreviewPlacementSelectId }, "Position"));
  const previewPlacementSelect = createEl(doc, "select", {
    id: graphPreviewPlacementSelectId,
    class: "bp_graph_controls_select bp_graph_preview_placement_select",
    "data-bp-graph-default-preview-placement": previewPlacement
  });
  appendSelectOption(doc, previewPlacementSelect, "docked", "Docked", previewPlacement !== "anchored");
  appendSelectOption(doc, previewPlacementSelect, "anchored", "Near node", previewPlacement === "anchored");
  optionsBody.appendChild(previewPlacementSelect);
  optionsPopover.appendChild(optionsBody);
  block.appendChild(optionsPopover);

  const canvas = createEl(doc, "div", {
    class: "bp_graph_canvas",
    "data-bp-graph-direction": graphOptions.direction,
    "data-bp-graph-pack": graphPackAttr(graphOptions.pack),
    "data-bp-graph-cluster": graphBoolAttr(graphOptions.cluster, true),
    "data-bp-graph-transitive-reduction": graphBoolAttr(graphOptions.transitiveReduction, false)
  });
  appendJsonScript(doc, canvas, "bp-graph-data", Object.assign({}, data, { variants: variants }));
  block.appendChild(canvas);
  return block;
}

function readGraphNodeSvgHref(node) {
  if (!(node instanceof Element)) return "";
  const links = [];
  if (String(node.localName || "").toLowerCase() === "a") links.push(node);
  node.querySelectorAll("a").forEach(function (link) {
    links.push(link);
  });
  for (const link of links) {
    const href = (
      link.getAttribute("href") ||
      link.getAttribute("xlink:href") ||
      (link.getAttributeNS
        ? link.getAttributeNS("http://www.w3.org/1999/xlink", "href")
        : "") ||
      ""
    ).trim();
    if (href.length > 0) return href;
  }
  return "";
}

function graphDataNodeForPreview(graphData, label, previewKey) {
  if (!graphData || typeof graphData !== "object" || !Array.isArray(graphData.nodes)) return null;
  const normalizedLabel = String(label || "").trim();
  const normalizedPreviewKey = String(previewKey || "").trim();
  return graphData.nodes.find(function (node) {
    if (!node || typeof node !== "object") return false;
    const nodePreviewKey = typeof node.previewKey === "string" ? node.previewKey.trim() : "";
    const nodeLabel = typeof node.label === "string" ? node.label.trim() : "";
    const nodeDisplayLabel = typeof node.displayLabel === "string" ? node.displayLabel.trim() : "";
    return (
      (normalizedPreviewKey.length > 0 && nodePreviewKey === normalizedPreviewKey) ||
      (normalizedLabel.length > 0 && (nodeLabel === normalizedLabel || nodeDisplayLabel === normalizedLabel))
    );
  }) || null;
}

function graphPreviewHref(graphData, node, label, previewKey) {
  const svgHref = readGraphNodeSvgHref(node);
  if (svgHref.length > 0) return svgHref;
  const graphNode = graphDataNodeForPreview(graphData, label, previewKey);
  return graphNode && typeof graphNode.href === "string" ? graphNode.href.trim() : "";
}

function graphPreviewLinkTitle(graphData, label, previewKey) {
  const graphNode = graphDataNodeForPreview(graphData, label, previewKey);
  const graphTitle = graphNode && typeof graphNode.title === "string" ? graphNode.title.trim() : "";
  const normalizedLabel = String(label || "").trim();
  return graphTitle && normalizedLabel && graphTitle !== normalizedLabel ? normalizedLabel : "";
}

function graphPreviewHeading(graphData, label, previewKey) {
  const graphNode = graphDataNodeForPreview(graphData, label, previewKey);
  const graphTitle = graphNode && typeof graphNode.title === "string" ? graphNode.title.trim() : "";
  return graphTitle || String(label || "").trim();
}

function attachPreviewHandlers(previewUtils, graphBlock, graphContainer, previewController, previewKeyByNodeId) {
  if (!previewController) return;
  const graphState = ensureGraphBlockState(graphBlock);
  const previewKeys =
    previewKeyByNodeId instanceof Map ? previewKeyByNodeId : new Map();
  const svg = graphContainer.select("svg").node();
  if (!svg || !(svg instanceof SVGElement)) {
    previewController.hide();
    return;
  }
  if (previewKeys.size === 0) {
    previewController.hide();
    return;
  }
  // The surface chooses the preview's typed content or rendered fragment, and drops
  // a request that a later show or hide supersedes.
  const show = function (label, anchorNode) {
    const nodeId = anchorNode instanceof Element ? graphNodeId(anchorNode) : "";
    const previewKey = nodeId ? (previewKeys.get(nodeId) || "") : "";
    if (!previewKey) return;
    const anchor = anchorNode instanceof Element ? anchorNode : null;
    previewController.showPreview({
      previewKey,
      heading: graphPreviewHeading(graphState.graphData, label, previewKey),
      headingHref: graphPreviewHref(graphState.graphData, anchor, label, previewKey),
      headingTitle: graphPreviewLinkTitle(graphState.graphData, label, previewKey),
      anchor,
      onShown: function () { graphState.previewActiveNode = anchor; }
    });
  };
  const canPreviewNode = function (node) {
    if (!(node instanceof Element)) return false;
    const nodeId = graphNodeId(node);
    const previewKey = nodeId ? (previewKeys.get(nodeId) || "") : "";
    return !!previewKey;
  };
  svg.querySelectorAll("g.node").forEach(function (node) {
    if (!canPreviewNode(node)) return;
    node.style.cursor = "pointer";
    node.setAttribute("tabindex", "0");
    const titleNode = node.querySelector("title");
    if (titleNode) titleNode.remove();
    [node].concat(Array.from(node.querySelectorAll("*"))).forEach(function (el) {
      if (!(el instanceof Element)) return;
      if (el.hasAttribute("title")) el.removeAttribute("title");
      if (el.hasAttribute("xlink:title")) el.removeAttribute("xlink:title");
      if (el.removeAttributeNS) {
        el.removeAttributeNS("http://www.w3.org/1999/xlink", "title");
      }
    });
  });
  const showFromNode = function (node) {
    if (!(node instanceof Element) || !canPreviewNode(node)) return false;
    // Reselecting the visible node must supersede any other pending preview.
    const label = graphNodeLabel(node);
    show(label, node);
    return true;
  };
  previewController.bindTriggers({
    eventRoot: svg,
    eventRootBoundAttr: "data-bp-preview-bound",
    triggerSelector: "g.node",
    filterTrigger: canPreviewNode,
    show: showFromNode,
    hide: function () { previewController.hide(); },
    getActiveTrigger: function () { return graphState.previewActiveNode; },
    activateOnClick: true,
    activateOnKeydown: true,
    enterRequiresHover: true,
    bindEscape: false,
    bindWindow: false
  });
}

function attachVariantSelectors(graphContainer, variantsByKey, activeVariant, onSelect, onHover, onHoverLeave) {
  if (!activeVariant) return;
  const mapNodeTargets = function (entries) {
    const out = new Map();
    if (!Array.isArray(entries)) return out;
    entries.forEach(function (entry) {
      if (!Array.isArray(entry) || entry.length !== 2) return;
      const nodeId = String(entry[0] || "").trim();
      const nextKey = String(entry[1] || "").trim();
      if (!nodeId || !nextKey || !variantsByKey.has(nextKey)) return;
      out.set(nodeId, nextKey);
    });
    return out;
  };
  const selectVariantByNodeId = mapNodeTargets(activeVariant.selectOnNodeId);
  const hoverVariantByNodeId = mapNodeTargets(activeVariant.hoverOnNodeId);
  const svg = graphContainer.select("svg").node();
  if (!svg) return;
  const readVariantState = function () {
    const state = svg.__bpVariantState;
    if (state && state.selectVariantByNodeId instanceof Map && state.hoverVariantByNodeId instanceof Map) {
      return state;
    }
    return {
      selectVariantByNodeId: new Map(),
      hoverVariantByNodeId: new Map(),
      lastHoverNodeId: ""
    };
  };
  svg.__bpVariantState = {
    selectVariantByNodeId: selectVariantByNodeId,
    hoverVariantByNodeId: hoverVariantByNodeId,
    lastHoverNodeId: ""
  };

  const nodeSelectKey = function (node) {
    const id = graphNodeId(node);
    if (!id) return "";
    const state = readVariantState();
    return state.selectVariantByNodeId.get(id) || "";
  };
  const activateFromTarget = function (target, ev) {
    if (!(target instanceof Element)) return;
    const node = target.closest("g.node");
    if (!node) return;
    const nextKey = nodeSelectKey(node);
    if (!nextKey) return;
    if (ev) {
      ev.preventDefault();
      ev.stopPropagation();
    }
    onSelect(nextKey);
  };
  const hoverFromTarget = function (target) {
    if (!(target instanceof Element)) return;
    const node = target.closest("g.node");
    if (!node) return;
    const id = graphNodeId(node);
    if (!id) return;
    const state = readVariantState();
    const nextKey = state.hoverVariantByNodeId.get(id) || "";
    if (!nextKey || id === state.lastHoverNodeId) return;
    state.lastHoverNodeId = id;
    onHover(id, nextKey, node);
  };

  svg.querySelectorAll("g.node").forEach(function (node) {
    const selectKey = nodeSelectKey(node);
    const id = graphNodeId(node);
    const state = readVariantState();
    const hoverKey = id ? (state.hoverVariantByNodeId.get(id) || "") : "";
    if (!selectKey && !hoverKey) return;
    node.style.cursor = "pointer";
    node.setAttribute("tabindex", "0");
  });
  if (svg.getAttribute("data-bp-variant-bound") === "1") return;
  svg.setAttribute("data-bp-variant-bound", "1");
  svg.addEventListener("click", function (ev) {
    activateFromTarget(ev.target, ev);
  });
  svg.addEventListener("keydown", function (ev) {
    if (ev.key !== "Enter" && ev.key !== " ") return;
    activateFromTarget(ev.target, ev);
  });
  svg.addEventListener("mouseover", function (ev) {
    hoverFromTarget(ev.target);
  });
  svg.addEventListener("mouseleave", function () {
    const state = readVariantState();
    state.lastHoverNodeId = "";
    if (typeof onHoverLeave === "function") onHoverLeave();
  });
}

function syncLegend(graphBlock, activeKey) {
  const fullLegend = graphBlock.querySelector('.bp_graph_legend[data-bp-legend-kind="full"]');
  const groupLegend = graphBlock.querySelector('.bp_graph_legend[data-bp-legend-kind="group"]');
  const showGroupLegend = activeKey === "group";
  if (fullLegend) fullLegend.hidden = showGroupLegend;
  if (groupLegend) groupLegend.hidden = !showGroupLegend;
}

function bindGraphPopover(previewUtils, graphBlock, buttonSelector, panelSelector, closeSelector, boundAttr) {
  const triggerButton = graphBlock.querySelector(buttonSelector);
  const popoverPanel = graphBlock.querySelector(panelSelector);
  const popoverClose = popoverPanel
    ? popoverPanel.querySelector(closeSelector)
    : null;
  return previewUtils.bindAnchoredPopover({
    root: graphBlock,
    trigger: triggerButton,
    panel: popoverPanel,
    close: popoverClose,
    boundAttr: boundAttr,
    offset: 8,
    responsive: true
  });
}

function bindLegendPopover(previewUtils, graphBlock) {
  return bindGraphPopover(
    previewUtils,
    graphBlock,
    ".bp_graph_legend_button",
    ".bp_graph_legend_popover",
    ".bp_graph_legend_popover_close",
    "data-bp-legend-bound"
  );
}

function bindOptionsPopover(previewUtils, graphBlock) {
  return bindGraphPopover(
    previewUtils,
    graphBlock,
    ".bp_graph_options_button",
    ".bp_graph_options_popover",
    ".bp_graph_options_popover_close",
    "data-bp-options-bound"
  );
}

// Graph previews use the shared panel shell, built here so server-rendered and
// runtime-built graph blocks get the same panels.
function ensureGraphPreviewPanel(previewUtils, graphBlock, roleClass, closeLabel, behavior) {
  const existing = graphBlock.querySelector("." + roleClass);
  if (existing instanceof Element) return existing;
  return previewUtils.createPreviewPanel({
    document: graphBlock.ownerDocument,
    parent: graphBlock,
    roleClass: roleClass,
    closeLabel: closeLabel,
    mode: behavior.mode,
    placement: behavior.placement
  });
}

function selectDefault(select, attr, fallback) {
  if (!(select instanceof Element)) return fallback;
  return select.getAttribute(attr) || select.value || fallback;
}

export function initGraphBlock(previewUtils, graphBlock, options) {
      const opts = options && typeof options === "object" ? options : {};
      if (!(graphBlock instanceof Element)) return;
      const graphRoot = graphBlock.querySelector(".bp_graph_canvas");
      if (!graphRoot) return;
      if (opts.layout) {
        const layoutMode = graphLayoutMode(graphRoot, opts);
        graphBlock.setAttribute("data-bp-graph-layout", layoutMode);
        graphRoot.setAttribute("data-bp-graph-layout", layoutMode);
      }
      const graphContainer = d3.select(graphRoot);
      if (graphContainer.empty()) return;
      const graphState = ensureGraphBlockState(graphBlock);
      const existingController =
        graphState.controller && graphState.controller.__bpGraphController
          ? graphState.controller
          : (
            graphBlock.__bpGraphController &&
              graphBlock.__bpGraphController.__bpGraphController
              ? graphBlock.__bpGraphController
              : null
          );
      if (existingController) return existingController;
      const graphApiData = getGraphData(graphBlock);
      if (graphApiData) {
        graphState.graphData = graphApiData;
        graphBlock.__bpGraphData = graphApiData;
      }
      const selector = graphBlock.querySelector(".bp_graph_view_select");
      const directionSelector = graphBlock.querySelector(".bp_graph_direction_select");
      const packInput = graphBlock.querySelector(".bp_graph_pack_input");
      const clusterInput = graphBlock.querySelector(".bp_graph_cluster_input");
      const clusterToggle = graphBlock.querySelector(".bp_graph_cluster_toggle");
      const transitiveReductionInput = graphBlock.querySelector(".bp_graph_transitive_reduction_input");
      const previewModeSelector = graphBlock.querySelector(".bp_graph_preview_mode_select");
      const previewPlacementSelector = graphBlock.querySelector(".bp_graph_preview_placement_select");
      const previewPanelNode = ensureGraphPreviewPanel(
        previewUtils, graphBlock, "bp_graph_preview", "Close informal preview", {
          mode: selectDefault(previewModeSelector, "data-bp-graph-default-preview-mode", "pinned"),
          placement: selectDefault(previewPlacementSelector, "data-bp-graph-default-preview-placement", "docked")
        }
      );
      const previewPanelBehavior = readPreviewBehaviorDefaults(previewPanelNode, "pinned", "docked");
      let previewController = null;
      previewController = previewUtils.createPreviewSurface({
        panel: previewPanelNode,
        defaults: {
          mode: previewPanelBehavior.mode,
          placement: previewPanelBehavior.placement
        },
        onHide: function () {
          graphState.previewActiveNode = null;
        }
      });
      graphState.previewController = previewController;
      const readPreviewMode = function () {
        if (previewModeSelector) return previewModeSelector.value;
        if (previewController && previewController.behavior) return previewController.behavior.mode;
        return previewPanelBehavior.mode || "pinned";
      };
      const readPreviewPlacement = function () {
        if (previewPlacementSelector) return previewPlacementSelector.value;
        if (previewController && previewController.behavior) return previewController.behavior.placement;
        return previewPanelBehavior.placement || "docked";
      };
      const setPreviewBehavior = function (nextMode, nextPlacement, options) {
        const opts = options && typeof options === "object" ? options : {};
        const behavior = previewController
          ? previewController.setBehavior({ mode: nextMode, placement: nextPlacement })
          : {
            mode: nextMode || previewPanelBehavior.mode || "pinned",
            placement: nextPlacement || previewPanelBehavior.placement || "docked"
          };
        const mode = behavior.mode;
        const placement = behavior.placement;
        if (previewPanelNode && !previewController) {
          previewPanelNode.setAttribute("data-bp-preview-mode", mode);
          previewPanelNode.setAttribute("data-bp-preview-placement", placement);
        }
        if (previewModeSelector) previewModeSelector.value = mode;
        if (previewPlacementSelector) previewPlacementSelector.value = placement;
        if (previewController) {
          if (!opts.keepOpen) previewController.hide();
        }
        return behavior;
      };
      setPreviewBehavior(
        previewModeSelector
          ? (previewModeSelector.getAttribute("data-bp-graph-default-preview-mode") || previewModeSelector.value)
          : (previewPanelBehavior.mode || "pinned"),
        previewPlacementSelector
          ? (previewPlacementSelector.getAttribute("data-bp-graph-default-preview-placement") || previewPlacementSelector.value)
          : (previewPanelBehavior.placement || "docked"),
        { keepOpen: true }
      );

      const rawVariants = graphApiData.variants;
      const variants = rawVariants.map(function (variant) {
        return {
          key: variant.key,
          label: variant.label,
          dot: variant.dot,
          options: normalizeGraphOptions(variant.options),
          selectOnNodeId: variant.selectOnNodeId,
          hoverOnNodeId: variant.hoverOnNodeId,
          previewKeyByNodeId: new Map(variant.previewKeyByNodeId)
        };
      });
      const variantsByKey = new Map(variants.map(function (variant) {
        return [variant.key, variant];
      }));
      graphBlock.__bpGraphVariants = variants;

      if (selector && selector.options.length === 0) {
        variants.forEach(function (variant) {
          const option = document.createElement("option");
          option.value = variant.key;
          option.textContent = variant.label;
          selector.appendChild(option);
        });
      }

      let activeKey = variantsByKey.has("full") ? "full" : variants[0].key;
      if (selector && variantsByKey.has(selector.value)) {
        activeKey = selector.value;
      }
      if (selector) selector.value = activeKey;
      let activeOptions = normalizeGraphOptions({
        direction: directionSelector
          ? directionSelector.getAttribute("data-bp-graph-default-direction")
          : graphContainer.attr("data-bp-graph-direction"),
        pack: packInput
          ? packInput.getAttribute("data-bp-graph-default-pack")
          : graphContainer.attr("data-bp-graph-pack"),
        cluster: clusterInput
          ? clusterInput.getAttribute("data-bp-graph-default-cluster")
          : graphContainer.attr("data-bp-graph-cluster"),
        transitiveReduction: transitiveReductionInput
          ? transitiveReductionInput.getAttribute("data-bp-graph-default-transitive-reduction")
          : graphContainer.attr("data-bp-graph-transitive-reduction")
      });
      if (directionSelector) directionSelector.value = activeOptions.direction;
      if (packInput) packInput.checked = activeOptions.pack;
      if (clusterInput) clusterInput.checked = activeOptions.cluster;
      if (transitiveReductionInput) transitiveReductionInput.checked = activeOptions.transitiveReduction;
      syncLegend(graphBlock, activeKey);
      const legendPopover = bindLegendPopover(previewUtils, graphBlock);
      const optionsPopover = bindOptionsPopover(previewUtils, graphBlock);

      const getActiveVariant = function () {
        const fallback = variantsByKey.get("full") || variants[0];
        return variantsByKey.get(activeKey) || fallback;
      };

      const getActiveOptions = function () {
        return normalizeGraphOptions(activeOptions);
      };

      const groupHoverPanel = ensureGraphPreviewPanel(
        previewUtils, graphBlock, "bp_group_hover_preview", "Close group preview",
        { mode: "pinned", placement: "docked" }
      );
      let groupHoverGraphviz = null;
      const groupHoverBehavior = readPreviewBehaviorDefaults(groupHoverPanel, "pinned", "docked");
      let groupHoverController = null;
      groupHoverController = previewUtils.createPreviewSurface({
        panel: groupHoverPanel,
        defaults: {
          mode: groupHoverBehavior.mode,
          placement: groupHoverBehavior.placement
        },
        renderBody: function (body, variant) {
          const width = Math.max(320, body.clientWidth || 0);
          const height = Math.max(220, body.clientHeight || 0);
          const container = d3.select(body);
          if (!groupHoverGraphviz) {
            groupHoverGraphviz = container.graphviz().fit(true);
          }
          groupHoverGraphviz
            .width(width)
            .height(height)
            .renderDot(dotForVariantOptions(variant, getActiveOptions()));
        },
        side: "beside",
        boundary: graphBlock,
        margin: 10,
        offset: 10,
        onHide: function () {
          graphState.groupHoverAnchorNode = null;
          graphState.groupHoverShownKey = "";
          graphState.groupHoverShownNodeId = "";
        }
      });
      graphState.groupHoverController = groupHoverController;
      const groupHoverLifetime = groupHoverController
        ? groupHoverController.bindTriggers({
          panelBoundAttr: "data-bp-group-hover-bound",
          hide: function () {
            if (groupHoverController) groupHoverController.hide();
          },
          getActiveTrigger: function () { return graphState.groupHoverAnchorNode; },
          bindEscape: false,
          bindWindow: false
        })
        : {
          cancelHide: function () {},
          scheduleHide: function () {}
        };

      const lifecycleSurface = previewController || groupHoverController;
      if (!graphState.windowHandlersBound && lifecycleSurface) {
        graphState.windowHandlersBound = true;
        // Anchored preview panels are kept in place by placeAnchoredPanel; the toolbar
        // popovers are positioned relative to the graph block and follow it here.
        const repositionPanels = function () {
          if (legendPopover && legendPopover.isOpen()) {
            legendPopover.position();
          }
          if (optionsPopover && optionsPopover.isOpen()) {
            optionsPopover.position();
          }
        };
        lifecycleSurface.bindDismissal({
          owner: graphBlock,
          boundAttr: "data-bp-graph-panel-dismiss-bound",
          bindTrigger: false,
          bindOutside: false,
          bindEscape: true,
          isOpen: function () {
            return (
              (legendPopover && legendPopover.isOpen()) ||
              (optionsPopover && optionsPopover.isOpen()) ||
              (
                graphState.groupHoverController &&
                graphState.groupHoverController.panel &&
                !graphState.groupHoverController.panel.hidden
              ) ||
              (
                graphState.previewController &&
                graphState.previewController.panel &&
                !graphState.previewController.panel.hidden
              )
            );
          },
          close: function () {
            if (legendPopover) legendPopover.close();
            if (optionsPopover) optionsPopover.close();
            if (graphState.groupHoverController) graphState.groupHoverController.hide();
            if (graphState.previewController) graphState.previewController.hide();
          }
        });
        lifecycleSurface.bindRepositioner({
          owner: graphBlock,
          boundAttr: "data-bp-graph-panel-reposition-bound",
          reposition: repositionPanels
        });
      }

      const showGroupHoverPreview = function (nodeId, nextKey, anchorNode) {
        if (!groupHoverController) return;
        groupHoverLifetime.cancelHide();
        if (activeKey !== "group") {
          groupHoverController.hide();
          return;
        }
        const variant = variantsByKey.get(nextKey);
        if (!variant || !variant.dot || !nodeId) {
          groupHoverController.hide();
          return;
        }
        if (
          !groupHoverController.panel.hidden &&
          graphState.groupHoverShownKey === nextKey &&
          graphState.groupHoverShownNodeId === nodeId
        ) {
          groupHoverController.position(anchorNode);
          return;
        }
        graphState.groupHoverAnchorNode = anchorNode instanceof Element ? anchorNode : null;
        graphState.groupHoverShownKey = nextKey;
        graphState.groupHoverShownNodeId = nodeId;
        groupHoverController.show("Preview: " + variant.label, variant, graphState.groupHoverAnchorNode);
      };

      const switchVariant = function (nextKey) {
        if (!variantsByKey.has(nextKey) || nextKey === activeKey) return;
        activeKey = nextKey;
        if (selector) selector.value = nextKey;
        syncLegend(graphBlock, activeKey);
        renderGraph();
      };

      const switchGraphOptions = function (nextOptions) {
        const rawNextOptions = nextOptions && typeof nextOptions === "object" ? nextOptions : {};
        const normalized = normalizeGraphOptions({
          direction: Object.prototype.hasOwnProperty.call(rawNextOptions, "direction")
            ? rawNextOptions.direction
            : activeOptions.direction,
          pack: Object.prototype.hasOwnProperty.call(rawNextOptions, "pack")
            ? rawNextOptions.pack
            : activeOptions.pack,
          cluster: Object.prototype.hasOwnProperty.call(rawNextOptions, "cluster")
            ? rawNextOptions.cluster
            : activeOptions.cluster,
          transitiveReduction: Object.prototype.hasOwnProperty.call(rawNextOptions, "transitiveReduction")
            ? rawNextOptions.transitiveReduction
            : activeOptions.transitiveReduction
        });
        if (graphOptionsKey(normalized) === graphOptionsKey(activeOptions)) return;
        activeOptions = normalized;
        if (directionSelector) directionSelector.value = normalized.direction;
        if (packInput) packInput.checked = normalized.pack;
        if (clusterInput) clusterInput.checked = normalized.cluster;
        if (transitiveReductionInput) transitiveReductionInput.checked = normalized.transitiveReduction;
        renderGraph();
      };

      const switchDirection = function (nextDirection) {
        switchGraphOptions({ direction: nextDirection });
      };

      const switchPack = function (nextPack) {
        switchGraphOptions({ pack: nextPack });
      };

      const switchCluster = function (nextCluster) {
        switchGraphOptions({ cluster: nextCluster });
      };

      const switchTransitiveReduction = function (nextValue) {
        switchGraphOptions({ transitiveReduction: nextValue });
      };

      const scheduleRender = debounce(function () {
        renderGraph();
      }, 180);

      function renderGraph() {
        const activeVariant = getActiveVariant();
        const options = getActiveOptions();
        const optionsKey = graphOptionsKey(options);
        const dot = dotForVariantOptions(activeVariant, options);
        if (!activeVariant || !dot) return;
        if (clusterToggle) {
          clusterToggle.hidden = !dotHasClusters(activeVariant.dot);
        }
        graphState.renderToken += 1;
        const renderToken = graphState.renderToken;
        syncLegend(graphBlock, activeVariant.key);
        if (previewController) previewController.hide();
        if (groupHoverController) groupHoverController.hide();
        layoutGraphCanvas(graphRoot, graphState, opts);
        const width = graphRoot.clientWidth;
        const height = graphRoot.clientHeight;
        rememberGraphLayoutMeasurements(graphBlock, graphRoot, graphState);
        const finalizeRender = function () {
          if (graphState.renderToken !== renderToken) return;
          if (graphState.renderFinalizedToken === renderToken) return;
          graphState.renderFinalizedToken = renderToken;
          attachPreviewHandlers(
            previewUtils,
            graphBlock,
            graphContainer,
            previewController,
            activeVariant.previewKeyByNodeId
          );
          attachVariantSelectors(
            graphContainer,
            variantsByKey,
            activeVariant,
            switchVariant,
            showGroupHoverPreview,
            groupHoverBehavior.isHover && groupHoverController
              ? function () { groupHoverLifetime.scheduleHide(); }
              : null
          );
        };

        if (
          (graphState.renderedVariantKey &&
            graphState.renderedVariantKey !== activeVariant.key) ||
          (graphState.renderedOptionsKey &&
            graphState.renderedOptionsKey !== optionsKey)
        ) {
          resetGraphvizForVariant(graphRoot, graphState);
        }
        const gv = graphState.graphviz || graphContainer.graphviz();
        graphState.graphviz = gv;
        graphState.renderedVariantKey = activeVariant.key;
        graphState.renderedOptionsKey = optionsKey;
        graphRoot.setAttribute("data-bp-active-direction", options.direction);
        graphRoot.setAttribute("data-bp-active-pack", graphPackAttr(options.pack));
        graphRoot.setAttribute("data-bp-active-cluster", graphBoolAttr(options.cluster, true));
        graphRoot.setAttribute(
          "data-bp-active-transitive-reduction",
          graphBoolAttr(options.transitiveReduction, false)
        );
        gv
          .zoom(true)
          .width(width)
          .height(height)
          .fit(true)
          .on("end", function () {
            applyReadableInitialZoom(graphRoot, gv, graphState, activeVariant.key + "\n" + optionsKey);
            // Marks a finished render, its zoom applied, for tooling and tests.
            graphRoot.setAttribute("data-bp-graph-render", String(renderToken));
            finalizeRender();
          });
        gv.renderDot(dot);
        setTimeout(function () {
          finalizeRender();
        }, 120);
      }

      if (selector) {
        selector.addEventListener("change", function () {
          switchVariant(selector.value);
        });
      }
      if (directionSelector) {
        directionSelector.addEventListener("change", function () {
          switchDirection(directionSelector.value);
          if (optionsPopover) optionsPopover.close();
        });
      }
      if (packInput) {
        packInput.addEventListener("change", function () {
          switchPack(packInput.checked);
        });
      }
      if (clusterInput) {
        clusterInput.addEventListener("change", function () {
          switchCluster(clusterInput.checked);
        });
      }
      if (transitiveReductionInput) {
        transitiveReductionInput.addEventListener("change", function () {
          switchTransitiveReduction(transitiveReductionInput.checked);
        });
      }
      if (previewModeSelector) {
        previewModeSelector.addEventListener("change", function () {
          setPreviewBehavior(previewModeSelector.value, readPreviewPlacement());
        });
      }
      if (previewPlacementSelector) {
        previewPlacementSelector.addEventListener("change", function () {
          setPreviewBehavior(readPreviewMode(), previewPlacementSelector.value);
        });
      }

      const controller = {
        __bpGraphController: true,
        block: graphBlock,
        canvas: graphRoot,
        state: graphState,
        variants: variants,
        variantsByKey: variantsByKey,
        getActiveVariant: getActiveVariant,
        getActiveOptions: getActiveOptions,
        layout: function (layoutOptions) {
          layoutGraphCanvas(graphRoot, graphState, layoutOptions || opts);
          return controller;
        },
        render: function () {
          renderGraph();
          return controller;
        },
        scheduleRender: function () {
          scheduleRender();
          return controller;
        },
        setView: function (nextKey) {
          switchVariant(nextKey);
          return controller;
        },
        setVariant: function (nextKey) {
          switchVariant(nextKey);
          return controller;
        },
        setOptions: function (nextOptions) {
          switchGraphOptions(nextOptions);
          return controller;
        },
        setDirection: function (nextDirection) {
          switchDirection(nextDirection);
          return controller;
        },
        setPack: function (nextPack) {
          switchPack(nextPack);
          return controller;
        },
        setPreviewBehavior: function (nextMode, nextPlacement, behaviorOptions) {
          setPreviewBehavior(nextMode, nextPlacement, behaviorOptions);
          return controller;
        }
      };
      graphState.controller = controller;
      graphBlock.__bpGraphController = controller;

      renderGraph();
      if (!graphState.blockResizeBound) {
        graphState.blockResizeBound = true;
        window.addEventListener("resize", scheduleRender);
        if (typeof ResizeObserver === "function") {
          const observer = new ResizeObserver(function (entries) {
            let shouldRender = false;
            entries.forEach(function (entry) {
              if (!entry || !entry.target || !entry.contentRect) return;
              const nextWidth = Math.round(entry.contentRect.width);
              const nextHeight = Math.round(entry.contentRect.height);
              if (entry.target === graphBlock) {
                if (Math.abs(nextWidth - graphState.lastBlockWidth) > 1) {
                  graphState.lastBlockWidth = nextWidth;
                  shouldRender = true;
                }
                return;
              }
              if (entry.target === graphRoot) {
                const widthChanged = Math.abs(nextWidth - graphState.lastCanvasWidth) > 1;
                const heightChanged = Math.abs(nextHeight - graphState.lastCanvasHeight) > 1;
                if (widthChanged) {
                  graphState.lastCanvasWidth = nextWidth;
                  graphState.lastCanvasHeight = nextHeight;
                  shouldRender = true;
                  return;
                }
                if (heightChanged) {
                  graphState.lastCanvasWidth = nextWidth;
                  graphState.lastCanvasHeight = nextHeight;
                  if (!resizeRenderedGraphToCanvas(graphRoot, graphState)) {
                    shouldRender = true;
                  }
                }
              }
            });
            if (shouldRender) scheduleRender();
          });
          observer.observe(graphBlock);
          observer.observe(graphRoot);
          graphState.resizeObserver = observer;
        }
      }
      return controller;
    }

/** Smallest on-screen node label size, in CSS pixels, that the initial view allows. */
const readableGraphLabelPixels = 8;

/** On-screen size of a node label when the whole graph is fitted, or null before layout. */
function fittedGraphLabelPixels(svg) {
  const viewBox = svg && svg.viewBox && svg.viewBox.baseVal;
  const box = svg && svg.getBoundingClientRect();
  if (!viewBox || !viewBox.width || !viewBox.height || !box || !box.width || !box.height) return null;
  const label = svg.querySelector("g.node text");
  const labelSize = label ? parseFloat(label.getAttribute("font-size")) : NaN;
  if (!Number.isFinite(labelSize)) return null;
  return labelSize * Math.min(box.width / viewBox.width, box.height / viewBox.height);
}

/** The zoom toggle in a graph block's controls, created on first use; null without controls. */
function graphZoomToggle(graphRoot) {
  const block = graphRoot.closest(".bp_graph_fullwidth") || graphRoot.parentElement;
  const actions = block && block.querySelector(".bp_graph_controls_actions");
  if (!actions) return null;
  let toggle = actions.querySelector(".bp_graph_zoom_toggle");
  if (!toggle) {
    toggle = document.createElement("button");
    toggle.type = "button";
    toggle.className = "bp_graph_controls_button bp_graph_zoom_toggle";
    actions.prepend(toggle);
  }
  return toggle;
}

/**
 * Show the whole graph when its labels stay legible. Otherwise zoom until labels reach
 * a readable size, anchored at the graph's top-left, and offer the whole-graph view.
 * The reader's choice holds for the view (`viewKey`: variant and layout options): a
 * re-render that only follows a resize keeps the chosen preset and any zoom or pan
 * the reader made since; a newly selected view starts zoomed to a readable size.
 */
function applyReadableInitialZoom(graphRoot, gv, graphState, viewKey) {
  if (graphState.zoomViewKey !== viewKey) {
    graphState.zoomViewKey = viewKey;
    graphState.showsWholeGraph = false;
    graphState.readerTransform = null;
  }
  const zoom = gv.zoomBehavior();
  // Only zooms the reader makes carry a source event; the presets below do not.
  zoom.on("zoom.bpReader", function (event) {
    if (event && event.sourceEvent) graphState.readerTransform = event.transform;
  });
  const restoreReaderView = function () {
    if (graphState.readerTransform) zoom.transform(gv.zoomSelection(), graphState.readerTransform);
  };
  const svg = graphRoot.querySelector("svg");
  const labelPixels = fittedGraphLabelPixels(svg);
  const toggle = graphZoomToggle(graphRoot);
  if (labelPixels === null || labelPixels >= readableGraphLabelPixels) {
    if (toggle) toggle.hidden = true;
    restoreReaderView();
    return;
  }
  const viewBox = svg.viewBox.baseVal;
  const box = svg.getBoundingClientRect();
  const scale = readableGraphLabelPixels / labelPixels;
  // The SVG is letterboxed, so the visible top-left lies outside the viewBox origin.
  const fitScale = Math.min(box.width / viewBox.width, box.height / viewBox.height);
  const margin = 12 / fitScale;
  const visibleLeft = viewBox.x - (box.width / fitScale - viewBox.width) / 2 + margin;
  const visibleTop = viewBox.y - (box.height / fitScale - viewBox.height) / 2 + margin;
  const content = gv.zoomSelection().select("g").node();
  // Choosing a preset from the toggle replaces the reader's own zoom and pan.
  const choose = function (show) {
    return function () {
      graphState.readerTransform = null;
      show();
    };
  };
  const showReadable = function () {
    const bounds = content.getBBox();
    zoom.scaleTo(gv.zoomSelection(), scale);
    zoom.translateTo(gv.zoomSelection(), bounds.x, bounds.y, [visibleLeft, visibleTop]);
    graphState.showsWholeGraph = false;
    if (!toggle) return;
    toggle.textContent = "Show whole graph";
    toggle.title = "Zoomed in so that labels are readable. Drag to pan and scroll to zoom.";
    toggle.onclick = choose(showWhole);
  };
  const showWhole = function () {
    gv.resetZoom();
    graphState.showsWholeGraph = true;
    if (!toggle) return;
    toggle.textContent = "Zoom to readable size";
    toggle.title = "Showing the whole graph. Its labels are too small to read at this size.";
    toggle.onclick = choose(showReadable);
  };
  if (graphState.showsWholeGraph) {
    showWhole();
  } else {
    showReadable();
  }
  restoreReaderView();
  if (toggle) toggle.hidden = false;
}

/** Replace a graph block's empty canvas with an explanation when it cannot be drawn. */
function showGraphLoadError(graphBlock) {
  const canvas = graphBlock.querySelector(".bp_graph_canvas");
  if (!canvas || canvas.querySelector(".bp_graph_load_error")) return;
  const message = document.createElement("p");
  message.className = "bp_graph_load_error";
  message.setAttribute("role", "alert");
  message.textContent =
    "The dependency graph could not be drawn because its drawing libraries " +
    "(d3 and d3-graphviz) did not load. Check the network connection and reload the page.";
  canvas.prepend(message);
}

const defaultGraphRuntimeLibraryUrls = {
  d3: "https://cdn.jsdelivr.net/npm/d3@7.9.0/dist/d3.min.js",
  graphviz: "https://cdn.jsdelivr.net/npm/d3-graphviz@5.6.0/build/d3-graphviz.min.js"
};

let graphRuntimeLibrariesPromise = null;

function readGraphRuntimeLibraryUrls(options) {
  const opts = options && typeof options === "object" ? options : {};
  const libs = opts.libraries && typeof opts.libraries === "object" ? opts.libraries : {};
  return {
    d3: typeof libs.d3 === "string" && libs.d3.length > 0 ? libs.d3 : defaultGraphRuntimeLibraryUrls.d3,
    graphviz:
      typeof libs.graphviz === "string" && libs.graphviz.length > 0
        ? libs.graphviz
        : defaultGraphRuntimeLibraryUrls.graphviz
  };
}

function hasD3Library() {
  return !!(window.d3 && typeof window.d3.select === "function");
}

function hasGraphvizLibrary() {
  if (!hasD3Library()) return false;
  try {
    const probe = document.createElement("div");
    return typeof window.d3.select(probe).graphviz === "function";
  } catch (_err) {
    return false;
  }
}

export function ensureGraphRuntimeLibraries(options) {
  const urls = readGraphRuntimeLibraryUrls(options);
  if (hasGraphvizLibrary()) return Promise.resolve();
  if (!graphRuntimeLibrariesPromise) {
    graphRuntimeLibrariesPromise = Promise.resolve()
      .then(function () {
        if (hasD3Library()) return null;
        return load(urls.d3);
      })
      .then(function () {
        if (hasGraphvizLibrary()) return null;
        return load(urls.graphviz);
      })
      .catch(function (err) {
        graphRuntimeLibrariesPromise = null;
        throw err;
      });
  }
  return graphRuntimeLibrariesPromise;
}

export function getGraphRenderApi(options) {
  const opts = options && typeof options === "object" ? options : {};
  if (opts.previewUtils && typeof opts.previewUtils === "object") {
    return Promise.resolve(opts.previewUtils);
  }
  return Promise.reject(
    new Error("Blueprint graph rendering requires the page preview context.")
  );
}

function isGraphSearchRoot(root) {
  return (
    root instanceof Element ||
    root instanceof Document ||
    (typeof DocumentFragment !== "undefined" && root instanceof DocumentFragment)
  );
}

function graphBlocksIn(root) {
  const scope = isGraphSearchRoot(root) ? root : document;
  const blocks = [];
  if (scope instanceof Element && scope.matches(".bp_graph_fullwidth")) {
    blocks.push(scope);
  }
  if (typeof scope.querySelectorAll === "function") {
    scope.querySelectorAll(".bp_graph_fullwidth").forEach(function (block) {
      if (block instanceof Element && blocks.indexOf(block) < 0) {
        blocks.push(block);
      }
    });
  }
  return blocks;
}

function normalizeGraphRenderArgs(root, options) {
  if (isGraphSearchRoot(root)) {
    return {
      root: root,
      options: options && typeof options === "object" ? options : {}
    };
  }
  return {
    root: document,
    options: root && typeof root === "object" ? root : {}
  };
}

export async function renderGraphBlock(graphBlock, options) {
  const opts = options && typeof options === "object" ? options : {};
  const previewUtils = await getGraphRenderApi(opts);
  await Promise.all([ensureGraphRuntimeLibraries(opts), previewUtils.mountPageUi()]);
  const controller = initGraphBlock(previewUtils, graphBlock, opts);
  if (opts.refresh && controller && typeof controller.render === "function") {
    controller.render();
  }
  return controller || null;
}

export async function renderGraphs(root, options) {
  const args = normalizeGraphRenderArgs(root, options);
  const blocks = graphBlocksIn(args.root);
  if (blocks.length === 0) return [];
  const previewUtils = await getGraphRenderApi(args.options);
  await Promise.all([ensureGraphRuntimeLibraries(args.options), previewUtils.mountPageUi()]);
  return blocks
    .map(function (block) {
      const controller = initGraphBlock(previewUtils, block, args.options);
      if (args.options.refresh && controller && typeof controller.render === "function") {
        controller.render();
      }
      return controller || null;
    })
    .filter(function (controller) { return !!controller; });
}

export async function renderGraphData(host, graphData, options) {
  const opts = options && typeof options === "object" ? options : {};
  if (!(host instanceof Element)) return null;
  const block = await createGraphBlock(graphData, Object.assign({}, opts, { document: host.ownerDocument || document }));
  if (!block) return null;
  if (opts.replace === false) {
    host.appendChild(block);
  } else {
    host.replaceChildren(block);
  }
  return renderGraphBlock(block, opts);
}

export function bindGraphs(previewUtils, options) {
    const opts = options && typeof options === "object" ? options : {};
    const root = isGraphSearchRoot(opts.root) ? opts.root : document;
    const graphBlocks = graphBlocksIn(root);
    if (graphBlocks.length === 0) return Promise.resolve([]);
    return Promise.all([ensureGraphRuntimeLibraries(opts), previewUtils.mountPageUi()])
      .then(function () {
        return graphBlocks
          .map(function (graphBlock) {
            return initGraphBlock(previewUtils, graphBlock, opts) || null;
          })
          .filter(function (controller) { return !!controller; });
      }, function (err) {
        graphBlocks.forEach(showGraphLoadError);
        throw err;
      });
}

export function startGraphRuntime(previewUtils, options) {
  if (document.readyState === "loading") {
    return new Promise(function (resolve, reject) {
      document.addEventListener("DOMContentLoaded", function () {
        bindGraphs(previewUtils, options).then(resolve, reject);
      }, { once: true });
    });
  } else {
    return bindGraphs(previewUtils, options);
  }
}

export const graphRuntime = {
  ensureGraphRuntimeLibraries,
  getGraphRenderApi,
  createGraphBlock,
  initGraphBlock,
  renderGraphBlock,
  renderGraphs,
  renderGraphData,
  bindGraphs,
  startGraphRuntime
};

export default graphRuntime;
