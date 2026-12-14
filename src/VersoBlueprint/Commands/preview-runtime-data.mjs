import { dataApiModuleUrl as coreDataApiModuleUrl, dataUrl as coreDataUrl, graphApiModuleUrl as coreGraphApiModuleUrl, htmlCacheUrl as coreHtmlCacheUrl, manifestUrl as coreManifestUrl, previewApiModuleUrl as corePreviewApiModuleUrl, previewKey as corePreviewKey, statementPreviewKey as coreStatementPreviewKey } from "../blueprint-preview-core.mjs";
import { escapeHtml, previewDebug } from "./preview-runtime-base.mjs";
import { resolveSourceMetadata } from "./preview-runtime-source-metadata.mjs";
import { getBlueprintProgram } from "./blueprint-vir-client.mjs";
import { resolveLabelWithVir, resolveDeclarationWithVir } from "./manifest-resolver.mjs";

  // Generated-data URL helpers.

  function normalizeBlueprintDataOptions(options) {
    return options && typeof options === "object" ? options : {};
  }

  function readOptionString(options, name) {
    const opts = normalizeBlueprintDataOptions(options);
    return typeof opts[name] === "string" ? opts[name] : "";
  }

  function readOptionFunction(options, name) {
    const opts = normalizeBlueprintDataOptions(options);
    return typeof opts[name] === "function" ? opts[name] : null;
  }

  function createBlueprintStore(fields) {
    return Object.assign({
      status: null,
      map: null,
      decodedFile: null,
      promise: null,
      revision: 0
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

  export function createBlueprintDataApi(options) {
    const initialOptions = normalizeBlueprintDataOptions(options);
    let blueprintDataBaseUrl = readOptionString(initialOptions, "dataBaseUrl");
    let blueprintFetchJson = readOptionFunction(initialOptions, "fetchJson");

    function readBlueprintDataBaseUrl() {
      return blueprintDataBaseUrl || undefined;
    }

    function readBlueprintFetchJson() {
      return blueprintFetchJson;
    }

    function setBlueprintDataBaseUrlForApi(baseUrl) {
      const nextBaseUrl = typeof baseUrl === "string" ? baseUrl : "";
      if (blueprintDataBaseUrl === nextBaseUrl) return;
      blueprintDataBaseUrl = nextBaseUrl;
      resetBlueprintDataStoresForApi();
    }

    function setBlueprintFetchJsonForApi(fetchJson) {
      const nextFetchJson = typeof fetchJson === "function" ? fetchJson : null;
      if (blueprintFetchJson === nextFetchJson) return;
      blueprintFetchJson = nextFetchJson;
      resetBlueprintDataStoresForApi();
    }

    function blueprintDataUrlForApi(filename) {
      return coreDataUrl(filename, readBlueprintDataBaseUrl());
    }

    function blueprintDataLoadOptions(options) {
      const opts = normalizeBlueprintDataOptions(options);
      const loadOptions = Object.assign({}, opts);
      if (typeof loadOptions.fetchJson !== "function") {
        const fetchJson = readBlueprintFetchJson();
        if (fetchJson) loadOptions.fetchJson = fetchJson;
      }
      return loadOptions;
    }

    function fetchBlueprintJsonForApi(url, options) {
      const opts = blueprintDataLoadOptions(options);
      if (typeof opts.fetchJson === "function") {
        return Promise.resolve(opts.fetchJson(url, opts));
      }
      const globalScope = typeof globalThis !== "undefined" ? globalThis : {};
      const fetchFn = globalScope && globalScope.fetch;
      if (typeof fetchFn !== "function") {
        return Promise.reject(
          new Error("Blueprint preview API requires fetch or createPreview({ fetchJson })")
        );
      }
      const fetchOptions =
        opts.fetchOptions && typeof opts.fetchOptions === "object"
          ? opts.fetchOptions
          : undefined;
      return fetchFn.call(globalScope, url, fetchOptions).then(function (resp) {
        if (!resp.ok) {
          throw new Error("HTTP " + resp.status + " while loading " + url);
        }
        return resp.json();
      });
    }

    function blueprintManifestUrlForApi() {
      return coreManifestUrl(readBlueprintDataBaseUrl());
    }

    function dataApiModuleUrlForApi() {
      return coreDataApiModuleUrl(readBlueprintDataBaseUrl());
    }

    function previewApiModuleUrlForApi() {
      return corePreviewApiModuleUrl(readBlueprintDataBaseUrl());
    }

    function graphApiModuleUrlForApi() {
      return coreGraphApiModuleUrl(readBlueprintDataBaseUrl());
    }

    function blueprintHtmlCacheUrlForApi() {
      return coreHtmlCacheUrl(readBlueprintDataBaseUrl());
    }

    // Manifest/cache status, loading, and diagnostics.

    const blueprintManifestStoreForApi = createBlueprintStore({
      url: blueprintManifestUrlForApi,
      decode: decodeBlueprintManifest,
      decodeFile: decodeBlueprintManifestFile,
      debugLabel: "manifest.loadFailed",
      consoleLabel: "Blueprint manifest",
      unavailableTitle: "Preview manifest unavailable.",
      requiredFilename: "blueprint-manifest.json",
      missingTitle: "Preview entry missing from manifest.",
      missingReadyText: "The site emitted a Blueprint manifest, but this preview key was not present."
    });

    const blueprintHtmlCacheStoreForApi = createBlueprintStore({
      url: blueprintHtmlCacheUrlForApi,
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

    function resetBlueprintStoreForApi(store) {
      store.revision += 1;
      store.status = null;
      store.map = null;
      store.decodedFile = null;
      store.promise = null;
    }

    function resetBlueprintDataStoresForApi() {
      resetBlueprintStoreForApi(blueprintManifestStoreForApi);
      resetBlueprintStoreForApi(blueprintHtmlCacheStoreForApi);
    }

    function defaultBlueprintStoreStatusForApi(store) {
      return {
        state: "idle",
        attempts: 0,
        url: store.url(),
        lastError: "",
        entryCount: 0
      };
    }

    function cloneBlueprintStoreStatusForApi(store, status) {
      const fallback = defaultBlueprintStoreStatusForApi(store);
      if (!status || typeof status !== "object") return fallback;
      return {
        state: typeof status.state === "string" ? status.state : fallback.state,
        attempts: Number.isFinite(status.attempts) ? status.attempts : fallback.attempts,
        url: typeof status.url === "string" ? status.url : fallback.url,
        lastError: typeof status.lastError === "string" ? status.lastError : fallback.lastError,
        entryCount: Number.isFinite(status.entryCount) ? status.entryCount : fallback.entryCount
      };
    }

    function readBlueprintStoreStatusForApi(store) {
      return cloneBlueprintStoreStatusForApi(store, store.status);
    }

    function setBlueprintStoreStatusForApi(store, status) {
      store.status = status;
      return status;
    }

    function readBlueprintManifestStatusForApi() {
      return readBlueprintStoreStatusForApi(blueprintManifestStoreForApi);
    }

    function readBlueprintHtmlCacheStatusForApi() {
      return readBlueprintStoreStatusForApi(blueprintHtmlCacheStoreForApi);
    }

    function readBlueprintHtmlCacheTexPreludeForApi() {
      const decoded = blueprintHtmlCacheStoreForApi.decodedFile;
      if (!decoded || typeof decoded !== "object") return null;
      return typeof decoded.texPrelude === "string" ? decoded.texPrelude : "";
    }

    function readBlueprintManifestTexPreludeForApi() {
      const decoded = blueprintManifestStoreForApi.decodedFile;
      if (!decoded || typeof decoded !== "object") return null;
      return typeof decoded.texPrelude === "string" ? decoded.texPrelude : "";
    }

    function blueprintStoreDiagnosticHtmlForApi(store, previewKey) {
      const status = readBlueprintStoreStatusForApi(store);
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

    function blueprintManifestDiagnosticHtmlForApi(previewKey) {
      return blueprintStoreDiagnosticHtmlForApi(blueprintManifestStoreForApi, previewKey);
    }

    function blueprintHtmlCacheDiagnosticHtmlForApi(previewKey) {
      return blueprintStoreDiagnosticHtmlForApi(blueprintHtmlCacheStoreForApi, previewKey);
    }

    function fetchBlueprintStoreDataForApi(store, options) {
      const jsonUrl = store.url();
      return fetchBlueprintJsonForApi(jsonUrl, options).then(function (data) {
        return { data: data, url: jsonUrl };
      });
    }

    function loadBlueprintStoreForApi(store, options) {
      const existing = store.map;
      if (existing instanceof Map) {
        return Promise.resolve(existing);
      }
      const existingPromise = store.promise;
      if (existingPromise) {
        return existingPromise;
      }
      const url = store.url();
      const revision = store.revision;
      const previousStatus = readBlueprintStoreStatusForApi(store);
      const attempts =
        Number.isFinite(previousStatus.attempts) ? previousStatus.attempts + 1 : 1;
      setBlueprintStoreStatusForApi(store, {
        state: "loading",
        attempts: attempts,
        url: url,
        lastError: "",
        entryCount: 0
      });
      let promise = null;
      promise = fetchBlueprintStoreDataForApi(store, blueprintDataLoadOptions(options))
        .then(function (result) {
          if (store.revision !== revision) return loadBlueprintStoreForApi(store, options);
          const map = store.decode(result.data);
          store.map = map;
          store.decodedFile =
            typeof store.decodeFile === "function"
              ? store.decodeFile(result.data, map)
              : null;
          setBlueprintStoreStatusForApi(store, {
            state: "ready",
            attempts: attempts,
            url: result.url,
            lastError: "",
            entryCount: map.size
          });
          return map;
        })
        .catch(function (err) {
          if (store.revision !== revision) return loadBlueprintStoreForApi(store, options);
          const message =
            err && typeof err.message === "string" && err.message.length > 0
              ? err.message
              : String(err);
          store.map = null;
          store.decodedFile = null;
          setBlueprintStoreStatusForApi(store, {
            state: "error",
            attempts: attempts,
            url: url,
            lastError: message,
            entryCount: 0
          });
          previewDebug(store.debugLabel, {
            url: url,
            attempts: attempts,
            error: message
          });
          try {
            console.error("[bp-preview] " + store.consoleLabel + " load failed", {
              url: url,
              error: message
            });
          } catch (_consoleErr) {}
          return new Map();
        })
        .then(function (map) {
          if (store.promise === promise) {
            store.promise = null;
          }
          return map;
        });
      store.promise = promise;
      return promise;
    }

    function loadBlueprintManifestForApi(options) {
      return loadBlueprintStoreForApi(blueprintManifestStoreForApi, options);
    }

    async function resolveWithManifestIndexForApi(options, invoke) {
      for (;;) {
        const store = blueprintManifestStoreForApi;
        const startRevision = store.revision;
        await loadBlueprintManifestForApi(options);
        if (store.revision !== startRevision) continue;
        const file = store.decodedFile;
        if (!file) return null;
        const revision = store.revision;
        let ready;
        try {
          ready = await getBlueprintProgram();
        } catch (error) {
          if (store.revision !== revision) continue;
          throw error;
        }
        if (store.revision !== revision) continue;
        // Revision validation and synchronous VIR lookup run in the same continuation.
        return invoke(ready, file);
      }
    }

    async function loadBlueprintDefaultPreviewEntryForApi(label, options) {
      const normalizedLabel = typeof label === "string" ? label.trim() : "";
      if (!normalizedLabel) return null;
      const file = await loadBlueprintManifestFileForApi(options);
      return file.defaultPreviewsByLabel.get(normalizedLabel) || null;
    }

    async function loadBlueprintManifestFileForApi(options) {
      await loadBlueprintManifestForApi(options);
      return blueprintManifestStoreForApi.decodedFile || {
        previews: new Map(),
        nodesByLabel: new Map(),
        defaultPreviewsByLabel: new Map(),
        virIndex: {
          defaultByLabel: Object.create(null),
          entriesByKey: Object.create(null),
          entriesByLabel: Object.create(null),
          declsByLabel: Object.create(null)
        },
        groups: [],
        groupsByLabel: new Map(),
        sourceDocuments: [],
        sourceDocumentsById: new Map()
      };
    }

    async function loadBlueprintGroupsForApi(options) {
      const file = await loadBlueprintManifestFileForApi(options);
      return file.groups;
    }

    async function loadBlueprintGroupForApi(label, options) {
      const groupLabel = typeof label === "string" ? label.trim() : "";
      if (!groupLabel) return null;
      const file = await loadBlueprintManifestFileForApi(options);
      return file.groupsByLabel.get(groupLabel) || null;
    }

    async function loadBlueprintSourceDocumentsForApi(options) {
      const file = await loadBlueprintManifestFileForApi(options);
      return file.sourceDocuments;
    }

    async function loadBlueprintSourceDocumentForApi(id, options) {
      const trimmedId = typeof id === "string" ? id.trim() : "";
      if (!trimmedId) return null;
      const file = await loadBlueprintManifestFileForApi(options);
      return file.sourceDocumentsById.get(trimmedId) || null;
    }

    function loadBlueprintHtmlCacheForApi(options) {
      return loadBlueprintStoreForApi(blueprintHtmlCacheStoreForApi, options);
    }

    function readBlueprintStoreEntryForApi(store, previewKey) {
      if (typeof previewKey !== "string" || previewKey.length === 0) return null;
      const map = store.map;
      if (!(map instanceof Map)) return null;
      return map.get(previewKey) || null;
    }

    async function loadBlueprintStoreEntryForApi(store, previewKey, options) {
      const exact = readBlueprintStoreEntryForApi(store, previewKey);
      if (exact) return exact;
      const entryMap = await loadBlueprintStoreForApi(store, options);
      if (!(entryMap instanceof Map)) return null;
      if (typeof previewKey === "string" && previewKey.length > 0 && entryMap.has(previewKey)) {
        return entryMap.get(previewKey) || null;
      }
      return null;
    }

    async function loadBlueprintManifestNodeForApi(label, options) {
      const key = typeof label === "string" ? label.trim() : "";
      if (!key) return null;
      const file = await loadBlueprintManifestFileForApi(options);
      return file.nodesByLabel.get(key) || null;
    }

    async function loadBlueprintManifestEntryForApi(previewKey, options) {
      return loadBlueprintStoreEntryForApi(blueprintManifestStoreForApi, previewKey, options);
    }

    async function loadBlueprintHtmlCacheEntryForApi(previewKey, options) {
      return loadBlueprintStoreEntryForApi(blueprintHtmlCacheStoreForApi, previewKey, options);
    }

    async function resolveBlueprintLabelForApi(label, options) {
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
      const resolved = await resolveWithManifestIndexForApi(
        options,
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

    async function resolveBlueprintDeclarationForApi(declName, options) {
      const normalizedDecl = typeof declName === "string" ? declName.trim() : "";
      const key = declarationPreviewKey(normalizedDecl);
      if (!normalizedDecl) {
        return missingPreviewLookupResult({
          declaration: "",
          key: "",
          reason: previewLookupReasons.missingDeclaration
        }, sourceLocationMessages.declarationMissing);
      }
      const resolved = await resolveWithManifestIndexForApi(
        options,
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

    function resolveBlueprintSourceMetadataForApi(source, options) {
      const opts = Object.assign({}, normalizeBlueprintDataOptions(options), { dataApi });
      return resolveSourceMetadata(source, opts);
    }

    const dataApi = {
      dataUrl: blueprintDataUrlForApi,
      fetchJson: fetchBlueprintJsonForApi,
      decodeKeyedEntries: decodeBlueprintKeyedEntries,
      decodeManifest: decodeBlueprintManifest,
      decodeHtmlCache: decodeBlueprintHtmlCache,
      manifestUrl: blueprintManifestUrlForApi,
      dataApiModuleUrl: dataApiModuleUrlForApi,
      previewApiModuleUrl: previewApiModuleUrlForApi,
      graphApiModuleUrl: graphApiModuleUrlForApi,
      missingPreviewKeyDiagnosticHtml: missingPreviewKeyDiagnosticHtml,
      htmlCacheUrl: blueprintHtmlCacheUrlForApi,
      manifestStore: blueprintManifestStoreForApi,
      htmlCacheStore: blueprintHtmlCacheStoreForApi,
      defaultStoreStatus: defaultBlueprintStoreStatusForApi,
      cloneStoreStatus: cloneBlueprintStoreStatusForApi,
      readStoreStatus: readBlueprintStoreStatusForApi,
      setStoreStatus: setBlueprintStoreStatusForApi,
      readManifestStatus: readBlueprintManifestStatusForApi,
      readHtmlCacheStatus: readBlueprintHtmlCacheStatusForApi,
      readHtmlCacheTexPrelude: readBlueprintHtmlCacheTexPreludeForApi,
      readManifestTexPrelude: readBlueprintManifestTexPreludeForApi,
      storeDiagnosticHtml: blueprintStoreDiagnosticHtmlForApi,
      manifestDiagnosticHtml: blueprintManifestDiagnosticHtmlForApi,
      htmlCacheDiagnosticHtml: blueprintHtmlCacheDiagnosticHtmlForApi,
      fetchStoreData: fetchBlueprintStoreDataForApi,
      loadStore: loadBlueprintStoreForApi,
      loadManifest: loadBlueprintManifestForApi,
      loadGroups: loadBlueprintGroupsForApi,
      loadGroup: loadBlueprintGroupForApi,
      loadSourceDocuments: loadBlueprintSourceDocumentsForApi,
      loadSourceDocument: loadBlueprintSourceDocumentForApi,
      loadHtmlCache: loadBlueprintHtmlCacheForApi,
      readStoreEntry: readBlueprintStoreEntryForApi,
      previewKey: previewKey,
      statementPreviewKey: statementPreviewKey,
      resolveLabel: resolveBlueprintLabelForApi,
      resolveDeclaration: resolveBlueprintDeclarationForApi,
      loadStoreEntry: loadBlueprintStoreEntryForApi,
      loadManifestEntry: loadBlueprintManifestEntryForApi,
      loadDefaultPreviewEntry: loadBlueprintDefaultPreviewEntryForApi,
      loadManifestNode: loadBlueprintManifestNodeForApi,
      loadHtmlCacheEntry: loadBlueprintHtmlCacheEntryForApi,
      resolveSourceMetadata: resolveBlueprintSourceMetadataForApi,
      setDataBaseUrl: setBlueprintDataBaseUrlForApi,
      setFetchJson: setBlueprintFetchJsonForApi,
      resetStore: resetBlueprintStoreForApi,
      resetStores: resetBlueprintDataStoresForApi
    };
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

  const displayStandings = new Set([
    "missing", "stub", "unfinished", "unassessed", "review-out-of-date",
    "awaiting-review", "waiting", "linked", "complete"
  ]);
  const assessmentRoles = ["statement", "implementation", "proof"];
  const assessmentKeys = [...assessmentRoles, "axiomLike"];

  /** @param {unknown} value @returns {boolean} */
  export function isNodeAssessment(value) {
    if (!isDisplayRecord(value)) return false;
    const keys = Object.keys(value);
    return keys.length === assessmentKeys.length && assessmentKeys.every(key => keys.includes(key)) &&
      typeof value.axiomLike === "boolean" &&
      assessmentRoles.every(role => value[role] === null ||
        (typeof value[role] === "string" && displayStandings.has(value[role])));
  }

  const displayStatuses = new Set(["unassessed", "pending", "blocked", "complete"]);
  const realizationKeyFields = ["node", "origin", "format", "role"];
  const translationKeyFields = ["project", "name"];

  /** @param {unknown} value @returns {value is Record<string, unknown>} */
  function isDisplayRecord(value) {
    return !!value && typeof value === "object" && !Array.isArray(value);
  }

  /** @param {unknown} rows @param {(row: unknown) => boolean} valid */
  function displayRowsMatch(rows, valid) {
    if (!Array.isArray(rows)) return false;
    for (const row of rows) if (!valid(row)) return false;
    return true;
  }

  /** @param {unknown} record @param {string[]} fields */
  function hasDisplayStrings(record, fields) {
    return isDisplayRecord(record) &&
      fields.every(field => Object.hasOwn(record, field) && typeof record[field] === "string");
  }

  /** @param {Record<string, unknown>} row @param {string[]} fields */
  function hasDisplayKey(row, fields) {
    return Object.hasOwn(row, "key") && hasDisplayStrings(row.key, fields);
  }

  /** @param {unknown} row @returns {row is Record<string, unknown>} */
  function hasDisplayStanding(row) {
    return isDisplayRecord(row) && Object.hasOwn(row, "standing") &&
      typeof row.standing === "string" && displayStandings.has(row.standing);
  }

  /** @param {unknown} value */
  function isDisplayContext(value) {
    return isDisplayRecord(value) && Object.hasOwn(value, "project") && typeof value.project === "string" &&
      Object.hasOwn(value, "system") && (value.system === null || typeof value.system === "string");
  }

  /** @param {unknown} ref */
  function isDisplayRequirementRef(ref) {
    if (!isDisplayRecord(ref) || !Object.hasOwn(ref, "key") || !isDisplayRecord(ref.key)) return false;
    if (!hasDisplayStrings(ref, ["node", "kind", "subject", "declaration", "claim", "name"])) return false;
    const { key } = ref;
    if (!Object.hasOwn(key, "name") || typeof key.name !== "string" ||
        !Object.hasOwn(key, "subject") || !isDisplayRecord(key.subject)) return false;
    const tags = Object.keys(key.subject);
    if (tags.length !== 1) return false;
    const subject = key.subject[tags[0]];
    switch (tags[0]) {
      case "realization": return isDisplayAddress(subject);
      case "declaration": return isDisplayRecord(subject) && hasDisplayKey(subject, realizationKeyFields) &&
        Object.hasOwn(subject, "object") && isDisplayRecord(subject.object) &&
        Object.hasOwn(subject.object, "native") && typeof subject.object.native === "string" &&
        Object.hasOwn(subject.object, "context") && isDisplayContext(subject.object.context);
      case "translation": return isDisplayRecord(subject) && hasDisplayKey(subject, translationKeyFields);
      case "claim": return isDisplayRecord(subject) && hasDisplayKey(subject, ["name"]) &&
        isDisplayRecord(subject.key) && Object.hasOwn(subject.key, "translation") &&
        hasDisplayStrings(subject.key.translation, translationKeyFields);
      default: return false;
    }
  }

  /** @param {unknown} rows */
  function validDisplayRequirements(rows) {
    return displayRowsMatch(rows, row => isDisplayRecord(row) &&
      Object.hasOwn(row, "ref") && isDisplayRequirementRef(row.ref) &&
      Object.hasOwn(row, "waitsOn") && displayRowsMatch(row.waitsOn, isDisplayRequirementRef) &&
      ["status", "localStatus"].every(field => {
        const status = row[field];
        return Object.hasOwn(row, field) && typeof status === "string" && displayStatuses.has(status);
      }));
  }

  /** @param {unknown} row */
  function isDisplayAddress(row) {
    return isDisplayRecord(row) && hasDisplayKey(row, realizationKeyFields);
  }

  /** @param {unknown} row */
  function isDisplayLink(row) {
    return hasDisplayStanding(row) && hasDisplayKey(row, translationKeyFields) &&
      ["coverageResult", "correspondenceResult"].every(field => {
        const status = row[field];
        return Object.hasOwn(row, field) &&
          (status === null || (typeof status === "string" && displayStatuses.has(status)));
      }) && displayRowsMatch(row.source, isDisplayAddress) && displayRowsMatch(row.target, isDisplayAddress) &&
      displayRowsMatch(row.claims, claim => hasDisplayStanding(claim) && validDisplayRequirements(claim.requirements)) &&
      validDisplayRequirements(row.requirements);
  }

  /** @param {unknown} rows */
  function isDisplayStringArray(rows) {
    return displayRowsMatch(rows, item => typeof item === "string");
  }

  /** @param {unknown} row */
  function isDisplayView(row) {
    return hasDisplayStanding(row) &&
      Object.hasOwn(row, "language") && typeof row.language === "string" &&
      Object.hasOwn(row, "realizations") && isDisplayStringArray(row.realizations) &&
      Object.hasOwn(row, "role") && typeof row.role === "string" &&
      Object.hasOwn(row, "through") && isDisplayStringArray(row.through);
  }

  /** @param {unknown} display */
  function isRealizationDisplay(display) {
    return isDisplayRecord(display) &&
      Object.hasOwn(display, "realizations") &&
      Object.hasOwn(display, "links") &&
      Object.hasOwn(display, "views") &&
      Object.hasOwn(display, "prerequisites") &&
      displayRowsMatch(display.realizations, row =>
        isDisplayAddress(row) && hasDisplayStanding(row) && validDisplayRequirements(row.requirements)
      ) && displayRowsMatch(display.links, isDisplayLink) &&
      displayRowsMatch(display.views, isDisplayView) && validDisplayRequirements(display.prerequisites);
  }

  export function decodeBlueprintManifestFile(data, previews) {
    const previewMap = previews instanceof Map ? previews : decodeBlueprintManifest(data);
    const groupData = decodeBlueprintGroups(data);
    validateBlueprintGroupJoins(previewMap, groupData, data.nodes);
    const sourceData = decodeBlueprintSourceDocuments(data);
    const defaultPreviewsByLabel = new Map();
    const canonicalDefaults = new Set();
    const defaultByLabel = Object.create(null);
    const entriesByKey = Object.create(null);
    const entriesByLabel = Object.create(null);
    const declsByLabel = Object.create(null);
    function pushBucket(table, key, value) {
      const list = table[key];
      if (list) list.push(value);
      else table[key] = [value];
    }
    for (const [trimmedKey, entry] of previewMap.entries()) {
      entriesByKey[trimmedKey] = entry;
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
      defaultPreviewsByLabel.set(entry.label, entry);
      defaultByLabel[entry.label] = entry;
      if (typeof entry.authoredLabel === "string" && entry.authoredLabel &&
          entry.authoredLabel !== entry.label && !defaultPreviewsByLabel.has(entry.authoredLabel)) {
        defaultPreviewsByLabel.set(entry.authoredLabel, entry);
        defaultByLabel[entry.authoredLabel] = entry;
      }
    }
    const nodesByLabel = new Map();
    for (const row of data.nodes) {
      if (!row || typeof row !== "object") continue;
      const label = typeof row.label === "string" ? row.label.trim() : "";
      if (!label) continue;
      if (!Object.hasOwn(row, "realizations") || !isRealizationDisplay(row.realizations)) {
        throw new Error("Blueprint manifest node " + label + " has invalid realizations display");
      }
      if (row.assessment === undefined) {
        nodesByLabel.set(label, { ...row, assessment: null });
        continue;
      }
      if (row.assessment !== null && !isNodeAssessment(row.assessment)) {
        throw new Error("Blueprint manifest node " + label + " has invalid assessment");
      }
      nodesByLabel.set(label, row);
    }
    return {
      previews: previewMap,
      nodesByLabel,
      defaultPreviewsByLabel,
      virIndex: { defaultByLabel, entriesByKey, entriesByLabel, declsByLabel },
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
        if (typeof entry.html !== "string") {
          throw new Error("Blueprint HTML cache entry " + index + " is missing html");
        }
        if (!entry.html.trim()) {
          throw new Error("Blueprint HTML cache entry " + index + " has empty html");
        }
        const overrides = entry.codeOverrides;
        if (overrides !== undefined && (!Array.isArray(overrides) ||
            !overrides.every(pair => Array.isArray(pair) && pair.length === 2 &&
              pair.every(value => typeof value === "string" && value.trim())) ||
            new Map(overrides).size !== overrides.length)) {
          throw new Error("Blueprint HTML cache entry " + index + " has invalid codeOverrides");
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

  export function previewKey(label, facet) {
    return corePreviewKey(label, facet);
  }

  export function statementPreviewKey(label) {
    return coreStatementPreviewKey(label);
  }

  export const previewRuntimeData = {
    createBlueprintDataApi,
    decodeBlueprintKeyedEntries,
    decodeBlueprintManifest,
    decodeBlueprintGroups,
    decodeBlueprintSourceDocuments,
    decodeBlueprintManifestFile,
    decodeBlueprintHtmlCache,
    missingPreviewKeyDiagnosticHtml,
    previewKey,
    statementPreviewKey
  };

export default previewRuntimeData;
