// Zero-copy Js.Object lookup bridge: manifest objects stay in JavaScript and
// Lean owns normalization, precedence, and fallback selection policy.

function unavailableSourceLocation(message) {
  return {
    ok: false,
    location: null,
    error: typeof message === "string" && message ? message : "source location unavailable"
  };
}

function reattachLookupResult(kind, result, previews) {
  if (!result || typeof result !== "object" || Array.isArray(result) ||
      typeof result.ok !== "boolean" || typeof result.key !== "string" ||
      typeof result.reason !== "string" || typeof result.href !== "string") {
    throw new Error("Invalid manifest resolver response");
  }
  const entry = result.ok ? previews.get(result.key.trim()) || null : null;
  if (result.ok && !entry) {
    throw new Error("Resolved manifest entry missing from host");
  }
  return {
    ok: result.ok,
    reason: result.reason,
    key: result.key,
    ...(kind === "label"
      ? { label: result.label, facet: result.facet }
      : { declaration: result.declaration }),
    manifestEntry: entry,
    href: result.href,
    sourceLocation: entry
      ? entry.sourceLocation
      : unavailableSourceLocation(result.sourceLocationError),
  };
}

export function resolveLabelWithVir(ready, file, rawLabel, rawFacet, explicitFacet) {
  const index = file.virIndex;
  const result = ready.program.call(
    ready.entries.manifestResolveLabel,
    index.defaultByLabel,
    file.previews.get.bind(file.previews),
    index.entriesByLabel,
    typeof rawLabel === "string" ? rawLabel : "",
    typeof rawFacet === "string" ? rawFacet : "",
    Boolean(explicitFacet)
  );
  return reattachLookupResult("label", result, file.previews);
}

export function resolveDeclarationWithVir(ready, file, rawDeclaration) {
  const index = file.virIndex;
  const result = ready.program.call(
    ready.entries.manifestResolveDeclaration,
    file.previews.get.bind(file.previews),
    index.declsByLabel,
    typeof rawDeclaration === "string" ? rawDeclaration : ""
  );
  return reattachLookupResult("declaration", result, file.previews);
}
