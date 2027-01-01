// One lazy Blueprint program per page, shared by the application bridges.
// End the document before retiring its React host and the VIR program.
const lifetime = new AbortController();
export const programSignal = lifetime.signal;
let readyPromise;
let program;

/** @type {Record<string, unknown>} */
const dynamicHostBindings = {};
/** @type {Promise<{ createMathComponent: unknown }> | undefined} */
let reactHostPromise;
/** @type {{ hostBindings: Record<string, unknown>, dispose: () => void } | null} */
let mountedReactHost = null;

/**
 * Lazily import `blueprint-react-host.mjs` and attach its `react.*` host bindings
 * to the shared VIR program's live `hostBindings` table. Safe to call concurrently;
 * the page controller unmounts its roots before the host is disposed.
 */
export async function ensureBlueprintReactHost() {
  programSignal.throwIfAborted();
  if (!reactHostPromise) {
    const pending = (async () => {
      const reactHostModule = await import(new URL("./blueprint-react-host.mjs", import.meta.url).href);
      programSignal.throwIfAborted();
      const reactHost = reactHostModule.createReactHostBindings();
      if (programSignal.aborted) {
        reactHost.dispose();
        throw programSignal.reason;
      }
      Object.assign(dynamicHostBindings, reactHost.hostBindings);
      mountedReactHost = reactHost;
      return { createMathComponent: reactHostModule.createMathComponent };
    })().catch(error => {
      if (reactHostPromise === pending) reactHostPromise = undefined;
      throw error;
    });
    reactHostPromise = pending;
  }
  const host = await reactHostPromise;
  programSignal.throwIfAborted();
  return host;
}

export async function getBlueprintProgram() {
  programSignal.throwIfAborted();
  if (!readyPromise) {
    const pending = (async () => {
      const configUrl = new URL("./blueprint-vir.mjs", import.meta.url);
      const { default: config } = await import(configUrl.href);
      const { createProgram } = await import(new URL(config.runtimeModule, import.meta.url).href);
      programSignal.throwIfAborted();
      const opened = await createProgram({
        runtimeManifestUrl: new URL(config.runtimeManifest, import.meta.url),
        programPackUrl: new URL(config.programPack, import.meta.url),
        // Keep VIR's call-time check here. The React provider arrives only
        // after the first typed preview is selected.
        hostBindings: dynamicHostBindings,
      });
      if (programSignal.aborted) {
        opened.dispose();
        throw programSignal.reason;
      }
      program = opened;
      return { program, entries: config.entries };
    })().catch(error => {
      if (readyPromise === pending) readyPromise = undefined;
      throw error;
    });
    readyPromise = pending;
  }
  const ready = await readyPromise;
  programSignal.throwIfAborted();
  return ready;
}

export function disposeBlueprintProgram() {
  if (programSignal.aborted) return;
  lifetime.abort(new Error("Blueprint VIR program is disposed"));
  if (mountedReactHost) {
    const reactHost = mountedReactHost;
    mountedReactHost = null;
    try { reactHost.dispose(); } catch (_err) {}
    for (const key of Object.keys(reactHost.hostBindings)) {
      delete dynamicHostBindings[key];
    }
  }
  program?.dispose();
  program = undefined;
  readyPromise = undefined;
  reactHostPromise = undefined;
}

if (typeof window !== "undefined") {
  window.addEventListener("pagehide", event => {
    if (!event.persisted) disposeBlueprintProgram();
  }, { signal: programSignal });
}
