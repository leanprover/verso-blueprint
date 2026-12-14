/*
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
*/

// Infoview owns document events, RPC sessions and navigation. The VIR program
// renders the panel with the Graphviz and maximization components supplied here.
import * as React from "react";
import {
  EditorContext, mapRpcError, useClientNotificationEffect, useEvent,
  useRpcSession, useServerNotificationEffect,
} from "@leanprover/infoview";
import GraphvizDisplay from "widget_module:hash,GRAPHVIZ_DISPLAY_HASH";
import Maximizable from "widget_module:hash,MAXIMIZABLE_HASH";
import { acquireWidget } from "./widget-runtime.mjs";

const e = React.createElement;
const cursorRPC = "Informal.Widget.BlueprintGraph.cursorInfo";
const graphRPC = "Informal.Widget.BlueprintGraph.graphView";

function toDotDecodedKey(name) {
  if (!name) return name;
  return name
    .replace(/\\+"/g, (m) => "\\".repeat((m.length - 1) * 2) + '"')
    .replace(/\\+$/g, (m) => "\\".repeat(m.length * 2));
}

// A keyed component scopes all outstanding requests to one document and server.
// Keep the previous picture during cursor verification, but disable navigation.
function useCursor(session, uri, line, character, refresh) {
  const [cursor, setCursor] = React.useState(null);
  const [processing, setProcessing] = React.useState(false);
  const [revision, advance] = React.useReducer(n => n + 1, 0);
  const expectedVersion = React.useRef(null);
  const key = JSON.stringify([line, character, revision, refresh]);

  useClientNotificationEffect("textDocument/didChange", event => {
    if (event?.textDocument?.uri !== uri || !event.contentChanges?.length) return;
    expectedVersion.current = event.textDocument.version;
    setProcessing(true);
    advance();
  }, [uri]);

  useServerNotificationEffect("$/lean/fileProgress", event => {
    if (event?.textDocument?.uri !== uri) return;
    const busy = event.processing?.length > 0;
    setProcessing(busy);
    if (!busy) advance();
  }, [uri]);

  React.useEffect(() => {
    if (processing) return;
    const ac = new AbortController();
    let timer;
    async function lookup(attempt) {
      try {
        const info = await session.current.call(cursorRPC, { pos: { line, character } },
          { abortSignal: ac.signal });
        if (ac.signal.aborted) return;
        if (expectedVersion.current != null && info.docVersion < expectedVersion.current) {
          throw new Error("Waiting for updated Blueprint source");
        }
        expectedVersion.current = null;
        setCursor(prev => !info.enabled ? null : {
          key, version: info.docVersion, pos: { line, character },
          focus: info.label ?? prev?.focus ?? null,
          svgId: info.label == null ? prev?.svgId : info.svgId,
        });
      } catch {
        if (ac.signal.aborted) return;
        if (attempt < 3) timer = setTimeout(() => lookup(attempt + 1), 1000);
        else setCursor(null);
      }
    }
    lookup(0);
    return () => {
      ac.abort();
      clearTimeout(timer);
    };
  }, [key, processing]);

  return { cursor, verified: !processing && cursor?.key === key };
}

function useGraph(session, cursor, verified, hops, cone, refresh) {
  const [graph, setGraph] = React.useState(null);
  const fullGraph = hops === null;
  const focus = fullGraph ? null : cursor.focus;
  const upstreamHops = fullGraph ? null : cone === "down" ? 0 : hops;
  const downstreamHops = fullGraph ? null : cone === "up" ? 0 : hops;
  // Cursor position checks options on the server. It is not part of the graph
  // identity, so moving within a neighborhood does not request another view.
  const key = JSON.stringify([cursor.version, focus, fullGraph, upstreamHops, downstreamHops, refresh]);
  React.useEffect(() => {
    if (!verified || graph?.key === key) return;
    const ac = new AbortController();
    session.current.call(graphRPC, {
      pos: cursor.pos, focus, fullGraph, upstreamHops, downstreamHops,
    }, { abortSignal: ac.signal }).then(view => {
      if (ac.signal.aborted) return;
      if (view.docVersion !== cursor.version) {
        setGraph({ key, error: "Blueprint source changed. Refresh the graph." });
        return;
      }
      setGraph({ key, view });
    }).catch(error => {
      if (!ac.signal.aborted) setGraph({ key, error: mapRpcError(error).message });
    });
    return () => ac.abort();
  }, [verified, key, graph?.key]);
  return { view: graph?.view, error: graph?.error, busy: !verified || graph?.key !== key };
}

function Failure({ error, retry }) {
  return e("p", { role: "alert", style: { color: "var(--vscode-errorForeground, red)" } },
    "Blueprint graph: " + error + " ", e("button", { onClick: retry }, "Retry"));
}

class GraphBoundary extends React.Component {
  state = { error: null };
  static getDerivedStateFromError(error) { return { error }; }
  render() {
    if (!this.state.error) return this.props.children;
    return e(Failure, { error: this.state.error.message, retry: () => this.setState({ error: null }) });
  }
}

function GraphPanel({ session, ...props }) {
  const [runtime, setRuntime] = React.useState(null);
  const [attempt, retry] = React.useReducer(n => n + 1, 0);
  React.useEffect(() => {
    const ac = new AbortController();
    setRuntime(null);
    acquireWidget(session.current, ac.signal).then(({ shell }) => {
      if (!ac.signal.aborted) setRuntime({ shell });
    }).catch(error => {
      if (!ac.signal.aborted) setRuntime({ error: mapRpcError(error).message });
    });
    return () => ac.abort();
  }, [attempt]);
  if (!runtime) return null;
  if (runtime.error) return e(Failure, { error: runtime.error, retry });
  return e(runtime.shell.graphPanel, props);
}

function GraphView({ session, editor, cursor, verified, refresh, onRefresh }) {
  const panelId = "vbp-lg-" + React.useId().replace(/[^A-Za-z0-9_-]/g, "");
  const [hops, setHops] = React.useState(2);
  const [cone, setCone] = React.useState("both");
  const [isOpen, setOpen] = React.useState(true);
  const { view, error, busy } = useGraph(session, cursor, verified, hops, cone, refresh);
  const locations = React.useMemo(() =>
    new Map((view?.locs ?? []).map(([label, loc]) => [toDotDecodedKey(label), loc])), [view]);
  const attributer = React.useCallback(d => {
    if (d?.tag === "g" && d.attributes?.class?.split(/\s+/).includes("node") && locations.has(d.key)) {
      d.attributes.cursor = "pointer";
    }
  }, [locations]);
  const onClickNode = React.useCallback((_event, d) => {
    const target = locations.get(d?.key);
    if (busy || !target) return;
    const [uri, range] = target;
    editor.revealLocation({ uri, range }).catch(() => {});
  }, [editor, locations, busy]);

  if (error) return e(Failure, { error, retry: onRefresh });
  if (!view || (!view.hasNodes && !view.warnings.length && !view.notes.length)) return null;
  return e(GraphBoundary, null, e(GraphPanel, {
    session, panelId, isOpen, busy, hops, cone,
    onToggle: event => setOpen(event.currentTarget.open),
    onSelectHops: setHops, onSelectCone: setCone, onRefresh,
    focusLabel: cursor.focus, activeSvgId: cursor.svgId,
    centerOnVertex: toDotDecodedKey(cursor.focus),
    hasNodes: view.hasNodes, dot: view.dot,
    shownNodes: view.shownNodes, totalNodes: view.totalNodes,
    warnings: view.warnings, notes: view.notes,
    attributer, onClickNode, GraphvizDisplay, Maximizable,
  }));
}

function DocumentGraph({ editor, pos }) {
  const session = React.useRef(null);
  session.current = useRpcSession();
  const [refresh, onRefresh] = React.useReducer(n => n + 1, 0);
  const { cursor, verified } = useCursor(session, pos.uri, pos.line, pos.character, refresh);
  if (!cursor) return null;
  return e(GraphView, { session, editor, cursor, verified, refresh, onRefresh });
}

export default function BlueprintWidgetHost({ pos }) {
  const editor = React.useContext(EditorContext);
  const [server, restart] = React.useReducer(n => n + 1, 0);
  const [stopped, setStopped] = React.useState(false);
  useEvent(editor.events.serverStopped, reason => setStopped(Boolean(reason)), []);
  useEvent(editor.events.serverRestarted, () => {
    setStopped(false);
    restart();
  }, []);
  if (!pos?.uri || stopped) return null;
  return e(DocumentGraph, { key: JSON.stringify([pos.uri, server]), editor, pos });
}
