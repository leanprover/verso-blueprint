/*
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
*/

// Infoview owns document events, RPC sessions and navigation. The VIR program
// renders the graph and previews, using editor components and offline math supplied here.
import * as React from "react";
import {
  EditorContext, importWidgetModule, mapRpcError, useClientNotificationEffect, useEvent,
  useRpcSession, useServerNotificationEffect,
} from "@leanprover/infoview";
import GraphvizDisplay from "widget_module:hash,GRAPHVIZ_DISPLAY_HASH";
import Maximizable from "widget_module:hash,MAXIMIZABLE_HASH";
import { acquireWidget } from "./widget-runtime.mjs";

const e = React.createElement;
const cursorRPC = "Informal.Widget.BlueprintGraph.cursorInfo";
const documentRPC = "Informal.Widget.BlueprintWidget.documentView";
const statementRPC = "Informal.Widget.BlueprintWidget.statementView";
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
          declaration: info.declaration, manual: info.manual,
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

function useProjection(session, state, active, rpc, params, identity) {
  const { cursor, verified, recheck } = state;
  const [reply, setReply] = React.useState(null);
  const key = JSON.stringify([cursor.version, ...identity]);
  // The projection owns the RPC. A position change only suspends the subscriber
  // until its scoped option and focus are known, even if the request finishes.
  const pending = React.useRef(null);
  React.useEffect(() => () => {
    pending.current?.controller.abort();
    pending.current = null;
  }, [active, key]);

  React.useEffect(() => {
    if (!active || !verified || reply?.key === key) return;
    if (!pending.current) {
      const controller = new AbortController();
      const result = session.current.call(rpc, { pos: cursor.pos, ...params }, { abortSignal: controller.signal });
      pending.current = { controller, result };
    }
    let subscribed = true;
    pending.current.result.then(view => {
      if (!subscribed) return;
      pending.current = null;
      if (view.docVersion > cursor.version) {
        recheck(view.docVersion);
      } else if (view.docVersion !== cursor.version) {
        setReply({ key, error: "Blueprint source changed. Refresh the preview." });
      } else {
        setReply({ key, view });
      }
    }, error => {
      if (!subscribed) return;
      pending.current = null;
      setReply({ key, error: mapRpcError(error).message });
    });
    return () => { subscribed = false; };
  }, [active, verified, key, reply?.key, recheck]);
  return { view: reply?.view, error: reply?.error, busy: !verified || reply?.key !== key };
}

function Failure({ error, retry, title = "Blueprint graph" }) {
  return e("p", { role: "alert", style: { color: "var(--vscode-errorForeground, red)" } },
    title + ": " + error + " ", e("button", { onClick: retry }, "Retry"));
}

class PanelBoundary extends React.Component {
  state = { error: null };
  static getDerivedStateFromError(error) { return { error }; }
  render() {
    if (!this.state.error) return this.props.children;
    return e(Failure, { title: this.props.title, error: this.state.error.message ?? String(this.state.error), retry: () => this.setState({ error: null }) });
  }
}

function RuntimePanel({ session, preview, pos, ...props }) {
  const [runtime, setRuntime] = React.useState(null);
  const [attempt, retry] = React.useReducer(n => n + 1, 0);
  React.useEffect(() => {
    const ac = new AbortController();
    setRuntime(null);
    Promise.all([
      acquireWidget(session.current, ac.signal, Boolean(preview)),
      preview ? importWidgetModule(session.current, pos, "PREVIEW_MATH_HASH") : null,
    ]).then(([shell, math]) => {
      if (!ac.signal.aborted) setRuntime({ shell, katex: math?.default });
    }).catch(error => {
      if (!ac.signal.aborted) setRuntime({ error: mapRpcError(error).message });
    });
    return () => ac.abort();
  }, [attempt, preview]);
  if (!runtime) return null;
  if (runtime.error) return e(Failure, {
    error: runtime.error, retry, title: preview?.title,
  });
  if (preview) return e(PreviewPanel, {
    renderer: runtime.shell[preview.kind], katex: runtime.katex, preview, pos, ...props,
  });
  return e(runtime.shell.graphPanel, props);
}

function GraphView({ session, editor, state, refresh, onRefresh }) {
  const panelId = "vbp-lg-" + React.useId().replace(/[^A-Za-z0-9_-]/g, "");
  const [hops, setHops] = React.useState(2);
  const [cone, setCone] = React.useState("both");
  const [isOpen, setOpen] = React.useState(true);
  const { cursor, processing } = state;
  const fullGraph = hops === null;
  const focus = fullGraph ? null : cursor.focus;
  const upstreamHops = fullGraph ? null : cone === "down" ? 0 : hops;
  const downstreamHops = fullGraph ? null : cone === "up" ? 0 : hops;
  // Cursor position checks options on the server. It is not part of the graph
  // identity, so moving within a neighborhood does not request another view.
  const params = { focus, fullGraph, upstreamHops, downstreamHops };
  const { view, error, busy } = useProjection(session, state, isOpen && !processing,
    graphRPC, params, [params, refresh]);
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
  return e(PanelBoundary, null, e(RuntimePanel, {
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

const MathContext = React.createContext(null);

function Formula({ source, children, ...attributes }) {
  const { katex, prelude } = React.useContext(MathContext);
  const displayMode = attributes["data-verso-math-mode"] === "display";
  const html = React.useMemo(() =>
    katex.renderToString(prelude ? `${prelude}\n${source}` : source, {
      output: "mathml", displayMode, throwOnError: false, trust: false, macros: {},
    }), [katex, prelude, source, displayMode]);
  return e("span", { ...attributes, dangerouslySetInnerHTML: { __html: html } });
}

const statementPreview = { kind: "statement", title: "Statement Preview", rpc: statementRPC };
const documentPreview = { kind: "document", title: "Document Preview", rpc: documentRPC };

function comparePos(a, b) {
  return a.line - b.line || a.character - b.character;
}

// Map a rendered descendant to its top-level Cast block, including children
// of transparent concatenations that have no wrapper in the DOM.
function sourceAt(sources, element, includedParts) {
  let path = element.closest("[data-verso-block]")?.dataset.versoBlock;
  while (path) {
    if (sources.has(path)) return sources.get(path);
    // Only reverse navigation falls back to the local inclusion. Its body
    // belongs to another file and must not become part of the current marker.
    if (includedParts?.has(path)) return sources.get(path + "-heading");
    const cut = path.lastIndexOf("-");
    if (cut < 0) break;
    path = path.slice(0, cut);
  }
}

// Cursor movement updates only the current marker and this panel's scroll
// position. It never rebuilds the page or scrolls the enclosing Infoview.
function DocumentPane({ view, pos, busy, checking, editor, children }) {
  const box = React.useRef(null);
  const sources = React.useMemo(() =>
    new Map(view.sources.map(entry => [entry.path, entry.range])), [view]);
  const includedParts = React.useMemo(() => new Set(view.includedParts), [view]);
  const index = React.useRef(null);
  React.useLayoutEffect(() => {
    const byRange = new Map();
    for (const block of box.current.querySelectorAll("[data-verso-block]")) {
      const range = sourceAt(sources, block);
      if (!range) continue;
      const roots = byRange.get(range) ?? [];
      if (roots.at(-1)?.contains(block)) continue;
      block.tabIndex = -1;
      roots.push(block);
      byRange.set(range, roots);
    }
    index.current = byRange;
  }, [sources]);

  const current = React.useMemo(() => {
    // An edit can move the cursor before its new source map arrives.
    if (checking) return;
    let end;
    for (const range of sources.values()) {
      if (comparePos(pos, range.start) < 0) break;
      const delta = comparePos(pos, range.end);
      if (delta < 0) return range;
      if (delta === 0) end = range;
    }
    return end;
  }, [sources, pos.line, pos.character, checking]);

  React.useLayoutEffect(() => {
    const port = box.current;
    const marked = index.current.get(current) ?? [];
    for (const block of marked) block.classList.add("vbp-current");
    if (marked.length) {
      marked[0].setAttribute("aria-current", "location");
      const area = port.getBoundingClientRect();
      const bounds = marked[0].getBoundingClientRect();
      const outside = bounds.bottom <= area.top || bounds.top >= area.bottom;
      const clipped = bounds.top < area.top || bounds.bottom > area.bottom;
      if (outside || (clipped && bounds.height <= area.height)) {
        port.scrollTop += bounds.top - area.top - 10;
      }
    }
    return () => {
      marked[0]?.removeAttribute("aria-current");
      for (const block of marked) block.classList.remove("vbp-current");
    };
  }, [current, sources]);

  function revealSource(event) {
    if (busy || event.target.closest("a,button,input,select,textarea,summary")) return;
    const port = box.current;
    const range = event.target === port ? current : sourceAt(sources, event.target, includedParts);
    if (event.type === "keydown") {
      if (event.altKey || event.shiftKey || event.ctrlKey || event.metaKey) return;
      if (event.key === "ArrowDown" || event.key === "ArrowUp") {
        const ranges = Array.from(index.current.keys());
        const i = ranges.indexOf(range);
        const next = event.key === "ArrowDown" ? i + 1 : (i < 0 ? ranges.length : i) - 1;
        const block = index.current.get(ranges[next])?.[0];
        if (block) {
          event.preventDefault();
          block.focus({ preventScroll: true });
          const bounds = block.getBoundingClientRect();
          port.scrollTop += bounds.top - port.getBoundingClientRect().top - 10;
        }
        return;
      }
      if (event.key !== "Enter") return;
    }
    if (range) {
      event.preventDefault();
      editor.revealLocation({ uri: pos.uri, range }).catch(() => {});
    }
  }
  return e("details", { className: "vbp-document", open: true, "aria-busy": busy },
    e("summary", null, "Document Preview", checking && e("span", { className: "vbp-checking" }, " · Checking…")),
    view.warning && e("p", { role: "status" }, view.warning),
    e("div", {
      className: "vbp-document-body", ref: box, role: "region", "aria-label": "Document Preview",
      title: "Double-click to reveal source. Use ↑ and ↓ to choose a block, then Enter to reveal it.",
      "aria-keyshortcuts": "ArrowUp ArrowDown Enter",
      onDoubleClick: revealSource, onKeyDown: revealSource, tabIndex: 0,
    }, e("fieldset", { disabled: busy }, children)));
}

function PreviewPanel({ renderer, katex, preview, view, busy, checking, editor, pos }) {
  const Component = React.useMemo(() => renderer.createPanel(Formula), [renderer]);
  const data = React.useMemo(() => renderer.decode(view.panel), [renderer, view]);
  const onReveal = React.useCallback(event => {
    if (event.currentTarget.matches(":disabled")) return;
    const key = event.currentTarget.value;
    const target = key === "statement" ? view.source : view.targets[Number(key)];
    if (!target) return;
    const [uri, range] = target;
    editor.revealLocation({ uri, range }).catch(() => {});
  }, [editor, view]);
  const statementBusy = preview === statementPreview && busy;
  const content = React.useMemo(() =>
    e(MathContext.Provider, { value: { katex, prelude: view.prelude } },
      e(Component, { [preview.kind]: data, busy: statementBusy, onReveal: statementBusy ? undefined : onReveal })),
    [Component, data, preview, katex, view.prelude, statementBusy, onReveal]);
  return preview === documentPreview ? e(DocumentPane, { view, pos, busy, checking, editor }, content) : content;
}

function PreviewView({ session, editor, state, refresh, onRefresh, pos, preview }) {
  const { cursor, processing } = state;
  const identity = preview === documentPreview ? [refresh] : [cursor.declaration, cursor.focus, refresh];
  const { view, error, busy } = useProjection(session, state, !processing, preview.rpc, {}, identity);
  if (error) return e(Failure, { error, retry: onRefresh, title: preview.title });
  if (!view?.panel) return null;
  return e(PanelBoundary, { title: preview.title },
    e(RuntimePanel, { session, preview, editor, view, busy, pos: { ...pos, ...cursor.pos },
      checking: processing || view.docVersion !== cursor.version }));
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
  const props = { session, editor, state, refresh, onRefresh };
  const preview = state.cursor.manual ? documentPreview : state.cursor.declaration ? statementPreview : null;
  return e(React.Fragment, null,
    preview ? e(PreviewView, { ...props, pos, preview, key: preview.kind }) : null,
    e(GraphView, props));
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
