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
let warm = null;

function decodeBytes(encoded) {
  const binary = globalThis.atob(encoded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < bytes.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

async function loadProgram(session, manifest, signal) {
  const bundle = await session.call("Informal.Widget.BlueprintWidget.virBundle", {}, { abortSignal: signal });
  signal.throwIfAborted();
  if (bundle.runtimeContentId !== manifest.runtimeContentId ||
      bundle.programContentId !== manifest.programContentId) {
    throw new Error("Blueprint widget resources changed during loading");
  }
  const prepared = await prepareRuntime({
    wasmBytes: decodeBytes(bundle.wasmBase64),
    runtimeManifest: JSON.parse(bundle.runtimeManifestJson),
    expectedRuntimeContentId: manifest.runtimeContentId,
    signal,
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
    const shell = program.call("VersoBlueprint.Vir.Widget.createShell", null);
    return { program, shell };
  } catch (error) {
    program.dispose();
    throw error;
  }
}

function evictIfIdle(entry) {
  if (!entry || entry.users !== 0 || entry.disposed) return;
  if (entry === warm && entry.program?.status === "active") return;
  entry.disposed = true;
  if (programs.get(entry.key) === entry) programs.delete(entry.key);
  if (warm === entry) warm = null;
  if (entry.program) entry.program.dispose();
  else entry.controller.abort();
}

export async function acquireWidget(session, signal) {
  const manifest = await session.call("Informal.Widget.BlueprintWidget.virManifest", {}, { abortSignal: signal });
  signal.throwIfAborted();
  const { runtimeContentId, programContentId } = manifest;
  if (!runtimeContentId || !programContentId) throw new Error("Missing Blueprint widget resource IDs");
  const key = runtimeContentId + ":" + programContentId;
  let entry = programs.get(key);
  if (!entry || (entry.program && entry.program.status !== "active")) {
    const controller = new AbortController();
    entry = { key, controller, users: 0, disposed: false };
    programs.set(key, entry);
    entry.ready = loadProgram(session, manifest, controller.signal).then(({ program, shell }) => {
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
  try {
    const shell = await entry.ready;
    signal.throwIfAborted();
    const previous = warm;
    warm = entry;
    evictIfIdle(previous);
    return { shell, release };
  } catch (error) {
    release();
    throw error;
  }
}
