/*
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
*/

// Maintainer end-to-end VS Code + Lean 4 Infoview smoke harness for VersoBlueprint's
// BlueprintGraph widget. Uses only Node.js built-ins (no external npm dependencies).

import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import {
  accessSync,
  constants as fsConstants,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  statSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { homedir, tmpdir } from "node:os";
import { delimiter, dirname, isAbsolute, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const PACKAGE_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const WITH_LAKE_CACHE = join(PACKAGE_ROOT, "scripts", "with-blueprint-lake-cache");
const DEFAULT_FIXTURE_REL = join("tests", "VersoBlueprintTests", "BlueprintWidget.lean");
const DEFAULT_INFORMAL_MARKER = ':::theorem "widget.test.informal"';
const DEFAULT_FORMAL_MARKER = '@[blueprint "widget.test.formal"]';
const DEFAULT_PREVIEW_FIXTURE_REL = join("tests", "VersoBlueprintTests", "BlueprintWidgetPreview.lean");
const DEFAULT_PREVIEW_INFORMAL_MARKER = ':::theorem "widget.preview.main"';
const DEFAULT_PREVIEW_FORMAL_MARKER = '@[blueprint "widget.preview.base"]';
const PANEL_NODE_SELECTOR = ".vbp-live-graph-panel .vbp-live-graph svg g.node";
const PANEL_GRAPH_SELECTOR = ".vbp-live-graph-panel .vbp-live-graph svg g.graph";
const MANIFEST_REL_PATHS = [
  join("_out", "site", "html-multi", "-verso-data", "blueprint-manifest.json"),
  join("_out", "site", "html-single", "-verso-data", "blueprint-manifest.json"),
];

export const USAGE = `Usage:
  ./scripts/check-widget-vscode.sh [OPTIONS]

Run a headless (xvfb-run) VS Code + Lean 4 Infoview smoke check for VersoBlueprint's
live BlueprintGraph widget, or launch an interactive VS Code window with
Blueprint's shared Lake artifact-cache environment pre-wired.

Options:
  -h, --help                     Show this help message and exit
  --workspace DIR                Workspace directory (default: repository root)
  --file PATH                    Lean file to open (default: ${DEFAULT_FIXTURE_REL}
                                 when --workspace is omitted; relative paths resolve from --workspace)
  --line N                       1-based line number to open at (default: derived from fixture marker, or 1)
  --expect-node SUBSTR           Assert a rendered SVG node title contains SUBSTR (repeatable)
  --click-node SUBSTR            Click the rendered SVG node whose title contains SUBSTR
  --expect-jump-line N|MIN-MAX   Assert clicking --click-node moves the editor cursor to line N or [MIN, MAX]
  --expect-jump-tab FILENAME     Assert clicking --click-node opens/switches to editor tab FILENAME
  --check-preview                Assert the live VersoCast Blueprint Preview panel renders (article, blocks, math, debug toggle, double-click reveal)
  --expect-preview-text SUBSTR   Assert the rendered Cast preview article text contains SUBSTR (repeatable; implies --check-preview)
  --no-check-hops                Skip clicking the k-hop neighborhood toolbar pills (1 / 2 / 3 / All)
  --no-warnings                  Fail if any p.warning banner is rendered (even when no manifest exists on disk)
  --allow-warnings               Do not fail on p.warning banners rendered in the Infoview
  --screenshot PATH              Save a PNG screenshot of the VS Code workbench (also attempted on failure)
  --theme light|dark|hc          Configure VS Code color theme (Default Light/Dark Modern or High Contrast)
  --infoview-width PX            Resize the Lean Infoview split pane to PX pixels (200-1600, headless only)
  --timeout SEC                  Wall-clock seconds to wait for BlueprintGraph SVG nodes to render (default: 180)
  --extensions-dir DIR           Directory containing leanprover.lean4-* (or exact extension directory)
  --code-bin PATH                VS Code executable name or path (default: code)
  --use-display                  Use the current DISPLAY instead of spawning xvfb-run
  --interactive                  Launch an isolated interactive VS Code window on the current display
                                 with the workspace's Lake artifact-cache environment and wait until closed
  --no-lake-cache                Do not wrap launches with scripts/with-blueprint-lake-cache
`;

export class UsageError extends Error {
  constructor(message) {
    super(message);
    this.exitCode = 2;
  }
}

export class PreflightError extends Error {
  constructor(message) {
    super(message);
    this.exitCode = 1;
  }
}

export class LauncherExitError extends Error {
  constructor(message, exitCode = 1) {
    super(message);
    this.exitCode = Number.isInteger(exitCode) && exitCode > 0 && exitCode < 256 ? exitCode : 1;
  }
}

export function parsePositiveInt(raw, flag) {
  if (!/^[1-9]\d*$/.test(raw)) {
    throw new UsageError(`${flag} expects a positive integer, got: ${raw}`);
  }
  const n = Number(raw);
  if (!Number.isSafeInteger(n) || n <= 0) {
    throw new UsageError(`${flag} integer out of safe range: ${raw}`);
  }
  return n;
}

export function parseLineRange(raw, flag) {
  const single = /^([1-9]\d*)$/.exec(raw);
  if (single) {
    const line = parsePositiveInt(single[1], flag);
    return { min: line, max: line };
  }
  const range = /^([1-9]\d*)-([1-9]\d*)$/.exec(raw);
  if (range) {
    const min = parsePositiveInt(range[1], flag);
    const max = parsePositiveInt(range[2], flag);
    if (min > max) {
      throw new UsageError(`${flag} range start (${min}) must be <= end (${max})`);
    }
    return { min, max };
  }
  throw new UsageError(`${flag} expects N or MIN-MAX, got: ${raw}`);
}

export function resolveDefaultFixtureSpec(
  filePath,
  informalMarker = DEFAULT_INFORMAL_MARKER,
  formalMarker = DEFAULT_FORMAL_MARKER,
) {
  if (!existsSync(filePath)) {
    throw new PreflightError(`Default fixture file does not exist: ${filePath}`);
  }
  const lines = readFileSync(filePath, "utf8").split(/\r?\n/);
  const informalIdx = lines.findIndex((line) => line.includes(informalMarker));
  const formalIdx = lines.findIndex((line) => line.includes(formalMarker));
  if (informalIdx < 0) {
    throw new PreflightError(`Missing default fixture marker ${informalMarker} in ${filePath}`);
  }
  if (formalIdx < 0) {
    throw new PreflightError(`Missing default fixture marker ${formalMarker} in ${filePath}`);
  }
  return {
    startLine: informalIdx + 1,
    jumpRange: { min: Math.max(1, formalIdx), max: formalIdx + 2 },
  };
}

export function parseArgs(argv) {
  const opts = {
    help: false,
    workspace: null,
    file: null,
    line: null,
    expectNodes: [],
    clickNode: null,
    expectJumpLine: null,
    expectJumpTab: null,
    checkPreview: false,
    expectPreviewTexts: [],
    checkHops: true,
    noCheckHopsExplicit: false,
    noWarnings: false,
    allowWarnings: false,
    screenshot: null,
    theme: null,
    infoviewWidth: null,
    timeoutSec: 180,
    timeoutExplicit: false,
    extensionsDir: null,
    codeBin: "code",
    useDisplay: false,
    interactive: false,
    useLakeCache: true,
    usingDefaultFixture: false,
  };

  function nextValue(i, flag) {
    if (i + 1 >= argv.length) {
      throw new UsageError(`Missing value for ${flag}`);
    }
    const val = argv[i + 1];
    if (val === "" || val.startsWith("-")) {
      throw new UsageError(`Missing or invalid value for ${flag}: ${JSON.stringify(val)}`);
    }
    return val;
  }

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    switch (arg) {
      case "-h":
      case "--help":
        opts.help = true;
        break;
      case "--workspace":
        opts.workspace = nextValue(i++, arg);
        break;
      case "--file":
        opts.file = nextValue(i++, arg);
        break;
      case "--line":
        opts.line = parsePositiveInt(nextValue(i++, arg), arg);
        break;
      case "--expect-node":
        opts.expectNodes.push(nextValue(i++, arg));
        break;
      case "--click-node":
        opts.clickNode = nextValue(i++, arg);
        break;
      case "--expect-jump-line":
        opts.expectJumpLine = parseLineRange(nextValue(i++, arg), arg);
        break;
      case "--expect-jump-tab":
        opts.expectJumpTab = nextValue(i++, arg);
        break;
      case "--check-preview":
        opts.checkPreview = true;
        break;
      case "--expect-preview-text":
        opts.checkPreview = true;
        opts.expectPreviewTexts.push(nextValue(i++, arg));
        break;
      case "--no-check-hops":
        opts.checkHops = false;
        opts.noCheckHopsExplicit = true;
        break;
      case "--no-warnings":
        opts.noWarnings = true;
        break;
      case "--allow-warnings":
        opts.allowWarnings = true;
        break;
      case "--screenshot":
        opts.screenshot = nextValue(i++, arg);
        break;
      case "--theme": {
        const rawTheme = nextValue(i++, arg);
        if (rawTheme !== "light" && rawTheme !== "dark" && rawTheme !== "hc") {
          throw new UsageError(`--theme expects light, dark, or hc, got: ${rawTheme}`);
        }
        opts.theme = rawTheme;
        break;
      }
      case "--infoview-width": {
        const w = parsePositiveInt(nextValue(i++, arg), arg);
        if (w < 200 || w > 1600) {
          throw new UsageError(`--infoview-width expects an integer between 200 and 1600, got: ${w}`);
        }
        opts.infoviewWidth = w;
        break;
      }
      case "--timeout":
        opts.timeoutSec = parsePositiveInt(nextValue(i++, arg), arg);
        opts.timeoutExplicit = true;
        break;
      case "--extensions-dir":
        opts.extensionsDir = nextValue(i++, arg);
        break;
      case "--code-bin":
        opts.codeBin = nextValue(i++, arg);
        break;
      case "--use-display":
        opts.useDisplay = true;
        break;
      case "--interactive":
        opts.interactive = true;
        break;
      case "--no-lake-cache":
        opts.useLakeCache = false;
        break;
      default:
        throw new UsageError(`Unknown argument: ${arg}`);
    }
  }

  if (opts.help) return opts;

  if (opts.noWarnings && opts.allowWarnings) {
    throw new UsageError("--no-warnings and --allow-warnings cannot be combined");
  }

  if (opts.interactive) {
    const forbidden = [];
    if (opts.expectNodes.length > 0) forbidden.push("--expect-node");
    if (opts.clickNode !== null) forbidden.push("--click-node");
    if (opts.expectJumpLine !== null) forbidden.push("--expect-jump-line");
    if (opts.expectJumpTab !== null) forbidden.push("--expect-jump-tab");
    if (opts.checkPreview) forbidden.push("--check-preview");
    if (opts.noCheckHopsExplicit) forbidden.push("--no-check-hops");
    if (opts.noWarnings) forbidden.push("--no-warnings");
    if (opts.allowWarnings) forbidden.push("--allow-warnings");
    if (opts.screenshot !== null) forbidden.push("--screenshot");
    if (opts.infoviewWidth !== null) forbidden.push("--infoview-width");
    if (opts.timeoutExplicit) forbidden.push("--timeout");
    if (opts.useDisplay) forbidden.push("--use-display");
    if (opts.file === null && opts.line !== null) {
      forbidden.push("--line (without --file)");
    }
    if (forbidden.length > 0) {
      throw new UsageError(`Headless-only or invalid option(s) cannot be combined with --interactive: ${forbidden.join(", ")}`);
    }
  }

  const usingDefaultFixture = opts.workspace === null && opts.file === null;
  opts.usingDefaultFixture = usingDefaultFixture;
  opts.workspace = resolve(opts.workspace ?? PACKAGE_ROOT);

  if (usingDefaultFixture) {
    if (opts.checkPreview) {
      opts.file = join(opts.workspace, DEFAULT_PREVIEW_FIXTURE_REL);
      const fixtureSpec = resolveDefaultFixtureSpec(
        opts.file,
        DEFAULT_PREVIEW_INFORMAL_MARKER,
        DEFAULT_PREVIEW_FORMAL_MARKER,
      );
      opts.line ??= fixtureSpec.startLine;
      if (!opts.interactive && opts.expectNodes.length === 0) {
        opts.expectNodes = ["widget.preview.base", "widget.preview.main"];
      }
      if (!opts.interactive && opts.expectPreviewTexts.length === 0) {
        opts.expectPreviewTexts = [
          "live Cast preview property",
          "Immediate from the base formalization",
        ];
      }
      if (!opts.interactive && opts.clickNode === null) {
        opts.clickNode = "widget.preview.base";
        if (opts.expectJumpLine === null && opts.expectJumpTab === null) {
          opts.expectJumpLine = fixtureSpec.jumpRange;
        }
      }
    } else {
      opts.file = join(opts.workspace, DEFAULT_FIXTURE_REL);
      const fixtureSpec = resolveDefaultFixtureSpec(opts.file);
      opts.line ??= fixtureSpec.startLine;
      if (!opts.interactive && opts.expectNodes.length === 0) {
        opts.expectNodes = ["widget.test.formal", "widget.test.informal"];
      }
      if (!opts.interactive && opts.clickNode === null) {
        opts.clickNode = "widget.test.formal";
        if (opts.expectJumpLine === null && opts.expectJumpTab === null) {
          opts.expectJumpLine = fixtureSpec.jumpRange;
        }
      }
    }
  } else {
    if (opts.file === null && !opts.interactive) {
      throw new UsageError("--file is required when --workspace is specified (unless --interactive is set)");
    }
    if (opts.file !== null) {
      opts.file = isAbsolute(opts.file) ? resolve(opts.file) : resolve(opts.workspace, opts.file);
      opts.line ??= 1;
    }
  }

  if ((opts.expectJumpLine !== null || opts.expectJumpTab !== null) && opts.clickNode === null) {
    throw new UsageError("--expect-jump-line and --expect-jump-tab require --click-node");
  }

  if (opts.screenshot !== null) {
    opts.screenshot = resolve(opts.screenshot);
  }

  return opts;
}

export function resolveExecutable(cmd, envPath = process.env.PATH ?? "") {
  const isExecutableFile = (p) => {
    try {
      const st = statSync(p);
      if (!st.isFile()) return false;
      accessSync(p, fsConstants.X_OK);
      return true;
    } catch {
      return false;
    }
  };
  if (cmd.includes("/")) {
    const abs = resolve(cmd);
    return isExecutableFile(abs) ? abs : null;
  }
  for (const dir of envPath.split(delimiter).filter(Boolean)) {
    const candidate = join(dir, cmd);
    if (isExecutableFile(candidate)) return candidate;
  }
  return null;
}

export function compareVersions(a, b) {
  const parse = (v) => {
    const [core, pre = ""] = String(v).split("-", 2);
    const nums = core.split(".").map((part) => (/^\d+$/.test(part) ? Number.parseInt(part, 10) : 0));
    const preParts = pre ? pre.split(".") : [];
    return { nums, pre, preParts };
  };
  const va = parse(a);
  const vb = parse(b);
  const len = Math.max(va.nums.length, vb.nums.length);
  for (let i = 0; i < len; i++) {
    const diff = (va.nums[i] ?? 0) - (vb.nums[i] ?? 0);
    if (diff !== 0) return diff;
  }
  if (va.pre === vb.pre) return 0;
  if (va.pre === "") return 1;
  if (vb.pre === "") return -1;
  const preLen = Math.max(va.preParts.length, vb.preParts.length);
  for (let i = 0; i < preLen; i++) {
    const pa = va.preParts[i];
    const pb = vb.preParts[i];
    if (pa === pb) continue;
    if (pa === undefined) return -1;
    if (pb === undefined) return 1;
    const aNum = /^\d+$/.test(pa);
    const bNum = /^\d+$/.test(pb);
    if (aNum && bNum) {
      const diff = Number.parseInt(pa, 10) - Number.parseInt(pb, 10);
      if (diff !== 0) return diff;
    } else if (aNum !== bNum) {
      return aNum ? -1 : 1;
    } else {
      return pa < pb ? -1 : 1;
    }
  }
  return 0;
}

function readLeanExtensionCandidate(fullPath, fallbackName) {
  let st;
  try {
    st = statSync(fullPath);
  } catch {
    return null;
  }
  if (!st.isDirectory()) return null;
  const pkgPath = join(fullPath, "package.json");
  if (!existsSync(pkgPath)) return null;
  try {
    const pkg = JSON.parse(readFileSync(pkgPath, "utf8"));
    if (pkg.publisher !== "leanprover" || pkg.name !== "lean4") return null;
    const version =
      typeof pkg.version === "string" && pkg.version.length > 0
        ? pkg.version
        : fallbackName.replace(/^leanprover\.lean4-/, "");
    return { name: fallbackName, fullPath, version };
  } catch {
    return null;
  }
}

export function findLeanExtension(explicitDir) {
  if (explicitDir) {
    const resolved = resolve(explicitDir);
    const direct = readLeanExtensionCandidate(resolved, resolved.split("/").at(-1) || "leanprover.lean4");
    if (direct) return direct;
  }

  const candidates = explicitDir
    ? [resolve(explicitDir)]
    : [
        ...(process.env.VSCODE_EXTENSIONS ? [resolve(process.env.VSCODE_EXTENSIONS)] : []),
        join(homedir(), ".vscode", "extensions"),
      ];

  const found = [];
  for (const dir of candidates) {
    if (!existsSync(dir)) continue;
    let st;
    try {
      st = statSync(dir);
    } catch {
      continue;
    }
    if (!st.isDirectory()) continue;
    for (const entry of readdirSync(dir)) {
      if (!entry.startsWith("leanprover.lean4-")) continue;
      const cand = readLeanExtensionCandidate(join(dir, entry), entry);
      if (cand) found.push(cand);
    }
    if (found.length > 0) break;
  }

  if (found.length === 0) {
    throw new PreflightError(
      `Could not find a valid leanprover.lean4-* VS Code extension (directory with package.json) in: ${candidates.join(", ")}. ` +
        "Install the Lean 4 VS Code extension or pass --extensions-dir DIR."
    );
  }

  found.sort((a, b) => compareVersions(a.version, b.version) || (a.name < b.name ? -1 : 1));
  return found.at(-1);
}

const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
const log = (...args) => console.log(`[${(performance.now() / 1000).toFixed(1)}s]`, ...args);

function remainingMs(deadlineMs) {
  return Math.max(0, Math.floor(deadlineMs - performance.now()));
}

function listOwnedPidsByUserDataDir(userDataDir) {
  const needle = `--user-data-dir=${userDataDir}`;
  const pids = new Set();
  if (!existsSync("/proc")) return pids;
  for (const entry of readdirSync("/proc")) {
    if (!/^\d+$/.test(entry)) continue;
    const pid = Number.parseInt(entry, 10);
    if (pid === process.pid) continue;
    try {
      const args = readFileSync(`/proc/${pid}/cmdline`, "utf8").split("\0");
      if (args.includes(needle)) {
        pids.add(pid);
      }
    } catch {
      // process exited or unreadable
    }
  }
  return pids;
}

function procState(pid) {
  try {
    const stat = readFileSync(`/proc/${pid}/stat`, "utf8");
    const closeParen = stat.lastIndexOf(")");
    if (closeParen < 0) return null;
    const fields = stat.slice(closeParen + 2).split(" ");
    return { state: fields[0], pgid: Number.parseInt(fields[2], 10) };
  } catch {
    return null;
  }
}

function isPidAlive(pid) {
  const info = procState(pid);
  if (info !== null) {
    return info.state !== "Z" && info.state !== "X";
  }
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
}

function signalOwnedProcesses(children, userDataDir, sig) {
  for (const child of [...children].reverse()) {
    if (!child.pid) continue;
    try {
      process.kill(-child.pid, sig);
    } catch {
      try {
        process.kill(child.pid, sig);
      } catch {
        // already exited
      }
    }
  }
  if (userDataDir) {
    for (const pid of listOwnedPidsByUserDataDir(userDataDir)) {
      try {
        process.kill(pid, sig);
      } catch {
        // already exited
      }
    }
  }
}

function isProcessGroupAlive(pgid) {
  if (existsSync("/proc")) {
    for (const entry of readdirSync("/proc")) {
      if (!/^\d+$/.test(entry)) continue;
      const pid = Number.parseInt(entry, 10);
      if (pid === process.pid) continue;
      const info = procState(pid);
      if (info && info.pgid === pgid && info.state !== "Z" && info.state !== "X") {
        return true;
      }
    }
    return false;
  }
  try {
    process.kill(-pgid, 0);
    return true;
  } catch (err) {
    return err?.code === "EPERM";
  }
}

function anyOwnedProcessAlive(children, userDataDir) {
  for (const child of children) {
    if (!child.pid) continue;
    if (isProcessGroupAlive(child.pid)) {
      return true;
    }
    if (child.exitCode === null && child.signalCode === null && isPidAlive(child.pid)) {
      return true;
    }
  }
  if (userDataDir && listOwnedPidsByUserDataDir(userDataDir).size > 0) {
    return true;
  }
  return false;
}

const VSCODE_COLOR_THEMES = Object.freeze({
  light: "Default Light Modern",
  dark: "Default Dark Modern",
  hc: "Default High Contrast",
});

function createIsolatedProfile(scratch, leanExt, { interactive, theme = null }) {
  const userDataDir = join(scratch, "user");
  const extensionsDir = join(scratch, "extensions");
  mkdirSync(join(userDataDir, "User"), { recursive: true });
  mkdirSync(extensionsDir, { recursive: true });
  symlinkSync(leanExt.fullPath, join(extensionsDir, leanExt.name));
  const settings = {
    "files.autoSave": "off",
    "files.hotExit": "off",
    "workbench.startupEditor": "none",
    "window.restoreWindows": "none",
    "chat.disableAIFeatures": true,
    "update.mode": "none",
    "extensions.autoUpdate": false,
    "git.enabled": false,
    "editor.editContext": false,
  };
  if (theme && VSCODE_COLOR_THEMES[theme]) {
    settings["workbench.colorTheme"] = VSCODE_COLOR_THEMES[theme];
  }
  if (!interactive) {
    settings["security.workspace.trust.enabled"] = false;
  }
  writeFileSync(join(userDataDir, "User", "settings.json"), JSON.stringify(settings, null, 2));
  return { userDataDir, extensionsDir };
}

export async function connectCdp(target, deadlineMs = performance.now() + 20000) {
  const openBudget = Math.min(20000, remainingMs(deadlineMs));
  if (openBudget <= 0) {
    throw new Error(`Timed out before opening DevTools WebSocket for ${target.url}`);
  }
  const socket = new WebSocket(target.webSocketDebuggerUrl);
  try {
    await new Promise((done, fail) => {
      const timer = setTimeout(() => {
        try {
          socket.close();
        } catch {
          // ignore
        }
        fail(new Error(`DevTools WebSocket open timed out for ${target.url}`));
      }, openBudget);
      socket.onopen = () => {
        clearTimeout(timer);
        done();
      };
      socket.onerror = () => {
        clearTimeout(timer);
        fail(new Error(`WebSocket connection failed for ${target.url}`));
      };
    });
  } catch (err) {
    try {
      socket.close();
    } catch {
      // ignore
    }
    throw err;
  }

  const client = {
    next: 0,
    pending: new Map(),
    contexts: new Set(),
    errors: [],
    console: [],
    closed: false,
  };

  socket.onmessage = (event) => {
    const message = JSON.parse(event.data);
    if (message.id) {
      const entry = client.pending.get(message.id);
      if (entry) {
        clearTimeout(entry.timer);
        client.pending.delete(message.id);
        if (message.error) {
          entry.reject(new Error(`DevTools ${entry.method} error: ${message.error.message ?? JSON.stringify(message.error)}`));
        } else {
          entry.resolve(message);
        }
      }
      return;
    }
    if (message.method === "Runtime.executionContextCreated") {
      client.contexts.add(message.params.context.id);
    } else if (message.method === "Runtime.executionContextDestroyed") {
      client.contexts.delete(message.params.executionContextId);
    } else if (message.method === "Runtime.executionContextsCleared") {
      client.contexts.clear();
    } else if (message.method === "Runtime.exceptionThrown") {
      const details = message.params.exceptionDetails;
      client.errors.push(details.exception?.description ?? details.text ?? "Unknown exception");
    } else if (message.method === "Runtime.consoleAPICalled") {
      const text = (message.params.args ?? [])
        .map((arg) => arg.value ?? arg.description ?? "")
        .join(" ");
      client.console.push(`${message.params.type}: ${text}`);
    }
  };

  const failPending = (reason) => {
    client.closed = true;
    for (const { timer, reject } of client.pending.values()) {
      clearTimeout(timer);
      reject(new Error(reason));
    }
    client.pending.clear();
  };

  socket.onclose = () => failPending("DevTools WebSocket closed");
  socket.onerror = () => failPending("DevTools WebSocket error");

  client.send = (method, params = {}, timeoutMs = 20000) => {
    if (client.closed) {
      return Promise.reject(new Error(`DevTools ${method} failed: socket is closed`));
    }
    const effectiveTimeout = Math.max(100, timeoutMs);
    return new Promise((resolveMsg, rejectMsg) => {
      const id = ++client.next;
      const timer = setTimeout(() => {
        client.pending.delete(id);
        rejectMsg(new Error(`DevTools ${method} timed out after ${effectiveTimeout}ms`));
      }, effectiveTimeout);
      client.pending.set(id, { method, resolve: resolveMsg, reject: rejectMsg, timer });
      try {
        socket.send(JSON.stringify({ id, method, params }));
      } catch (err) {
        clearTimeout(timer);
        client.pending.delete(id);
        rejectMsg(err);
      }
    });
  };

  client.eval = async (expression, contextId, timeoutMs = 20000) => {
    const reply = await client.send(
      "Runtime.evaluate",
      {
        expression,
        contextId,
        returnByValue: true,
        awaitPromise: true,
      },
      timeoutMs
    );
    if (reply.result?.exceptionDetails) {
      throw new Error(reply.result.exceptionDetails.exception?.description ?? "Runtime.evaluate failed");
    }
    return reply.result?.result?.value;
  };

  client.close = () => {
    client.closed = true;
    try {
      socket.close();
    } catch {
      // ignore
    }
  };

  try {
    const enableBudget = Math.min(20000, remainingMs(deadlineMs));
    if (enableBudget <= 0) {
      throw new Error(`Timed out before Runtime.enable for ${target.url}`);
    }
    await client.send("Runtime.enable", {}, enableBudget);
    await sleep(Math.min(250, Math.max(0, remainingMs(deadlineMs))));
    return client;
  } catch (err) {
    client.close();
    throw err;
  }
}

async function saveScreenshot(workbench, outPath) {
  if (!outPath) return false;
  if (!workbench || workbench.closed) {
    throw new Error("Cannot capture screenshot: VS Code workbench CDP session is not connected");
  }
  const shot = await workbench.send("Page.captureScreenshot", { format: "png" });
  const data = shot?.result?.data;
  if (typeof data !== "string" || data.length === 0) {
    throw new Error("Page.captureScreenshot returned empty image data");
  }
  mkdirSync(dirname(outPath), { recursive: true });
  writeFileSync(outPath, Buffer.from(data, "base64"));
  log("Saved screenshot:", outPath);
  return true;
}

function buildWrappedLaunch(opts, codeExec, codeArgs, scratch) {
  let command = codeExec;
  let args = [...codeArgs];

  if (opts.useLakeCache) {
    args = [command, ...args];
    command = WITH_LAKE_CACHE;
  }

  if (!opts.interactive && !opts.useDisplay) {
    const xauthFile = join(scratch, "Xauthority");
    args = ["-a", "-f", xauthFile, "-s", "-screen 0 1920x1200x24 -nolisten tcp", command, ...args];
    command = resolveExecutable("xvfb-run");
  }

  return { command, args };
}

function attachProcessLifecycle(child, label) {
  const outputChunks = [];
  let outputBytes = 0;
  const captureStream = (stream) => {
    if (!stream) return;
    stream.on("data", (chunk) => {
      if (outputBytes < 8192) {
        outputChunks.push(chunk.toString("utf8"));
        outputBytes += chunk.length;
      }
    });
  };
  captureStream(child.stdout);
  captureStream(child.stderr);
  const state = {
    spawnError: null,
    exited: false,
    exitCode: null,
    signal: null,
    output: () => outputChunks.join("").trim(),
  };
  const settled = new Promise((resolveDone, rejectDone) => {
    child.on("error", (err) => {
      state.spawnError = err;
      rejectDone(new Error(`${label} failed to spawn: ${err.message}`));
    });
    child.on("exit", (code, signal) => {
      state.exited = true;
      state.exitCode = code;
      state.signal = signal;
      resolveDone({ code, signal });
    });
  });
  // Avoid unhandled rejections when checked lazily during polling.
  settled.catch(() => {});
  return { state, settled };
}

function assertLauncherRunning(launcherState, phase) {
  if (launcherState.spawnError) {
    throw new LauncherExitError(`VS Code launcher failed to spawn (${phase}): ${launcherState.spawnError.message}`, 1);
  }
  if (launcherState.exited) {
    const detail = launcherState.output();
    const exitCode = launcherState.exitCode && launcherState.exitCode > 0 ? launcherState.exitCode : 1;
    throw new LauncherExitError(
      `VS Code launcher exited unexpectedly during ${phase} (code=${launcherState.exitCode}, signal=${launcherState.signal})` +
        (detail ? `:\n${detail}` : ""),
      exitCode
    );
  }
}

async function readDevToolsPort(userDataDir, deadlineMs, launcherState) {
  const portFile = join(userDataDir, "DevToolsActivePort");
  while (remainingMs(deadlineMs) > 0) {
    assertLauncherRunning(launcherState, "startup");
    if (existsSync(portFile)) {
      const firstLine = readFileSync(portFile, "utf8").split(/\r?\n/)[0]?.trim() ?? "";
      if (/^[1-9]\d*$/.test(firstLine)) {
        return Number.parseInt(firstLine, 10);
      }
    }
    await sleep(Math.min(250, remainingMs(deadlineMs)));
  }
  const detail = launcherState.output();
  throw new Error(
    `Timed out waiting for VS Code DevToolsActivePort file in ${userDataDir}` +
      (detail ? `:\n${detail}` : "")
  );
}

async function fetchJsonWithDeadline(url, deadlineMs) {
  const budget = Math.min(5000, remainingMs(deadlineMs));
  if (budget <= 0) return [];
  const res = await fetch(url, { signal: AbortSignal.timeout(budget) });
  return await res.json();
}

export async function main(argv = process.argv.slice(2)) {
  const opts = parseArgs(argv);
  if (opts.help) {
    process.stdout.write(USAGE);
    return;
  }

  if (!existsSync(opts.workspace) || !statSync(opts.workspace).isDirectory()) {
    throw new PreflightError(`Workspace directory does not exist or is not a directory: ${opts.workspace}`);
  }
  if (opts.file !== null && (!existsSync(opts.file) || !statSync(opts.file).isFile())) {
    throw new PreflightError(`Target Lean file does not exist or is not a regular file: ${opts.file}`);
  }
  const codeExec = resolveExecutable(opts.codeBin);
  if (!codeExec) {
    throw new PreflightError(
      `VS Code executable not found or not executable: ${opts.codeBin}. Install VS Code or pass --code-bin PATH.`
    );
  }
  const leanExt = findLeanExtension(opts.extensionsDir);
  if (!opts.interactive && (typeof globalThis.WebSocket !== "function" || typeof globalThis.fetch !== "function")) {
    throw new PreflightError("Node.js >= 22 (with built-in WebSocket and fetch) is required");
  }
  if (opts.useLakeCache && !resolveExecutable(WITH_LAKE_CACHE)) {
    throw new PreflightError(`Missing or non-executable Lake cache helper script: ${WITH_LAKE_CACHE}`);
  }
  const needsXvfb = !opts.interactive && !opts.useDisplay;
  if (needsXvfb && !resolveExecutable("xvfb-run")) {
    throw new PreflightError(
      "xvfb-run executable not found. Install xvfb or pass --use-display to use an existing X11 display."
    );
  }
  if ((opts.interactive || opts.useDisplay) && !process.env.DISPLAY && !process.env.WAYLAND_DISPLAY) {
    throw new PreflightError("DISPLAY/WAYLAND_DISPLAY is not set; omit --use-display/--interactive to run under xvfb-run.");
  }

  log("Workspace:", opts.workspace);
  if (opts.file) log("Target file:", `${opts.file}:${opts.line}`);
  log("Lean extension:", `${leanExt.name} (v${leanExt.version})`);

  const children = [];
  let scratch = null;
  let userDataDir = null;
  let workbench = null;
  let infoview = null;
  let launcher = null;
  let cleanupDone = false;
  let screenshotSaved = false;

  const cleanupSyncForSignal = () => {
    if (cleanupDone) return;
    cleanupDone = true;
    workbench?.close();
    infoview?.close();
    signalOwnedProcesses(children, userDataDir, "SIGTERM");
    signalOwnedProcesses(children, userDataDir, "SIGKILL");
    if (scratch) {
      rmSync(scratch, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
    }
  };

  const cleanupAsync = async () => {
    if (cleanupDone) return;
    workbench?.close();
    infoview?.close();
    signalOwnedProcesses(children, userDataDir, "SIGTERM");
    const termDeadline = performance.now() + 5000;
    while (!cleanupDone && performance.now() < termDeadline && anyOwnedProcessAlive(children, userDataDir)) {
      await sleep(100);
    }
    if (!cleanupDone && anyOwnedProcessAlive(children, userDataDir)) {
      signalOwnedProcesses(children, userDataDir, "SIGKILL");
      const killDeadline = performance.now() + 1500;
      while (!cleanupDone && performance.now() < killDeadline && anyOwnedProcessAlive(children, userDataDir)) {
        await sleep(100);
      }
    }
    if (!cleanupDone) {
      cleanupDone = true;
      if (scratch) {
        rmSync(scratch, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
      }
    }
  };

  const onSigInt = () => {
    log("Received SIGINT, cleaning up...");
    cleanupSyncForSignal();
    process.exit(130);
  };
  const onSigTerm = () => {
    log("Received SIGTERM, cleaning up...");
    cleanupSyncForSignal();
    process.exit(143);
  };
  process.on("SIGINT", onSigInt);
  process.on("SIGTERM", onSigTerm);

  const captureScreenshot = async ({ allowError }) => {
    if (screenshotSaved || !opts.screenshot) return;
    try {
      screenshotSaved = await saveScreenshot(workbench, opts.screenshot);
    } catch (err) {
      if (allowError) {
        log("Warning: failed to save failure screenshot:", err.message);
      } else {
        throw err;
      }
    }
  };

  try {
    scratch = mkdtempSync(join(tmpdir(), "vbp-widget-vscode-"));
    const profile = createIsolatedProfile(scratch, leanExt, {
      interactive: opts.interactive,
      theme: opts.theme,
    });
    userDataDir = profile.userDataDir;

    if (opts.interactive) {
      const codeArgs = [
        `--user-data-dir=${profile.userDataDir}`,
        `--extensions-dir=${profile.extensionsDir}`,
        "--new-window",
        "--wait",
        opts.workspace,
      ];
      if (opts.file) {
        codeArgs.push("--goto", `${opts.file}:${opts.line}:1`);
      }
      const launch = buildWrappedLaunch(opts, codeExec, codeArgs, scratch);
      log("Launching interactive VS Code (close the window or press Ctrl-C to exit)...");
      const child = spawn(launch.command, launch.args, {
        cwd: opts.workspace,
        stdio: "inherit",
        detached: true,
      });
      children.push(child);
      const { settled } = attachProcessLifecycle(child, "Interactive VS Code");
      const { code, signal } = await settled;
      if (signal) {
        throw new LauncherExitError(`Interactive VS Code terminated by signal ${signal}`, 1);
      }
      if (code !== 0) {
        throw new LauncherExitError(`Interactive VS Code exited with status ${code}`, code ?? 1);
      }
      return;
    }

    const deadlineMs = performance.now() + opts.timeoutSec * 1000;
    const codeArgs = [
      `--user-data-dir=${profile.userDataDir}`,
      `--extensions-dir=${profile.extensionsDir}`,
      "--remote-debugging-port=0",
      "--disable-workspace-trust",
      "--new-window",
      "--wait",
      opts.workspace,
      "--goto",
      `${opts.file}:${opts.line}:1`,
    ];
    const launch = buildWrappedLaunch(opts, codeExec, codeArgs, scratch);
    const codeProc = spawn(launch.command, launch.args, {
      cwd: opts.workspace,
      stdio: ["ignore", "pipe", "pipe"],
      detached: true,
    });
    children.push(codeProc);
    launcher = attachProcessLifecycle(codeProc, "Headless VS Code");

    const port = await readDevToolsPort(profile.userDataDir, deadlineMs, launcher.state);
    log("Connected DevTools port from isolated profile:", port);

    let context = null;
    let lastInfoviewSnapshot = null;
    let lastProgressLog = performance.now();

    while (remainingMs(deadlineMs) > 0) {
      assertLauncherRunning(launcher.state, "discovery");

      const targets = await fetchJsonWithDeadline(`http://127.0.0.1:${port}/json/list`, deadlineMs).catch(() => []);
      if (workbench?.closed) {
        workbench = null;
      }
      const page = targets.find((target) => target.type === "page" && target.url.includes("workbench"));
      if (page && !workbench) {
        workbench = await connectCdp(page, deadlineMs).catch(() => null);
        if (workbench) log("Connected to VS Code workbench");
      }

      if (infoview && (infoview.closed || context === null || !infoview.contexts.has(context))) {
        infoview.close();
        infoview = null;
        context = null;
      }

      if (!infoview) {
        for (const target of targets.filter((t) => t.type === "iframe")) {
          if (remainingMs(deadlineMs) <= 0) break;
          const client = await connectCdp(target, deadlineMs).catch(() => null);
          if (!client) continue;
          for (const id of [...client.contexts]) {
            if (remainingMs(deadlineMs) <= 0) break;
            const probeBudget = Math.min(5000, remainingMs(deadlineMs));
            const probe = await client
              .eval(
                `(() => {
                  const text = document.body?.innerText ?? '';
                  const nodes = document.querySelectorAll(${JSON.stringify(PANEL_NODE_SELECTOR)}).length;
                  const warnings = [...document.querySelectorAll('.vbp-live-graph-panel p.warning')].map(p => p.textContent);
                  const hasPanel = Boolean(document.querySelector('.vbp-blueprint-panel, .vbp-live-graph-panel'));
                  const hasPreviewArticle = Boolean(document.querySelector('.vbp-live-preview-panel [data-cast-preview] article'));
                  const hasGraphTab = Boolean(document.querySelector('[role="tab"][data-vbp-tab="graph"]'));
                  const hasInfoview = hasPanel || text.includes('Lean Infoview') || text.includes('Tactic state') ||
                    text.includes('Expected type') || text.includes('All Messages') || text.includes('No info found') ||
                    text.includes('Imports are out of date');
                  return { hasInfoview, hasPanel, hasPreviewArticle, hasGraphTab, nodes, warnings, snippet: text.slice(0, 600) };
                })()`,
                id,
                probeBudget
              )
              .catch(() => null);

            if (probe && probe.hasInfoview) {
              lastInfoviewSnapshot = {
                probe,
                console: [...client.console],
                errors: [...client.errors],
              };
              if (probe.snippet.includes("Imports are out of date")) {
                client.close();
                throw new Error(
                  "Lean language server reported 'Imports are out of date and must be rebuilt'. " +
                    "Build the target first with scripts/lean-low-priority lake build."
                );
              }
              if (probe.nodes > 0 || (probe.hasPreviewArticle && probe.hasGraphTab)) {
                infoview = client;
                context = id;
                break;
              }
            }
          }
          if (client !== infoview) client.close();
          if (context) break;
        }
      }
      if (context && infoview && !infoview.closed && workbench && !workbench.closed) break;

      if (performance.now() - lastProgressLog >= 15000) {
        lastProgressLog = performance.now();
        log("Waiting for widget... lastInfoview:", JSON.stringify(lastInfoviewSnapshot?.probe ?? null));
      }
      await sleep(Math.min(500, remainingMs(deadlineMs)));
    }

    if (!context || !infoview || infoview.closed) {
      log("FAILED to find rendered graph nodes. Last snapshot:", JSON.stringify(lastInfoviewSnapshot, null, 2));
      throw new Error(`BlueprintGraph SVG nodes did not render within ${opts.timeoutSec}s`);
    }
    if (!workbench || workbench.closed) {
      throw new Error("Connected to Infoview widget, but VS Code workbench CDP target is unavailable");
    }

    // Optionally resize the Lean InfoView editor group via its vertical split sash.
    if (opts.infoviewWidth !== null) {
      const locateInfoviewSash = () =>
        workbench.eval(
          `(() => {
            const groups = [...document.querySelectorAll('.editor-group-container')];
            const infoGroup = groups.find(g => (g.querySelector('.tab.active, .tabs-container')?.textContent ?? '').includes('InfoView'));
            if (!infoGroup) return null;
            const rect = infoGroup.getBoundingClientRect();
            const sashes = [...document.querySelectorAll('.monaco-sash.vertical')]
              .map(el => el.getBoundingClientRect())
              .filter(r => r.height > 100 && r.left > 0 && Math.abs((r.left + r.width / 2) - rect.left) <= 24);
            sashes.sort((a, b) => Math.abs((a.left + a.width / 2) - rect.left) - Math.abs((b.left + b.width / 2) - rect.left));
            const sash = sashes[0];
            if (!sash) return { width: Math.round(rect.width), sash: null };
            return {
              width: Math.round(rect.width),
              sash: { x: Math.round(sash.left + sash.width / 2), y: Math.round(sash.top + sash.height / 2) },
            };
          })()`,
        );
      const before = await locateInfoviewSash();
      if (!before?.sash) {
        throw new Error(
          `Could not locate vertical split sash for --infoview-width ${opts.infoviewWidth}px (current=${before?.width ?? "unknown"}px)`
        );
      }
      const dx = before.width - opts.infoviewWidth;
      if (Math.abs(dx) > 4) {
        const startX = before.sash.x;
        const endX = Math.max(120, startX + dx);
        const y = before.sash.y;
        let pressed = false;
        let lastX = startX;
        try {
          await workbench.send("Input.dispatchMouseEvent", {
            type: "mousePressed", x: startX, y, button: "left", clickCount: 1,
          });
          pressed = true;
          for (const step of [0.25, 0.5, 0.75, 1.0]) {
            lastX = Math.round(startX + (endX - startX) * step);
            await workbench.send("Input.dispatchMouseEvent", {
              type: "mouseMoved", x: lastX, y, button: "left", buttons: 1,
            });
          }
        } finally {
          if (pressed) {
            await workbench.send("Input.dispatchMouseEvent", {
              type: "mouseReleased", x: lastX, y, button: "left", clickCount: 1,
            }).catch(() => {});
          }
        }
        await sleep(500);
      }
      const after = await locateInfoviewSash();
      const actualWidth = after?.width ?? null;
      log(`Resized Infoview width: ${before.width}px -> ${actualWidth ?? "?"}px (target: ${opts.infoviewWidth}px)`);
      if (actualWidth === null || Math.abs(actualWidth - opts.infoviewWidth) > 20) {
        throw new Error(
          `--infoview-width ${opts.infoviewWidth}px could not be achieved in the current workbench layout ` +
            `(measured ${actualWidth ?? "unknown"}px; tolerance ±20px)`
        );
      }
    }

    const readActiveTab = () =>
      infoview.eval(
        `(() => {
          const tabs = [...document.querySelectorAll('.vbp-blueprint-panel [role="tab"][data-vbp-tab]')].map(b => ({
            tab: b.getAttribute('data-vbp-tab') ?? '',
            label: b.textContent?.trim() ?? '',
            selected: b.getAttribute('aria-selected') === 'true',
          }));
          return {
            hasTabs: tabs.length > 0,
            activeTab: tabs.find(t => t.selected)?.tab ?? null,
            tabs,
          };
        })()`,
        context
      );

    const clickBlueprintTab = async (targetTab) => {
      const clicked = await infoview.eval(
        `(() => {
          const btn = document.querySelector('.vbp-blueprint-panel [role="tab"][data-vbp-tab=' + ${JSON.stringify(targetTab)} + ']');
          if (!btn) return false;
          btn.click();
          return true;
        })()`,
        context
      );
      assert.ok(clicked, `expected Blueprint tab '${targetTab}' button to exist`);
      const pollDeadline = performance.now() + 5000;
      while (performance.now() < pollDeadline) {
        const state = await readActiveTab();
        if (state.activeTab === targetTab) return state;
        await sleep(100);
      }
      assert.fail(`Blueprint tab '${targetTab}' did not become aria-selected="true" within 5s`);
    };

    const readGraphState = () =>
      infoview.eval(
        `(() => {
          const panel = document.querySelector('.vbp-live-graph-panel');
          const nodes = [...document.querySelectorAll(${JSON.stringify(PANEL_NODE_SELECTOR)})].map(g => {
            const a = g.querySelector('a');
            const href = a ? (a.getAttribute('href') ?? a.getAttributeNS('http://www.w3.org/1999/xlink', 'href')) : null;
            const shape = g.querySelector('ellipse, polygon');
            return {
              title: g.querySelector('title')?.textContent ?? '',
              label: g.querySelector('text')?.textContent?.trim() ?? '',
              fill: shape?.getAttribute('fill') ?? '',
              stroke: shape?.getAttribute('stroke') ?? '',
              cursor: g.getAttribute('cursor') ?? g.style?.cursor ?? '',
              href,
            };
          });
          const warnings = [...document.querySelectorAll('.vbp-live-graph-panel p.warning')].map(p => p.textContent);
          const notes = [...document.querySelectorAll('.vbp-live-graph-panel p.vbp-live-graph-note')].map(p => p.textContent);
          const errorTexts = [...document.querySelectorAll('.vbp-live-graph-panel p')]
            .filter(p => !p.classList.contains('warning') && !p.classList.contains('vbp-live-graph-note'))
            .map(p => p.textContent?.trim() ?? '')
            .filter(Boolean);
          const hopButtons = [...document.querySelectorAll('.vbp-live-graph-panel .vbp-live-graph-btn')].map(b => ({
            label: b.textContent?.trim() ?? '',
            pressed: b.getAttribute('aria-pressed'),
          }));
          const summary =
            panel?.getAttribute('data-vbp-graph-summary')?.trim() ||
            panel?.querySelector('.vbp-live-graph-summary')?.textContent?.trim() ||
            '';
          const theme = panel?.querySelector('.vbp-live-graph-legend')?.getAttribute('data-vbp-theme') ?? '';
          const gTransform = document.querySelector(${JSON.stringify(PANEL_GRAPH_SELECTOR)})?.getAttribute('transform') ?? '';
          return { nodes, warnings, notes, errorTexts, hopButtons, summary, theme, gTransform };
        })()`,
        context
      );

    const waitForGraphNodes = async () => {
      let state = null;
      const pollDeadline = performance.now() + Math.min(20000, remainingMs(deadlineMs));
      while (performance.now() < pollDeadline) {
        assertLauncherRunning(launcher.state, "wait for graph nodes");
        state = await readGraphState();
        if (state.nodes.length > 0) {
          // Allow d3-graphviz initial layout/centering to settle.
          await sleep(1500);
          return readGraphState();
        }
        await sleep(250);
      }
      return state ?? readGraphState();
    };

    const initialTabState = await readActiveTab();
    if (initialTabState.hasTabs) {
      log("Initial Blueprint tabs:", JSON.stringify(initialTabState.tabs));
    }

    if (opts.checkPreview) {
      assertLauncherRunning(launcher.state, "cast preview");
      if (initialTabState.hasTabs) {
        assert.equal(
          initialTabState.activeTab,
          "preview",
          `expected #doc file to default to 'preview' tab, got '${initialTabState.activeTab}'`,
        );
      }
      const readPreviewState = () =>
        infoview.eval(
          `(() => {
            const panel = document.querySelector('.vbp-live-preview-panel');
            const article = panel?.querySelector('[data-cast-preview] article');
            const status = panel?.querySelector('[data-cast-preview-shell] [role="status"]')?.textContent?.trim() ?? '';
            const bpLabels = [...(article?.querySelectorAll('[data-bp-label]') ?? [])].map(
              el => el.getAttribute('data-bp-label')
            );
            const mathCount = article?.querySelectorAll('math').length ?? 0;
            const focusedBlocks = [...(article?.querySelectorAll('.vir-verso-block-focused') ?? [])].map(
              el => el.getAttribute('data-verso-block') ?? ''
            );
            const headings = [...(article?.querySelectorAll('[data-verso-block$="-heading"]:not([data-verso-block="part-root-heading"])') ?? [])].map(
              el => ({ path: el.getAttribute('data-verso-block') ?? '', text: el.textContent?.trim() ?? '' })
            );
            const hasDebugPanel = Boolean(panel?.querySelector('[data-verso-debug-panel]'));
            return {
              hasPanel: Boolean(panel),
              hasArticle: Boolean(article),
              status,
              text: article?.innerText ?? '',
              bpLabels,
              mathCount,
              focusedBlocks,
              headings,
              hasDebugPanel,
            };
          })()`,
          context
        );

      let preview = null;
      const previewDeadline = performance.now() + Math.min(30000, remainingMs(deadlineMs));
      while (performance.now() < previewDeadline) {
        assertLauncherRunning(launcher.state, "cast preview poll");
        preview = await readPreviewState();
        if (preview.hasArticle && preview.text.trim().length > 0 && preview.status === "") break;
        await sleep(250);
      }
      log("Cast preview state:", JSON.stringify({
        hasPanel: preview?.hasPanel,
        hasArticle: preview?.hasArticle,
        status: preview?.status,
        bpLabels: preview?.bpLabels,
        mathCount: preview?.mathCount,
        focusedBlocks: preview?.focusedBlocks,
        headings: preview?.headings,
        textSample: preview?.text?.slice(0, 200),
      }));
      assert.ok(preview?.hasPanel, "expected .vbp-live-preview-panel to render for Manual document");
      assert.ok(preview?.hasArticle, "expected Cast preview <article> to render");
      assert.equal(preview.status, "", `expected preview status to settle, got: ${preview.status}`);
      if (opts.usingDefaultFixture) {
        assert.ok(
          preview.mathCount >= 3,
          `expected >= 3 rendered KaTeX MathML formulas in default preview fixture, got ${preview.mathCount}`,
        );
        assert.ok(
          preview.focusedBlocks.length > 0,
          `expected cursor-followed block outline (.vir-verso-block-focused) in default preview fixture`,
        );
        assert.ok(
          !preview.text.includes("[block extension:"),
          `expected all Blueprint directives in default preview fixture to have dedicated renderers, got: ${preview.text}`,
        );
      }
      for (const expectedText of opts.expectPreviewTexts) {
        assert.ok(
          preview.text.includes(expectedText),
          `expected Cast preview text to include ${JSON.stringify(expectedText)}, got: ${JSON.stringify(preview.text.slice(0, 400))}`
        );
      }

      // Toggle Debug checkbox and verify VersoCast.Debug timing panel mounts.
      const toggledDebug = await infoview.eval(
        `(() => {
          const label = [...document.querySelectorAll('.vbp-live-preview-panel [data-cast-preview-shell] label')].find(
            el => el.textContent?.trim() === 'Debug'
          );
          const input = label?.querySelector('input');
          if (!input) return false;
          input.click();
          return true;
        })()`,
        context
      );
      assert.ok(toggledDebug, "toggled Cast preview Debug checkbox");
      let debugMounted = false;
      for (let i = 0; i < 20; i++) {
        await sleep(150);
        const cur = await readPreviewState();
        if (cur.hasDebugPanel) {
          debugMounted = true;
          break;
        }
      }
      assert.ok(debugMounted, "expected [data-verso-debug-panel] to mount when Debug is toggled on");
      // Toggle Debug back off before screenshot so the document stays clearly visible.
      await infoview.eval(
        `(() => {
          const label = [...document.querySelectorAll('.vbp-live-preview-panel [data-cast-preview-shell] label')].find(
            el => el.textContent?.trim() === 'Debug'
          );
          label?.querySelector('input')?.click();
        })()`,
        context
      );
      await sleep(200);

      // Verify double-click on a secondary heading reveals its exact source line in the editor.
      if (opts.usingDefaultFixture) {
        assert.ok(
          preview.headings.some((h) => h.text === "Secondary Section"),
          `expected default preview fixture to render 'Secondary Section' heading, got: ${JSON.stringify(preview.headings)}`,
        );
      }
      if (opts.usingDefaultFixture || preview.headings.length > 0) {
        const readSel = () =>
          workbench.eval("document.getElementById('status.editor.selection')?.innerText ?? ''");
        const beforeDbl = await readSel();
        const targetHeading = opts.usingDefaultFixture ? "Secondary Section" : null;
        const headingText = await infoview.eval(
          `(() => {
            const target = ${JSON.stringify(targetHeading)};
            const nodes = [...document.querySelectorAll('.vbp-live-preview-panel article [data-verso-block$="-heading"]:not([data-verso-block="part-root-heading"])')];
            const node = target ? nodes.find(el => (el.textContent?.trim() ?? '') === target) : nodes[0];
            if (!node) return '';
            node.dispatchEvent(new MouseEvent('dblclick', { bubbles: true, cancelable: true }));
            return node.textContent?.trim() ?? '';
          })()`,
          context
        );
        const sourceLines = readFileSync(opts.file, "utf8").split(/\r?\n/);
        const expectedHeadingLine =
          sourceLines.findIndex(
            (line) => /^#+\s+/.test(line) && line.replace(/^#+\s+/, "").trim() === headingText,
          ) + 1;
        if (opts.usingDefaultFixture) {
          assert.equal(headingText, "Secondary Section", "expected to dispatch double-click on 'Secondary Section'");
          assert.ok(expectedHeadingLine > 0, `expected '# Secondary Section' heading in ${opts.file}`);
        }
        let afterDbl = beforeDbl;
        for (let i = 0; i < 40; i++) {
          await sleep(150);
          afterDbl = await readSel();
          if (expectedHeadingLine > 0 ? afterDbl.startsWith(`Ln ${expectedHeadingLine},`) : afterDbl !== beforeDbl) {
            break;
          }
        }
        log(`Cast preview double-click '${headingText}': ${beforeDbl} -> ${afterDbl}`);
        if (expectedHeadingLine > 0) {
          assert.match(
            afterDbl,
            new RegExp(`^Ln ${expectedHeadingLine},`),
            `double-clicking Cast preview heading '${headingText}' expected Ln ${expectedHeadingLine}, got '${afterDbl}'`,
          );
        } else {
          assert.notEqual(
            afterDbl,
            beforeDbl,
            `double-clicking Cast preview heading '${headingText}' did not move editor selection (stayed at '${beforeDbl}')`
          );
        }
      }
    }

    // Switch to the Graph tab if a tabbed #doc panel is active on Preview.
    const tabBeforeGraph = await readActiveTab();
    if (tabBeforeGraph.hasTabs && tabBeforeGraph.activeTab !== "graph") {
      await clickBlueprintTab("graph");
    }

    const initial = await waitForGraphNodes();
    log("Initial graph state:", JSON.stringify({
      nodeCount: initial.nodes.length,
      summary: initial.summary,
      theme: initial.theme,
      warnings: initial.warnings,
      notes: initial.notes,
      errorTexts: initial.errorTexts,
      hopButtons: initial.hopButtons,
      sampleTitles: initial.nodes.slice(0, 10).map((n) => n.title),
      sampleFills: initial.nodes.slice(0, 5).map((n) => n.fill),
    }));
    if (opts.theme !== null && initial.theme !== opts.theme) {
      throw new Error(`Expected graph theme '${opts.theme}', got '${initial.theme}'`);
    }

    assert.ok(initial.nodes.length > 0, "at least one BlueprintGraph SVG node rendered");
    assert.deepEqual(initial.errorTexts, [], "expected zero widget error messages");
    assert.ok(
      initial.nodes.every((n) => !n.href),
      `expected zero href attributes on SVG nodes, found: ${JSON.stringify(initial.nodes.filter((n) => n.href))}`
    );

    if (!opts.allowWarnings) {
      const hasDiskManifest = MANIFEST_REL_PATHS.some((rel) => existsSync(join(opts.workspace, rel)));
      if (opts.noWarnings || hasDiskManifest) {
        assert.deepEqual(initial.warnings, [], "expected zero Infoview p.warning banners");
      } else {
        const unexpectedWarnings = initial.warnings.filter(
          (w) => !w.includes("Could not load generated Blueprint data")
        );
        assert.deepEqual(
          unexpectedWarnings,
          [],
          `expected only the missing-manifest notice when no disk manifest exists, got: ${JSON.stringify(initial.warnings)}`
        );
      }
    }

    for (const expected of opts.expectNodes) {
      const match = initial.nodes.find((n) => n.title.includes(expected));
      assert.ok(
        match,
        `expected rendered SVG node matching '${expected}', found titles: ${JSON.stringify(initial.nodes.map((n) => n.title))}`
      );
    }

    if (opts.checkHops) {
      const labels = initial.hopButtons.map((b) => b.label);
      for (const pill of ["1", "2", "3", "All"]) {
        assert.ok(labels.includes(pill), `expected k-hop button '${pill}', found: ${JSON.stringify(labels)}`);
      }
      const summaryMatch = /\((\d+)\s*\/\s*(\d+)\s+nodes\)/.exec(initial.summary);
      const totalNodesFromSummary = summaryMatch ? Number.parseInt(summaryMatch[2], 10) : null;

      const hasExpectedNodes = (s) =>
        opts.expectNodes.every((expected) => s.nodes.some((n) => n.title.includes(expected)));

      const clickHopAndWait = async (targetPill, predicate, description) => {
        assertLauncherRunning(launcher.state, `hop '${targetPill}'`);
        const clickedPill = await infoview.eval(
          `(() => {
            const btn = [...document.querySelectorAll('.vbp-live-graph-panel .vbp-live-graph-btn')].find(
              b => (b.textContent?.trim() ?? '') === ${JSON.stringify(targetPill)}
            );
            if (!btn) return false;
            btn.click();
            return true;
          })()`,
          context
        );
        assert.ok(clickedPill, `clicked k-hop button '${targetPill}'`);

        let state = null;
        const pollDeadline = performance.now() + 10000;
        while (performance.now() < pollDeadline) {
          assertLauncherRunning(launcher.state, `hop '${targetPill}' poll`);
          await sleep(250);
          state = await readGraphState();
          const active = state.hopButtons
            .filter((b) => b.pressed === "true")
            .map((b) => b.label);
          if (active.includes(targetPill) && state.errorTexts.length === 0 && predicate(state)) {
            log(`After clicking hop '${targetPill}':`, JSON.stringify({
              nodes: state.nodes.length,
              summary: state.summary,
              active,
            }));
            return state;
          }
        }
        assert.fail(
          `Hop '${targetPill}' did not satisfy '${description}' within 10s; last state: ${JSON.stringify({
            nodes: state?.nodes.length,
            titles: state?.nodes.map((n) => n.title),
            summary: state?.summary,
            errorTexts: state?.errorTexts,
            active: state?.hopButtons.filter((b) => b.pressed === "true").map((b) => b.label),
          })}`
        );
      };

      await clickHopAndWait(
        "1",
        (s) =>
          opts.usingDefaultFixture
            ? s.nodes.length === initial.nodes.length && hasExpectedNodes(s)
            : s.nodes.length > 0,
        opts.usingDefaultFixture
          ? `rendered ${initial.nodes.length} expected fixture nodes`
          : "rendered >= 1 node"
      );
      await clickHopAndWait(
        "3",
        (s) =>
          opts.usingDefaultFixture
            ? s.nodes.length === initial.nodes.length && hasExpectedNodes(s)
            : s.nodes.length > 0,
        opts.usingDefaultFixture
          ? `rendered ${initial.nodes.length} expected fixture nodes`
          : "rendered >= 1 node"
      );
      await clickHopAndWait(
        "All",
        (s) =>
          (totalNodesFromSummary !== null
            ? s.nodes.length === totalNodesFromSummary
            : s.nodes.length >= initial.nodes.length) && hasExpectedNodes(s),
        totalNodesFromSummary !== null
          ? `rendered all ${totalNodesFromSummary} nodes including expected fixture nodes`
          : `rendered >= ${initial.nodes.length} nodes including expected nodes`
      );
      await clickHopAndWait(
        "2",
        (s) =>
          (opts.usingDefaultFixture || totalNodesFromSummary !== null
            ? s.nodes.length === initial.nodes.length
            : s.nodes.length > 0) && hasExpectedNodes(s),
        `returned to initial 2-hop count (${initial.nodes.length}) with expected nodes`
      );
    }

    if (opts.clickNode !== null) {
      assertLauncherRunning(launcher.state, "click-to-jump");
      const currentState = await readGraphState();
      const targetNode = currentState.nodes.find((n) => n.title.includes(opts.clickNode));
      assert.ok(targetNode, `cannot click '${opts.clickNode}': node not found in SVG`);
      assert.equal(targetNode.cursor, "pointer", `clickable node '${opts.clickNode}' should have pointer cursor`);

      const readWorkbenchCursor = () =>
        workbench.eval(`(() => ({
          tab: document.querySelector('.tab.active .label-name')?.textContent ?? '',
          selection: document.getElementById('status.editor.selection')?.innerText ?? '',
        }))()`);

      const before = await readWorkbenchCursor();
      log("Before click:", before);

      const dispatched = await infoview.eval(
        `(() => {
          const g = [...document.querySelectorAll(${JSON.stringify(PANEL_NODE_SELECTOR)})].find(
            el => (el.querySelector('title')?.textContent ?? '').includes(${JSON.stringify(opts.clickNode)})
          );
          if (!g) return false;
          g.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true }));
          return true;
        })()`,
        context
      );
      assert.ok(dispatched, `dispatched click event on node '${opts.clickNode}'`);

      const matchesJumpExpectations = (cur) => {
        const changed = cur.tab !== before.tab || cur.selection !== before.selection;
        if (!changed) return false;
        if (opts.expectJumpTab !== null && cur.tab !== opts.expectJumpTab) return false;
        if (opts.expectJumpLine !== null) {
          const match = /Ln (\d+),/.exec(cur.selection);
          if (!match) return false;
          const actualLine = Number.parseInt(match[1], 10);
          if (actualLine < opts.expectJumpLine.min || actualLine > opts.expectJumpLine.max) return false;
        }
        return true;
      };

      let after = before;
      for (let i = 0; i < 40; i++) {
        await sleep(250);
        after = await readWorkbenchCursor();
        if (matchesJumpExpectations(after)) break;
      }
      log("After click:", after);

      assert.ok(
        after.tab !== before.tab || after.selection !== before.selection,
        `clicking graph node '${opts.clickNode}' did not move editor cursor or active tab (stayed at ${JSON.stringify(after)})`
      );
      if (opts.expectJumpTab !== null) {
        assert.equal(after.tab, opts.expectJumpTab, `expected active tab '${opts.expectJumpTab}', got '${after.tab}'`);
      }
      if (opts.expectJumpLine !== null) {
        const match = /Ln (\d+),/.exec(after.selection);
        assert.ok(match, `could not parse line number from status bar selection: '${after.selection}'`);
        const actualLine = Number.parseInt(match[1], 10);
        assert.ok(
          actualLine >= opts.expectJumpLine.min && actualLine <= opts.expectJumpLine.max,
          `expected cursor line in [${opts.expectJumpLine.min}, ${opts.expectJumpLine.max}], got Ln ${actualLine} ('${after.selection}')`
        );
      }

      // Let centering animation settle before capturing screenshot.
      await sleep(1500);
      const gTransformAfter = await infoview.eval(
        `document.querySelector(${JSON.stringify(PANEL_GRAPH_SELECTOR)})?.getAttribute('transform') ?? ''`,
        context
      );
      log("Graph transform before -> after click:", initial.gTransform, "->", gTransformAfter);
    }

    // Verify Graph -> Preview linking on the default `#doc` preview fixture:
    // clicking a graph node whose statement card lives in the current `#doc` preview
    // switches back to the Preview tab, highlights the card (even after editor cursor sync),
    // jumps the editor to its theorem line, and returning to Graph focuses that node.
    if (opts.checkPreview && opts.usingDefaultFixture) {
      assertLauncherRunning(launcher.state, "graph-to-preview link");
      const tabBeforeLink = await readActiveTab();
      if (tabBeforeLink.hasTabs && tabBeforeLink.activeTab !== "graph") {
        await clickBlueprintTab("graph");
        await waitForGraphNodes();
      }
      const clickedMain = await infoview.eval(
        `(() => {
          const g = [...document.querySelectorAll(${JSON.stringify(PANEL_NODE_SELECTOR)})].find(
            el => (el.querySelector('title')?.textContent ?? '').includes('widget.preview.main')
          );
          if (!g) return false;
          g.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true }));
          return true;
        })()`,
        context
      );
      assert.ok(clickedMain, "dispatched click on graph node 'widget.preview.main'");
      let linked = null;
      const linkDeadline = performance.now() + 6000;
      while (performance.now() < linkDeadline) {
        linked = await infoview.eval(
          `(() => {
            const tab = document.querySelector('.vbp-blueprint-panel [role="tab"][data-vbp-tab="preview"]');
            const card = [...document.querySelectorAll('.vbp-live-preview-panel [data-bp-label]')].find(
              el => el.getAttribute('data-bp-label') === 'widget.preview.main' && el.classList.contains('vbp-card-statement')
            );
            const boxShadow = card ? getComputedStyle(card).boxShadow : 'none';
            return {
              previewSelected: tab?.getAttribute('aria-selected') === 'true',
              linked: card?.getAttribute('data-vbp-linked') === 'true',
              hasHighlightStyle: boxShadow !== '' && boxShadow !== 'none',
            };
          })()`,
          context
        );
        if (linked.previewSelected && linked.linked && linked.hasHighlightStyle) break;
        await sleep(100);
      }
      log("Graph -> Preview link state:", JSON.stringify(linked));
      assert.ok(linked?.previewSelected, "expected clicking local #doc graph node to switch to Preview tab");
      assert.ok(linked?.linked, "expected target preview statement card to be highlighted (data-vbp-linked='true')");
      assert.ok(linked?.hasHighlightStyle, "expected target preview card to have visible linked highlight styling");

      // Wait for editor cursor sync (~700ms) and verify highlight styling survives React re-render
      // AND editor jumped to `:::theorem "widget.preview.main"` (lines 22-24).
      await sleep(700);
      const afterSync = await infoview.eval(
        `(() => {
          const card = [...document.querySelectorAll('.vbp-live-preview-panel [data-bp-label]')].find(
            el => el.getAttribute('data-bp-label') === 'widget.preview.main' && el.classList.contains('vbp-card-statement')
          );
          const boxShadow = card ? getComputedStyle(card).boxShadow : 'none';
          const summaryMeta = document.querySelector('.vbp-blueprint-summary-meta')?.textContent?.trim() ?? '';
          return {
            linked: card?.getAttribute('data-vbp-linked') === 'true',
            hasHighlightStyle: boxShadow !== '' && boxShadow !== 'none',
            summaryMeta,
          };
        })()`,
        context
      );
      const linkedSel = await workbench.eval("document.getElementById('status.editor.selection')?.innerText ?? ''");
      log("After cursor sync:", JSON.stringify({ ...afterSync, linkedSel }));
      assert.ok(afterSync.linked && afterSync.hasHighlightStyle, "expected linked card highlight to survive editor cursor sync");
      assert.match(linkedSel, /^Ln (22|23|24),/, `expected editor cursor on widget.preview.main (Ln 22-24), got '${linkedSel}'`);
      assert.match(afterSync.summaryMeta, /widget\.preview\.main/, `expected Blueprint focus to update to widget.preview.main after reveal, got '${afterSync.summaryMeta}'`);

      // Switch back to Graph and verify Graph -> Preview -> Graph restores focus & SVG highlight on `widget.preview.main`.
      await clickBlueprintTab("graph");
      await waitForGraphNodes();
      const restoredGraph = await infoview.eval(
        `(() => {
          const focusText = document.querySelector('.vbp-live-graph-focus')?.textContent?.trim() ?? '';
          const styleText = [...document.querySelectorAll('.vbp-live-graph-panel style')].map(s => s.textContent ?? '').join('\\n');
          const graphBox = document.querySelector('.vbp-live-graph-panel .vbp-live-graph');
          const panelId = graphBox?.getAttribute('id') ?? '';
          const mainNode = [...document.querySelectorAll(${JSON.stringify(PANEL_NODE_SELECTOR)})].find(
            el => (el.querySelector('title')?.textContent ?? '').includes('widget.preview.main')
          );
          const mainId = mainNode?.getAttribute('id') ?? '';
          const filter = mainNode ? getComputedStyle(mainNode).filter : 'none';
          return {
            focusText,
            panelId,
            mainId,
            filter,
            focusedInCss: Boolean(panelId && mainId) && styleText.includes('#' + panelId + ' svg g.node#' + mainId),
          };
        })()`,
        context
      );
      log("Restored Graph focus after Graph -> Preview -> Graph:", JSON.stringify(restoredGraph));
      assert.match(restoredGraph.focusText, /widget\.preview\.main/, `expected Graph focus pill on widget.preview.main, got '${restoredGraph.focusText}'`);
      assert.ok(restoredGraph.focusedInCss, `expected panel-scoped focus CSS '#${restoredGraph.panelId} svg g.node#${restoredGraph.mainId}'`);
      assert.match(restoredGraph.filter, /drop-shadow/, `expected computed drop-shadow filter on focused node, got '${restoredGraph.filter}'`);
    }

    const finalState = await readGraphState();
    assert.deepEqual(finalState.errorTexts, [], "expected zero widget error messages at end of run");
    assertLauncherRunning(launcher.state, "final assertions");
    await captureScreenshot({ allowError: false });
    assertLauncherRunning(launcher.state, "completion");

    log("Infoview exceptions:", infoview.errors);
    if (infoview.console.length > 0) {
      log("Infoview console (last 10):", infoview.console.slice(-10));
    }
    assert.deepEqual(infoview.errors, [], "expected zero uncaught runtime exceptions in Infoview");
    console.log("VS CODE WIDGET SMOKE TEST: PASS");
  } catch (err) {
    const checkLauncherWithGrace = async () => {
      if (!launcher || err instanceof LauncherExitError) return;
      if (!launcher.state.exited) {
        await Promise.race([launcher.settled, sleep(250)]);
      }
      assertLauncherRunning(launcher.state, "runtime");
    };
    await checkLauncherWithGrace();
    await captureScreenshot({ allowError: true });
    await checkLauncherWithGrace();
    throw err;
  } finally {
    await cleanupAsync();
    process.off("SIGINT", onSigInt);
    process.off("SIGTERM", onSigTerm);
  }
}

const isEntrypoint =
  typeof process.argv[1] === "string" && resolve(process.argv[1]) === fileURLToPath(import.meta.url);

if (isEntrypoint) {
  main().catch((err) => {
    if (err instanceof UsageError) {
      console.error(`Error: ${err.message}\n\nRun with --help for usage.`);
      process.exit(err.exitCode);
    }
    if (err instanceof PreflightError || err instanceof LauncherExitError) {
      console.error(`${err instanceof PreflightError ? "Preflight error" : "Launcher error"}: ${err.message}`);
      process.exit(err.exitCode);
    }
    console.error(err);
    process.exit(1);
  });
}
