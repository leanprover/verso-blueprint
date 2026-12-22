import { dataUrl as coreDataUrl, htmlCacheUrl as coreHtmlCacheUrl, manifestUrl as coreManifestUrl } from "../blueprint-preview-core.mjs";
import { escapeHtml, previewDebug } from "./preview-runtime-base.mjs";
import { resolveSourceMetadata } from "./preview-runtime-source-metadata.mjs";
import { getBlueprintProgram } from "./blueprint-vir-client.mjs";

  function createBlueprintStore(fields) {
    return Object.assign({
      status: null,
      decodedFile: null,
      promise: null
    }, fields || {});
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
      decode: decodeBlueprintManifestFile,
      debugLabel: "manifest.loadFailed",
      consoleLabel: "Blueprint manifest",
      unavailableTitle: "Preview manifest unavailable.",
      requiredFilename: "blueprint-manifest.json",
      missingTitle: "Preview entry missing from manifest.",
      missingReadyText: "The site emitted a Blueprint manifest, but this preview key was not present."
    });

    const htmlStore = createBlueprintStore({
      url: coreHtmlCacheUrl(dataBaseUrl),
      decode: data => ({previews: decodeBlueprintHtmlCache(data)}),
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

    function readManifestTexPrelude() {
      return manifestStore.decodedFile?.texPrelude ?? null;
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
      if (store.decodedFile) return Promise.resolve(store.decodedFile.previews);
      if (store.promise) return store.promise;
      const {url} = store;
      const attempts = readStatus(store).attempts + 1;
      store.status = {state: "loading", attempts, url, lastError: "", entryCount: 0};
      store.promise = fetchData(url).then(data => {
        store.decodedFile = store.decode(data);
        const map = store.decodedFile.previews;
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
      if (!normalizedLabel) {
        return {
          ok: false, key: "", label: "", facet: lookup.facet, reason: "missing-label",
          manifestEntry: null, href: "",
          sourceLocation: { ok: false, location: null, error: "label missing" }
        };
      }
      const previews = await loadStore(manifestStore);
      // Resolve a failed attempt against empty data without caching it.
      const file = manifestStore.decodedFile ?? { previews, labelIndex: [] };
      const {program, entries} = await getBlueprintProgram();
      const result = program.call(
        entries.manifestResolveLabel, previews.get.bind(previews), file,
        normalizedLabel, lookup.facet, lookup.explicitFacet
      );
      if (typeof result?.ok !== "boolean" || typeof result.key !== "string" ||
          typeof result.reason !== "string" || typeof result.href !== "string") {
        throw new Error("Invalid manifest resolver response");
      }
      // VIR selects the key. Preserve the host entry and source location by identity.
      const {sourceLocationError, ...selection} = result;
      const manifestEntry = result.ok ? previews.get(result.key.trim()) : null;
      if (result.ok && !manifestEntry) throw new Error("Resolved manifest entry missing from host");
      return {
        ...selection, manifestEntry,
        sourceLocation: manifestEntry?.sourceLocation ?? {ok: false, location: null, error: sourceLocationError}
      };
    }

    const dataApi = Object.freeze({
      manifestEntry: key => manifestStore.decodedFile?.previews.get(key),
      dataUrl,
      fetchJson: fetchData,
      readManifestStatus: () => ({ ...readStatus(manifestStore) }),
      readHtmlCacheStatus: () => ({ ...readStatus(htmlStore) }),
      readManifestTexPrelude,
      manifestDiagnosticHtml,
      htmlCacheDiagnosticHtml,
      loadManifest: () => loadStore(manifestStore),
      loadSourceDocument,
      resolveLabel,
      loadManifestEntry: key => loadEntry(manifestStore, key),
      loadHtmlCacheEntry: key => loadEntry(htmlStore, key),
      resolveSourceMetadata: source => resolveSourceMetadata(source, dataApi)
    });
    return dataApi;
  }

  function decodeBlueprintKeyedEntries(data, spec) {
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
    return {map, entries};
  }

  function decodeBlueprintSourceDocuments(data) {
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

  export function decodeBlueprintManifestFile(data) {
    const {map: previews, entries} = decodeBlueprintKeyedEntries(data, {
      arrayField: "previews",
      objectMessage: "Blueprint manifest must be an object with a previews array",
      missingArrayMessage: "Blueprint manifest is missing previews array",
      entryName: "Blueprint manifest entry",
      duplicateMessage: "Blueprint manifest contains duplicate key ",
      validateEntry: validateManifestEntrySourceLocation
    });
    const sourceData = decodeBlueprintSourceDocuments(data);
    return {
      previews,
      // VIR replaces the ordered rows with completed buckets the first time
      // a key alone cannot decide a lookup (including a non-default hit).
      labelIndex: entries,
      sourceDocuments: sourceData.sourceDocuments,
      sourceDocumentsById: sourceData.sourceDocumentsById,
      texPrelude:
        typeof data.texPrelude === "string"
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
        if (typeof entry.html !== "string" || !entry.html.trim()) {
          throw new Error(owner + " has empty html");
        }
      }
    }).map;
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
