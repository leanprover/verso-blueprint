/*
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
*/

// Maintainer end-to-end VS Code + Lean 4 Infoview smoke harness for VersoBlueprint's
// BlueprintGraph widget. Uses only Node.js built-ins (no external npm dependencies).

import assert from "node:assert/strict";
import { execFileSync, spawn, spawnSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import net from "node:net";
import { homedir, tmpdir } from "node:os";
import { dirname, isAbsolute, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const PACKAGE_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const WITH_LAKE_CACHE = join(PACKAGE_ROOT, "scripts", "with-blueprint-lake-cache");
const DEFAULT_FIXTURE_REL = join("tests", "VersoBlueprintTests", "BlueprintWidget.lean");

const USAGE = `Usage:
  ./scripts/check-widget-vscode.sh [OPTIONS]

Run a headless (Xvfb) VS Code + Lean 4 Infoview smoke check for VersoBlueprint's
live BlueprintGraph widget, or launch an interactive VS Code window with
Blueprint's shared Lake artifact-cache environment pre-wired.

Options:
  -h, --help                     Show this help message and exit
  --workspace DIR                Workspace directory (default: repository root)
  --file PATH                    Lean file to open (default: ${DEFAULT_FIXTURE_REL}
                                 when --workspace is omitted; relative paths resolve from --workspace)
  --line N                       1-based line number to open at (default: 42 for the default fixture, 1 otherwise)
  --expect-node SUBSTR           Assert a rendered SVG node title contains SUBSTR (repeatable)
  --click-node SUBSTR            Click the rendered SVG node whose title contains SUBSTR
  --expect-jump-line N|MIN-MAX   Assert clicking --click-node moves the editor cursor to line N or [MIN, MAX]
  --expect-jump-tab FILENAME     Assert clicking --click-node opens/switches to editor tab FILENAME
  --no-check-hops                Skip clicking the k-hop neighborhood toolbar pills (1 / 2 / 3 / All)
  --no-warnings                  Fail if any p.warning banner is rendered (even when no manifest exists on disk)
  --allow-warnings               Do not fail on p.warning banners rendered in the Infoview
  --screenshot PATH              Save a PNG screenshot of the VS Code workbench (also saved on failure)
  --timeout SEC                  Seconds to wait for BlueprintGraph SVG nodes to render (default: 180)
  --extensions-dir DIR           Directory containing the installed leanprover.lean4-* extension
  --code-bin PATH                VS Code executable name or path (default: code)
  --use-display                  Use the current DISPLAY instead of spawning Xvfb
  --interactive                  Launch an isolated interactive VS Code window on the current display
                                 with the workspace's Lake artifact-cache environment and wait until closed
  --no-lake-cache                Do not populate LAKE_* variables via scripts/with-blueprint-lake-cache
`;

class UsageError extends Error {
  constructor(message) {
    super(message);
    this.exitCode = 2;
  }
}

class PreflightError extends Error {
  constructor(message) {
    super(message);
    this.exitCode = 1;
  }
}

function parsePositiveInt(raw, flag) {
  if (!/^[1-9]\d*$/.test(raw)) {
    throw new UsageError(`${flag} expects a positive integer, got: ${raw}`);
  }
  return Number.parseInt(raw, 10);
}

function parseLineRange(raw, flag) {
  const single = /^([1-9]\d*)$/.exec(raw);
  if (single) {
    const line = Number.parseInt(single[1], 10);
    return { min: line, max: line };
  }
  const range = /^([1-9]\d*)-([1-9]\d*)$/.exec(raw);
  if (range) {
    const min = Number.parseInt(range[1], 10);
    const max = Number.parseInt(range[2], 10);
    if (min > max) {
      throw new UsageError(`${flag} range start (${min}) must be <= end (${max})`);
    }
    return { min, max };
  }
  throw new UsageError(`${flag} expects N or MIN-MAX, got: ${raw}`);
}

function parseArgs(argv) {
  const opts = {
    help: false,
    workspace: null,
    file: null,
    line: null,
    expectNodes: [],
    clickNode: null,
    expectJumpLine: null,
    expectJumpTab: null,
    checkHops: true,
    noWarnings: false,
    allowWarnings: false,
    screenshot: null,
    timeoutSec: 180,
    extensionsDir: null,
    codeBin: "code",
    useDisplay: false,
    interactive: false,
    useLakeCache: true,
  };

  function nextValue(i, flag) {
    if (i + 1 >= argv.length) {
      throw new UsageError(`Missing value for ${flag}`);
    }
    return argv[i + 1];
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
      case "--no-check-hops":
        opts.checkHops = false;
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
      case "--timeout":
        opts.timeoutSec = parsePositiveInt(nextValue(i++, arg), arg);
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

  const usingDefaultFixture = opts.workspace === null && opts.file === null;
  opts.workspace = resolve(opts.workspace ?? PACKAGE_ROOT);

  if (usingDefaultFixture) {
    opts.file = join(opts.workspace, DEFAULT_FIXTURE_REL);
    opts.line ??= 42;
    if (!opts.interactive && opts.expectNodes.length === 0) {
      opts.expectNodes = ["widget.test.formal", "widget.test.informal"];
    }
    if (!opts.interactive && opts.clickNode === null) {
      opts.clickNode = "widget.test.formal";
      if (opts.expectJumpLine === null && opts.expectJumpTab === null) {
        opts.expectJumpLine = { min: 36, max: 38 };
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

function commandExists(cmd) {
  if (cmd.includes("/")) {
    return existsSync(cmd);
  }
  const probe = spawnSync("which", [cmd], { stdio: "ignore" });
  return probe.status === 0;
}

function findLeanExtension(explicitDir) {
  const candidates = explicitDir
    ? [resolve(explicitDir)]
    : [
        ...(process.env.VSCODE_EXTENSIONS ? [resolve(process.env.VSCODE_EXTENSIONS)] : []),
        join(homedir(), ".vscode", "extensions"),
      ];

  for (const dir of candidates) {
    if (!existsSync(dir)) continue;
    const matches = readdirSync(dir)
      .filter((name) => name.startsWith("leanprover.lean4-"))
      .sort();
    const latest = matches.at(-1);
    if (latest) {
      return { dir, name: latest, fullPath: join(dir, latest) };
    }
  }

  throw new PreflightError(
    `Could not find a leanprover.lean4-* VS Code extension in: ${candidates.join(", ")}. ` +
      "Install the Lean 4 VS Code extension or pass --extensions-dir DIR."
  );
}

function resolveLakeCacheEnv(workspace, enabled) {
  if (!enabled) return {};
  if (!existsSync(WITH_LAKE_CACHE)) {
    throw new PreflightError(`Missing Lake cache helper script: ${WITH_LAKE_CACHE}`);
  }
  const stdout = execFileSync(WITH_LAKE_CACHE, ["--print-config"], {
    cwd: workspace,
    encoding: "utf8",
  });
  const env = {};
  for (const line of stdout.split(/\r?\n/)) {
    const idx = line.indexOf("=");
    if (idx > 0) {
      env[line.slice(0, idx)] = line.slice(idx + 1);
    }
  }
  return env;
}

async function findFreePort() {
  return await new Promise((resolvePort, rejectPort) => {
    const server = net.createServer();
    server.unref();
    server.on("error", rejectPort);
    server.listen(0, "127.0.0.1", () => {
      const address = server.address();
      const port = typeof address === "object" && address ? address.port : 0;
      server.close(() => resolvePort(port));
    });
  });
}

function pickFreeDisplay() {
  for (let attempt = 0; attempt < 100; attempt++) {
    const num = 100 + Math.floor(Math.random() * 800);
    if (!existsSync(`/tmp/.X${num}-lock`) && !existsSync(`/tmp/.X11-unix/X${num}`)) {
      return `:${num}`;
    }
  }
  throw new PreflightError("Could not find a free X11 display number for Xvfb");
}

const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
const log = (...args) => console.log(`[${(performance.now() / 1000).toFixed(1)}s]`, ...args);

function createIsolatedProfile(leanExt) {
  const scratch = mkdtempSync(join(tmpdir(), "vbp-widget-vscode-"));
  const userDataDir = join(scratch, "user");
  const extensionsDir = join(scratch, "extensions");
  mkdirSync(join(userDataDir, "User"), { recursive: true });
  mkdirSync(extensionsDir, { recursive: true });
  symlinkSync(leanExt.fullPath, join(extensionsDir, leanExt.name));
  writeFileSync(
    join(userDataDir, "User", "settings.json"),
    JSON.stringify(
      {
        "files.autoSave": "off",
        "files.hotExit": "off",
        "workbench.startupEditor": "none",
        "window.restoreWindows": "none",
        "chat.disableAIFeatures": true,
        "update.mode": "none",
        "extensions.autoUpdate": false,
        "security.workspace.trust.enabled": false,
        "git.enabled": false,
        "editor.editContext": false,
      },
      null,
      2
    )
  );
  return { scratch, userDataDir, extensionsDir };
}

async function connectCdp(target) {
  const socket = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((done, fail) => {
    socket.onopen = done;
    socket.onerror = () => fail(new Error(`WebSocket connection failed for ${target.url}`));
  });

  const client = {
    next: 0,
    pending: new Map(),
    contexts: new Set(),
    errors: [],
    console: [],
  };

  socket.onmessage = (event) => {
    const message = JSON.parse(event.data);
    if (message.id) {
      const entry = client.pending.get(message.id);
      if (entry) {
        clearTimeout(entry.timer);
        client.pending.delete(message.id);
        entry.resolve(message);
      }
      return;
    }
    if (message.method === "Runtime.executionContextCreated") {
      client.contexts.add(message.params.context.id);
    } else if (message.method === "Runtime.executionContextDestroyed") {
      client.contexts.delete(message.params.executionContextId);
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

  socket.onclose = () => {
    for (const { timer, reject } of client.pending.values()) {
      clearTimeout(timer);
      reject(new Error("DevTools WebSocket closed"));
    }
    client.pending.clear();
  };

  client.send = (method, params = {}) =>
    new Promise((resolveMsg, rejectMsg) => {
      const id = ++client.next;
      const timer = setTimeout(() => {
        client.pending.delete(id);
        rejectMsg(new Error(`DevTools ${method} timed out`));
      }, 20000);
      client.pending.set(id, { resolve: resolveMsg, reject: rejectMsg, timer });
      socket.send(JSON.stringify({ id, method, params }));
    });

  client.eval = async (expression, contextId) => {
    const reply = await client.send("Runtime.evaluate", {
      expression,
      contextId,
      returnByValue: true,
      awaitPromise: true,
    });
    if (reply.result?.exceptionDetails) {
      throw new Error(reply.result.exceptionDetails.exception?.description ?? "Runtime.evaluate failed");
    }
    return reply.result?.result?.value;
  };

  client.close = () => {
    try {
      socket.close();
    } catch {
      // ignore
    }
  };

  await client.send("Runtime.enable");
  await sleep(250);
  return client;
}

async function saveScreenshot(workbench, outPath) {
  if (!workbench || !outPath) return;
  const shot = await workbench.send("Page.captureScreenshot", { format: "png" }).catch(() => null);
  if (!shot?.result?.data) return;
  mkdirSync(dirname(outPath), { recursive: true });
  writeFileSync(outPath, Buffer.from(shot.result.data, "base64"));
  log("Saved screenshot:", outPath);
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.help) {
    process.stdout.write(USAGE);
    return;
  }

  if (!opts.interactive && (typeof globalThis.WebSocket !== "function" || typeof globalThis.fetch !== "function")) {
    throw new PreflightError("Node.js >= 22 (with built-in WebSocket and fetch) is required");
  }
  if (!existsSync(opts.workspace)) {
    throw new PreflightError(`Workspace directory does not exist: ${opts.workspace}`);
  }
  if (opts.file !== null && !existsSync(opts.file)) {
    throw new PreflightError(`Target Lean file does not exist: ${opts.file}`);
  }
  if (!commandExists(opts.codeBin)) {
    throw new PreflightError(
      `VS Code executable not found: ${opts.codeBin}. Install VS Code or pass --code-bin PATH.`
    );
  }
  const leanExt = findLeanExtension(opts.extensionsDir);
  const needsXvfb = !opts.interactive && !opts.useDisplay;
  if (needsXvfb && !commandExists("Xvfb")) {
    throw new PreflightError(
      "Xvfb executable not found. Install xvfb or pass --use-display to use an existing X11 display."
    );
  }
  if ((opts.interactive || opts.useDisplay) && !process.env.DISPLAY && !process.env.WAYLAND_DISPLAY) {
    throw new PreflightError("DISPLAY/WAYLAND_DISPLAY is not set; omit --use-display/--interactive to run under Xvfb.");
  }

  const lakeEnv = resolveLakeCacheEnv(opts.workspace, opts.useLakeCache);
  const env = { ...process.env, ...lakeEnv };

  log("Workspace:", opts.workspace);
  if (opts.file) log("Target file:", `${opts.file}:${opts.line}`);
  log("Lean extension:", leanExt.name);
  if (lakeEnv.LAKE_CACHE_DIR) {
    log("Lake cache dir:", lakeEnv.LAKE_CACHE_DIR);
  }

  const profile = createIsolatedProfile(leanExt);
  const children = [];
  let workbench = null;
  let infoview = null;
  let cleanedUp = false;
  let screenshotSaved = false;

  const captureScreenshotOnce = async () => {
    if (screenshotSaved || !opts.screenshot || !workbench) return;
    await saveScreenshot(workbench, opts.screenshot);
    screenshotSaved = true;
  };

  const cleanup = () => {
    if (cleanedUp) return;
    cleanedUp = true;
    workbench?.close();
    infoview?.close();
    for (const child of children.reverse()) {
      try {
        process.kill(-child.pid, "SIGTERM");
      } catch {
        try {
          child.kill("SIGTERM");
        } catch {
          // ignore
        }
      }
    }
    spawnSync("pkill", ["-f", `user-data-dir=${profile.userDataDir}`], { stdio: "ignore" });
    rmSync(profile.scratch, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  };

  const handleSignal = (signal, code) => {
    log(`Received ${signal}, cleaning up...`);
    cleanup();
    process.exit(code);
  };
  process.on("SIGINT", () => handleSignal("SIGINT", 130));
  process.on("SIGTERM", () => handleSignal("SIGTERM", 143));

  try {
    if (opts.interactive) {
      const codeArgs = [
        `--user-data-dir=${profile.userDataDir}`,
        `--extensions-dir=${profile.extensionsDir}`,
        "--disable-workspace-trust",
        "--new-window",
        "--wait",
        opts.workspace,
      ];
      if (opts.file) {
        codeArgs.push("--goto", `${opts.file}:${opts.line}:1`);
      }
      log("Launching interactive VS Code (close the window or press Ctrl-C to exit)...");
      const child = spawn(opts.codeBin, codeArgs, { stdio: "inherit", env, detached: true });
      children.push(child);
      await new Promise((done, fail) => {
        child.on("exit", done);
        child.on("error", fail);
      });
      return;
    }

    if (needsXvfb) {
      const display = pickFreeDisplay();
      const xvfb = spawn("Xvfb", [display, "-screen", "0", "1920x1200x24"], {
        stdio: "ignore",
        detached: true,
      });
      children.push(xvfb);
      env.DISPLAY = display;
      await sleep(1000);
      if (xvfb.exitCode !== null) {
        throw new Error(`Xvfb exited immediately with status ${xvfb.exitCode} on display ${display}`);
      }
      log("Started Xvfb on", display);
    }

    const port = await findFreePort();
    const codeArgs = [
      `--user-data-dir=${profile.userDataDir}`,
      `--extensions-dir=${profile.extensionsDir}`,
      `--remote-debugging-port=${port}`,
      "--disable-workspace-trust",
      "--new-window",
      opts.workspace,
      "--goto",
      `${opts.file}:${opts.line}:1`,
    ];
    const codeProc = spawn(opts.codeBin, codeArgs, { stdio: "ignore", env, detached: true });
    children.push(codeProc);
    log("Launched headless VS Code on CDP port", port);

    let context = null;
    let lastInfoviewSnapshot = null;

    for (let attempt = 0; attempt < opts.timeoutSec; attempt++) {
      await sleep(1000);
      const targets = await fetch(`http://127.0.0.1:${port}/json/list`)
        .then((res) => res.json())
        .catch(() => []);
      const page = targets.find((target) => target.type === "page" && target.url.includes("workbench"));
      if (page && !workbench) {
        workbench = await connectCdp(page).catch(() => null);
        if (workbench) log("Connected to VS Code workbench");
      }

      for (const target of targets.filter((t) => t.type === "iframe")) {
        const client = await connectCdp(target).catch(() => null);
        if (!client) continue;
        for (const id of client.contexts) {
          const probe = await client
            .eval(
              `(() => {
                const text = document.body?.innerText ?? '';
                const nodes = [...document.querySelectorAll('svg g.node')].length;
                const warnings = [...document.querySelectorAll('p.warning')].map(p => p.textContent);
                const hasInfoview = text.includes('Lean Infoview') || text.includes('Tactic state') ||
                  text.includes('Expected type') || text.includes('All Messages') || text.includes('No info found') ||
                  text.includes('Imports are out of date') || nodes > 0 || warnings.length > 0;
                return { hasInfoview, nodes, warnings, snippet: text.slice(0, 600) };
              })()`,
              id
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
              await captureScreenshotOnce();
              throw new Error(
                "Lean language server reported 'Imports are out of date and must be rebuilt'. " +
                  "Build the target first with scripts/lean-low-priority lake build (using the same LAKE_CACHE_DIR)."
              );
            }
            if (probe.nodes > 0) {
              infoview = client;
              context = id;
              break;
            }
          }
        }
        if (client !== infoview) client.close();
        if (context) break;
      }
      if (context) break;

      if (attempt > 0 && attempt % 15 === 0) {
        log(`Waiting (${attempt}s)... lastInfoview:`, JSON.stringify(lastInfoviewSnapshot?.probe ?? null));
      }
    }

    if (!context) {
      log("FAILED to find rendered graph nodes. Last snapshot:", JSON.stringify(lastInfoviewSnapshot, null, 2));
      await captureScreenshotOnce();
      throw new Error(`BlueprintGraph SVG nodes did not render within ${opts.timeoutSec}s`);
    }

    // Allow d3-graphviz initial layout/centering to settle.
    await sleep(2000);

    const initial = await infoview.eval(
      `(() => {
        const nodes = [...document.querySelectorAll('svg g.node')].map(g => {
          const a = g.querySelector('a');
          const href = a ? (a.getAttribute('href') ?? a.getAttributeNS('http://www.w3.org/1999/xlink', 'href')) : null;
          return {
            title: g.querySelector('title')?.textContent ?? '',
            label: g.querySelector('text')?.textContent?.trim() ?? '',
            cursor: g.getAttribute('cursor') ?? g.style?.cursor ?? '',
            href,
          };
        });
        const warnings = [...document.querySelectorAll('p.warning')].map(p => p.textContent);
        const hopButtons = [...document.querySelectorAll('.vbp-live-graph-btn')].map(b => ({
          label: b.textContent?.trim() ?? '',
          pressed: b.getAttribute('aria-pressed'),
        }));
        const summary = document.querySelector('.vbp-live-graph-summary')?.textContent?.trim() ?? '';
        const gTransform = document.querySelector('svg g.graph')?.getAttribute('transform') ?? '';
        return { nodes, warnings, hopButtons, summary, gTransform };
      })()`,
      context
    );
    log("Initial graph state:", JSON.stringify({
      nodeCount: initial.nodes.length,
      summary: initial.summary,
      warnings: initial.warnings,
      hopButtons: initial.hopButtons,
      sampleTitles: initial.nodes.slice(0, 10).map((n) => n.title),
    }));

    assert.ok(initial.nodes.length > 0, "at least one BlueprintGraph SVG node rendered");
    assert.ok(
      initial.nodes.every((n) => !n.href),
      `expected zero href attributes on SVG nodes, found: ${JSON.stringify(initial.nodes.filter((n) => n.href))}`
    );
    if (!opts.allowWarnings) {
      const hasDiskManifest = existsSync(
        join(opts.workspace, "_out", "site", "html-multi", "-verso-data", "blueprint-manifest.json")
      );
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
      for (const targetPill of ["1", "All", "2"]) {
        const clickedPill = await infoview.eval(
          `(() => {
            const btn = [...document.querySelectorAll('.vbp-live-graph-btn')].find(
              b => (b.textContent?.trim() ?? '') === ${JSON.stringify(targetPill)}
            );
            if (!btn) return false;
            btn.click();
            return true;
          })()`,
          context
        );
        assert.ok(clickedPill, `clicked k-hop button '${targetPill}'`);
        await sleep(1000);
        const hopState = await infoview.eval(
          `(() => {
            const nodes = document.querySelectorAll('svg g.node').length;
            const active = [...document.querySelectorAll('.vbp-live-graph-btn')]
              .filter(b => b.getAttribute('aria-pressed') === 'true')
              .map(b => b.textContent?.trim() ?? '');
            return { nodes, active };
          })()`,
          context
        );
        log(`After clicking hop '${targetPill}':`, JSON.stringify(hopState));
        assert.ok(hopState.nodes > 0, `SVG graph still rendered after clicking '${targetPill}'`);
        assert.ok(
          hopState.active.includes(targetPill),
          `expected hop button '${targetPill}' to have aria-pressed=true, active: ${JSON.stringify(hopState.active)}`
        );
      }
    }

    if (opts.clickNode !== null) {
      const targetNode = initial.nodes.find((n) => n.title.includes(opts.clickNode));
      assert.ok(targetNode, `cannot click '${opts.clickNode}': node not found in SVG`);
      assert.equal(targetNode.cursor, "pointer", `clickable node '${opts.clickNode}' should have pointer cursor`);

      const posBefore = await workbench.eval("document.getElementById('status.editor.selection')?.innerText ?? ''");
      const tabBefore = await workbench.eval("document.querySelector('.tab.active .label-name')?.textContent ?? ''");
      log("Before click:", { tabBefore, posBefore });

      const dispatched = await infoview.eval(
        `(() => {
          const g = [...document.querySelectorAll('svg g.node')].find(
            el => (el.querySelector('title')?.textContent ?? '').includes(${JSON.stringify(opts.clickNode)})
          );
          if (!g) return false;
          g.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true }));
          return true;
        })()`,
        context
      );
      assert.ok(dispatched, `dispatched click event on node '${opts.clickNode}'`);

      let posAfter = posBefore;
      let tabAfter = tabBefore;
      for (let i = 0; i < 40; i++) {
        await sleep(250);
        posAfter = await workbench.eval("document.getElementById('status.editor.selection')?.innerText ?? ''");
        tabAfter = await workbench.eval("document.querySelector('.tab.active .label-name')?.textContent ?? ''");
        if (opts.expectJumpTab !== null) {
          if (tabAfter === opts.expectJumpTab) break;
        } else if (posAfter !== posBefore) {
          break;
        }
      }
      log("After click:", { tabAfter, posAfter });

      if (opts.expectJumpTab !== null) {
        assert.equal(tabAfter, opts.expectJumpTab, `expected active tab '${opts.expectJumpTab}', got '${tabAfter}'`);
      }
      if (opts.expectJumpLine !== null) {
        const match = /Ln (\d+),/.exec(posAfter);
        assert.ok(match, `could not parse line number from status bar selection: '${posAfter}'`);
        const actualLine = Number.parseInt(match[1], 10);
        assert.ok(
          actualLine >= opts.expectJumpLine.min && actualLine <= opts.expectJumpLine.max,
          `expected cursor line in [${opts.expectJumpLine.min}, ${opts.expectJumpLine.max}], got Ln ${actualLine} ('${posAfter}')`
        );
      } else if (opts.expectJumpTab === null) {
        assert.notEqual(posAfter, posBefore, "clicking graph node moved editor cursor");
      }

      // Let centering animation settle before capturing screenshot.
      await sleep(1500);
      const gTransformAfter = await infoview.eval(
        "document.querySelector('svg g.graph')?.getAttribute('transform') ?? ''",
        context
      );
      log("Graph transform before -> after click:", initial.gTransform, "->", gTransformAfter);
    }

    await captureScreenshotOnce();

    log("Infoview exceptions:", infoview.errors);
    if (infoview.console.length > 0) {
      log("Infoview console (last 10):", infoview.console.slice(-10));
    }
    assert.deepEqual(infoview.errors, [], "expected zero uncaught runtime exceptions in Infoview");
    console.log("VS CODE WIDGET SMOKE TEST: PASS");
  } catch (err) {
    await captureScreenshotOnce();
    throw err;
  } finally {
    cleanup();
  }
}

main().catch((err) => {
  if (err instanceof UsageError) {
    console.error(`Error: ${err.message}\n\nRun with --help for usage.`);
    process.exit(err.exitCode);
  }
  if (err instanceof PreflightError) {
    console.error(`Preflight error: ${err.message}`);
    process.exit(err.exitCode);
  }
  console.error(err);
  process.exit(1);
});
