import { getBlueprintProgram } from "./blueprint-vir-client.mjs";
import { requireBlueprintDataApi } from "./preview-runtime-base.mjs";

const EMPTY_PROBE = { isObject: false, key: "", hasMarker: false, sourceDocIds: [] };

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function probeEntry(value) {
  if (!isPlainObject(value)) return EMPTY_PROBE;
  const key = typeof value.key === "string" ? value.key : "";
  const hasMarker =
    typeof value.authoredLabel === "string" ||
    typeof value.targetKind === "string" ||
    typeof value.facet === "string" ||
    Array.isArray(value.sources) ||
    Array.isArray(value.externalMarkup) ||
    Array.isArray(value.leanCodePreviewKeys);
  const sourceDocIds = Array.isArray(value.sources)
    ? value.sources.map(ref =>
        isPlainObject(ref) && typeof ref.document === "string" ? ref.document : "")
    : [];
  return { isObject: true, key, hasMarker, sourceDocIds };
}

function buildInspectInput(source, resolvedEntry) {
  const isObj = isPlainObject(source);
  const hasOwnManifestEntry = isObj && Object.hasOwn(source, "manifestEntry");
  return {
    stringKey: typeof source === "string" ? source : "",
    hasOwnManifestEntry,
    nested: hasOwnManifestEntry ? probeEntry(source.manifestEntry) : EMPTY_PROBE,
    outer: isObj ? probeEntry(source) : EMPTY_PROBE,
    resolved: probeEntry(resolvedEntry),
  };
}

// Lean owns entry selection and reference normalization. The host owns fetching
// and reattaches original objects; it never exposes serialized entry/span clones.
export async function resolveSourceMetadata(source, options) {
  const opts = options && typeof options === "object" ? options : {};
  const { program, entries } = await getBlueprintProgram();
  const inspect = entry => {
    const result = program.call(entries.manifestInspectSource, buildInspectInput(source, entry));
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
    result.target === "nested" ? source.manifestEntry :
    result.target === "outer" ? source :
    result.target === "resolved" ? fetchedEntry :
    null;
  if (result.target && !manifestEntry) {
    throw new Error("Source entry missing from host");
  }
  const resolved = { ok: result.ok, key: result.key, reason: result.reason, manifestEntry, sources: [] };
  if (!result.ok) return resolved;
  const refs = manifestEntry.sources;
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
      const original = refs[index];
      const sourceRef = isPlainObject(original) ? original : {};
      return {
        sourceRef,
        documentId,
        document: documents.get(documentId) || null,
        spans: Array.isArray(sourceRef.spans) ? sourceRef.spans : [],
      };
    }),
  };
}

export const previewRuntimeSourceMetadata = {
  resolveSourceMetadata
};

export default previewRuntimeSourceMetadata;
