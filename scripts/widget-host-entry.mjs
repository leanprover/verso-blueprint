/*
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
*/

// Infoview owns document events, RPC sessions and navigation. The VIR program
// renders the graph and previews, using editor components and offline math supplied here.
import * as React from "react";
import { failureMessage } from "../src/VersoBlueprint/Commands/preview-runtime-base.mjs";
import { renderFormula } from "../src/VersoBlueprint/Commands/preview-runtime-hydration.mjs";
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
const availabilityRPC = "Informal.Widget.BlueprintGraph.availability";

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
  const key = JSON.stringify([rpc, cursor.version, ...identity]);
  // The projection owns the RPC. A position change only suspends the subscriber
  // until its scoped option and focus are known, even if the request finishes.
  const pending = React.useRef(null);
  React.useEffect(() => () => {
    pending.current?.controller.abort();
    pending.current = null;
  }, [active, key]);

  React.useEffect(() => {
    if (!rpc) {
      setReply(null);
      return;
    }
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
        setReply({ rpc, key, error: "Blueprint source changed. Refresh the preview." });
      } else {
        setReply({ rpc, key, view });
      }
    }, error => {
      if (!subscribed) return;
      pending.current = null;
      setReply({ rpc, key, error: rpcFailureMessage(error) });
    });
    return () => { subscribed = false; };
  }, [active, verified, key, reply?.key, recheck]);
  // During an edit retain only a reply for the same kind of projection.
  if (reply?.rpc !== rpc) return { busy: true };
  return { view: reply?.view, error: reply?.error, busy: !verified || reply?.key !== key };
}

function rpcFailureMessage(error) {
  try { return failureMessage(mapRpcError(error)); }
  catch { return failureMessage(error); }
}

function Failure({ error, retry, title = "Blueprint graph" }) {
  return e("p", { role: "alert", style: { color: "var(--vscode-errorForeground, red)" } },
    title + ": " + error + " ", e("button", { onClick: retry }, "Retry"));
}

class PanelBoundary extends React.Component {
  state = { failure: null };
  static getDerivedStateFromError(error) { return { failure: { error } }; }
  render() {
    const { failure } = this.state;
    if (failure === null) return this.props.children;
    return e(Failure, {
      title: this.props.title, error: failureMessage(failure.error),
      retry: () => this.setState({ failure: null }),
    });
  }
}

// Delay the message, never the navigation guard. A quick reply or unmount
// cancels the timer, and status text never pushes the reading area down.
function Status({ message }) {
  const [shown, setShown] = React.useState("");
  React.useEffect(() => {
    if (!message) return;
    const timer = setTimeout(() => setShown(message), 250);
    return () => {
      clearTimeout(timer);
      setShown("");
    };
  }, [message]);
  return e("span", { className: "vbp-status", role: "status" }, shown);
}

function Loading({ graph }) {
  return e("div", { className: "vbp-loading", "aria-busy": true },
    e(Status, { message: graph ? "Loading graph…" : "Loading preview…" }));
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
      if (!ac.signal.aborted) setRuntime({ error: rpcFailureMessage(error) });
    });
    return () => ac.abort();
  }, [attempt, preview]);
  if (!runtime) return preview === statementPreview ? null : e(Loading, { graph: !preview });
  if (runtime.error) return e(Failure, {
    error: runtime.error, retry, title: preview?.title,
  });
  if (preview) return e(PreviewPanel, {
    renderer: runtime.shell[preview.kind], katex: runtime.katex, preview, pos, ...props,
  });
  return e(runtime.shell.graphPanel, props);
}

function useGraph({ session, editor, state, refresh, onRefresh }, open, link) {
  const panelId = "vbp-lg-" + React.useId().replace(/[^A-Za-z0-9_-]/g, "");
  const [hops, setHops] = React.useState(2);
  const [cone, setCone] = React.useState("both");
  const { cursor, processing } = state;
  const fullGraph = hops === null;
  const focus = fullGraph ? null : cursor.focus;
  const upstreamHops = fullGraph ? null : cone === "down" ? 0 : hops;
  const downstreamHops = fullGraph ? null : cone === "up" ? 0 : hops;
  // Cursor position checks options on the server. It is not part of the graph
  // identity, so moving within a neighborhood does not request another view.
  const params = { focus, fullGraph, upstreamHops, downstreamHops };
  const { view, error, busy } = useProjection(session, state, open && !processing,
    graphRPC, params, [params, refresh]);
  const locations = React.useMemo(() =>
    new Map((view?.locs ?? []).map(loc => [toDotDecodedKey(loc.key), loc])), [view]);
  const attributer = React.useCallback(d => {
    if (d?.tag === "g" && d.attributes?.class?.split(/\s+/).includes("node") && locations.has(d.key)) {
      d.attributes.cursor = "pointer";
    }
  }, [locations]);
  const onClickNode = React.useCallback((_event, d) => {
    const target = locations.get(d?.key);
    if (busy || !target) return;
    const { uri, range } = target;
    link(target);
    editor.revealLocation({ uri, range }).catch(() => {});
  }, [editor, locations, busy, link]);

  if (error) return { body: e(Failure, { error, retry: onRefresh }) };
  if (!view?.panel) {
    // A probe after a plain-file edit can supersede an earlier empty graph.
    const empty = Boolean(view && (cursor.manual || view.docVersion === cursor.version));
    return { busy, empty, loading: !empty, body: !empty && open && e(Loading, { graph: true }) };
  }
  const { panel, dot } = view;
  // All has no seed. It can still highlight a cursor from the displayed version.
  const focused = !busy && (hops !== null || cursor.focusVersion === view.docVersion);
  const body = e(PanelBoundary, null, e(RuntimePanel, {
    session, panelId, busy, hops: String(hops ?? ""), cone,
    onSelectHops: event => setHops(event.currentTarget.value === "" ? null : Number(event.currentTarget.value)),
    onSelectCone: event => setCone(event.currentTarget.value),
    onRefresh, panel, dot,
    activeSvgId: focused ? cursor.svgId : null,
    centerOnVertex: focused ? toDotDecodedKey(cursor.focus) : null,
    attributer, onClickNode, GraphvizDisplay, Maximizable,
  }));
  return { body, busy, count: view.count, stale: view.docVersion !== cursor.version };
}

const MathContext = React.createContext(null);

function Formula({ source, children, ...attributes }) {
  const { katex, prelude } = React.useContext(MathContext);
  const displayMode = attributes["data-verso-math-mode"] === "display";
  const html = React.useMemo(() =>
    renderFormula(katex, source, prelude, displayMode, "mathml"),
    [katex, prelude, source, displayMode]);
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
function sourceRangeAt(sources, pos) {
  let end;
  for (const range of sources.values()) {
    if (comparePos(pos, range.start) < 0) break;
    const delta = comparePos(pos, range.end);
    if (delta < 0) return range;
    if (delta === 0) end = range;
  }
  return end;
}

function DocumentPane({ view, pos, busy, checking, visible, editor, children, target, onTarget }) {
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
    if (checking || !visible) return;
    return sourceRangeAt(sources, pos);
  }, [sources, pos.line, pos.character, checking, visible]);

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

  // Resolve a graph click only against its own source range and version.
  // A cold chapter may arrive after the editor has already moved.
  React.useLayoutEffect(() => {
    if (!target || busy || target.version !== view.docVersion) return;
    const range = sourceRangeAt(sources, target.range.start);
    const roots = index.current.get(range) ?? [];
    const card = roots.flatMap(root => root.matches("[data-bp-label]") ? [root] :
      Array.from(root.querySelectorAll("[data-bp-label]")))
      .find(node => node.dataset.bpLabel === target.label);
    if (card && visible) {
      card.tabIndex = -1;
      card.focus({ preventScroll: true });
      const port = box.current;
      port.scrollTop += card.getBoundingClientRect().top - port.getBoundingClientRect().top - 10;
    }
    onTarget(Boolean(card));
  }, [target, busy, sources, visible, onTarget]);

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
  return e("div", { className: "vbp-document", "aria-busy": busy },
    view.warning && e("p", { role: "status" }, view.warning),
    e("div", {
      className: "vbp-document-body", ref: box, role: "region", "aria-label": "Document Preview",
      title: "Double-click to reveal source. Use ↑ and ↓ to choose a block, then Enter to reveal it.",
      "aria-keyshortcuts": "ArrowUp ArrowDown Enter",
      onDoubleClick: revealSource, onKeyDown: revealSource, tabIndex: 0,
    }, e("fieldset", { disabled: busy }, children)));
}

function PreviewPanel({ renderer, katex, preview, view, busy, checking, visible, editor, pos, target, onTarget }) {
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
  return preview === documentPreview ? e(DocumentPane, {
    view, pos, busy, checking, visible, editor, target, onTarget,
  }, content) : content;
}

function PreviewView({ session, editor, state, onRefresh, pos, preview, reply, visible, target, onTarget }) {
  const { cursor, processing } = state;
  const { view, error, busy } = reply;
  if (error) return e(Failure, { error, retry: onRefresh, title: preview.title });
  if (!view?.panel) return visible && busy && preview === documentPreview ? e(Loading) : null;
  return e(PanelBoundary, { title: preview.title },
    e(RuntimePanel, { session, preview, editor, view, busy, visible, target, onTarget, pos: { ...pos, ...cursor.pos },
      checking: processing || view.docVersion !== cursor.version }));
}

const panelCss = `
.vbp-live-graph-panel { margin: .25rem 0 }
.vbp-live-graph-summary { cursor: pointer; user-select: none; font-weight: 600; margin-bottom: .3rem }
.vbp-status { font-weight:normal; color:var(--vscode-descriptionForeground, inherit) }
.vbp-live-graph-summary .vbp-status { float:right; max-width:42%; white-space:nowrap; overflow:hidden; text-overflow:ellipsis }
.vbp-loading { min-height:6rem }
.vbp-modes { display:flex; padding:2px; gap:2px; margin-block:.35rem .55rem;
  background:var(--vscode-editor-background); border-radius:.35rem;
  border:1px solid var(--vscode-contrastBorder,var(--vscode-panel-border,currentColor)) }
.vbp-modes label { flex:1; position:relative; text-align:center; min-width:0 }
.vbp-modes input { position:absolute; inset:0; width:100%; height:100%; opacity:0; cursor:pointer; margin:0 }
.vbp-modes span { display:block; padding:.25rem .1rem; border:1px solid transparent; border-radius:.25rem }
.vbp-modes input:not(:checked):hover + span { background:var(--vscode-list-hoverBackground) }
.vbp-modes input:checked + span { color:var(--vscode-button-foreground,white);
  background:var(--vscode-button-background,#005fb8); border-color:var(--vscode-contrastActiveBorder,transparent) }
.vbp-modes input:focus-visible + span, .vbp-document [data-bp-label]:focus {
  outline:2px solid var(--vscode-focusBorder,currentColor); outline-offset:1px }
.vbp-panes > div { min-width:0 }
.vbp-panes.vbp-split { display:grid; gap:.5rem; align-items:start;
  container: vbp-split / inline-size;
  grid-template-columns:repeat(auto-fit,minmax(min(100%, 310px), 1fr)) }
@container vbp-split (width < calc(620px + .5rem)) {
  .vbp-split .vbp-document-body { max-height:max(9rem, 33vh) }
  .vbp-split .vbp-live-graph > div { max-height:max(9rem, 35vh) }
}
`;

// Store only UI preferences in this Infoview. Never carry a target or a
// document reply across the URI/server boundary.
function usePreference(key, fallback) {
  const [value, setValue] = React.useState(() => {
    try { return sessionStorage.getItem(key) ?? fallback; } catch { return fallback; }
  });
  const update = React.useCallback(next => {
    setValue(next);
    try { sessionStorage.setItem(key, next); } catch { /* Storage is optional. */ }
  }, [key]);
  return [value, update];
}

const modes = { preview: "Preview", split: "Split", graph: "Graph" };

function ViewSelector({ selected, select }) {
  const name = React.useId();
  // Native radio buttons give a single tab stop and cyclic arrow navigation.
  function onKeyDown(event) {
    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
    if (event.key !== "Home" && event.key !== "End") return;
    event.preventDefault();
    const options = event.currentTarget.querySelectorAll("input");
    const option = event.key === "Home" ? options[0] : options[options.length - 1];
    option.focus();
    option.click();
  }
  return e("div", { className: "vbp-modes", role: "radiogroup", "aria-label": "Blueprint view", onKeyDown },
    Object.entries(modes).map(([value, title]) => e("label", { key: value },
      e("input", { type: "radio", name, value, checked: selected === value, onChange: () => select(value) }),
      e("span", null, title))));
}

// A jump may move the editor before the chapter arrives. Accept its own
// selection, but never let a late page override a subsequent cursor move.
function currentTarget(pending, cursor) {
  if (!pending || pending.version !== cursor.version) return null;
  const { start, end } = pending.range;
  if (cursor.pos === pending.origin ||
      (comparePos(start, cursor.pos) <= 0 && comparePos(cursor.pos, end) <= 0)) return pending;
  return null;
}

function BlueprintPanel(props) {
  const { state, pos, session, refresh } = props;
  const { manual, declaration, version } = state.cursor;
  const preview = manual ? documentPreview : declaration ? statementPreview : null;
  const [disclosure, setDisclosure] = usePreference("vbp.panel", "open");
  const [savedMode, select] = usePreference("vbp.view", "preview");
  const mode = Object.hasOwn(modes, savedMode) ? savedMode : "preview";
  const open = disclosure === "open";
  const [pending, setPending] = React.useState(null);
  const target = manual && open ? currentTarget(pending, state.cursor) : null;
  const link = React.useCallback(location => {
    setPending(manual && location.uri === pos.uri ? { ...location, version, origin: state.cursor.pos } : null);
  }, [manual, pos.uri, version, state.cursor.pos]);

  // A saved Graph selection must not wait for chapter rendering. Split starts
  // both projections together. An empty graph falls back to the chapter.
  const wantGraph = !manual || mode !== "preview";
  const graph = useGraph(props, open && wantGraph, link);
  const availability = useProjection(session, state, !manual && !open && !state.processing,
    availabilityRPC, {}, [refresh]);
  const showPreview = !manual || mode !== "graph" || Boolean(graph.empty);
  const showGraph = wantGraph && !graph.empty;
  const identity = manual ? [refresh] : [declaration, state.cursor.focus, refresh];
  const reply = useProjection(session, state,
    Boolean(preview && open && !state.processing && (showPreview || target)), preview?.rpc, {}, identity);
  const hasChoice = manual && (wantGraph ? !graph.empty : Boolean(reply.view?.hasGraph || reply.error));
  const onTarget = React.useCallback(found => {
    if (found && !showPreview) select("preview");
    else setPending(null);
  }, [showPreview, select]);
  React.useEffect(() => {
    if (!target || reply.error) setPending(null);
  }, [target, reply.error]);

  if (!manual) {
    // Keep the summary mounted (and focused) across the handoff from the
    // collapsed availability probe to the first full graph request.
    const probed = availability.view?.hasGraph ?? Boolean(availability.error);
    const hasGraph = graph.loading || (!open && availability.view) ? probed : Boolean(graph.body);
    if (!hasGraph && !(open && (reply.view?.panel || reply.error))) return null;
  }
  const checking = open && (state.processing || (showGraph && graph.stale) ||
    (showPreview && reply.view && reply.view.docVersion !== version));
  // Keep the node count in the disclosure name, separate from live progress.
  const summary = open && showGraph && graph.count ? "Blueprint (" + graph.count + ")" : "Blueprint";
  // The document stays mounted to preserve proof folds and selection.
  // Graphviz must only measure a visible container.
  return e("details", { className: "vbp-live-graph-panel", open,
    "aria-busy": Boolean(open && showGraph && graph.busy),
    onToggle: event => {
      if (event.target === event.currentTarget) setDisclosure(event.target.open ? "open" : "closed");
    },
  },
    e("summary", { className: "vbp-live-graph-summary", "aria-label": summary }, summary,
      e(Status, { message: checking ? "Checking…" : target && !showPreview ? "Opening preview…" : "" })),
    e("style", null, panelCss),
    hasChoice && e(ViewSelector, { selected: mode, select: next => { setPending(null); select(next); } }),
    e("div", { className: hasChoice && mode === "split" ? "vbp-panes vbp-split" : "vbp-panes" },
      e("div", { hidden: !showPreview }, preview && e(PreviewView, {
        ...props, preview, reply, visible: open && showPreview, key: preview.kind, target, onTarget,
      })),
      e("div", { hidden: !showGraph, role: "region", "aria-label": "Dependency graph" },
        open && showGraph && graph.body)));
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
  return e(BlueprintPanel, { session, editor, state, refresh, onRefresh, pos });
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
