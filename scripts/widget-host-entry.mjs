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
  const [error, setError] = React.useState(null);
  const [revision, advance] = React.useReducer(n => n + 1, 0);
  const minVersion = React.useRef(0);
  const key = JSON.stringify([line, character, revision, refresh]);

  function accept(document) {
    if (document?.uri !== uri || (document.version != null && document.version < minVersion.current)) return false;
    minVersion.current = document.version ?? minVersion.current;
    return true;
  }

  useClientNotificationEffect("textDocument/didChange", event => {
    if (!event.contentChanges?.length || !accept(event.textDocument)) return;
    setProcessing(true);
    setError(null);
    advance();
  }, [uri]);

  // A fatal range (LeanFileProgressKind.fatalError) replaces the final empty
  // progress notification. Waiting for another notification would strand Retry.
  useServerNotificationEffect("$/lean/fileProgress", event => {
    if (!accept(event.textDocument)) return;
    const fatal = event.processing.some(range => range.kind === 2);
    setProcessing(!fatal && event.processing.length > 0);
    setError(fatal ? "Lean could not finish processing this file." : null);
    advance();
  }, [uri]);

  const recheck = React.useCallback(version => {
    minVersion.current = Math.max(minVersion.current, version);
    setError(null);
    advance();
  }, []);

  React.useEffect(() => {
    if (processing || error) return;
    const ac = new AbortController();
    let timer;
    async function lookup(attempt) {
      try {
        const info = await session.current.call(cursorRPC, { pos: { line, character } },
          { abortSignal: ac.signal });
        if (ac.signal.aborted) return;
        if (info.docVersion < minVersion.current) {
          throw new Error("Waiting for updated Blueprint source");
        }
        minVersion.current = info.docVersion;
        setCursor(prev => !info.enabled ? null : {
          key, version: info.docVersion, pos: { line, character },
          focus: info.label ?? prev?.focus ?? null,
          svgId: info.label == null ? prev?.svgId : info.svgId,
          focusVersion: info.label == null ? prev?.focusVersion : info.docVersion,
        });
      } catch {
        if (ac.signal.aborted) return;
        if (attempt < 3) timer = setTimeout(() => lookup(attempt + 1), 1000);
        else setCursor(prev => prev && { ...prev, key, error: "Could not verify the current cursor position." });
      }
    }
    lookup(0);
    return () => {
      ac.abort();
      clearTimeout(timer);
    };
  }, [key, processing, error]);

  const verified = !processing && cursor?.key === key;
  return { cursor, verified, processing, error: error ?? (verified && cursor.error), recheck };
}

function useGraph(session, cursor, verified, active, hops, cone, refresh, recheck) {
  const [graph, setGraph] = React.useState(null);
  const fullGraph = hops === null;
  const focus = fullGraph ? null : cursor.focus;
  const upstreamHops = fullGraph ? null : cone === "down" ? 0 : hops;
  const downstreamHops = fullGraph ? null : cone === "up" ? 0 : hops;
  // Cursor position checks options on the server. It is not part of the graph
  // identity, so moving within a neighborhood does not request another view.
  const key = JSON.stringify([cursor.version, focus, fullGraph, upstreamHops, downstreamHops, refresh]);
  // The projection owns the RPC. A position change only suspends the subscriber
  // until its scoped option and focus are known, even if the request finishes.
  const pending = React.useRef(null);
  React.useEffect(() => () => {
    pending.current?.controller.abort();
    pending.current = null;
  }, [active, key]);

  React.useEffect(() => {
    if (!active || !verified || graph?.key === key) return;
    if (!pending.current) {
      const controller = new AbortController();
      const result = session.current.call(graphRPC, {
        pos: cursor.pos, focus, fullGraph, upstreamHops, downstreamHops,
      }, { abortSignal: controller.signal });
      pending.current = { controller, result };
    }
    let subscribed = true;
    pending.current.result.then(view => {
      if (!subscribed) return;
      pending.current = null;
      if (view.docVersion > cursor.version) {
        recheck(view.docVersion);
      } else if (view.docVersion !== cursor.version) {
        setGraph({ key, error: "Blueprint source changed. Refresh the graph." });
      } else {
        setGraph({ key, view });
      }
    }, error => {
      if (!subscribed) return;
      pending.current = null;
      setGraph({ key, error: mapRpcError(error).message });
    });
    return () => { subscribed = false; };
  }, [active, verified, key, graph?.key, recheck]);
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
    return e(Failure, { error: this.state.error.message ?? String(this.state.error), retry: () => this.setState({ error: null }) });
  }
}

function GraphPanel({ session, ...props }) {
  const [runtime, setRuntime] = React.useState(null);
  const [attempt, retry] = React.useReducer(n => n + 1, 0);
  React.useEffect(() => {
    const ac = new AbortController();
    setRuntime(null);
    acquireWidget(session.current, ac.signal).then(shell => {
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

function GraphView({ session, editor, state, refresh, onRefresh }) {
  const panelId = "vbp-lg-" + React.useId().replace(/[^A-Za-z0-9_-]/g, "");
  const [hops, setHops] = React.useState(2);
  const [cone, setCone] = React.useState("both");
  const [isOpen, setOpen] = React.useState(true);
  const { cursor, verified, processing, recheck } = state;
  const { view, error, busy } = useGraph(session, cursor, verified, isOpen && !processing,
    hops, cone, refresh, recheck);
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
  if (!view?.panel) return null;
  const { panel, dot } = view;
  // All has no seed. It can still highlight a cursor from the displayed version.
  const focused = !busy && (hops !== null || cursor.focusVersion === view.docVersion);
  return e(GraphBoundary, null, e(GraphPanel, {
    session, panelId, isOpen, busy: isOpen && busy, hops: String(hops ?? ""), cone,
    onToggle: event => {
      if (event.target === event.currentTarget) setOpen(event.currentTarget.open);
    },
    onSelectHops: event => setHops(event.currentTarget.value === "" ? null : Number(event.currentTarget.value)),
    onSelectCone: event => setCone(event.currentTarget.value),
    onRefresh, panel, dot,
    activeSvgId: focused ? cursor.svgId : null,
    centerOnVertex: focused ? toDotDecodedKey(cursor.focus) : null,
    attributer, onClickNode, GraphvizDisplay, Maximizable,
  }));
}

function DocumentGraph({ editor, pos }) {
  const session = React.useRef(null);
  session.current = useRpcSession();
  const [refresh, onRefresh] = React.useReducer(n => n + 1, 0);
  const state = useCursor(session, pos.uri, pos.line, pos.character, refresh);
  if (state.error) {
    return state.cursor ? e(Failure, { error: state.error, retry: () => state.recheck(0) }) : null;
  }
  if (!state.cursor) return null;
  return e(GraphView, { session, editor, state, refresh, onRefresh });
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
