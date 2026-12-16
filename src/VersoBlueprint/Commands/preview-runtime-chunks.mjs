import { dataUrl } from "../blueprint-preview-core.mjs";

const DEFAULT_MAX_CHUNKS = 8;

/**
 * Resolve a revisioned data chunk URL under `-verso-data/<directory>/`.
 *
 * @param {string} directory
 * @param {string} chunkName
 * @param {string | URL} [baseUrl]
 * @returns {string}
 */
export function chunkUrl(directory, chunkName, baseUrl) {
  return dataUrl(directory + "/" + chunkName, baseUrl?.toString());
}

/**
 * Validate a manifest chunk locator before issuing a network fetch.
 * Rejects path traversal or empty keys.
 *
 * @param {unknown} locator
 * @returns {{ chunkName: string, revision: string, recordKey: string } | null}
 */
export function normalizeChunkLocator(locator) {
  if (!locator || typeof locator !== "object") return null;
  const obj = /** @type {Record<string, unknown>} */ (locator);
  const chunkName = typeof obj.chunkName === "string" ? obj.chunkName.trim() : "";
  const revision = typeof obj.revision === "string" ? obj.revision.trim() : "";
  const recordKey = typeof obj.recordKey === "string" ? obj.recordKey.trim() : "";
  if (!chunkName || !revision || !recordKey) return null;
  if (chunkName.includes("/") || chunkName.includes("\\") || chunkName.includes("..")) {
    return null;
  }
  return { chunkName, revision, recordKey };
}

/**
 * Default JSON fetcher for browser data chunks.
 *
 * @param {string} url
 * @returns {Promise<unknown>}
 */
async function defaultFetchChunkJson(url) {
  if (typeof fetch !== "function") {
    throw new Error("fetch is unavailable for loading data chunk: " + url);
  }
  const response = await fetch(url, { credentials: "same-origin" });
  if (!response.ok) {
    throw new Error("HTTP " + response.status + " while fetching " + url);
  }
  return response.json();
}

/**
 * Create a bounded LRU cache for the data chunks of one store directory, with in-flight request
 * deduplication and generation-guarded invalidation (so stale pre-clear loads
 * never decode or overwrite newer cache entries after `clear()` or teardown).
 *
 * Note: VIR `JSL` handles stored in cached entries are GC-managed via
 * `FinalizationRegistry` and deterministic `program.dispose()`, so the LRU
 * bounds strong references without needing an explicit per-handle `.release()`.
 *
 * @param {{ directory: string, maxEntries?: number, onEvict?: ((entry: { cacheKey: string, url: string, revision: string, value: unknown }) => void) | null }} config
 */
export function createChunkCache(config) {
  if (!config || typeof config.directory !== "string" || !config.directory) {
    throw new TypeError("createChunkCache requires a store directory");
  }
  const directory = config.directory;
  const maxEntries =
    typeof config.maxEntries === "number" && config.maxEntries >= 1
      ? Math.floor(config.maxEntries)
      : DEFAULT_MAX_CHUNKS;
  const onEvict = typeof config.onEvict === "function" ? config.onEvict : null;

  /** @type {Map<string, { cacheKey: string, url: string, revision: string, value: unknown }>} */
  const entries = new Map();
  /** @type {Map<string, Promise<{ ok: true, cacheKey: string, url: string, revision: string, value: unknown } | { ok: false, url: string, error: string }>>} */
  const inFlight = new Map();
  let generation = 0;

  /** @param {{ cacheKey: string, url: string, revision: string, value: unknown }} entry */
  function safeEvict(entry) {
    if (!onEvict) return;
    try {
      onEvict(entry);
    } catch (_err) {}
  }

  /**
   * @param {unknown} rawLocator
   * @param {{ baseUrl?: string | URL, urlResolver?: (chunkName: string) => string, fetchJson?: (url: string) => Promise<unknown>, decode?: (rawJson: unknown, locator: { chunkName: string, revision: string, recordKey: string }) => unknown }} [options]
   */
  async function load(rawLocator, options) {
    const locator = normalizeChunkLocator(rawLocator);
    if (!locator) {
      return { ok: false, url: "", error: "invalid " + directory + " chunk locator" };
    }
    const baseUrl = options && options.baseUrl !== undefined ? options.baseUrl : undefined;
    const url =
      options && typeof options.urlResolver === "function"
        ? options.urlResolver(locator.chunkName)
        : chunkUrl(directory, locator.chunkName, baseUrl);
    const cacheKey = url + "@" + locator.revision;

    const existing = entries.get(cacheKey);
    if (existing) {
      // Refresh LRU recency.
      entries.delete(cacheKey);
      entries.set(cacheKey, existing);
      return {
        ok: true,
        cacheKey: existing.cacheKey,
        url: existing.url,
        revision: existing.revision,
        value: existing.value,
      };
    }

    const pending = inFlight.get(cacheKey);
    if (pending) {
      return pending;
    }

    const fetchJson =
      options && typeof options.fetchJson === "function"
        ? options.fetchJson
        : defaultFetchChunkJson;
    const decode = options && typeof options.decode === "function" ? options.decode : null;
    const opGeneration = generation;

    /** @type {Promise<{ ok: true, cacheKey: string, url: string, revision: string, value: unknown } | { ok: false, url: string, error: string }>} */
    const promise = (async () => {
      try {
        const rawJson = await fetchJson(url);
        if (opGeneration !== generation) {
          return /** @type {const} */ ({
            ok: false,
            url,
            error: directory + " chunk cache cleared during load",
          });
        }
        if (!rawJson || typeof rawJson !== "object") {
          return /** @type {const} */ ({
            ok: false,
            url,
            error: "malformed " + directory + " chunk payload",
          });
        }
        const value = decode ? decode(rawJson, locator) : rawJson;
        if (opGeneration !== generation) {
          return /** @type {const} */ ({
            ok: false,
            url,
            error: directory + " chunk cache cleared during decode",
          });
        }
        const record = { cacheKey, url, revision: locator.revision, value };
        entries.set(cacheKey, record);
        while (entries.size > maxEntries) {
          const oldestKey = entries.keys().next().value;
          if (oldestKey === undefined) break;
          const oldest = entries.get(oldestKey);
          entries.delete(oldestKey);
          if (oldest) safeEvict(oldest);
        }
        return /** @type {const} */ ({
          ok: true,
          cacheKey,
          url,
          revision: locator.revision,
          value,
        });
      } catch (err) {
        const message =
          err instanceof Error && typeof err.message === "string" && err.message.length > 0
            ? err.message
            : String(err);
        return /** @type {const} */ ({ ok: false, url, error: message });
      }
    })();

    inFlight.set(cacheKey, promise);
    promise.finally(() => {
      if (opGeneration === generation && inFlight.get(cacheKey) === promise) {
        inFlight.delete(cacheKey);
      }
    });
    return promise;
  }

  function clear() {
    generation += 1;
    inFlight.clear();
    const all = [...entries.values()];
    entries.clear();
    for (const entry of all) {
      safeEvict(entry);
    }
  }

  function size() {
    return entries.size;
  }

  /** @param {string} cacheKey */
  function has(cacheKey) {
    return entries.has(cacheKey);
  }

  return { load, clear, size, has };
}
