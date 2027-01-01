import { getGraphData } from "../blueprint-graph-core.mjs";
import {
  normalizeGraphOptions,
  graphPackAttr,
  graphOptionsKey,
  layoutGraphCanvas,
  graphNodeId,
  ensureGraphBlockState,
  rememberGraphLayoutMeasurements,
  resizeRenderedGraphToCanvas,
  resetGraphvizForVariant
} from "./graph-runtime-core.mjs";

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

function dotForVariantOptions(variant, options) {
  if (!variant || typeof variant !== "object") return "";
  return dotWithGraphOptions(variant.dot, options);
}

// Graphviz can finish layout even after destroy(). Check ownership before
// render writes the SVG. The end event is too late to prevent that write.
function renderLayout(gv, dot, isCurrent) {
  gv.dot(dot, () => {
    if (isCurrent()) gv.render();
  });
}

function preparePreviewNodes(graphRoot, variant) {
  graphRoot.querySelectorAll("svg g.node").forEach(function (node) {
    const id = graphNodeId(node);
    const preview = variant.previewKeyByNodeId.has(id);
    if (!preview && !variant.selectOnNodeId.has(id) && !variant.hoverOnNodeId.has(id)) return;
    node.style.cursor = "pointer";
    node.setAttribute("tabindex", "0");
    if (!preview) return;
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
}

function syncLegend(graphBlock, activeKey) {
  const fullLegend = graphBlock.querySelector('.bp_graph_legend[data-bp-legend-kind="full"]');
  const groupLegend = graphBlock.querySelector('.bp_graph_legend[data-bp-legend-kind="group"]');
  const showGroupLegend = activeKey === "group";
  if (fullLegend) fullLegend.hidden = showGroupLegend;
  if (groupLegend) groupLegend.hidden = !showGroupLegend;
}

function bindGraphPopover(previewUtils, graphBlock, buttonSelector, panelSelector, closeSelector) {
  const triggerButton = graphBlock.querySelector(buttonSelector);
  const popoverPanel = graphBlock.querySelector(panelSelector);
  const popoverClose = popoverPanel
    ? popoverPanel.querySelector(closeSelector)
    : null;
  return previewUtils.bindAnchoredPopover({
    trigger: triggerButton,
    panel: popoverPanel,
    close: popoverClose
  });
}

function bindLegendPopover(previewUtils, graphBlock) {
  return bindGraphPopover(
    previewUtils,
    graphBlock,
    ".bp_graph_legend_button",
    ".bp_graph_legend_popover",
    ".bp_graph_legend_popover_close"
  );
}

function bindOptionsPopover(previewUtils, graphBlock) {
  return bindGraphPopover(
    previewUtils,
    graphBlock,
    ".bp_graph_options_button",
    ".bp_graph_options_popover",
    ".bp_graph_options_popover_close"
  );
}

function selectDefault(select, attr, fallback) {
  if (!(select instanceof HTMLSelectElement)) return fallback;
  return select.getAttribute(attr) || select.value || fallback;
}

// The same generated block can be hydrated again as a slide becomes visible.
// Its state owns the one live render function until the page signal aborts.
function initGraphBlock(previewUtils, graphBlock, refresh, signal) {
      const graphRoot = graphBlock.querySelector(".bp_graph_canvas");
      if (!graphRoot) return;
      if (graphBlock.__bpGraphState?.render) {
        if (refresh) graphBlock.__bpGraphState.render();
        return;
      }
      const graphContainer = d3.select(graphRoot);
      if (graphContainer.empty()) return;
      const graphApiData = getGraphData(graphBlock);
      if (!graphApiData) return;
      graphRoot.querySelector(".bp_graph_load_error")?.remove();
      const graphState = ensureGraphBlockState(graphBlock);
      const selector = graphBlock.querySelector(".bp_graph_view_select");
      const directionSelector = graphBlock.querySelector(".bp_graph_direction_select");
      const packInput = graphBlock.querySelector(".bp_graph_pack_input");
      const previewModeSelector = graphBlock.querySelector(".bp_graph_preview_mode_select");
      const previewPlacementSelector = graphBlock.querySelector(".bp_graph_preview_placement_select");

      const variants = graphApiData.variants.map(variant => ({
        ...variant,
        previewKeyByNodeId: new Map(variant.previewKeyByNodeId),
        selectOnNodeId: new Map(variant.selectOnNodeId),
        hoverOnNodeId: new Map(variant.hoverOnNodeId)
      }));
      const variantsByKey = new Map(variants.map(variant => [variant.key, variant]));
      // The decoder requires a full graph first. Preserve a reader's selection on remount.
      let selected = variantsByKey.get(selector?.value) ?? variants[0];
      if (selector) selector.value = selected.key;
      let activeOptions = normalizeGraphOptions({
        direction: directionSelector
          ? directionSelector.getAttribute("data-bp-graph-default-direction")
          : graphContainer.attr("data-bp-graph-direction"),
        pack: packInput
          ? packInput.getAttribute("data-bp-graph-default-pack")
          : graphContainer.attr("data-bp-graph-pack")
      });
      if (directionSelector) directionSelector.value = activeOptions.direction;
      if (packInput) packInput.checked = activeOptions.pack;
      bindLegendPopover(previewUtils, graphBlock);
      const optionsPopover = bindOptionsPopover(previewUtils, graphBlock);

      const previewController = previewUtils.createPreviewSurface({
        parent: graphBlock,
        roleClass: "bp_graph_preview",
        closeLabel: "Close informal preview",
        mode: selectDefault(previewModeSelector, "data-bp-graph-default-preview-mode", "pinned"),
        placement: selectDefault(previewPlacementSelector, "data-bp-graph-default-preview-placement", "docked"),
        canvas: graphRoot,
        requestFor(anchor) {
          const previewKey = selected.previewKeyByNodeId.get(graphNodeId(anchor));
          return previewKey ? {previewKey, anchor} : null;
        },
        handleGroup(node, activate) {
          const id = graphNodeId(node);
          const key = (activate ? selected.selectOnNodeId : selected.hoverOnNodeId).get(id);
          if (!key) return false;
          if (activate) switchVariant(key);
          else showGroupHoverPreview(id, key, node);
          return true;
        }
      });
      const syncPreviewControls = () => {
        const {bpPreviewMode, bpPreviewPlacement} = previewController.panel.dataset;
        if (previewModeSelector) previewModeSelector.value = bpPreviewMode;
        if (previewPlacementSelector) previewPlacementSelector.value = bpPreviewPlacement;
      };
      syncPreviewControls();

      let groupHoverGraphviz = null;
      const groupHoverController = previewUtils.createPreviewSurface({
        parent: graphBlock,
        roleClass: "bp_group_hover_preview",
        closeLabel: "Close group preview",
        mode: "pinned",
        placement: previewController.panel.dataset.bpPreviewPlacement,
        renderBody: function (body, variant) {
          const width = Math.max(320, body.clientWidth || 0);
          const height = Math.max(220, body.clientHeight || 0);
          const container = d3.select(body);
          if (!groupHoverGraphviz) {
            groupHoverGraphviz = container.graphviz({ useWorker: false }).fit(true);
          }
          groupHoverGraphviz.width(width).height(height);
          const renderToken = graphState.renderToken;
          renderLayout(groupHoverGraphviz, dotForVariantOptions(variant, activeOptions), () =>
            isCurrentRender(renderToken) && graphState.groupHoverShownKey === variant.key);
        },
        side: "beside",
        boundary: graphBlock,
        margin: 10,
        offset: 10,
        onHide: function () {
          graphState.groupHoverShownKey = "";
          graphState.groupHoverShownNodeId = "";
        }
      });

      const setPreviewBehavior = (mode, placement) => {
        previewController.setBehavior({mode, placement});
        syncPreviewControls();
        previewController.hide();
        if (placement !== undefined) {
          groupHoverController.setBehavior({placement});
          groupHoverController.hide();
        }
      };

      const showGroupHoverPreview = function (nodeId, nextKey, anchorNode) {
        if (selected.key !== "group") {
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
        graphState.groupHoverShownKey = nextKey;
        graphState.groupHoverShownNodeId = nodeId;
        groupHoverController.show({heading: "Preview: " + variant.label, content: variant, anchor: anchorNode});
      };

      const switchVariant = function (nextKey) {
        const next = variantsByKey.get(nextKey);
        if (!next || next === selected) return;
        selected = next;
        if (selector) selector.value = selected.key;
        renderGraph();
      };

      const switchGraphOptions = function (changes) {
        const next = normalizeGraphOptions({ ...activeOptions, ...changes });
        if (graphOptionsKey(next) === graphOptionsKey(activeOptions)) return;
        activeOptions = next;
        renderGraph();
      };

      let resizeTimer;
      const scheduleRender = function () {
        if (signal.aborted) return;
        clearTimeout(resizeTimer);
        resizeTimer = setTimeout(renderGraph, 180);
      };

      function isCurrentRender(token) {
        return !signal.aborted && graphState.renderToken === token;
      }

      function renderGraph() {
        if (signal.aborted) return;
        const activeVariant = selected;
        const optionsKey = graphOptionsKey(activeOptions);
        const dot = dotForVariantOptions(activeVariant, activeOptions);
        if (!dot) return;
        graphState.renderToken += 1;
        const renderToken = graphState.renderToken;
        graphRoot.removeAttribute("data-bp-graph-render");
        syncLegend(graphBlock, activeVariant.key);
        previewController.hide();
        groupHoverController.hide();
        layoutGraphCanvas(graphRoot, graphState);
        const width = graphRoot.clientWidth;
        const height = graphRoot.clientHeight;
        rememberGraphLayoutMeasurements(graphBlock, graphRoot, graphState);

        if (
          (graphState.renderedVariantKey &&
            graphState.renderedVariantKey !== activeVariant.key) ||
          (graphState.renderedOptionsKey &&
            graphState.renderedOptionsKey !== optionsKey)
        ) {
          resetGraphvizForVariant(graphRoot, graphState);
        }
        const gv = graphState.graphviz || graphContainer.graphviz({ useWorker: false });
        graphState.graphviz = gv;
        graphState.renderedVariantKey = activeVariant.key;
        graphState.renderedOptionsKey = optionsKey;
        graphRoot.setAttribute("data-bp-active-direction", activeOptions.direction);
        graphRoot.setAttribute("data-bp-active-pack", graphPackAttr(activeOptions.pack));
        gv
          .zoom(true)
          .width(width)
          .height(height)
          .fit(true)
          .on("end", function () {
            if (!isCurrentRender(renderToken)) return;
            applyReadableInitialZoom(graphRoot, gv, graphState, activeVariant.key + "\n" + optionsKey);
            // Only Graphviz knows when the new SVG is available for binding.
            preparePreviewNodes(graphRoot, activeVariant);
            graphRoot.setAttribute("data-bp-graph-render", String(renderToken));
          });
        renderLayout(gv, dot, () => isCurrentRender(renderToken));
      }

      const listen = (input, update) => input?.addEventListener("change", update, { signal });
      listen(selector, () => switchVariant(selector.value));
      listen(directionSelector, () => {
        switchGraphOptions({ direction: directionSelector.value });
        optionsPopover?.close();
      });
      listen(packInput, () => switchGraphOptions({ pack: packInput.checked }));
      listen(previewModeSelector, () => setPreviewBehavior(previewModeSelector.value));
      listen(previewPlacementSelector, () => setPreviewBehavior(undefined, previewPlacementSelector.value));

      graphState.render = renderGraph;
      let observer;
      signal.addEventListener("abort", () => {
        clearTimeout(resizeTimer);
        observer?.disconnect();
        delete graphState.render;
        delete graphBlock.__bpGraphState;
        graphRoot.removeAttribute("data-bp-graph-render");
        const toggle = graphBlock.querySelector(".bp_graph_zoom_toggle");
        if (toggle) toggle.onclick = null;
        resetGraphvizForVariant(graphRoot, graphState);
        groupHoverGraphviz?.destroy?.();
      }, { once: true });

      renderGraph();
      window.addEventListener("resize", scheduleRender, { signal });
      if (typeof ResizeObserver === "function") {
        observer = new ResizeObserver(function (entries) {
          if (signal.aborted) return;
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
      }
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
    "The dependency graph could not be drawn because the page runtime or graph libraries " +
    "failed to load. Reload the page or verify that site assets are available.";
  canvas.prepend(message);
}

let d3 = null;
let graphLibrary = null;

function ensureGraphRuntimeLibraries() {
  graphLibrary ??= import("./blueprint-graphviz-bundle.mjs")
    .then(function (bundle) {
      if (!bundle || !bundle.d3 || typeof bundle.d3.select !== "function") {
        throw new Error("Bundled d3-graphviz runtime did not initialize");
      }
      d3 = bundle.d3;
    })
    .catch(function (err) {
      graphLibrary = null;
      throw err;
    });
  return graphLibrary;
}

/**
 * Generated pages and slides share the same controls, state and page lifetime.
 * @param {{root?: ParentNode, refresh?: boolean}} [options]
 */
export async function renderGraphs(preview, options = {}) {
  const { root = document, refresh = false } = options;
  const selector = ".bp_graph_fullwidth";
  const blocks = Array.from(root.querySelectorAll(selector));
  if (root instanceof Element && root.matches(selector)) blocks.unshift(root);
  if (!blocks.length) return;

  // Claim the page before starting any work. A rejected foreign mount must
  // leave the current graph untouched, even its error message.
  const pageReady = preview.mountPageUi();
  const signal = preview.pageSignal();
  let mountSignal;
  try {
    [mountSignal] = await Promise.all([pageReady, ensureGraphRuntimeLibraries()]);
  } catch (error) {
    if (signal.aborted) return;
    blocks.forEach(showGraphLoadError);
    throw error;
  }
  if (!mountSignal || mountSignal.aborted) return;
  for (const block of blocks) initGraphBlock(preview, block, refresh, mountSignal);
}
