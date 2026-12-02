import { getBlueprintProgram } from "./blueprint-vir-client.mjs";

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function projectSourceLocation(raw) {
  if (!isPlainObject(raw)) return raw;
  return Object.hasOwn(raw, "ok") ? { ok: raw.ok } : {};
}

function projectPreviewEntry(raw) {
  if (!isPlainObject(raw)) return raw;
  const out = {};
  if (Object.hasOwn(raw, "key")) out.key = raw.key;
  if (Object.hasOwn(raw, "targetKind")) out.targetKind = raw.targetKind;
  if (Object.hasOwn(raw, "label")) out.label = raw.label;
  if (Object.hasOwn(raw, "authoredLabel") && raw.authoredLabel !== raw.label) {
    out.authoredLabel = raw.authoredLabel;
  }
  if (Object.hasOwn(raw, "facet")) out.facet = raw.facet;
  if (raw.defaultPreview === true) out.defaultPreview = true;
  if (Object.hasOwn(raw, "href") && raw.href !== null && raw.href !== "") {
    out.href = raw.href;
  }
  if (Object.hasOwn(raw, "parent") && raw.parent !== null) out.parent = raw.parent;
  if (Object.hasOwn(raw, "parentTitle") && raw.parentTitle !== null) {
    out.parentTitle = raw.parentTitle;
  }
  if (Object.hasOwn(raw, "sourceLocation")) {
    out.sourceLocation = projectSourceLocation(raw.sourceLocation);
  }
  return out;
}

function projectNodeRow(raw) {
  if (!isPlainObject(raw)) return raw;
  const out = {};
  if (Object.hasOwn(raw, "label")) out.label = raw.label;
  if (Object.hasOwn(raw, "bodyless") && raw.bodyless !== null) {
    if (isPlainObject(raw.bodyless)) {
      const bodyless = {};
      if (Object.hasOwn(raw.bodyless, "parent") && raw.bodyless.parent !== null) {
        bodyless.parent = raw.bodyless.parent;
      }
      if (Object.hasOwn(raw.bodyless, "parentTitle") && raw.bodyless.parentTitle !== null) {
        bodyless.parentTitle = raw.bodyless.parentTitle;
      }
      out.bodyless = bodyless;
    } else {
      out.bodyless = raw.bodyless;
    }
  }
  return out;
}

function projectGroup(raw) {
  if (!isPlainObject(raw)) return raw;
  const out = {};
  if (Object.hasOwn(raw, "label")) out.label = raw.label;
  if (Object.hasOwn(raw, "title")) out.title = raw.title;
  if (Object.hasOwn(raw, "entries")) {
    out.entries = Array.isArray(raw.entries)
      ? raw.entries.map(member =>
          isPlainObject(member)
            ? (Object.hasOwn(member, "label") ? { label: member.label } : {})
            : member)
      : raw.entries;
  }
  return out;
}

// Send only the fields needed for label/declaration preparation; omit graphs,
// assessments, rendered code, external markup bodies, relations, and sources.
export function projectManifestForLookup(manifest) {
  if (!isPlainObject(manifest)) return manifest;
  const out = {};
  if (Object.hasOwn(manifest, "previews")) {
    out.previews = Array.isArray(manifest.previews)
      ? manifest.previews.map(projectPreviewEntry)
      : manifest.previews;
  }
  if (Object.hasOwn(manifest, "groups")) {
    out.groups = Array.isArray(manifest.groups)
      ? manifest.groups.map(projectGroup)
      : manifest.groups;
  }
  if (Object.hasOwn(manifest, "nodes")) {
    out.nodes = Array.isArray(manifest.nodes)
      ? manifest.nodes.map(projectNodeRow)
      : manifest.nodes;
  }
  if (Object.hasOwn(manifest, "sourceDocuments") &&
      manifest.sourceDocuments !== null &&
      !Array.isArray(manifest.sourceDocuments)) {
    out.sourceDocuments = manifest.sourceDocuments;
  }
  return out;
}

// Only transfer and identity projection live here; the selection policy is Lean.
export async function prepareManifestResolver(manifest, previews) {
  const input = JSON.stringify({ abiVersion: 1, manifest: projectManifestForLookup(manifest) });
  const { program, entries } = await getBlueprintProgram();
  const prepared = program.call(entries.manifestPrepare, input);
  return {
    resolve(requests) {
      if (requests.some(request => request.kind !== "label" && request.kind !== "declaration")) {
        throw new Error("The browser resolver supports label and declaration requests");
      }
      const output = JSON.parse(program.call(entries.manifestLookup, prepared,
        JSON.stringify({ abiVersion: 1, requests, includeEntry: false })));
      if (!output.ok) throw new Error(output.error || "Manifest resolution failed");
      if (output.abiVersion !== 1 || !Array.isArray(output.results) ||
          output.results.length !== requests.length) {
        throw new Error("Invalid manifest resolver response");
      }
      return output.results.map((result, index) => {
        if (result.requestId !== requests[index].id || result.kind !== requests[index].kind) {
          throw new Error("Mismatched manifest resolver response");
        }
        const entry = result.ok && typeof result.key === "string"
          ? previews.get(result.key.trim()) : null;
        if (result.ok && !entry) throw new Error("Resolved manifest entry missing from host");
        return {
          ok: result.ok,
          reason: result.reason,
          key: result.key,
          ...(result.kind === "label" ? { label: result.label, facet: result.facet } :
            { declaration: result.declaration }),
          manifestEntry: entry,
          href: result.href,
          sourceLocation: entry ? entry.sourceLocation : result.sourceLocation,
        };
      });
    },
  };
}
