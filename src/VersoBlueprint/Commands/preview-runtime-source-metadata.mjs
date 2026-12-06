import { getBlueprintProgram } from "./blueprint-vir-client.mjs";
import { requireBlueprintDataApi } from "./preview-runtime-base.mjs";

const EMPTY_PROBE = { isObject: false, key: "", hasMarker: false, sourceDocIds: [] };
const EMPTY_PROBED = { probe: EMPTY_PROBE, slots: [] };

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function ownEnumerable(obj, key) {
  return Object.prototype.propertyIsEnumerable.call(obj, key) ? obj[key] : undefined;
}

function probeEntry(value) {
  if (!isPlainObject(value)) return EMPTY_PROBED;
  const rawKey = ownEnumerable(value, "key");
  const key = typeof rawKey === "string" ? rawKey : "";
  const rawSources = ownEnumerable(value, "sources");
  const hasMarker =
    typeof ownEnumerable(value, "authoredLabel") === "string" ||
    typeof ownEnumerable(value, "targetKind") === "string" ||
    typeof ownEnumerable(value, "facet") === "string" ||
    Array.isArray(rawSources) ||
    Array.isArray(ownEnumerable(value, "externalMarkup")) ||
    Array.isArray(ownEnumerable(value, "leanCodePreviewKeys"));
  const sourceDocIds = [];
  const slots = [];
  if (Array.isArray(rawSources)) {
    const len = rawSources.length;
    for (let index = 0; index < len; index++) {
      const original = ownEnumerable(rawSources, index);
      const sourceRef = isPlainObject(original) ? original : {};
      const doc = isPlainObject(original) ? ownEnumerable(original, "document") : undefined;
      const spans = isPlainObject(original) ? ownEnumerable(original, "spans") : undefined;
      sourceDocIds.push(typeof doc === "string" ? doc : "");
      slots.push({ sourceRef, spans: Array.isArray(spans) ? spans : [] });
    }
  }
  return {
    probe: { isObject: true, key, hasMarker, sourceDocIds },
    slots,
  };
}

function snapshotSourceInput(source) {
  const isObj = isPlainObject(source);
  const hasOwnManifestEntry = isObj && Object.hasOwn(source, "manifestEntry");
  const nestedRef = hasOwnManifestEntry ? source.manifestEntry : null;
  const outerRef = isObj ? source : null;
  const nestedProbed = hasOwnManifestEntry ? probeEntry(nestedRef) : EMPTY_PROBED;
  const outerProbed = isObj ? probeEntry(outerRef) : EMPTY_PROBED;
  return {
    nestedRef,
    outerRef,
    nestedSlots: nestedProbed.slots,
    outerSlots: outerProbed.slots,
    baseInput: {
      stringKey: typeof source === "string" ? source : "",
      hasOwnManifestEntry,
      nested: nestedProbed.probe,
      outer: outerProbed.probe,
      resolved: EMPTY_PROBE,
    },
  };
}

// Lean owns entry selection and reference normalization. The host owns fetching
// and reattaches original objects; it never exposes serialized entry/span clones.
export async function resolveSourceMetadata(source, options) {
  const opts = options && typeof options === "object" ? options : {};
  // Capture input probes, source slots, and host references once before any async boundary.
  const snapshot = snapshotSourceInput(source);
  const { program, entries } = await getBlueprintProgram();
  const inspect = resolvedProbed => {
    const input = resolvedProbed
      ? { ...snapshot.baseInput, resolved: resolvedProbed.probe }
      : snapshot.baseInput;
    const result = program.call(entries.manifestInspectSource, input);
    if (!result || typeof result !== "object" || Array.isArray(result) ||
        typeof result.ok !== "boolean" || typeof result.key !== "string" ||
        typeof result.reason !== "string" || typeof result.target !== "string" ||
        !Array.isArray(result.documentIds)) {
      throw new Error("Invalid source metadata response");
    }
    return result;
  };
  let result = inspect(null);
  let fetchedEntry = null;
  let resolvedSlots = [];
  if (result.reason === "manifest-entry-missing") {
    fetchedEntry = await requireBlueprintDataApi(opts).loadManifestEntry(result.key, opts);
    if (fetchedEntry) {
      const resolvedProbed = probeEntry(fetchedEntry);
      resolvedSlots = resolvedProbed.slots;
      result = inspect(resolvedProbed);
    }
  }
  const manifestEntry =
    result.target === "nested" ? snapshot.nestedRef :
    result.target === "outer" ? snapshot.outerRef :
    result.target === "resolved" ? fetchedEntry :
    null;
  const capturedSlots =
    result.target === "nested" ? snapshot.nestedSlots :
    result.target === "outer" ? snapshot.outerSlots :
    result.target === "resolved" ? resolvedSlots :
    [];
  if (result.target && !manifestEntry) {
    throw new Error("Source entry missing from host");
  }
  const resolved = { ok: result.ok, key: result.key, reason: result.reason, manifestEntry, sources: [] };
  if (!result.ok) return resolved;
  if (capturedSlots.length !== result.documentIds.length) {
    throw new Error("Source reference count mismatch");
  }
  const dataApi = requireBlueprintDataApi(opts);
  const documents = new Map();
  const ids = [...new Set(result.documentIds.filter(Boolean))];
  await Promise.all(ids.map(async id => documents.set(id, await dataApi.loadSourceDocument(id, opts))));
  return {
    ...resolved,
    sources: result.documentIds.map((documentId, index) => {
      const slot = capturedSlots[index];
      return {
        sourceRef: slot.sourceRef,
        documentId,
        document: documents.get(documentId) || null,
        spans: slot.spans,
      };
    }),
  };
}

export const previewRuntimeSourceMetadata = {
  resolveSourceMetadata
};

export default previewRuntimeSourceMetadata;
