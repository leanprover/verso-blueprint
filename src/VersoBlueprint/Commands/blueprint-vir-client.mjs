// One lazy Blueprint program per page, shared by the application bridges.
// Invocation and resource semantics remain VIR's; encoding stays with callers.
let readyPromise;
let program;
let disposed = false;
let prewarmCancel = null;

export async function getBlueprintProgram() {
  if (disposed) throw new Error("Blueprint VIR program is disposed");
  if (!readyPromise) {
    const pending = (async () => {
      const configUrl = new URL("./blueprint-vir.mjs", import.meta.url);
      const { default: config } = await import(configUrl.href);
      const { createProgram } = await import(new URL(config.runtimeModule, import.meta.url).href);
      const opened = await createProgram({
        runtimeManifestUrl: new URL(config.runtimeManifest, import.meta.url),
        programManifestUrl: new URL(config.programManifest, import.meta.url),
      });
      if (disposed) {
        opened.dispose();
        throw new Error("Blueprint VIR program is disposed");
      }
      program = opened;
      return {program, entries: config.entries};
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
  disposed = true;
  if (typeof window !== "undefined") {
    window.removeEventListener("pagehide", handlePageHide);
  }
  if (prewarmCancel) {
    prewarmCancel();
    prewarmCancel = null;
  }
  program?.dispose();
  program = undefined;
  readyPromise = undefined;
}

if (typeof window !== "undefined") {
  window.addEventListener("pagehide", handlePageHide);
}
