import { dataUrl as coreDataUrl, htmlCacheUrl as coreHtmlCacheUrl, manifestUrl as coreManifestUrl, previewKey } from "../blueprint-preview-core.mjs";
import { escapeHtml, previewDebug } from "./preview-runtime-base.mjs";
import { resolveSourceMetadata } from "./preview-runtime-source-metadata.mjs";
import { getBlueprintProgram } from "./blueprint-vir-client.mjs";
import { resolveLabelWithVir, resolveDeclarationWithVir } from "./manifest-resolver.mjs";

  function createBlueprintStore(fields) {
    return Object.assign({
      status: null,
      map: null,
      decodedFile: null,
      promise: null
    }, fields || {});
  }

  function declarationPreviewKey(declName) {
    const trimmedDecl = typeof declName === "string" ? declName.trim() : "";
    if (!trimmedDecl) return "";
    if (trimmedDecl.startsWith("Informal.LeanCodePreview.")) return trimmedDecl;
    return "Informal.LeanCodePreview." + trimmedDecl;
  }

  const previewLookupReasons = Object.freeze({
    missingLabel: "missing-label",
    labelEntryMissing: "label-entry-missing",
    missingDeclaration: "missing-declaration",
    declarationEntryMissing: "declaration-entry-missing"
  });

  const sourceLocationMessages = Object.freeze({
    unavailable: "source location unavailable",
    labelMissing: "label missing",
    labelEntryMissing: "label entry missing",
    declarationMissing: "declaration missing",
    declarationEntryMissing: "declaration entry missing"
  });

  function sourceLocationUnavailable(message) {
    return {
      ok: false,
      location: null,
      error: typeof message === "string" && message ? message : sourceLocationMessages.unavailable
    };
  }

  function validateManifestEntrySourceLocation(entry, index) {
    const sourceLocation = entry.sourceLocation;
    if (!sourceLocation || typeof sourceLocation !== "object" || Array.isArray(sourceLocation)) {
      throw new Error("Blueprint manifest entry " + index + " is missing sourceLocation");
    }
    if (typeof sourceLocation.ok !== "boolean") {
      throw new Error("Blueprint manifest entry " + index + " sourceLocation.ok must be boolean");
    }
  }

  function missingPreviewLookupResult(fields, message) {
    return Object.assign({
      ok: false,
      manifestEntry: null,
      href: "",
      sourceLocation: sourceLocationUnavailable(message)
    }, fields || {});
  }

  function labelLookupOptions(options) {
    let rawFacet = null;
    if (typeof options === "string") {
      rawFacet = options;
    } else if (options && typeof options === "object" && !Array.isArray(options)) {
      rawFacet = options.facet;
    }
    const explicitFacet = typeof rawFacet === "string" && rawFacet.trim().length > 0;
    return {
      facet: explicitFacet ? rawFacet.trim() : "statement",
      explicitFacet: explicitFacet
    };
  }

  export function createBlueprintDataApi(options = {}) {
    // A site owns one provider. No pending or warm lookup can switch providers.
    const { dataBaseUrl, fetchJson, fetchOptions } = options ?? {};
    const dataUrl = filename => coreDataUrl(filename, dataBaseUrl);
    async function fetchData(url) {
      if (fetchJson) return fetchJson(url);
      const response = await fetch(url, fetchOptions);
      if (!response.ok) throw new Error("HTTP " + response.status + " while loading " + url);
      return response.json();
    }

    // Manifest/cache status, loading, and diagnostics.

    const manifestStore = createBlueprintStore({
      url: coreManifestUrl(dataBaseUrl),
      decode: decodeBlueprintManifest,
      decodeFile: decodeBlueprintManifestFile,
      debugLabel: "manifest.loadFailed",
      consoleLabel: "Blueprint manifest",
      unavailableTitle: "Preview manifest unavailable.",
      requiredFilename: "blueprint-manifest.json",
      missingTitle: "Preview entry missing from manifest.",
      missingReadyText: "The site emitted a Blueprint manifest, but this preview key was not present."
    });

    const htmlStore = createBlueprintStore({
      url: coreHtmlCacheUrl(dataBaseUrl),
      decode: decodeBlueprintHtmlCache,
      decodeFile: function (data) {
        return {
          texPrelude:
            data && typeof data === "object" && typeof data.texPrelude === "string"
              ? data.texPrelude
              : ""
        };
      },
      debugLabel: "htmlCache.loadFailed",
      consoleLabel: "Blueprint HTML cache",
      unavailableTitle: "Preview HTML cache unavailable.",
      requiredFilename: "blueprint-html-cache.json",
      missingTitle: "Preview entry missing from HTML cache.",
      missingReadyText: "The site emitted a rendered-fragment cache, but this preview key was not present."
    });

    function readStatus(store) {
      return store.status ?? {state: "idle", attempts: 0, url: store.url, lastError: "", entryCount: 0};
    }

    function readHtmlCacheTexPrelude() {
      const decoded = htmlStore.decodedFile;
      if (!decoded || typeof decoded !== "object") return null;
      return typeof decoded.texPrelude === "string" ? decoded.texPrelude : "";
    }

    function readManifestTexPrelude() {
      const decoded = manifestStore.decodedFile;
      if (!decoded || typeof decoded !== "object") return null;
      return typeof decoded.texPrelude === "string" ? decoded.texPrelude : "";
    }

    function diagnosticHtml(store, previewKey) {
      const status = readStatus(store);
      const trimmedKey = typeof previewKey === "string" ? previewKey.trim() : "";
      const keyHtml = trimmedKey ? "<code>" + escapeHtml(trimmedKey) + "</code>" : "this preview";
      if (status.state === "error") {
        const errorHtml = status.lastError
          ? "<p>Last load error: <code>" + escapeHtml(status.lastError) + "</code></p>"
          : "";
        return (
          "<div class=\"bp_html_cache_preview_notice\">" +
          "<p><strong>" + store.unavailableTitle + "</strong></p>" +
          "<p>Blueprint previews require <code>-verso-data/" + store.requiredFilename + "</code>. " +
          "Rebuild the site or retry after the current build finishes.</p>" +
          "<p>Requested preview: " + keyHtml + "</p>" +
          errorHtml +
          "</div>"
        );
      }
      if (status.state === "ready" && trimmedKey) {
        return (
          "<div class=\"bp_html_cache_preview_notice\">" +
          "<p><strong>" + store.missingTitle + "</strong></p>" +
          "<p>Requested preview: " + keyHtml + "</p>" +
          "<p>" + store.missingReadyText + "</p>" +
          "</div>"
        );
      }
      return "";
    }

    function manifestDiagnosticHtml(previewKey) {
      return diagnosticHtml(manifestStore, previewKey);
    }

    function htmlCacheDiagnosticHtml(previewKey) {
      return diagnosticHtml(htmlStore, previewKey);
    }

    // Share an in-flight request. Publish only a fully decoded file and
    // allow the next caller to retry a failed fetch or decode.
    function loadStore(store) {
      if (store.map) return Promise.resolve(store.map);
      if (store.promise) return store.promise;
      const {url} = store;
      const attempts = readStatus(store).attempts + 1;
      store.status = {state: "loading", attempts, url, lastError: "", entryCount: 0};
      store.promise = fetchData(url).then(data => {
        const map = store.decode(data);
        store.decodedFile = store.decodeFile(data, map);
        store.map = map;
        store.status = {state: "ready", attempts, url, lastError: "", entryCount: map.size};
        return map;
      }).catch(error => {
        const lastError = error instanceof Error ? error.message : String(error);
        store.status = {state: "error", attempts, url, lastError, entryCount: 0};
        previewDebug(store.debugLabel, {url, attempts, error: lastError});
        console.error("[bp-preview] " + store.consoleLabel + " load failed", {url, error: lastError});
        return new Map();
      }).finally(() => { store.promise = null; });
      return store.promise;
    }

    async function withManifestIndex(invoke) {
      await loadStore(manifestStore);
      const file = manifestStore.decodedFile;
      if (!file) return null;
      const ready = await getBlueprintProgram();
      return invoke(ready, file);
    }

    async function loadSourceDocument(id) {
      const key = typeof id === "string" ? id.trim() : "";
      if (!key) return null;
      await loadStore(manifestStore);
      return manifestStore.decodedFile?.sourceDocumentsById.get(key) ?? null;
    }

    async function loadEntry(store, key) {
      const entries = await loadStore(store);
      return entries.get(key) ?? null;
    }

    async function resolveLabel(label, options) {
      const normalizedLabel = typeof label === "string" ? label.trim() : "";
      const lookup = labelLookupOptions(options);
      const key = previewKey(normalizedLabel, lookup.facet);
      if (!normalizedLabel) {
        return missingPreviewLookupResult({
          label: "",
          facet: lookup.facet,
          key: "",
          reason: previewLookupReasons.missingLabel
        }, sourceLocationMessages.labelMissing);
      }
      const resolved = await withManifestIndex(
        (ready, file) => resolveLabelWithVir(
          ready,
          file,
          normalizedLabel,
          lookup.explicitFacet ? lookup.facet : "",
          lookup.explicitFacet
        )
      );
      if (!resolved) {
        return missingPreviewLookupResult({
          label: normalizedLabel,
          facet: lookup.facet,
          key: key,
          reason: previewLookupReasons.labelEntryMissing
        }, sourceLocationMessages.labelEntryMissing);
      }
      return resolved;
    }

    async function resolveDeclaration(declName) {
      const normalizedDecl = typeof declName === "string" ? declName.trim() : "";
      const key = declarationPreviewKey(normalizedDecl);
      if (!normalizedDecl) {
        return missingPreviewLookupResult({
          declaration: "",
          key: "",
          reason: previewLookupReasons.missingDeclaration
        }, sourceLocationMessages.declarationMissing);
      }
      const resolved = await withManifestIndex(
        (ready, file) => resolveDeclarationWithVir(ready, file, normalizedDecl)
      );
      if (!resolved) {
        return missingPreviewLookupResult({
          declaration: normalizedDecl,
          key: key,
          reason: previewLookupReasons.declarationEntryMissing
        }, sourceLocationMessages.declarationEntryMissing);
      }
      return resolved;
    }

    async function resolveCodeGroup(key, entry, cached) {
      const ready = await getBlueprintProgram();
      const entries = manifestStore.map;
      const bodies = htmlStore.map;
      const overrides = new Map(cached?.codeOverrides);
      return ready.program.call(
        ready.entries.manifestCodeGroup, key, entry.leanCodePreviewKeys,
        entries.get.bind(entries), member => bodies.get(member)?.html, overrides.get.bind(overrides)
      );
    }

    const dataApi = Object.freeze({
      resolveCodeGroup,
      dataUrl,
      fetchJson: fetchData,
      readManifestStatus: () => ({ ...readStatus(manifestStore) }),
      readHtmlCacheStatus: () => ({ ...readStatus(htmlStore) }),
      readHtmlCacheTexPrelude,
      readManifestTexPrelude,
      manifestDiagnosticHtml,
      htmlCacheDiagnosticHtml,
      loadManifest: () => loadStore(manifestStore),
      loadSourceDocument,
      resolveLabel,
      resolveDeclaration,
      loadManifestEntry: key => loadEntry(manifestStore, key),
      loadHtmlCacheEntry: key => loadEntry(htmlStore, key),
      resolveSourceMetadata: source => resolveSourceMetadata(source, dataApi)
    });
    return dataApi;
  }

  export function decodeBlueprintKeyedEntries(data, spec) {
    if (!data || typeof data !== "object" || Array.isArray(data)) {
      throw new Error(spec.objectMessage);
    }
    const entries = data[spec.arrayField];
    if (!Array.isArray(entries)) {
      throw new Error(spec.missingArrayMessage);
    }
    const map = new Map();
    entries.forEach(function (entry, index) {
      if (!entry || typeof entry !== "object" || Array.isArray(entry)) {
        throw new Error(spec.entryName + " " + index + " must be an object");
      }
      const key = typeof entry.key === "string" ? entry.key.trim() : "";
      if (!key) {
        throw new Error(spec.entryName + " " + index + " is missing key");
      }
      if (typeof spec.validateEntry === "function") {
        spec.validateEntry(entry, index);
      }
      if (map.has(key)) {
        throw new Error(spec.duplicateMessage + key);
      }
      map.set(key, entry);
    });
    return map;
  }

  export function decodeBlueprintManifest(data) {
    return decodeBlueprintKeyedEntries(data, {
      arrayField: "previews",
      objectMessage: "Blueprint manifest must be an object with a previews array",
      missingArrayMessage: "Blueprint manifest is missing previews array",
      entryName: "Blueprint manifest entry",
      duplicateMessage: "Blueprint manifest contains duplicate key ",
      validateEntry(entry, index) {
        validateManifestEntrySourceLocation(entry, index);
      }
    });
  }

  export function decodeBlueprintGroups(data) {
    if (!data || typeof data !== "object" || Array.isArray(data)) {
      throw new Error("Blueprint manifest must be an object with a groups array");
    }
    const groups = data.groups;
    if (!Array.isArray(groups)) {
      throw new Error("Blueprint manifest is missing groups array");
    }
    const groupsByLabel = new Map();
    const memberGroupsByLabel = new Map();
    groups.forEach(function (group, index) {
      if (!group || typeof group !== "object" || Array.isArray(group)) {
        throw new Error("Blueprint manifest group " + index + " must be an object");
      }
      const label = typeof group.label === "string" ? group.label.trim() : "";
      if (!label) {
        throw new Error("Blueprint manifest group " + index + " is missing label");
      }
      if (!Array.isArray(group.entries)) {
        throw new Error("Blueprint manifest group " + label + " is missing entries array");
      }
      if (groupsByLabel.has(label)) {
        throw new Error("Blueprint manifest contains duplicate group " + label);
      }
      const title = typeof group.title === "string" ? group.title.trim() : "";
      if (!title) {
        throw new Error("Blueprint manifest group " + label + " is missing title");
      }
      const memberLabels = new Set();
      group.entries.forEach(function (member, memberIndex) {
        if (!member || typeof member !== "object" || Array.isArray(member)) {
          throw new Error(
            "Blueprint manifest group " + label + " member " + memberIndex + " must be an object"
          );
        }
        const memberLabel = typeof member.label === "string" ? member.label.trim() : "";
        if (!memberLabel) {
          throw new Error(
            "Blueprint manifest group " + label + " member " + memberIndex + " is missing label"
          );
        }
        if (memberLabels.has(memberLabel)) {
          throw new Error(
            "Blueprint manifest contains duplicate member " + memberLabel + " in group " + label
          );
        }
        memberLabels.add(memberLabel);
        if (memberGroupsByLabel.has(memberLabel)) {
          throw new Error(
            "Blueprint manifest member " + memberLabel + " belongs to multiple groups: " +
              memberGroupsByLabel.get(memberLabel) + " and " + label
          );
        }
        memberGroupsByLabel.set(memberLabel, label);
      });
      groupsByLabel.set(label, group);
    });
    return {
      groups: groups,
      groupsByLabel: groupsByLabel,
      memberGroupsByLabel: memberGroupsByLabel
    };
  }

  function validateBlueprintGroupJoins(previews, groupData, nodes) {
    const matchedMembers = new Set();
    function checkJoin(context, rawLabel, rawParent, rawParentTitle) {
      const label = typeof rawLabel === "string" ? rawLabel.trim() : "";
      if (!label) {
        throw new Error("Blueprint manifest " + context + " is missing label");
      }
      const hasParent = rawParent !== null && typeof rawParent !== "undefined";
      const parent = typeof rawParent === "string" ? rawParent.trim() : "";
      if (hasParent && !parent) {
        throw new Error("Blueprint manifest " + context + " has invalid parent");
      }
      if (!hasParent) {
        if (rawParentTitle !== null && typeof rawParentTitle !== "undefined") {
          throw new Error(
            "Blueprint manifest " + context + " has parentTitle without parent"
          );
        }
        if (groupData.memberGroupsByLabel.has(label)) {
          throw new Error(
            "Blueprint manifest " + context +
              " has no parent but is listed in group " + groupData.memberGroupsByLabel.get(label)
          );
        }
        return;
      }
      const group = groupData.groupsByLabel.get(parent);
      if (!group) {
        throw new Error(
          "Blueprint manifest " + context + " references missing group " + parent
        );
      }
      if (rawParentTitle !== group.title) {
        throw new Error(
          "Blueprint manifest " + context +
            " has inconsistent parentTitle for group " + parent
        );
      }
      const memberGroup = groupData.memberGroupsByLabel.get(label);
      if (!memberGroup) {
        throw new Error(
          "Blueprint manifest " + context + " is missing from group " + parent
        );
      }
      if (memberGroup !== parent) {
        throw new Error(
          "Blueprint manifest " + context + " belongs to group " + memberGroup +
            " but references " + parent
        );
      }
      matchedMembers.add(label);
    }
    if (!Array.isArray(nodes)) {
      throw new Error("Blueprint manifest is missing nodes array");
    }
    const nodeLabels = new Set();
    nodes.forEach(function (row) {
      if (!row || typeof row !== "object") return;
      const label = typeof row.label === "string" ? row.label.trim() : "";
      if (label) nodeLabels.add(label);
      if (row.bodyless !== null && typeof row.bodyless !== "undefined") {
        if (typeof row.bodyless !== "object" || Array.isArray(row.bodyless)) {
          throw new Error("Blueprint manifest node " + label + " has invalid bodyless metadata");
        }
        checkJoin("bodyless node " + label, row.label, row.bodyless.parent, row.bodyless.parentTitle);
      }
    });
    previews.forEach(function (entry) {
      if (!entry || (entry.targetKind !== "block" && entry.targetKind !== "externalMarkup")) {
        return;
      }
      checkJoin("entry " + entry.key, entry.label, entry.parent, entry.parentTitle);
    });
    // Every group member joins to a preview facet or to the metadata of its bodyless node,
    // and must have an included node row.
    groupData.groups.forEach(function (group) {
      group.entries.forEach(function (member) {
        const memberLabel = member.label.trim();
        if (!matchedMembers.has(memberLabel) || !nodeLabels.has(memberLabel)) {
          throw new Error(
            "Blueprint manifest group " + group.label.trim() + " member " + memberLabel +
              " has no matching manifest entry"
          );
        }
      });
    });
  }

  export function decodeBlueprintSourceDocuments(data) {
    if (!data || typeof data !== "object" || Array.isArray(data)) {
      throw new Error("Blueprint manifest must be an object with a sourceDocuments array");
    }
    const documents = data.sourceDocuments;
    if (typeof documents === "undefined" || documents === null) {
      return { sourceDocuments: [], sourceDocumentsById: new Map() };
    }
    if (!Array.isArray(documents)) {
      throw new Error("Blueprint manifest sourceDocuments must be an array");
    }
    const sourceDocumentsById = new Map();
    documents.forEach(function (document, index) {
      if (!document || typeof document !== "object" || Array.isArray(document)) {
        throw new Error("Blueprint source document " + index + " must be an object");
      }
      const id = typeof document.id === "string" ? document.id.trim() : "";
      if (!id) {
        throw new Error("Blueprint source document " + index + " is missing id");
      }
      if (sourceDocumentsById.has(id)) {
        throw new Error("Blueprint manifest contains duplicate source document " + id);
      }
      sourceDocumentsById.set(id, document);
    });
    return {
      sourceDocuments: documents,
      sourceDocumentsById: sourceDocumentsById
    };
  }

  export function decodeBlueprintManifestFile(data, previews) {
    const previewMap = previews instanceof Map ? previews : decodeBlueprintManifest(data);
    const groupData = decodeBlueprintGroups(data);
    validateBlueprintGroupJoins(previewMap, groupData, data.nodes);
    const sourceData = decodeBlueprintSourceDocuments(data);
    const canonicalDefaults = new Set();
    const defaultByLabel = Object.create(null);
    const entriesByLabel = Object.create(null);
    const declsByLabel = Object.create(null);
    function pushBucket(table, key, value) {
      const list = table[key];
      if (list) list.push(value);
      else table[key] = [value];
    }
    for (const entry of previewMap.values()) {
      if (entry.targetKind === "block" || entry.targetKind === "externalMarkup") {
        if (typeof entry.label === "string" && entry.label) {
          pushBucket(entriesByLabel, entry.label, entry);
        }
        if (typeof entry.authoredLabel === "string" && entry.authoredLabel &&
            entry.authoredLabel !== entry.label) {
          pushBucket(entriesByLabel, entry.authoredLabel, entry);
        }
      } else if (entry.targetKind === "leanDecl") {
        if (typeof entry.label === "string" && entry.label) {
          pushBucket(declsByLabel, entry.label, entry);
        }
      }
      if (entry.defaultPreview !== true) continue;
      if (typeof entry.label !== "string" || !entry.label ||
          (entry.targetKind !== "block" && entry.targetKind !== "externalMarkup")) {
        throw new Error("Blueprint manifest default preview must identify a node");
      }
      if (canonicalDefaults.has(entry.label)) {
        throw new Error("Blueprint manifest contains duplicate default preview for " + entry.label);
      }
      canonicalDefaults.add(entry.label);
      defaultByLabel[entry.label] = entry;
      if (typeof entry.authoredLabel === "string" && entry.authoredLabel &&
          entry.authoredLabel !== entry.label && !Object.hasOwn(defaultByLabel, entry.authoredLabel)) {
        defaultByLabel[entry.authoredLabel] = entry;
      }
    }
    return {
      previews: previewMap,
      virIndex: { defaultByLabel, entriesByLabel, declsByLabel },
      groups: groupData.groups,
      groupsByLabel: groupData.groupsByLabel,
      sourceDocuments: sourceData.sourceDocuments,
      sourceDocumentsById: sourceData.sourceDocumentsById,
      texPrelude:
        data && typeof data === "object" && typeof data.texPrelude === "string"
          ? data.texPrelude
          : ""
    };
  }

  export function decodeBlueprintHtmlCache(data) {
    return decodeBlueprintKeyedEntries(data, {
      arrayField: "entries",
      objectMessage: "Blueprint HTML cache must be an object with an entries array",
      missingArrayMessage: "Blueprint HTML cache is missing entries array",
      entryName: "Blueprint HTML cache entry",
      duplicateMessage: "Blueprint HTML cache contains duplicate key ",
      validateEntry: function (entry, index) {
        const owner = "Blueprint HTML cache entry " + index + " (" + entry.key + ")";
        // Prose with a typed body has no fragment; its record carries only code overrides.
        if (entry.html === undefined) {
          if (entry.codeOverrides === undefined) {
            throw new Error(owner + " has neither html nor codeOverrides");
          }
        } else if (typeof entry.html !== "string" || !entry.html.trim()) {
          throw new Error(owner + " has empty html");
        }
        const overrides = entry.codeOverrides;
        if (overrides !== undefined && (!Array.isArray(overrides) ||
            !overrides.every(pair => Array.isArray(pair) && pair.length === 2 &&
              pair.every(value => typeof value === "string" && value.trim())) ||
            new Map(overrides).size !== overrides.length)) {
          throw new Error(owner + " has invalid codeOverrides");
        }
      }
    });
  }

  export function missingPreviewKeyDiagnosticHtml() {
    return (
      "<div class=\"bp_html_cache_preview_notice\">" +
      "<p><strong>Preview key missing.</strong></p>" +
      "<p>Provide a manifest/cache preview key such as " +
      "<code>some_label--statement</code> or <code>some_label--proof</code>.</p>" +
      "</div>"
    );
  }
