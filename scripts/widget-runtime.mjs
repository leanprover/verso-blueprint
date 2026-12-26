/*
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
*/

// Content IDs come from the server serving this document. Share the in-flight
// request across panels and keep one healthy program warm across file switches.
import { prepareRuntime } from "../.lake/packages/lean_vir/web/src/vir-runtime.js";
import { createBrowserHostBindings } from "../.lake/packages/lean_vir/web/src/vir-host-bindings.js";
import { createBrowserReactHostBindings } from "../.lake/packages/lean_vir/web/src/vir-react-host-bindings.js";

const programs = new Map();
const warm = new Map();

function decodeBytes(encoded) {
  const binary = globalThis.atob(encoded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < bytes.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

async function loadProgram(session, manifest, signal, preview) {
  const bundle = await session.call("Informal.Widget.BlueprintWidget.virBundle", { preview }, { abortSignal: signal });
  signal.throwIfAborted();
  if (bundle.runtimeContentId !== manifest.runtimeContentId ||
      bundle.programContentId !== manifest.programContentId) {
    throw new Error("Blueprint widget resources changed during loading");
  }
  const prepared = await prepareRuntime({
    wasmBytes: decodeBytes(bundle.wasmBase64),
    runtimeManifest: { contentId: bundle.runtimeContentId, descriptor: bundle.runtimeDescriptor },
    expectedRuntimeContentId: manifest.runtimeContentId,
    signal,
    // Widget bindings are complete at installation, including React.
    requireHostBindings: true,
    defaultHostBindings: () => createBrowserHostBindings({
      reactHostBindings: createBrowserReactHostBindings,
    }),
  });
  const program = await prepared.createProgram({
    irPackageSet: bundle.irPackagesBase64.map(decodeBytes),
    signal,
  });
  try {
    signal.throwIfAborted();
    function renderer(kind) {
      let component;
      return {
        createPanel: math => component ??= program.call(`VersoBlueprint.Vir.Widget.create${kind}Panel`, math),
        decode: panel => program.callWith({ argumentRepresentation: "json-safe-v1" },
          `VersoBlueprint.Vir.Widget.decode${kind}`, panel),
      };
    }
    const shell = preview ? { statement: renderer("Statement"), document: renderer("Document") }
      : program.call("VersoBlueprint.Vir.Widget.createShell", null);
    return { program, shell };
  } catch (error) {
    program.dispose();
    throw error;
  }
}

function evictIfIdle(entry) {
  if (!entry || entry.users !== 0 || entry.disposed) return;
  if (entry === warm.get(entry.preview) && entry.program?.status === "active") return;
  entry.disposed = true;
  if (programs.get(entry.key) === entry) programs.delete(entry.key);
  if (warm.get(entry.preview) === entry) warm.delete(entry.preview);
  if (entry.program) entry.program.dispose();
  else entry.controller.abort();
}

// The signal owns this consumer from acquisition until unmount, including after
// the promise resolves. Aborting it releases exactly one reservation.
export async function acquireWidget(session, signal, preview = false) {
  const manifest = await session.call("Informal.Widget.BlueprintWidget.virManifest", { preview }, { abortSignal: signal });
  signal.throwIfAborted();
  const { runtimeContentId, programContentId } = manifest;
  if (!runtimeContentId || !programContentId) throw new Error("Missing Blueprint widget resource IDs");
  const key = runtimeContentId + ":" + programContentId;
  let entry = programs.get(key);
  if (!entry || (entry.program && entry.program.status !== "active")) {
    evictIfIdle(entry);
    const controller = new AbortController();
    entry = { key, preview, controller, users: 0, disposed: false };
    programs.set(key, entry);
    entry.ready = loadProgram(session, manifest, controller.signal, preview).then(({ program, shell }) => {
      if (entry.disposed) {
        program.dispose();
        controller.signal.throwIfAborted();
      }
      entry.program = program;
      return shell;
    });
  }

  // Reserve before awaiting. Cancelling one consumer must not cancel siblings.
  entry.users++;
  let released = false;
  function release() {
    if (released) return;
    released = true;
    signal.removeEventListener("abort", release);
    entry.users--;
    evictIfIdle(entry);
  }
  signal.addEventListener("abort", release, { once: true });
  let cancel;
  try {
    const cancelled = new Promise((_, reject) => {
      cancel = () => reject(signal.reason);
      signal.addEventListener("abort", cancel, { once: true });
    });
    const shell = await Promise.race([entry.ready, cancelled]);
    signal.throwIfAborted();
    const previous = warm.get(preview);
    warm.set(preview, entry);
    evictIfIdle(previous);
    return shell;
  } catch (error) {
    release();
    throw error;
  } finally {
    signal.removeEventListener("abort", cancel);
  }
}
