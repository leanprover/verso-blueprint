// One lazy Blueprint program per page, shared by the application bridges.
// Invocation and resource semantics remain VIR's; encoding stays with callers.
// Sole `pagehide` teardown owner: registered hooks drain in LIFO order before `program.dispose()`.
let readyPromise;
let program;
let disposed = false;
let prewarmCancel = null;
const beforeDisposeHooks = new Set();

/** @param {() => void} fn */
export function registerBeforeProgramDispose(fn) {
  if (typeof fn !== "function" || disposed) return () => {};
  beforeDisposeHooks.add(fn);
  return () => { beforeDisposeHooks.delete(fn); };
}

let preparedPromise;

// Download, verify and compile the runtime and program once; creating the program
// from the result is then quick.
function prepareBlueprintAssets() {
  if (!preparedPromise) {
    const pending = (async () => {
      const configUrl = new URL("./blueprint-vir.mjs", import.meta.url);
      const { default: config } = await import(configUrl.href);
      const runtime = await import(new URL(config.runtimeModule, import.meta.url).href);
      const prepared = await runtime.prepareProgramAssets({
        runtimeManifestUrl: new URL(config.runtimeManifest, import.meta.url),
        programPackUrl: new URL(config.programPack, import.meta.url),
      });
      return { runtime, prepared, entries: config.entries };
    })().catch(error => {
      if (preparedPromise === pending) preparedPromise = undefined;
      throw error;
    });
    preparedPromise = pending;
  }
  return preparedPromise;
}

export async function getBlueprintProgram() {
  if (disposed) throw new Error("Blueprint VIR program is disposed");
  if (!readyPromise) {
    const pending = (async () => {
      const { runtime, prepared, entries } = await prepareBlueprintAssets();
      const opened = await runtime.createProgram({ prepared });
      if (disposed) {
        opened.dispose();
        throw new Error("Blueprint VIR program is disposed");
      }
      program = opened;
      return {program, entries};
    })().catch(error => {
      if (readyPromise === pending) readyPromise = undefined;
      throw error;
    });
    readyPromise = pending;
  }
  const ready = await readyPromise;
  if (disposed) throw new Error("Blueprint VIR program is disposed");
  return ready;
}

// Idle preparation for pages that expect VIR interactions: it downloads and compiles
// the program but does not start it. Native-only pages never call it, so they load
// no Wasm or IR.
export function prewarmBlueprintProgram() {
  if (disposed || preparedPromise || prewarmCancel) return;
  const start = () => {
    prewarmCancel = null;
    if (!disposed) prepareBlueprintAssets().catch(() => {});
  };
  if (typeof requestIdleCallback === "function") {
    const id = requestIdleCallback(start, { timeout: 2000 });
    prewarmCancel = () => cancelIdleCallback(id);
  } else if (typeof setTimeout === "function") {
    const id = setTimeout(start, 1500);
    prewarmCancel = () => clearTimeout(id);
  }
}

const handlePageHide = event => {
  if (!event.persisted) disposeBlueprintProgram();
};

export function disposeBlueprintProgram() {
  if (disposed) return;
  disposed = true;
  if (typeof window !== "undefined") {
    window.removeEventListener("pagehide", handlePageHide);
  }
  if (prewarmCancel) {
    prewarmCancel();
    prewarmCancel = null;
  }
  const hooks = [...beforeDisposeHooks].reverse();
  beforeDisposeHooks.clear();
  for (const fn of hooks) {
    try { fn(); } catch (_err) {}
  }
  program?.dispose();
  program = undefined;
  readyPromise = undefined;
}

if (typeof window !== "undefined") {
  window.addEventListener("pagehide", handlePageHide);
}
