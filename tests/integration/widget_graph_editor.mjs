// Stand-ins for the Infoview import map. React, the generated host and the
// embedded VIR program are real. Tests control when the graph RPC completes.
import * as React from "react";
import katex from "../../.lake/packages/verso/vendored-js/katex/katex.mjs";
import { createRoot } from "react-dom/client";

export async function importWidgetModule() { return { default: katex }; }

const uri = "file:///Widget.lean";
const events = {};
const editor = {
  events: { serverRestarted: "restart", serverStopped: "stop" },
  async revealLocation(target) { state.jumps++; state.lastTarget = target; },
};
export const EditorContext = React.createContext(editor);
export const mapRpcError = error => error;
export function useEvent(name, fn) {
  React.useEffect(() => {
    events[name] = fn;
    return () => { delete events[name]; };
  }, [name, fn]);
}
export { useEvent as useClientNotificationEffect, useEvent as useServerNotificationEffect };

export default function ProofWidgetsLeaf({ children, dot, onClickNode, centerOnVertex }) {
  if (!children && "graphFailure" in state) throw state.graphFailure;
  return children ?? React.createElement("button", {
    id: "graph", "data-center": centerOnVertex,
    onClick: event => onClickNode(event, { key: "hit" }),
  }, dot, React.createElement("svg", { width: 1, height: 1 },
    ["unassessed neutral", "blocked incomplete", "ready complete", "checked dependencies", "unknown"].map(pair =>
      React.createElement("g", { key: pair, className: "node " + pair.split(" ").map(k => "vbp-" + k).join(" ") },
        React.createElement("ellipse"), React.createElement("text")))));
}

// Use the browser to normalize CSS color-mix() and SVG paint values to sRGB.
function measureTheme() {
  const ctx = document.createElement("canvas").getContext("2d");
  function luminance(color) {
    ctx.fillStyle = color;
    ctx.fillRect(0, 0, 1, 1);
    const [r, g, b] = Array.from(ctx.getImageData(0, 0, 1, 1).data, c => {
      const t = c / 255;
      return t <= 0.04045 ? t / 12.92 : ((t + 0.055) / 1.055) ** 2.4;
    });
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  }
  const svg = document.querySelector("#graph svg");
  let contrast = Infinity, matches = true;
  for (const node of svg.querySelectorAll(".node")) {
    const [, border, fill = border] = node.classList;
    const swatch = cls => getComputedStyle(document.querySelector(".vbp-live-graph-swatch." + cls));
    const shape = getComputedStyle(node.querySelector("ellipse"));
    matches &&= shape.fill === swatch(fill).backgroundColor && shape.stroke === swatch(border).borderTopColor;
    const a = luminance(shape.fill), b = luminance(getComputedStyle(node.querySelector("text")).fill);
    contrast = Math.min(contrast, (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05));
  }
  return { contrast, matches, same: svg === state.original };
}

const state = {
  version: 1, label: "seed", enabled: true, removed: false, hold: false,
  documents: 0, statements: 0, previewBundles: 0, cursors: 0, requests: 0, bundles: 0, jumps: 0, aborts: 0,
  probes: 0,
};
const session = {
  async call(method, params, { abortSignal }) {
    const bundle = params.preview ? window.fixture.previewBundle : window.fixture.bundle;
    const { version, label, enabled, removed } = state;
    switch (method.split(".").at(-1)) {
      case "cursorInfo":
        state.cursors++;
        return { docVersion: version, label, enabled, manual: state.manual, declaration: state.declaration, svgId: label && "node_" + label };
      case "documentView": {
        state.documents++;
        const offset = state.sourceOffset ?? 0;
        const pos = line => ({ line: line + offset, character: 0 });
        const includedParts = ["part-root-part-0"];
        const sources = ["part-root-heading", "part-root-block-0", "part-root-block-1",
          includedParts[0] + "-heading"].map((path, i) =>
          ({ path, range: { start: pos(20 + i * 2), end: pos(22 + i * 2) } }));
        if (state.holdDocument) await new Promise(resolve => { state.resumeDocument = resolve; });
        return {
          docVersion: version, panel: window.fixture.document, sources, includedParts,
          hasGraph: !state.empty || state.warningOnly,
          targets: [[uri, { line: 42 }], [uri, { line: 43 }]], warning: state.warning, prelude: "",
        };
      }
      case "statementView": {
        state.statements++;
        if (state.holdStatement) await new Promise(resolve => { state.resumeStatement = resolve; });
        return {
          docVersion: version, panel: state.remote ? window.fixture.remote : window.fixture.statement,
          targets: [[uri, { line: 42 }]], source: ["file:///Other.lean", { line: 4 }], prelude: "",
        };
      }
      case "availability":
        state.probes++;
        return { docVersion: version, hasGraph: !state.empty || state.warningOnly };
      case "graphView": {
        state.requests++;
        if (state.disableDuringRequest) {
          state.disableDuringRequest = false;
          state.enabled = false;
          state.version++;
          return { docVersion: state.version, panel: null, dot: "", locs: [] };
        }
        if (state.hold) {
          await new Promise(resolve => {
            state.finish = resolve;
            abortSignal.addEventListener("abort", () => { state.aborts++; resolve(); }, { once: true });
          });
        }
        const focus = removed ? null : params.focus;
        return {
          docVersion: version, dot: "graph " + version,
          count: state.empty ? "" : "3 / 10 nodes",
          locs: [{ key: "hit", label: "sum_even", uri: state.linkUri ?? uri,
            range: { start: { line: state.linkLine ?? 22, character: 0 },
              end: { line: (state.linkLine ?? 22) + 1, character: 8 } } }],
          panel: state.warningOnly ? window.fixture.empty : state.empty ? null :
            focus ? { ...window.fixture.full, focus: { ...window.fixture.panel.focus, value: focus } }
                       : window.fixture.full,
        };
      }
      case "virManifest":
        return { runtimeContentId: bundle.runtimeContentId, programContentId: bundle.programContentId };
      case "virBundle":
        if (params.preview) state.previewBundles++;
        else state.bundles++;
        return bundle;
      default:
        throw new Error(method);
    }
  },
};
export const useRpcSession = () => session;

export function mount(Host) {
  const root = createRoot(document.querySelector("main"));
  window.IS_REACT_ACT_ENVIRONMENT = true;
  const fire = (name, args) => React.act(async () => { events[name](args); });
  window.ide = Object.assign(state, {
    measureTheme,
    move: line => React.act(async () => {
      root.render(React.createElement(Host, { pos: { uri, line, character: 0 } }));
    }),
    change: version => {
      state.version = version;
      return fire("textDocument/didChange", { textDocument: { uri, version }, contentChanges: [{}] });
    },
    progress: (version, processing) => fire("$/lean/fileProgress", { textDocument: { uri, version }, processing }),
    restart: () => fire("restart"),
  });
}
