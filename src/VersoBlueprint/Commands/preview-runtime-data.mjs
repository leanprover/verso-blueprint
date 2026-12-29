import { dataUrl as coreDataUrl, htmlCacheUrl as coreHtmlCacheUrl, manifestUrl as coreManifestUrl } from "../blueprint-preview-core.mjs";
import { failureMessage, previewDebug } from "./preview-runtime-base.mjs";

  function createBlueprintStore(fields) {
    return Object.assign({
      decodedFile: null,
      promise: null
    }, fields || {});
  }

  export function createBlueprintDataApi(options = {}) {
    // A site owns one provider. No pending or warm lookup can switch providers.
    const { dataBaseUrl, fetchJson, fetchOptions } = options ?? {};
    const dataUrl = filename => coreDataUrl(filename, dataBaseUrl);
    async function fetchData(url, signal = undefined) {
      if (fetchJson) return fetchJson(url, signal);
      const options = signal ? {
        ...fetchOptions,
        signal: fetchOptions?.signal ? AbortSignal.any([fetchOptions.signal, signal]) : signal
      } : fetchOptions;
      const response = await fetch(url, options);
      if (!response.ok) throw new Error("HTTP " + response.status + " while loading " + url);
      return response.json();
    }

    // Manifest and fragment transport.

    const manifestStore = createBlueprintStore({
      url: coreManifestUrl(dataBaseUrl),
      decode: decodeBlueprintManifestFile,
      debugLabel: "manifest.loadFailed",
      consoleLabel: "Blueprint manifest"
    });

    const htmlStore = createBlueprintStore({
      url: coreHtmlCacheUrl(dataBaseUrl),
      decode: data => ({previews: decodeBlueprintHtmlCache(data)}),
      debugLabel: "htmlCache.loadFailed",
      consoleLabel: "Blueprint HTML cache"
    });

    function readManifestTexPrelude() {
      return manifestStore.decodedFile?.texPrelude ?? null;
    }

    // The promise owns the outcome of this attempt. A retry can start before
    // the previous caller handles its rejection. Only cache complete files.
    function loadStore(store) {
      if (store.decodedFile) return Promise.resolve(store.decodedFile);
      if (store.promise) return store.promise;
      const {url} = store;
      store.promise = fetchData(url).then(data => {
        store.decodedFile = store.decode(data);
        return store.decodedFile;
      }).catch(error => {
        const message = failureMessage(error);
        previewDebug(store.debugLabel, {url, error: message});
        console.error("[bp-preview] " + store.consoleLabel + " load failed", {url, error: message});
        throw new Error(message, {cause: error});
      }).finally(() => { store.promise = null; });
      return store.promise;
    }

    async function loadEntry(store, key) {
      const file = await loadStore(store);
      return file.previews.get(key) ?? null;
    }

    const dataApi = Object.freeze({
      manifestEntry: key => manifestStore.decodedFile?.previews.get(key),
      dataUrl,
      fetchJson: fetchData,
      readManifestTexPrelude,
      loadManifest: async () => (await loadStore(manifestStore)).previews,
      manifestEntries: () => manifestStore.decodedFile.entries,
      loadManifestEntry: key => loadEntry(manifestStore, key),
      loadHtmlCacheEntry: key => loadEntry(htmlStore, key)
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

  export function decodeBlueprintManifestFile(data) {
    const {map: previews, entries} = decodeBlueprintKeyedEntries(data, {
      arrayField: "previews",
      objectMessage: "Blueprint manifest must be an object with a previews array",
      missingArrayMessage: "Blueprint manifest is missing previews array",
      entryName: "Blueprint manifest entry",
      duplicateMessage: "Blueprint manifest contains duplicate key "
    });
    return {
      previews,
      entries,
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
