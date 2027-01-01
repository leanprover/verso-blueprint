import { dataUrl as coreDataUrl } from "../blueprint-graph-core.mjs";
import { failureMessage, previewDebug } from "./preview-runtime-base.mjs";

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

  // Share the original sorted array, including across page remounts. Only
  // a rejected attempt is evicted. Its callers still see the same error.
  function loadRows(filename, field, label, eventName, onReady) {
    const url = dataUrl(filename);
    let pending;
    return () => pending ??= fetchData(url).then(file => {
      const rows = file?.[field];
      if (!Array.isArray(rows)) throw new Error(label + " is missing " + field + " array");
      onReady?.(file);
      return rows;
    }).catch(error => {
      pending = undefined;
      const message = failureMessage(error);
      previewDebug(eventName, {url, error: message});
      console.error("[bp-preview] " + label + " load failed", {url, error: message});
      throw new Error(message, {cause: error});
    });
  }

  let texPrelude = null;
  return Object.freeze({
    dataUrl,
    fetchJson: fetchData,
    readManifestTexPrelude: () => texPrelude,
    loadManifest: loadRows("blueprint-manifest.json", "previews", "Blueprint manifest",
      "manifest.loadFailed", file => {
        texPrelude = typeof file.texPrelude === "string" ? file.texPrelude : "";
      }),
    loadFragments: loadRows("blueprint-html-cache.json", "entries", "Blueprint HTML cache",
      "htmlCache.loadFailed"),
  });
}
