import { getBlueprintProgram } from "./blueprint-vir-client.mjs";
import { requireBlueprintDataApi } from "./preview-runtime-base.mjs";

const EMPTY_PROBE = { isObject: false, key: "", hasMarker: false, sourceDocIds: [] };

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function ownEnumerable(obj, key) {
  return Object.prototype.propertyIsEnumerable.call(obj, key) ? obj[key] : undefined;
}

function probeEntry(value) {
  if (!isPlainObject(value)) return EMPTY_PROBE;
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
  const sourceDocIds = Array.isArray(rawSources)
    ? Array.from({ length: rawSources.length }, (_, index) => {
        const ref = ownEnumerable(rawSources, index);
        if (!isPlainObject(ref)) return "";
        const doc = ownEnumerable(ref, "document");
        return typeof doc === "string" ? doc : "";
      })
    : [];
  return { isObject: true, key, hasMarker, sourceDocIds };
}

function snapshotSourceInput(source) {
  const isObj = isPlainObject(source);
  const hasOwnManifestEntry = isObj && Object.hasOwn(source, "manifestEntry");
  const nestedRef = hasOwnManifestEntry ? source.manifestEntry : null;
  const outerRef = isObj ? source : null;
  return {
    nestedRef,
    outerRef,
    baseInput: {
      stringKey: typeof source === "string" ? source : "",
      hasOwnManifestEntry,
      nested: hasOwnManifestEntry ? probeEntry(nestedRef) : EMPTY_PROBE,
      outer: isObj ? probeEntry(outerRef) : EMPTY_PROBE,
      resolved: EMPTY_PROBE,
    },
  };
}

// Lean owns entry selection and reference normalization. The host owns fetching
// and reattaches original objects; it never exposes serialized entry/span clones.
export async function resolveSourceMetadata(source, options) {
  const opts = options && typeof options === "object" ? options : {};
  // Capture input probe and host object references once before any async boundary.
  const snapshot = snapshotSourceInput(source);
  const { program, entries } = await getBlueprintProgram();
  const inspect = resolvedEntry => {
    const input = resolvedEntry
      ? { ...snapshot.baseInput, resolved: probeEntry(resolvedEntry) }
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
  if (result.reason === "manifest-entry-missing") {
    fetchedEntry = await requireBlueprintDataApi(opts).loadManifestEntry(result.key, opts);
    if (fetchedEntry) result = inspect(fetchedEntry);
  }
  const manifestEntry =
    result.target === "nested" ? snapshot.nestedRef :
    result.target === "outer" ? snapshot.outerRef :
    result.target === "resolved" ? fetchedEntry :
    null;
  if (result.target && !manifestEntry) {
    throw new Error("Source entry missing from host");
  }
  const resolved = { ok: result.ok, key: result.key, reason: result.reason, manifestEntry, sources: [] };
  if (!result.ok) return resolved;
  const refs = ownEnumerable(manifestEntry, "sources");
  if (!Array.isArray(refs) || refs.length !== result.documentIds.length) {
    throw new Error("Source reference count mismatch");
  }
  const dataApi = requireBlueprintDataApi(opts);
  const documents = new Map();
  const ids = [...new Set(result.documentIds.filter(Boolean))];
  await Promise.all(ids.map(async id => documents.set(id, await dataApi.loadSourceDocument(id, opts))));
  return {
    ...resolved,
    sources: result.documentIds.map((documentId, index) => {
      const original = ownEnumerable(refs, index);
      const sourceRef = isPlainObject(original) ? original : {};
      const spans = ownEnumerable(sourceRef, "spans");
      return {
        sourceRef,
        documentId,
        document: documents.get(documentId) || null,
        spans: Array.isArray(spans) ? spans : [],
      };
    }),
  };
}

export const previewRuntimeSourceMetadata = {
  resolveSourceMetadata
};

export default previewRuntimeSourceMetadata;
