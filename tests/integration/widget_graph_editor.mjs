// Stand-ins for the Infoview import map. React, the generated host and the
// embedded VIR program are real. Tests control when the graph RPC completes.
import * as React from "react";
import { createRoot } from "react-dom/client";

const uri = "file:///Widget.lean";
const events = {};
const editor = {
  events: { serverRestarted: "restart", serverStopped: "stop" },
  async revealLocation() { state.jumps++; },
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
  return children ?? React.createElement("button", {
    id: "graph", "data-center": centerOnVertex,
    onClick: event => onClickNode(event, { key: "hit" }),
  }, dot);
}

const state = {
  version: 1, label: "seed", enabled: true, removed: false, hold: false,
  cursors: 0, requests: 0, bundles: 0, jumps: 0, aborts: 0,
};
const session = {
  async call(method, params, { abortSignal }) {
    const { bundle } = window.fixture;
    const { version, label, enabled, removed } = state;
    switch (method.split(".").at(-1)) {
      case "cursorInfo":
        state.cursors++;
        return { docVersion: version, label, enabled, svgId: label && "node_" + label };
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
          locs: [["hit", [uri, {}]]],
          panel: focus ? { ...window.fixture.full, focus: { ...window.fixture.panel.focus, value: focus } }
                       : window.fixture.full,
        };
      }
      case "virManifest":
        return { runtimeContentId: bundle.runtimeContentId, programContentId: bundle.programContentId };
      case "virBundle":
        state.bundles++;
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
