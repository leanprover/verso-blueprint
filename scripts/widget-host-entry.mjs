// Thin Infoview host for the Blueprint Graph + live VersoCast Blueprint Preview widget.
//
// Bundled by `scripts/build-widget-host.mjs` into `src/VersoBlueprint/blueprint-widget-host.mjs`
// so downstream Blueprint packages run VIR + VersoCast + KaTeX MathML with zero `npm`
// invocation and zero `.vir/runtime.wasm` disk setup.
//
// All UI rendering (BlueprintGraph toolbar/cones/focus CSS/warnings, BlueprintPreview chrome,
// Cast document & Blueprint directive cards, Debug timing panel) lives in Lean/VIR
// (`VersoBlueprintVir.Widget.*`). This host owns only:
// - Ref-counted, instance-tracked VIR runtime acquisition from `VersoBlueprintVir.widgetResources`
// - Infoview RPC & LSP notification lifecycles (`cursorInfo`, `graphView`, `previewDocument`)
// - Native ProofWidgets (`GraphvizDisplay`, `Maximizable`) and offline KaTeX MathML leaves.

import * as React from "react";
import {
  DocumentPosition,
  EditorContext,
  InteractiveCode,
  TaggedText_stripTags,
  mapRpcError,
  useClientNotificationEffect,
  useEvent,
  useRpcSession,
  useServerNotificationEffect,
} from "@leanprover/infoview";
import GraphvizDisplay from "widget_module:hash,GRAPHVIZ_DISPLAY_HASH";
import Maximizable from "widget_module:hash,MAXIMIZABLE_HASH";
import { prepareRuntime } from "../.lake/packages/lean_vir/web/src/vir-runtime.js";
import { createBrowserHostBindings } from "../.lake/packages/lean_vir/web/src/vir-host-bindings.js";
import { createBrowserReactHostBindings } from "../.lake/packages/lean_vir/web/src/vir-react-host-bindings.js";
import katex from "../.lake/packages/verso/vendored-js/katex/katex.mjs";

const e = React.createElement;

const CURSOR_INFO_RPC = "Informal.Widget.BlueprintGraph.cursorInfo";
const GRAPH_VIEW_RPC = "Informal.Widget.BlueprintGraph.graphView";
const PREVIEW_DOCUMENT_RPC = "Informal.Widget.BlueprintWidget.previewDocument";
const CURSOR_CARD_RPC = "Informal.Widget.BlueprintWidget.cursorCard";
const VIR_MANIFEST_RPC = "Informal.Widget.BlueprintWidget.virManifest";
const VIR_BUNDLE_RPC = "Informal.Widget.BlueprintWidget.virBundle";

const DEFAULT_HOPS = 2;
const EMPTY_LOCS = [];
const EMPTY_WARNINGS = [];
const EMPTY_NOTES = [];
const TREND_LENGTH = 30;
const EMPTY_TIMING_REPORT = Object.freeze({
  measurement: null,
  details: [],
  notes: [],
  history: [],
});

/**
 * Detect the active VS Code color theme from `document.body.classList` so Graphviz
 * DOT colors and the compact legend stay legible in Light, Dark, and High Contrast themes.
 */
function detectVscodeTheme() {
  if (typeof document === "undefined" || !document.body?.classList) {
    return "light";
  }
  const cls = document.body.classList;
  if (cls.contains("vscode-high-contrast-light")) return "light";
  if (cls.contains("vscode-high-contrast")) return "hc";
  if (cls.contains("vscode-dark")) return "dark";
  return "light";
}

function useVscodeTheme() {
  const [theme, setTheme] = React.useState(detectVscodeTheme);
  React.useEffect(() => {
    if (typeof document === "undefined" || !document.body || typeof MutationObserver === "undefined") {
      return;
    }
    const sync = () => {
      const next = detectVscodeTheme();
      setTheme((prev) => (prev === next ? prev : next));
    };
    sync();
    const observer = new MutationObserver(sync);
    observer.observe(document.body, { attributes: true, attributeFilter: ["class"] });
    return () => observer.disconnect();
  }, []);
  return theme;
}

// Shared per-document TeX macro prelude so the singleton KaTeX math leaf created
// inside `VersoBlueprint.Vir.Widget.createShell` tracks `tex_prelude` dynamically.
const TexPreludeContext = React.createContext("");

function BlueprintMathFormula({ source, children: _children, ...attributes }) {
  const prelude = React.useContext(TexPreludeContext);
  const displayMode = attributes["data-verso-math-mode"] === "display";
  const html = React.useMemo(
    () =>
      katex.renderToString(prelude ? `${prelude}\n${source}` : source, {
        displayMode,
        // Native Chromium MathML renders crisply in both dark and light VS Code themes
        // without requiring external KaTeX webfont files or doubling HTML + MathML.
        output: "mathml",
        throwOnError: false,
        trust: false,
        macros: {},
      }),
    [prelude, source, displayMode],
  );
  return e("span", { ...attributes, dangerouslySetInnerHTML: { __html: html } });
}

function decodeBase64Bytes(base64) {
  const binary = globalThis.atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function toDotDecodedKey(name) {
  if (!name) return name;
  return name
    .replace(/\\+"/g, (m) => "\\".repeat((m.length - 1) * 2) + '"')
    .replace(/\\+$/g, (m) => "\\".repeat(m.length * 2));
}

function findPreviewCardByLabel(section, publicLabel) {
  if (!section || !publicLabel) return null;
  let fallback = null;
  for (const el of section.querySelectorAll("[data-bp-label]")) {
    if (el.getAttribute("data-bp-label") !== publicLabel) continue;
    if (el.classList.contains("vbp-card-statement")) return el;
    if (!fallback) fallback = el;
  }
  return fallback;
}

const PANEL_OPEN_STORAGE_KEY = "vbp.widget.panelOpen";
const DOC_TAB_STORAGE_KEY = "vbp.widget.docTab";
let persistedPanelOpen = true;
let persistedDocTab = null;

function readPersistedPanelOpen() {
  try {
    const raw = globalThis.sessionStorage?.getItem(PANEL_OPEN_STORAGE_KEY);
    if (raw === "true") return true;
    if (raw === "false") return false;
  } catch (_err) {}
  return persistedPanelOpen;
}

function writePersistedPanelOpen(next) {
  persistedPanelOpen = Boolean(next);
  try {
    globalThis.sessionStorage?.setItem(PANEL_OPEN_STORAGE_KEY, persistedPanelOpen ? "true" : "false");
  } catch (_err) {}
}

function readPersistedDocTab() {
  try {
    const raw = globalThis.sessionStorage?.getItem(DOC_TAB_STORAGE_KEY);
    if (raw === "preview" || raw === "graph") return raw;
  } catch (_err) {}
  return persistedDocTab;
}

function writePersistedDocTab(next) {
  const normalized = next === "graph" ? "graph" : "preview";
  persistedDocTab = normalized;
  try {
    globalThis.sessionStorage?.setItem(DOC_TAB_STORAGE_KEY, normalized);
  } catch (_err) {}
}

// Per-content-ID ref-counted VIR runtime cache.
// Each concrete `program` instance gets a unique `instanceId` so recreating a failed
// program from identical content IDs never shares `JSL` handles across instances.
// Leases are reserved synchronously (never across an `await` boundary) so concurrent
// evictions cannot dispose an entry before its caller acquires a reference.
const entriesByKey = new Map();
const pendingByKey = new Map();
let latestKey = null;
let nextProgramInstanceId = 0;

function disposeIfUnused(entry) {
  if (!entry || entry.disposed || entry.refCount !== 0) return;
  entry.disposed = true;
  if (entriesByKey.get(entry.key) === entry) {
    entriesByKey.delete(entry.key);
  }
  try {
    entry.program.dispose();
  } catch (_err) {}
}

function disposeIfUnusedAndStale(entry) {
  if (!entry || entry.disposed) return;
  const unhealthy = entry.program.status !== "active";
  const stale = entry.key !== latestKey;
  if (entry.refCount === 0 && (stale || unhealthy)) {
    disposeIfUnused(entry);
  }
}

function leaseEntry(entry) {
  if (!entry || entry.disposed || entry.program.status !== "active") {
    throw new Error("Attempted to lease an inactive or disposed VIR widget runtime");
  }
  entry.refCount += 1;
  let released = false;
  return {
    instanceId: entry.instanceId,
    key: entry.key,
    program: entry.program,
    shell: entry.shell,
    release() {
      if (released) return;
      released = true;
      entry.refCount = Math.max(0, entry.refCount - 1);
      disposeIfUnusedAndStale(entry);
    },
  };
}

function throwIfAborted(signal) {
  if (signal?.aborted) {
    const err = new Error("VIR widget acquisition aborted");
    err.name = "AbortError";
    throw err;
  }
}

async function leaseEntryForManifest(rpcSession, manifest, key, signal) {
  for (;;) {
    throwIfAborted(signal);
    const existing = entriesByKey.get(key);
    if (existing && !existing.disposed && existing.program.status === "active") {
      // Reserve synchronously before any `await` so a concurrent eviction cannot dispose it.
      return leaseEntry(existing);
    }
    if (existing) {
      disposeIfUnusedAndStale(existing);
    }

    let pending = pendingByKey.get(key);
    if (!pending || pending.abandoned) {
      const controller = new AbortController();
      const record = {
        promise: null,
        controller,
        waiters: 0,
        abandoned: false,
      };
      record.promise = (async () => {
        const bundle = await rpcSession.call(VIR_BUNDLE_RPC, {}, { abortSignal: controller.signal });
        if (
          bundle?.runtimeContentId !== manifest.runtimeContentId ||
          bundle?.programContentId !== manifest.programContentId
        ) {
          throw new Error("VIR widget bundle content IDs do not match requested manifest");
        }
        const wasmBytes = decodeBase64Bytes(bundle.wasmBase64);
        const runtimeManifest = JSON.parse(bundle.runtimeManifestJson);
        const irPackageSet = bundle.irPackagesBase64.map(decodeBase64Bytes);
        const prepared = await prepareRuntime({
          wasmBytes,
          runtimeManifest,
          expectedRuntimeContentId: bundle.runtimeContentId,
          signal: controller.signal,
          defaultHostBindings: () =>
            createBrowserHostBindings({
              infoviewEditorContext: EditorContext,
              infoviewPositionToTdpp: DocumentPosition.toTdpp,
              reactHostBindings: createBrowserReactHostBindings,
              infoviewUseClientNotificationEffect: useClientNotificationEffect,
              infoviewUseRpcSession: useRpcSession,
              infoviewInteractiveCode: InteractiveCode,
              infoviewStripTags: TaggedText_stripTags,
            }),
        });
        const program = await prepared.createProgram({
          irPackageSet,
          signal: controller.signal,
        });
        if (controller.signal.aborted) {
          program.dispose();
          throwIfAborted(controller.signal);
        }
        let shell;
        try {
          shell = program.call("VersoBlueprint.Vir.Widget.createShell", BlueprintMathFormula);
        } catch (err) {
          program.dispose();
          throw err;
        }
        if (controller.signal.aborted || record.abandoned || record.waiters === 0) {
          program.dispose();
          throwIfAborted(controller.signal);
          const err = new Error("VIR widget acquisition aborted");
          err.name = "AbortError";
          throw err;
        }
        const entry = {
          instanceId: ++nextProgramInstanceId,
          key,
          program,
          shell,
          refCount: 0,
          disposed: false,
        };
        entriesByKey.set(key, entry);
        return entry;
      })().finally(() => {
        if (pendingByKey.get(key) === record) {
          pendingByKey.delete(key);
        }
      });
      pending = record;
      pendingByKey.set(key, pending);
    }

    pending.waiters += 1;
    let countedOut = false;
    const detachWaiter = () => {
      if (countedOut) return;
      countedOut = true;
      pending.waiters = Math.max(0, pending.waiters - 1);
      if (pending.waiters === 0 && !pending.abandoned) {
        pending.abandoned = true;
        // Remove immediately so a replacement caller never joins an aborting entry.
        if (pendingByKey.get(key) === pending) {
          pendingByKey.delete(key);
        }
        pending.controller.abort();
      }
    };
    signal?.addEventListener("abort", detachWaiter, { once: true });
    let entry;
    try {
      entry = await pending.promise;
    } finally {
      signal?.removeEventListener("abort", detachWaiter);
      if (!countedOut) {
        countedOut = true;
        pending.waiters = Math.max(0, pending.waiters - 1);
      }
    }
    if (signal?.aborted) {
      if (pending.waiters === 0) {
        disposeIfUnused(entry);
      }
      throwIfAborted(signal);
    }
    if (!entry.disposed && entry.program.status === "active") {
      return leaseEntry(entry);
    }
    // Entry was disposed or failed concurrently before we resumed: retry cleanly.
  }
}

async function acquireWidgetShell(rpcSession, signal) {
  throwIfAborted(signal);
  const manifest = await rpcSession.call(VIR_MANIFEST_RPC, {}, { abortSignal: signal });
  throwIfAborted(signal);
  if (
    typeof manifest?.runtimeContentId !== "string" ||
    typeof manifest?.programContentId !== "string"
  ) {
    throw new Error("Invalid VIR widget manifest reply");
  }
  const key = `${manifest.runtimeContentId}:${manifest.programContentId}`;
  const lease = await leaseEntryForManifest(rpcSession, manifest, key, signal);
  if (signal?.aborted) {
    lease.release();
    disposeIfUnused(entriesByKey.get(key));
    throwIfAborted(signal);
  }
  latestKey = key;
  for (const cached of [...entriesByKey.values()]) {
    disposeIfUnusedAndStale(cached);
  }
  return lease;
}

function serverTiming(reply) {
  if (!Array.isArray(reply?.timing)) return [];
  return reply.timing
    .filter(
      (phase) =>
        phase &&
        typeof phase.key === "string" &&
        typeof phase.label === "string" &&
        Number.isFinite(phase.nanos) &&
        phase.nanos >= 0,
    )
    .map((phase) => ({
      key: phase.key,
      label: phase.label,
      nanos: Math.round(phase.nanos),
    }));
}

function kilobytes(bytes) {
  const tenths = Math.floor((bytes + 50) / 100);
  return `${Math.floor(tenths / 10)}.${tenths % 10} kB`;
}

const toNanos = (ms) => Math.round(ms * 1e6);

function measureUpdate(update, committed, first) {
  const { notified, requested, received, decoded } = update.times ?? {};
  const server = update.phases.filter((phase) => phase.key !== "decode");
  const serverNanos = server.reduce((sum, phase) => sum + phase.nanos, 0);
  const start = notified ?? requested;
  const label = `${notified !== undefined ? "Last edit" : first ? "Initial preview" : "Refresh"} · v${update.version}`;
  const ordered =
    [start, requested, received, decoded, committed].every(Number.isFinite) &&
    start <= requested &&
    requested <= received &&
    received <= decoded &&
    decoded <= committed;
  if (!ordered || serverNanos > toNanos(received - requested)) {
    return {
      measurement: { label, span: "server only", phases: server },
      warning: "Browser readings were inconsistent with the server's; showing the server phases.",
    };
  }
  const phases = [
    ...(notified !== undefined
      ? [{ key: "lean", label: "Lean", nanos: toNanos(requested - notified) }]
      : []),
    ...server,
    { key: "transport", label: "Transfer", nanos: toNanos(received - requested) - serverNanos },
    { key: "decode", label: "Decode", nanos: toNanos(decoded - received) },
    { key: "render", label: "Render", nanos: toNanos(committed - decoded) },
  ];
  return {
    measurement: {
      label,
      span: notified !== undefined ? "edit → commit" : "request → commit",
      phases,
      total: toNanos(committed - start),
      about:
        notified !== undefined
          ? "From the edit notification to the React commit showing the page."
          : "From the request to the React commit showing the page.",
    },
  };
}

let nextPreviewUpdateId = 0;

function useFollowedCursor(position, current) {
  const [held, setHeld] = React.useState(null);
  const line = position?.line;
  const character = position?.character;
  if (
    current &&
    Number.isInteger(line) &&
    Number.isInteger(character) &&
    (held?.line !== line || held?.character !== character)
  ) {
    const next = { line, character };
    setHeld(next);
    return next;
  }
  return held;
}

class WidgetErrorBoundary extends React.Component {
  state = { error: null, resetKey: this.props.resetKey };

  static getDerivedStateFromProps(props, state) {
    return props.resetKey === state.resetKey
      ? null
      : { error: null, resetKey: props.resetKey };
  }

  static getDerivedStateFromError(error) {
    return { error };
  }

  render() {
    if (this.state.error !== null) {
      return e(
        "p",
        { style: { color: "var(--vscode-errorForeground, red)", fontSize: "0.85em" } },
        `Blueprint widget error: ${this.state.error?.message ?? String(this.state.error)}`,
      );
    }
    return this.props.children;
  }
}

export default function BlueprintWidgetHost(props) {
  const ec = React.useContext(EditorContext);
  const rs = useRpcSession();
  const rsRef = React.useRef(rs);
  rsRef.current = rs;

  const rawPanelId = React.useId();
  const panelId = "vbp-lg-" + rawPanelId.replace(/[^A-Za-z0-9_-]/g, "");

  const uri = props.pos?.uri ?? "";
  const line = props.pos?.line ?? 0;
  const character = props.pos?.character ?? 0;
  const posKey = `${uri}:${line}:${character}`;
  const posRef = React.useRef({ line, character });
  posRef.current = { line, character };

  // 1. Cursor-local option & label lookup (`cursorInfo`).
  const [cursorState, setCursorState] = React.useState({
    uri: "",
    checkedPosKey: "",
    checkedPos: null,
    ready: false,
    enabled: false,
    docVersion: 0,
    snapEndPos: 0,
    currLabel: null,
    currSvgId: null,
    focusLabel: null,
    focusSvgId: null,
  });
  const [hops, setHops] = React.useState(DEFAULT_HOPS);
  const [cone, setCone] = React.useState("both");
  const [panelOpen, setPanelOpen] = React.useState(readPersistedPanelOpen);
  const [docTab, setDocTab] = React.useState(readPersistedDocTab);
  const [linkedCard, setLinkedCard] = React.useState(null);
  const linkedCardSeqRef = React.useRef(0);
  const consumedLinkSeqRef = React.useRef(0);
  const pendingLinkRef = React.useRef(false);
  const graphTheme = useVscodeTheme();
  const [renderedGraphTheme, setRenderedGraphTheme] = React.useState(graphTheme);
  const [refreshSeq, setRefreshSeq] = React.useState(0);
  const [docEventSeq, setDocEventSeq] = React.useState(0);
  const [cursorRetrySeq, setCursorRetrySeq] = React.useState(0);
  const [serverGen, setServerGen] = React.useState(0);
  const cursorRetryCountRef = React.useRef(0);

  // Synchronous selection token and cached request-key refs invalidated immediately
  // on any edit/busy/stop/restart/file-switch so returning to a prior URI always
  // refetches cleanly and double-click handlers reject stale ranges before React commits.
  const lastFetchedGraphKeyRef = React.useRef(null);
  const lastFetchedDocKeyRef = React.useRef(null);
  const selectionTokenRef = React.useRef(0);
  const versionAdvanceTokenRef = React.useRef(0);
  const cursorDocVersionRef = React.useRef(undefined);
  const prevUriRef = React.useRef(uri);
  if (prevUriRef.current !== uri) {
    prevUriRef.current = uri;
    selectionTokenRef.current += 1;
    versionAdvanceTokenRef.current += 1;
    cursorDocVersionRef.current = undefined;
    lastFetchedGraphKeyRef.current = null;
    lastFetchedDocKeyRef.current = null;
    pendingLinkRef.current = false;
  }

  // Per-URI processing and expected-version maps so events for A while viewing B are never dropped.
  const [busyUris, setBusyUris] = React.useState(() => new Set());
  const busyUrisRef = React.useRef(busyUris);
  busyUrisRef.current = busyUris;
  const [expectedVersionsByUri, setExpectedVersionsByUri] = React.useState(() => new Map());
  const [stopped, setStopped] = React.useState(false);
  const [previewRefreshSeq, setPreviewRefreshSeq] = React.useState(0);
  const [virRetrySeq, setVirRetrySeq] = React.useState(0);
  const editedAtRef = React.useRef(undefined);

  const processing = busyUris.has(uri);
  const recordedExpectedVersion = expectedVersionsByUri.get(uri);

  const [graphState, setGraphState] = React.useState({
    uri: "",
    serverGen: -1,
    programInstanceId: 0,
    resolved: false,
    loading: true,
    error: null,
    view: null,
    theme: "light",
    docVersion: -1,
    selectionToken: -1,
  });
  const [previewState, setPreviewState] = React.useState({
    uri: "",
    serverGen: -1,
    programInstanceId: 0,
    resolved: false,
    hasManualDoc: false,
    texPrelude: "",
    lastGood: null,
    previousGood: null,
    lastUpdate: null,
    status: { kind: "idle", message: "" },
    matchesSelection: false,
  });
  const [cursorCardState, setCursorCardState] = React.useState({
    key: null,
    uri: "",
    serverGen: -1,
    programInstanceId: 0,
    label: "",
    version: -1,
    selectionToken: -1,
    texPrelude: "",
    card: null,
  });
  const cursorCardStateRef = React.useRef(cursorCardState);
  cursorCardStateRef.current = cursorCardState;

  const invalidatePreviewSelection = React.useCallback(() => {
    selectionTokenRef.current += 1;
    lastFetchedGraphKeyRef.current = null;
    setPreviewState((prev) =>
      prev.matchesSelection ? { ...prev, matchesSelection: false } : prev,
    );
  }, []);

  React.useEffect(() => {
    cursorRetryCountRef.current = 0;
  }, [rs, uri, line, character, refreshSeq, docEventSeq, serverGen]);

  React.useEffect(() => {
    editedAtRef.current = undefined;
    pendingLinkRef.current = false;
    setLinkedCard(null);
  }, [uri]);

  useClientNotificationEffect(
    "textDocument/didChange",
    (event) => {
      const eventUri = event?.textDocument?.uri;
      if (!eventUri || !event?.contentChanges?.length) return;
      if (typeof event.textDocument.version === "number") {
        setExpectedVersionsByUri((prev) => {
          const next = new Map(prev);
          next.set(eventUri, event.textDocument.version);
          if (next.size > 200) {
            const oldest = next.keys().next().value;
            if (oldest !== undefined) next.delete(oldest);
          }
          return next;
        });
      }
      if (!busyUrisRef.current.has(eventUri)) {
        const nextBusy = new Set(busyUrisRef.current);
        nextBusy.add(eventUri);
        busyUrisRef.current = nextBusy;
        setBusyUris(nextBusy);
      }
      if (eventUri === uri) {
        editedAtRef.current = performance.now();
        versionAdvanceTokenRef.current += 1;
        invalidatePreviewSelection();
      }
    },
    [uri, invalidatePreviewSelection],
  );

  useServerNotificationEffect(
    "$/lean/fileProgress",
    (event) => {
      const eventUri = event?.textDocument?.uri;
      if (!eventUri) return;
      const busy = (event?.processing?.length ?? 0) > 0;
      const hadBusy = busyUrisRef.current.has(eventUri);
      if (busy !== hadBusy) {
        const nextBusy = new Set(busyUrisRef.current);
        if (busy) nextBusy.add(eventUri);
        else nextBusy.delete(eventUri);
        busyUrisRef.current = nextBusy;
        setBusyUris(nextBusy);
      }
      if (eventUri === uri) {
        if (busy) {
          invalidatePreviewSelection();
        } else {
          setDocEventSeq((n) => n + 1);
          setPreviewRefreshSeq((n) => n + 1);
        }
      }
    },
    [uri, invalidatePreviewSelection],
  );

  useEvent(
    ec.events.serverStopped,
    (reason) => {
      if (!reason) {
        setStopped(false);
        return;
      }
      invalidatePreviewSelection();
      setStopped(true);
    },
    [uri, invalidatePreviewSelection],
  );

  useEvent(
    ec.events.serverRestarted,
    () => {
      invalidatePreviewSelection();
      lastFetchedGraphKeyRef.current = null;
      lastFetchedDocKeyRef.current = null;
      setStopped(false);
      const emptyBusy = new Set();
      busyUrisRef.current = emptyBusy;
      setBusyUris(emptyBusy);
      setExpectedVersionsByUri(new Map());
      setServerGen((n) => n + 1);
      setDocEventSeq((n) => n + 1);
      setPreviewRefreshSeq((n) => n + 1);
    },
    [uri, invalidatePreviewSelection],
  );

  React.useEffect(() => {
    if (!props.pos) return;
    const ac = new AbortController();
    const requestVersionToken = versionAdvanceTokenRef.current;
    let retryTimer = null;
    rs.call(CURSOR_INFO_RPC, { pos: { line, character } }, { abortSignal: ac.signal })
      .then((info) => {
        if (ac.signal.aborted) return;
        cursorRetryCountRef.current = 0;
        const nextEnabled = info?.enabled !== false;
        const nextLabel = nextEnabled ? (info?.label ?? null) : null;
        const nextSvgId = nextEnabled ? (info?.svgId ?? null) : null;
        const nextVersion = info?.docVersion ?? 0;
        const nextSnapEndPos = typeof info?.snapEndPos === "number" ? info.snapEndPos : 0;
        const staleVersionReply = requestVersionToken !== versionAdvanceTokenRef.current;
        const uriIsBusy = busyUrisRef.current.has(uri);
        setExpectedVersionsByUri((prev) => {
          const recorded = prev.get(uri);
          if (recorded === undefined) return prev;
          // Clear when the server reached/passed the recorded edit, OR when an idle
          // fresh cursorInfo reports an authoritative lower version (file reopened).
          if (nextVersion >= recorded || (!staleVersionReply && !uriIsBusy)) {
            const next = new Map(prev);
            next.delete(uri);
            return next;
          }
          return prev;
        });
        setCursorState((prev) => {
          const sameFile = prev.uri === uri;
          const effectiveVersion =
            sameFile && staleVersionReply && prev.ready && nextVersion < prev.docVersion
              ? prev.docVersion
              : nextVersion;
          cursorDocVersionRef.current = effectiveVersion;
          const nextFocus =
            nextLabel !== null ? nextLabel : sameFile && nextEnabled ? prev.focusLabel : null;
          const nextFocusSvgId =
            nextLabel !== null ? nextSvgId : sameFile && nextEnabled ? prev.focusSvgId : null;
          if (
            prev.ready &&
            sameFile &&
            prev.checkedPosKey === posKey &&
            prev.enabled === nextEnabled &&
            prev.docVersion === effectiveVersion &&
            prev.snapEndPos === nextSnapEndPos &&
            prev.currLabel === nextLabel &&
            prev.currSvgId === nextSvgId &&
            prev.focusLabel === nextFocus &&
            prev.focusSvgId === nextFocusSvgId
          ) {
            return prev;
          }
          return {
            uri,
            checkedPosKey: posKey,
            checkedPos: { line, character },
            ready: true,
            enabled: nextEnabled,
            docVersion: effectiveVersion,
            snapEndPos: nextSnapEndPos,
            currLabel: nextLabel,
            currSvgId: nextSvgId,
            focusLabel: nextFocus,
            focusSvgId: nextFocusSvgId,
          };
        });
      })
      .catch(() => {
        if (ac.signal.aborted) return;
        setCursorState((prev) => ({
          ...prev,
          uri,
          checkedPosKey: "",
          checkedPos: null,
          ready: false,
          enabled: false,
          currLabel: null,
          currSvgId: null,
        }));
        if (cursorRetryCountRef.current < 3) {
          cursorRetryCountRef.current += 1;
          retryTimer = setTimeout(() => setCursorRetrySeq((n) => n + 1), 1000);
        }
      });
    return () => {
      ac.abort();
      if (retryTimer !== null) clearTimeout(retryTimer);
    };
  }, [rs, uri, line, character, posKey, refreshSeq, docEventSeq, cursorRetrySeq, serverGen]);

  const optionVerified =
    cursorState.ready &&
    cursorState.enabled &&
    cursorState.uri === uri &&
    cursorState.checkedPosKey === posKey;
  const confirmedOptOut =
    cursorState.ready &&
    !cursorState.enabled &&
    cursorState.uri === uri &&
    cursorState.checkedPosKey === posKey;

  // Distinguish an ordinary unverified cursor move from a confirmed opt-out so cold
  // VIR acquisition is not restarted on cursor moves, while confirmed opt-out cancels it.
  const [acquisitionEnabled, setAcquisitionEnabled] = React.useState(false);
  if (optionVerified && !acquisitionEnabled) {
    setAcquisitionEnabled(true);
  } else if (confirmedOptOut && acquisitionEnabled) {
    setAcquisitionEnabled(false);
  }

  // 2. Lazily acquire & lease the compiled VIR widget shell once per server generation.
  // Gated strictly on `serverGen` so a failed restart never silently reuses the prior generation's shell.
  const [virState, setVirState] = React.useState({
    serverGen: -1,
    instanceId: 0,
    key: "",
    shell: null,
    error: null,
  });
  const leaseRef = React.useRef(null);
  const acquiredGenRef = React.useRef(-1);

  React.useEffect(() => {
    if (!acquisitionEnabled) return;
    if (
      acquiredGenRef.current === serverGen &&
      leaseRef.current !== null &&
      leaseRef.current.program.status === "active"
    ) {
      return;
    }
    const ac = new AbortController();
    setVirState((prev) =>
      prev.serverGen === serverGen && prev.error !== null ? { ...prev, error: null } : prev,
    );
    acquireWidgetShell(rsRef.current, ac.signal)
      .then((lease) => {
        if (ac.signal.aborted) {
          lease.release();
          disposeIfUnused(entriesByKey.get(lease.key));
          return;
        }
        const prevLease = leaseRef.current;
        leaseRef.current = lease;
        acquiredGenRef.current = serverGen;
        setVirState({
          serverGen,
          instanceId: lease.instanceId,
          key: lease.key,
          shell: lease.shell,
          error: null,
        });
        if (prevLease && prevLease !== lease) {
          prevLease.release();
        }
      })
      .catch((err) => {
        if (ac.signal.aborted || err?.name === "AbortError") return;
        const prevLease = leaseRef.current;
        leaseRef.current = null;
        acquiredGenRef.current = -1;
        setVirState({
          serverGen,
          instanceId: 0,
          key: "",
          shell: null,
          error: mapRpcError(err).message,
        });
        prevLease?.release();
      });
    return () => ac.abort();
  }, [acquisitionEnabled, serverGen, virRetrySeq]);

  // Release our VIR program lease when this widget instance unmounts.
  React.useEffect(() => {
    return () => {
      const current = leaseRef.current;
      leaseRef.current = null;
      acquiredGenRef.current = -1;
      current?.release();
    };
  }, []);

  const currentVir = virState.serverGen === serverGen;
  const activeShell = currentVir ? virState.shell : null;
  const activeInstanceId = currentVir ? virState.instanceId : 0;
  const activeVirError = currentVir ? virState.error : null;

  // 3. Document-level graph fetch (`graphView`).
  const verifiedCursorVersion =
    cursorState.ready && cursorState.uri === uri ? cursorState.docVersion : undefined;
  cursorDocVersionRef.current = verifiedCursorVersion;
  const targetDocVersion =
    recordedExpectedVersion !== undefined && verifiedCursorVersion !== undefined
      ? Math.max(recordedExpectedVersion, verifiedCursorVersion)
      : recordedExpectedVersion !== undefined
        ? recordedExpectedVersion
        : verifiedCursorVersion;

  const fullGraph = hops === null;
  const effectiveFocus = fullGraph ? null : cursorState.focusLabel;
  const upstreamHops = fullGraph ? null : cone === "down" ? 0 : hops;
  const downstreamHops = fullGraph ? null : cone === "up" ? 0 : hops;
  const graphRequestKey = JSON.stringify([
    uri,
    serverGen,
    activeInstanceId,
    targetDocVersion ?? cursorState.docVersion,
    effectiveFocus,
    fullGraph,
    upstreamHops,
    downstreamHops,
    graphTheme,
    refreshSeq,
  ]);

  React.useEffect(() => {
    if (!optionVerified || activeInstanceId === 0 || processing || stopped) return;
    if (lastFetchedGraphKeyRef.current === graphRequestKey) return;
    const ac = new AbortController();
    const requestToken = selectionTokenRef.current;
    // Clear cached key before starting a replacement fetch so aborting an in-flight
    // transition (e.g. hops 2 -> 1 -> 2) never returns early with `loading: true`.
    lastFetchedGraphKeyRef.current = null;
    setGraphState((prev) => {
      const sameScope =
        prev.uri === uri &&
        prev.serverGen === serverGen &&
        prev.programInstanceId === activeInstanceId;
      return {
        uri,
        serverGen,
        programInstanceId: activeInstanceId,
        resolved: sameScope ? prev.resolved : false,
        loading: true,
        error: null,
        view: sameScope ? prev.view : null,
        theme: sameScope ? prev.theme : graphTheme,
        docVersion: sameScope ? prev.docVersion : -1,
        selectionToken: sameScope ? prev.selectionToken : -1,
      };
    });
    const requestedTheme = graphTheme;
    const requestedVersion = targetDocVersion;
    rsRef.current
      .call(
        GRAPH_VIEW_RPC,
        {
          pos: posRef.current,
          focus: effectiveFocus,
          fullGraph,
          upstreamHops,
          downstreamHops,
          theme: requestedTheme,
        },
        { abortSignal: ac.signal },
      )
      .then((view) => {
        if (ac.signal.aborted) return;
        const selectionStillLive = selectionTokenRef.current === requestToken;
        const viewVersion = Number.isSafeInteger(view?.docVersion)
          ? view.docVersion
          : requestedVersion ?? cursorState.docVersion;
        const versionMatches = requestedVersion === undefined || viewVersion === requestedVersion;
        if (selectionStillLive && versionMatches) {
          lastFetchedGraphKeyRef.current = graphRequestKey;
        }
        setGraphState({
          uri,
          serverGen,
          programInstanceId: activeInstanceId,
          resolved: true,
          loading: false,
          error: null,
          view,
          theme: requestedTheme,
          docVersion: viewVersion,
          selectionToken: selectionStillLive && versionMatches ? requestToken : -1,
        });
      })
      .catch((err) => {
        if (ac.signal.aborted) return;
        lastFetchedGraphKeyRef.current = null;
        setGraphState((prev) => {
          const sameScope =
            prev.uri === uri &&
            prev.serverGen === serverGen &&
            prev.programInstanceId === activeInstanceId;
          return {
            uri,
            serverGen,
            programInstanceId: activeInstanceId,
            resolved: true,
            loading: false,
            error: mapRpcError(err).message,
            view: sameScope ? prev.view : null,
            theme: sameScope ? prev.theme : requestedTheme,
            docVersion: sameScope ? prev.docVersion : -1,
            selectionToken: -1,
          };
        });
      });
    return () => ac.abort();
  }, [optionVerified, activeInstanceId, processing, stopped, docEventSeq, graphRequestKey]);

  const scopedGraph =
    activeInstanceId !== 0 &&
    graphState.uri === uri &&
    graphState.serverGen === serverGen &&
    graphState.programInstanceId === activeInstanceId;
  const graphSettled = stopped || (scopedGraph && graphState.resolved);
  const view = scopedGraph ? graphState.view : null;
  const viewTheme = scopedGraph ? graphState.theme : graphTheme;
  const viewThemeRef = React.useRef(viewTheme);
  viewThemeRef.current = viewTheme;
  const hasGraphNodes = view?.hasNodes === true;
  const graphError = scopedGraph ? graphState.error : null;
  const locs = view?.locs ?? EMPTY_LOCS;
  const locMap = React.useMemo(() => {
    const m = new Map();
    for (const loc of locs) {
      if (!loc || typeof loc !== "object") continue;
      if (typeof loc.label !== "string" || typeof loc.uri !== "string" || !loc.range) continue;
      m.set(toDotDecodedKey(loc.label), {
        label: loc.label,
        publicLabel: typeof loc.publicLabel === "string" ? loc.publicLabel : loc.label,
        uri: loc.uri,
        range: loc.range,
      });
    }
    return m;
  }, [locs]);

  const attributer = React.useCallback(
    function (d) {
      if (!d || typeof d !== "object") return;
      if (d.tag === "svg") {
        const nextTheme = viewThemeRef.current;
        setRenderedGraphTheme((prev) => (prev === nextTheme ? prev : nextTheme));
        return;
      }
      if (
        d.tag !== "g" ||
        !d.attributes ||
        !String(d.attributes.class ?? "")
          .split(/\s+/)
          .includes("node") ||
        !("key" in d) ||
        !locMap.has(d.key)
      ) {
        return;
      }
      d.attributes.cursor = "pointer";
    },
    [locMap],
  );

  const handleTogglePanelOpen = React.useCallback((ev) => {
    if (ev && ev.target !== ev.currentTarget) return;
    const next = Boolean(ev?.currentTarget?.open);
    writePersistedPanelOpen(next);
    setPanelOpen(next);
  }, []);
  const handleSelectPreviewTab = React.useCallback(() => {
    writePersistedDocTab("preview");
    setDocTab("preview");
  }, []);
  const handleSelectGraphTab = React.useCallback(() => {
    writePersistedDocTab("graph");
    setDocTab("graph");
  }, []);
  const handleTabKeyDown = React.useCallback((ev) => {
    const key = ev?.key;
    const currentTab =
      ev?.currentTarget?.getAttribute?.("data-vbp-tab") === "graph" ? "graph" : "preview";
    let targetTab = null;
    if (key === "ArrowLeft" || key === "ArrowRight") {
      targetTab = currentTab === "preview" ? "graph" : "preview";
    } else if (key === "Home") {
      targetTab = "preview";
    } else if (key === "End") {
      targetTab = "graph";
    } else {
      return;
    }
    ev.preventDefault?.();
    writePersistedDocTab(targetTab);
    setDocTab(targetTab);
    const tablist = ev.currentTarget?.parentElement;
    const nextBtn = tablist?.querySelector?.(`[data-vbp-tab="${targetTab}"]`);
    nextBtn?.focus?.();
  }, []);

  const handleSelectHops = React.useCallback((nextHops) => {
    setHops(nextHops === null || nextHops === undefined ? null : Number(nextHops));
  }, []);
  const handleSelectCone = React.useCallback((nextCone) => {
    setCone(String(nextCone));
  }, []);
  const handleRefresh = React.useCallback(() => {
    if (busyUrisRef.current.has(uri)) {
      const nextBusy = new Set(busyUrisRef.current);
      nextBusy.delete(uri);
      busyUrisRef.current = nextBusy;
      setBusyUris(nextBusy);
    }
    setExpectedVersionsByUri((prev) => {
      if (!prev.has(uri)) return prev;
      const next = new Map(prev);
      next.delete(uri);
      return next;
    });
    setRefreshSeq((n) => n + 1);
    setPreviewRefreshSeq((n) => n + 1);
  }, [uri]);
  const handleRetryVir = React.useCallback(() => {
    setVirRetrySeq((n) => n + 1);
  }, []);

  // 4. Live Cast Manual preview fetch (`BlueprintWidget.previewDocument`).
  const docRequestKey = JSON.stringify([
    uri,
    serverGen,
    activeInstanceId,
    targetDocVersion ?? null,
    previewRefreshSeq,
  ]);

  React.useEffect(() => {
    if (!optionVerified || !activeShell || activeInstanceId === 0 || processing || stopped) return;
    if (lastFetchedDocKeyRef.current === docRequestKey) return;
    const ac = new AbortController();
    const requestToken = selectionTokenRef.current;
    const notified = Number.isFinite(editedAtRef.current) ? editedAtRef.current : undefined;
    editedAtRef.current = undefined;
    const requested = performance.now();
    const requestedVersion = targetDocVersion;
    setPreviewState((prev) => {
      const sameScope =
        prev.uri === uri &&
        prev.serverGen === serverGen &&
        prev.programInstanceId === activeInstanceId;
      if (sameScope) {
        return {
          ...prev,
          status: prev.hasManualDoc ? { kind: "loading", message: "Loading preview…" } : prev.status,
          matchesSelection: false,
        };
      }
      // Clear last-fetched key alongside state so returning to a prior file always refetches.
      lastFetchedDocKeyRef.current = null;
      return {
        uri,
        serverGen,
        programInstanceId: activeInstanceId,
        resolved: false,
        hasManualDoc: false,
        texPrelude: "",
        lastGood: null,
        previousGood: null,
        lastUpdate: null,
        status: { kind: "idle", message: "" },
        matchesSelection: false,
      };
    });
    const params =
      requestedVersion === undefined
        ? { pos: posRef.current }
        : { pos: posRef.current, expectedVersion: requestedVersion };
    rsRef.current
      .call(PREVIEW_DOCUMENT_RPC, params, { abortSignal: ac.signal })
      .then((reply) => {
        if (ac.signal.aborted) return;
        const received = performance.now();
        if (reply?.hasManualDoc !== true) {
          lastFetchedDocKeyRef.current = docRequestKey;
          const resolvedVersion = Number.isSafeInteger(reply?.version)
            ? reply.version
            : requestedVersion;
          if (resolvedVersion !== undefined) {
            if (
              cursorDocVersionRef.current !== undefined &&
              resolvedVersion > cursorDocVersionRef.current
            ) {
              cursorDocVersionRef.current = resolvedVersion;
              versionAdvanceTokenRef.current += 1;
              setCursorState((prev) =>
                prev.ready && prev.uri === uri && resolvedVersion > prev.docVersion
                  ? { ...prev, docVersion: resolvedVersion }
                  : prev,
              );
            }
            setExpectedVersionsByUri((prev) => {
              const recorded = prev.get(uri);
              if (recorded === undefined || recorded > resolvedVersion) return prev;
              const next = new Map(prev);
              next.delete(uri);
              return next;
            });
          }
          setPreviewState({
            uri,
            serverGen,
            programInstanceId: activeInstanceId,
            resolved: true,
            hasManualDoc: false,
            texPrelude: "",
            lastGood: null,
            previousGood: null,
            lastUpdate: null,
            status: { kind: "idle", message: "" },
            matchesSelection: false,
          });
          return;
        }
        if (
          reply?.uri !== uri ||
          !Number.isSafeInteger(reply.version) ||
          reply.version < 0 ||
          (requestedVersion !== undefined && reply.version !== requestedVersion) ||
          typeof reply.documentJson !== "string" ||
          typeof reply.sourceMapJson !== "string" ||
          typeof reply.hasErrors !== "boolean"
        ) {
          setPreviewState((prev) => {
            const sameScope =
              prev.uri === uri &&
              prev.serverGen === serverGen &&
              prev.programInstanceId === activeInstanceId;
            return {
              uri,
              serverGen,
              programInstanceId: activeInstanceId,
              resolved: true,
              hasManualDoc: true,
              texPrelude: sameScope ? prev.texPrelude : "",
              lastGood: sameScope ? prev.lastGood : null,
              previousGood: sameScope ? prev.previousGood : null,
              lastUpdate: sameScope ? prev.lastUpdate : null,
              status: {
                kind: "error",
                message: "Preview reply does not match the requested page/version",
              },
              matchesSelection: false,
            };
          });
          return;
        }
        const decodedRes = activeShell.decodePreview(reply);
        const decoded = performance.now();
        if (ac.signal.aborted) return;
        if (!decodedRes?.ok) {
          setPreviewState((prev) => {
            const sameScope =
              prev.uri === uri &&
              prev.serverGen === serverGen &&
              prev.programInstanceId === activeInstanceId;
            return {
              uri,
              serverGen,
              programInstanceId: activeInstanceId,
              resolved: true,
              hasManualDoc: true,
              texPrelude: sameScope ? prev.texPrelude : "",
              lastGood: sameScope ? prev.lastGood : null,
              previousGood: sameScope ? prev.previousGood : null,
              lastUpdate: sameScope ? prev.lastUpdate : null,
              status: {
                kind: "error",
                message: `Invalid manual preview: ${decodedRes?.error ?? "decode failed"}`,
              },
              matchesSelection: false,
            };
          });
          return;
        }
        const selectionStillLive = selectionTokenRef.current === requestToken;
        if (selectionStillLive) {
          lastFetchedDocKeyRef.current = docRequestKey;
          if (
            cursorDocVersionRef.current !== undefined &&
            reply.version > cursorDocVersionRef.current
          ) {
            cursorDocVersionRef.current = reply.version;
            versionAdvanceTokenRef.current += 1;
            setCursorState((prev) =>
              prev.ready && prev.uri === uri && reply.version > prev.docVersion
                ? { ...prev, docVersion: reply.version }
                : prev,
            );
          }
          setExpectedVersionsByUri((prev) => {
            const recorded = prev.get(uri);
            if (recorded === undefined || recorded > reply.version) return prev;
            const next = new Map(prev);
            next.delete(uri);
            return next;
          });
        }
        const decodeMs = Math.max(0, decoded - received);
        const phases = [
          ...serverTiming(reply),
          { key: "decode", label: "Decode", nanos: Math.round(decodeMs * 1e6) },
        ];
        const lastUpdate = {
          id: ++nextPreviewUpdateId,
          ok: true,
          version: reply.version,
          bytes: new Blob([reply.documentJson]).size,
          phases,
          times: { notified, requested, received, decoded },
        };
        const lastGood = {
          uri,
          serverGen,
          programInstanceId: activeInstanceId,
          selectionToken: requestToken,
          value: decodedRes.value,
          version: reply.version,
        };
        const nextPrelude = typeof reply.texPrelude === "string" ? reply.texPrelude : "";
        setPreviewState((prev) => {
          const sameScope =
            prev.uri === uri &&
            prev.serverGen === serverGen &&
            prev.programInstanceId === activeInstanceId;
          const prior = sameScope ? prev.lastGood : null;
          const previousGood = !prior
            ? null
            : prior.version !== reply.version
              ? prior
              : prev.previousGood;
          return {
            uri,
            serverGen,
            programInstanceId: activeInstanceId,
            resolved: true,
            hasManualDoc: true,
            texPrelude: nextPrelude,
            lastGood,
            previousGood,
            lastUpdate,
            status: { kind: "ready", message: "" },
            matchesSelection: selectionStillLive,
          };
        });
      })
      .catch((err) => {
        if (ac.signal.aborted) return;
        lastFetchedDocKeyRef.current = null;
        const msg =
          err?.code === -32602 && typeof err.message === "string"
            ? err.message.trim()
            : mapRpcError(err).message;
        setPreviewState((prev) => {
          const sameScope =
            prev.uri === uri &&
            prev.serverGen === serverGen &&
            prev.programInstanceId === activeInstanceId;
          if (!sameScope) return prev;
          return {
            ...prev,
            resolved: true,
            status: prev.hasManualDoc
              ? { kind: "error", message: msg || "Could not load Blueprint preview." }
              : prev.status,
            matchesSelection: false,
          };
        });
      });
    return () => ac.abort();
  }, [optionVerified, activeShell, activeInstanceId, processing, stopped, docRequestKey]);

  // Preview UI controls + cursor following + timing + double-click jump-to-source.
  const [followCursor, setFollowCursor] = React.useState(true);
  const [debug, setDebug] = React.useState(false);
  const [highlightChanges, setHighlightChanges] = React.useState(false);
  const handleToggleFollowCursor = React.useCallback(() => setFollowCursor((v) => !v), []);
  const handleToggleDebug = React.useCallback(() => setDebug((v) => !v), []);
  const handleToggleHighlightChanges = React.useCallback(() => setHighlightChanges((v) => !v), []);

  const [timingReport, setTimingReport] = React.useState(EMPTY_TIMING_REPORT);
  const recordedTimingRef = React.useRef({ uri: "", lastId: null, completed: 0 });
  const sectionRef = React.useRef(null);
  const headerRef = React.useRef(null);
  const followedNodeRef = React.useRef(null);

  React.useEffect(() => {
    if (recordedTimingRef.current.uri !== uri) {
      recordedTimingRef.current = { uri, lastId: null, completed: 0 };
      setTimingReport(EMPTY_TIMING_REPORT);
    }
  }, [uri]);

  const scopedPreview =
    activeInstanceId !== 0 &&
    previewState.uri === uri &&
    previewState.serverGen === serverGen &&
    previewState.programInstanceId === activeInstanceId;
  const previewSettled = stopped || (scopedPreview && previewState.resolved);
  const layoutSettled = previewSettled && graphSettled;
  const hasManualDoc = layoutSettled && scopedPreview && previewState.hasManualDoc;
  const graphWarnings = view?.warnings ?? EMPTY_WARNINGS;
  const graphNotes = view?.notes ?? EMPTY_NOTES;
  const showGraph =
    layoutSettled &&
    ((view !== null && (hasGraphNodes || graphWarnings.length > 0 || graphNotes.length > 0)) ||
      graphError !== null);
  const activeTab = hasManualDoc && showGraph ? (docTab ?? "preview") : "preview";
  const graphMounted = panelOpen && showGraph && (!hasManualDoc || activeTab === "graph");

  React.useEffect(() => {
    if (!hasGraphNodes || !graphMounted) {
      setRenderedGraphTheme((prev) => (prev === viewTheme ? prev : viewTheme));
    }
  }, [hasGraphNodes, graphMounted, viewTheme]);
  const legendTheme = hasGraphNodes && graphMounted ? renderedGraphTheme : viewTheme;

  // 5. Cursor-local Blueprint Statement card for plain `.lean` files (`BlueprintWidget.cursorCard`).
  // Strictly bound to `(uri, serverGen, programInstanceId, label, snapEndPos, targetDocVersion, selectionToken)`
  // and keyed alongside the stored card itself so aborting B on return to A can never leave A blank,
  // two declarations sharing a label stay distinct via `snapEndPos`, and moving within one declaration
  // neither aborts an in-flight RPC nor repeats a completed one (while display/reveal remain gated on `optionVerified`).
  const cursorMatchesVersion =
    targetDocVersion === undefined || cursorState.docVersion === targetDocVersion;
  const cursorCardFetchLabel =
    !hasManualDoc &&
    cursorState.ready &&
    cursorState.enabled &&
    cursorState.uri === uri &&
    cursorMatchesVersion
      ? cursorState.currLabel
      : null;
  const activeCursorLabel = optionVerified ? cursorCardFetchLabel : null;
  const cardRequestKey =
    cursorCardFetchLabel !== null
      ? JSON.stringify([
          uri,
          serverGen,
          activeInstanceId,
          cursorCardFetchLabel,
          cursorState.snapEndPos,
          targetDocVersion ?? "unknown",
          refreshSeq,
        ])
      : null;
  React.useEffect(() => {
    if (
      !activeShell?.decodeCursorCard ||
      activeInstanceId === 0 ||
      hasManualDoc ||
      !cursorCardFetchLabel ||
      cardRequestKey === null ||
      processing ||
      stopped
    ) {
      return;
    }
    const requestToken = selectionTokenRef.current;
    const cachedCard = cursorCardStateRef.current;
    if (
      cachedCard.key === cardRequestKey &&
      cachedCard.selectionToken === requestToken &&
      cachedCard.card !== null
    ) {
      return;
    }
    const ac = new AbortController();
    const requestedVersion = targetDocVersion;
    setCursorCardState((prev) => {
      if (
        prev.key === cardRequestKey &&
        prev.selectionToken === requestToken &&
        prev.card !== null
      ) {
        return prev;
      }
      return {
        key: null,
        uri,
        serverGen,
        programInstanceId: activeInstanceId,
        label: cursorCardFetchLabel,
        version: -1,
        selectionToken: -1,
        texPrelude: "",
        card: null,
      };
    });
    const cardPos = cursorState.checkedPos;
    if (!cardPos) {
      return;
    }
    const params =
      requestedVersion === undefined
        ? { pos: cardPos, label: cursorCardFetchLabel }
        : { pos: cardPos, label: cursorCardFetchLabel, expectedVersion: requestedVersion };
    rsRef.current
      .call(CURSOR_CARD_RPC, params, { abortSignal: ac.signal })
      .then((reply) => {
        if (ac.signal.aborted) return;
        const selectionStillLive = selectionTokenRef.current === requestToken;
        if (
          !selectionStillLive ||
          reply?.found !== true ||
          reply?.uri !== uri ||
          !Number.isSafeInteger(reply.version) ||
          reply.version < 0 ||
          (requestedVersion !== undefined && reply.version !== requestedVersion) ||
          typeof reply.headerJson !== "string"
        ) {
          setCursorCardState({
            key: null,
            uri,
            serverGen,
            programInstanceId: activeInstanceId,
            label: cursorCardFetchLabel,
            version: -1,
            selectionToken: -1,
            texPrelude: "",
            card: null,
          });
          return;
        }
        const decoded = activeShell.decodeCursorCard({
          uri: reply.uri,
          version: reply.version,
          headerJson: reply.headerJson,
          statementDocumentJson:
            typeof reply.statementDocumentJson === "string" ? reply.statementDocumentJson : null,
        });
        setCursorCardState({
          key: decoded?.ok ? cardRequestKey : null,
          uri,
          serverGen,
          programInstanceId: activeInstanceId,
          label: cursorCardFetchLabel,
          version: reply.version,
          selectionToken: requestToken,
          texPrelude: typeof reply.texPrelude === "string" ? reply.texPrelude : "",
          card: decoded?.ok ? decoded.value : null,
        });
      })
      .catch(() => {
        if (ac.signal.aborted) return;
        setCursorCardState({
          key: null,
          uri,
          serverGen,
          programInstanceId: activeInstanceId,
          label: cursorCardFetchLabel,
          version: -1,
          selectionToken: -1,
          texPrelude: "",
          card: null,
        });
      });
    return () => ac.abort();
  }, [
    activeShell,
    activeInstanceId,
    hasManualDoc,
    cursorCardFetchLabel,
    cardRequestKey,
    processing,
    stopped,
  ]);

  // Keep `<details>` mounted (hidden via `PreviewPanel`'s `hidden={!optionVerified}`) while
  // cursor verification runs within the same declaration so user-collapsed disclosure state
  // is preserved, while gating interactive reveal and TeX prelude on `optionVerified`.
  const mountedCursorCard =
    layoutSettled &&
    activeInstanceId !== 0 &&
    !hasManualDoc &&
    !processing &&
    !stopped &&
    cursorCardFetchLabel !== null &&
    cardRequestKey !== null &&
    cursorCardState.key === cardRequestKey &&
    cursorCardState.uri === uri &&
    cursorCardState.serverGen === serverGen &&
    cursorCardState.programInstanceId === activeInstanceId &&
    cursorCardState.label === cursorCardFetchLabel &&
    cursorCardState.selectionToken === selectionTokenRef.current &&
    (targetDocVersion === undefined || cursorCardState.version === targetDocVersion) &&
    cursorCardState.card !== null;
  const scopedCursorCard = mountedCursorCard && activeCursorLabel !== null;

  const previewLastGood =
    scopedPreview && previewState.lastGood?.programInstanceId === activeInstanceId
      ? previewState.lastGood
      : null;
  const previewPreviousGood =
    scopedPreview && previewState.previousGood?.programInstanceId === activeInstanceId
      ? previewState.previousGood
      : null;
  const previewCurrent =
    scopedPreview &&
    previewState.matchesSelection &&
    !processing &&
    !stopped &&
    previewLastGood !== null &&
    previewLastGood.selectionToken === selectionTokenRef.current &&
    (targetDocVersion === undefined || previewLastGood.version === targetDocVersion);
  const followedCursor = useFollowedCursor(props.pos, previewCurrent);

  const handleRevealLocation = React.useCallback(
    (loc) => {
      if (!loc || typeof loc.uri !== "string" || !loc.range) return;
      if (processing || stopped) return;
      if (hasManualDoc) {
        if (!previewCurrent || !previewLastGood) return;
        if (previewLastGood.selectionToken !== selectionTokenRef.current) return;
      } else {
        if (!scopedCursorCard) return;
        if (cursorCardState.selectionToken !== selectionTokenRef.current) return;
      }
      ec.revealLocation({ uri: loc.uri, range: loc.range }).catch(() => {});
    },
    [
      ec,
      processing,
      stopped,
      hasManualDoc,
      previewCurrent,
      previewLastGood,
      scopedCursorCard,
      cursorCardState.selectionToken,
    ],
  );

  const onClickNode = React.useCallback(
    (_ev, d) => {
      if (!d || typeof d !== "object" || !("key" in d) || !locMap.has(d.key)) return;
      if (processing || stopped || !optionVerified) return;
      if (!scopedGraph || !view || graphState.loading) return;
      if (graphState.selectionToken !== selectionTokenRef.current) return;
      if (targetDocVersion !== undefined && graphState.docVersion !== targetDocVersion) return;
      const entry = locMap.get(d.key);
      if (
        hasManualDoc &&
        previewCurrent &&
        previewLastGood &&
        previewLastGood.selectionToken === selectionTokenRef.current &&
        entry.uri === uri &&
        findPreviewCardByLabel(sectionRef.current, entry.publicLabel)
      ) {
        pendingLinkRef.current = true;
        writePersistedDocTab("preview");
        setDocTab("preview");
        setLinkedCard({ uri, label: entry.publicLabel, seq: ++linkedCardSeqRef.current });
      }
      ec.revealLocation({ uri: entry.uri, range: entry.range }).catch(() => {});
    },
    [
      ec,
      locMap,
      processing,
      stopped,
      optionVerified,
      scopedGraph,
      view,
      graphState.loading,
      graphState.selectionToken,
      graphState.docVersion,
      targetDocVersion,
      hasManualDoc,
      previewCurrent,
      previewLastGood,
      uri,
    ],
  );

  React.useEffect(() => {
    if (!scopedPreview) return;
    const update = previewState.lastUpdate;
    if (!update || update.id === recordedTimingRef.current.lastId) return;
    recordedTimingRef.current.lastId = update.id;
    const { measurement, warning } = measureUpdate(
      update,
      performance.now(),
      recordedTimingRef.current.completed++ === 0,
    );
    const total =
      measurement.total ?? measurement.phases.reduce((sum, phase) => sum + phase.nanos, 0);
    setTimingReport((prev) => ({
      measurement,
      details: [["payload", kilobytes(update.bytes)]],
      notes: warning ? [warning] : [],
      history: [...prev.history, { label: measurement.label, total }].slice(-TREND_LENGTH),
    }));
  }, [scopedPreview, previewState.lastUpdate]);

  React.useEffect(() => {
    if (!hasManualDoc || activeTab !== "preview") {
      followedNodeRef.current = null;
      return;
    }
    if (pendingLinkRef.current) return;
    const node = sectionRef.current?.querySelector("article .vir-verso-block-focused") ?? null;
    if (node === followedNodeRef.current) return;
    followedNodeRef.current = node;
    if (!node || !sectionRef.current) return;
    sectionRef.current.style.setProperty(
      "--cast-shell-height",
      `${headerRef.current?.offsetHeight ?? 0}px`,
    );
    node.scrollIntoView({ block: "nearest" });
  });

  React.useEffect(() => {
    if (!linkedCard || linkedCard.uri !== uri || !hasManualDoc || activeTab !== "preview") {
      pendingLinkRef.current = false;
      return;
    }
    if (linkedCard.seq <= consumedLinkSeqRef.current) {
      pendingLinkRef.current = false;
      return;
    }
    const section = sectionRef.current;
    if (!section) {
      pendingLinkRef.current = false;
      return;
    }
    const reqSeq = linkedCard.seq;
    consumedLinkSeqRef.current = reqSeq;
    pendingLinkRef.current = false;
    const card = findPreviewCardByLabel(section, linkedCard.label);
    if (!card) {
      setLinkedCard((prev) => (prev?.seq === reqSeq ? null : prev));
      return;
    }
    section.style.setProperty(
      "--cast-shell-height",
      `${headerRef.current?.offsetHeight ?? 0}px`,
    );
    card.scrollIntoView({ behavior: "smooth", block: "center" });
    card.setAttribute("data-vbp-linked", "true");
    const addedTabIndex = !card.hasAttribute("tabindex");
    if (addedTabIndex) {
      card.setAttribute("tabindex", "-1");
    }
    card.focus?.({ preventScroll: true });
    const clearHighlight = () => {
      card.removeAttribute("data-vbp-linked");
      if (addedTabIndex) {
        card.removeAttribute("tabindex");
      }
    };
    const timer = setTimeout(() => {
      clearHighlight();
      setLinkedCard((prev) => (prev?.seq === reqSeq ? null : prev));
    }, 1800);
    return () => {
      clearTimeout(timer);
      clearHighlight();
      pendingLinkRef.current = false;
    };
  }, [linkedCard, uri, hasManualDoc, activeTab]);

  const handlePreviewDoubleClick = React.useCallback(
    (event) => {
      if (!activeShell?.locatePreview || !previewLastGood || !previewCurrent) return;
      // Re-check the synchronous selection token at click time to close the pre-commit window.
      if (previewLastGood.selectionToken !== selectionTokenRef.current) return;
      if (!(event.target instanceof Element)) return;
      if (event.target.closest("a, button, input, select, textarea, summary")) return;
      for (
        let node = event.target.closest("article [data-verso-block]");
        node;
        node = node.parentElement?.closest("article [data-verso-block]")
      ) {
        const located = activeShell.locatePreview(
          previewLastGood.value,
          node.getAttribute("data-verso-block"),
        );
        if (located?.found) {
          ec.revealLocation({ uri, range: located.range }).catch(() => {});
          return;
        }
      }
    },
    [activeShell, previewLastGood, previewCurrent, ec, uri],
  );

  if (!cursorState.ready || !cursorState.enabled) {
    return null;
  }

  if (activeVirError && !activeShell) {
    return e(
      "div",
      {
        style: {
          display: "flex",
          alignItems: "center",
          gap: "8px",
          color: "var(--vscode-errorForeground, red)",
          fontSize: "0.85em",
          margin: "6px 0",
        },
      },
      e("span", null, `Failed to initialize Blueprint VIR widget: ${activeVirError}`),
      e(
        "button",
        {
          type: "button",
          onClick: handleRetryVir,
          style: {
            padding: "2px 8px",
            border: "1px solid var(--vscode-button-border, currentColor)",
            borderRadius: "3px",
            background: "var(--vscode-button-secondaryBackground, transparent)",
            color: "var(--vscode-button-secondaryForeground, inherit)",
            cursor: "pointer",
            fontSize: "0.9em",
          },
        },
        "Retry",
      ),
    );
  }

  if (!activeShell) {
    return null;
  }

  const activeSvgId = cursorState.currSvgId ?? cursorState.focusSvgId;
  const centerLabel = cursorState.currLabel ?? cursorState.focusLabel;
  const centerOnVertex = centerLabel ? toDotDecodedKey(centerLabel) : undefined;
  const reportJson = debug ? JSON.stringify(timingReport) : null;
  const previewStatusKind = stopped
    ? "error"
    : processing
      ? "loading"
      : scopedPreview
        ? previewState.status.kind
        : "idle";
  const previewStatusMessage = stopped
    ? "Lean server stopped."
    : processing
      ? "Waiting for Lean…"
      : scopedPreview
        ? previewState.status.message
        : "";

  const graphProps = {
    panelId,
    embedded: true,
    optionVerified,
    ready: cursorState.ready,
    enabled: cursorState.enabled,
    hops,
    cone,
    theme: legendTheme,
    focusLabel: cursorState.focusLabel,
    activeSvgId,
    dot: view?.dot ?? "",
    hasView: view !== null,
    hasNodes: hasGraphNodes,
    totalNodes: view?.totalNodes ?? 0,
    shownNodes: view?.shownNodes ?? 0,
    warnings: graphWarnings,
    notes: graphNotes,
    error: graphError,
    centerOnVertex,
    onSelectHops: handleSelectHops,
    onSelectCone: handleSelectCone,
    onRefresh: handleRefresh,
    attributer,
    onClickNode,
    GraphvizDisplay,
    Maximizable,
  };
  const previewProps = {
    embedded: true,
    optionVerified,
    hasManualDoc,
    cursorCard: mountedCursorCard ? cursorCardState.card : null,
    onRevealLocation: handleRevealLocation,
    statusKind: previewStatusKind,
    statusMessage: previewStatusMessage,
    onRetry: handleRefresh,
    matchesSelection: previewCurrent,
    followCursor,
    debug,
    highlightChanges,
    onToggleFollowCursor: handleToggleFollowCursor,
    onToggleDebug: handleToggleDebug,
    onToggleHighlightChanges: handleToggleHighlightChanges,
    onDoubleClick: handlePreviewDoubleClick,
    sectionRef,
    headerRef,
    data: previewLastGood?.value ?? null,
    previous: previewPreviousGood?.value ?? null,
    cursorLine: followedCursor?.line ?? -1,
    cursorCharacter: followedCursor?.character ?? -1,
    reportJson,
  };

  return e(
    WidgetErrorBoundary,
    { resetKey: `${uri}:${serverGen}:${activeInstanceId}` },
    e(
      TexPreludeContext.Provider,
      {
        value: hasManualDoc
          ? previewState.texPrelude
          : scopedCursorCard
            ? cursorCardState.texPrelude
            : "",
      },
      e(activeShell.blueprintPanel, {
        panelId,
        optionVerified,
        isOpen: panelOpen,
        onToggleOpen: handleTogglePanelOpen,
        hasManualDoc,
        showGraph,
        hasCursorCard: mountedCursorCard,
        hasGraphNodes,
        shownNodes: view?.shownNodes ?? 0,
        totalNodes: view?.totalNodes ?? 0,
        focusLabel: cursorState.focusLabel,
        activeTab,
        onSelectPreview: handleSelectPreviewTab,
        onSelectGraph: handleSelectGraphTab,
        onTabKeyDown: handleTabKeyDown,
        graphProps,
        previewProps,
      }),
    ),
  );
}
