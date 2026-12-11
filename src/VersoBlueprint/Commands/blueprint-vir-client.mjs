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

export async function getBlueprintProgram() {
  if (disposed) throw new Error("Blueprint VIR program is disposed");
  if (!readyPromise) {
    const pending = (async () => {
      const configUrl = new URL("./blueprint-vir.mjs", import.meta.url);
      const { default: config } = await import(configUrl.href);
      const [{ createProgram }, reactHostModule] = await Promise.all([
        import(new URL(config.runtimeModule, import.meta.url).href),
        import(new URL("./blueprint-react-host.mjs", import.meta.url).href),
      ]);
      const reactHost = reactHostModule.createReactHostBindings();
      let opened;
      try {
        opened = await createProgram({
          runtimeManifestUrl: new URL(config.runtimeManifest, import.meta.url),
          programPackUrl: new URL(config.programPack, import.meta.url),
          hostBindings: reactHost.hostBindings,
        });
      } catch (err) {
        reactHost.dispose();
        throw err;
      }
      if (disposed) {
        try {
          reactHost.dispose();
        } finally {
          opened.dispose();
        }
        throw new Error("Blueprint VIR program is disposed");
      }
      registerBeforeProgramDispose(() => reactHost.dispose());
      program = opened;
      return {
        program,
        entries: config.entries,
        createMathComponent: reactHostModule.createMathComponent,
      };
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

// Opt-in idle pre-warming for pages that expect VIR interactions; never called
// automatically on native-only pages so zero Wasm/IR assets load unless requested.
export function prewarmBlueprintProgram() {
  if (disposed || readyPromise || prewarmCancel) return;
  const start = () => {
    prewarmCancel = null;
    if (!disposed && !readyPromise) {
      getBlueprintProgram().catch(() => {});
    }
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
