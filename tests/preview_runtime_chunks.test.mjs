import assert from "node:assert/strict";
import test from "node:test";
import {
  createChunkCache,
  normalizeChunkLocator,
  chunkUrl,
} from "../src/VersoBlueprint/Commands/preview-runtime-chunks.mjs";
import { createPagePreview } from "../src/VersoBlueprint/Commands/preview-runtime-api.mjs";
import { decodeBlueprintHtmlCache } from "../src/VersoBlueprint/Commands/preview-runtime-data.mjs";
import { resolveBlueprintPreview } from "../src/VersoBlueprint/Commands/preview-runtime-render.mjs";

test("normalizeChunkLocator rejects invalid and path-traversal locators", () => {
  assert.equal(normalizeChunkLocator(null), null);
  assert.equal(normalizeChunkLocator({ chunkName: "", revision: "abc", recordKey: "Foo" }), null);
  assert.equal(
    normalizeChunkLocator({ chunkName: "../evil.json", revision: "abc", recordKey: "Foo" }),
    null,
  );
  assert.equal(
    normalizeChunkLocator({ chunkName: "sub/chunk.json", revision: "abc", recordKey: "Foo" }),
    null,
  );
  assert.deepEqual(
    normalizeChunkLocator({
      chunkName: "decls-0-abcd1234.json",
      revision: "abcd1234",
      recordKey: "Foo.bar",
    }),
    {
      chunkName: "decls-0-abcd1234.json",
      revision: "abcd1234",
      recordKey: "Foo.bar",
    },
  );
});

test("chunkUrl resolves under -verso-data/snippets/", () => {
  const url = chunkUrl("snippets", "decls-0-1234.json", "https://example.org/site/-verso-data/");
  assert.equal(url, "/site/-verso-data/snippets/decls-0-1234.json");
});

test("createChunkCache deduplicates in-flight fetches, reports LRU eviction, and retries failed requests", async () => {
  const evicted = [];
  const cache = createChunkCache({
    directory: "snippets",
    maxEntries: 2,
    onEvict: (entry) => evicted.push(entry.value),
  });

  let fetchCalls = 0;
  /** @type {() => void} */
  let releaseFirst = () => {};
  const firstGate = new Promise((resolve) => {
    releaseFirst = resolve;
  });

  const loc0 = { chunkName: "decls-0-r0.json", revision: "r0", recordKey: "A" };
  const loc1 = { chunkName: "decls-1-r1.json", revision: "r1", recordKey: "B" };
  const loc2 = { chunkName: "decls-2-r2.json", revision: "r2", recordKey: "C" };

  const fetchJson = async (url) => {
    fetchCalls += 1;
    if (url.endsWith("decls-0-r0.json")) {
      await firstGate;
    }
    return { url, records: [] };
  };

  // Concurrent requests for the same chunk share a single fetch.
  const pA = cache.load(loc0, {
    baseUrl: "https://example.org/-verso-data/",
    fetchJson,
    decode: (raw) => ({ handle: "H0", raw }),
  });
  const pB = cache.load(loc0, {
    baseUrl: "https://example.org/-verso-data/",
    fetchJson,
    decode: (raw) => ({ handle: "H0", raw }),
  });
  releaseFirst();
  const [rA, rB] = await Promise.all([pA, pB]);
  assert.equal(fetchCalls, 1);
  assert.equal(rA.ok, true);
  assert.equal(rB.ok, true);
  assert.equal(rA.value.handle, "H0");
  assert.equal(cache.size(), 1);

  // Load second chunk; refresh loc0 so loc1 becomes least-recently-used.
  await cache.load(loc1, {
    baseUrl: "https://example.org/-verso-data/",
    fetchJson,
    decode: () => ({ handle: "H1" }),
  });
  await cache.load(loc0, {
    baseUrl: "https://example.org/-verso-data/",
    fetchJson,
  });
  assert.equal(fetchCalls, 2);

  // Loading loc2 evicts loc1 (H1), keeping loc0 and loc2.
  await cache.load(loc2, {
    baseUrl: "https://example.org/-verso-data/",
    fetchJson,
    decode: () => ({ handle: "H2" }),
  });
  assert.equal(cache.size(), 2);
  assert.deepEqual(evicted.map((v) => v.handle), ["H1"]);

  // Transient error is not cached and can succeed on retry.
  let failOnce = true;
  const locErr = { chunkName: "decls-3-r3.json", revision: "r3", recordKey: "D" };
  const bad = await cache.load(locErr, {
    baseUrl: "https://example.org/-verso-data/",
    fetchJson: async () => {
      if (failOnce) {
        failOnce = false;
        throw new Error("network blip");
      }
      return { ok: true };
    },
  });
  assert.equal(bad.ok, false);
  const recovered = await cache.load(locErr, {
    baseUrl: "https://example.org/-verso-data/",
    fetchJson: async () => ({ ok: true }),
    decode: () => ({ handle: "H3" }),
  });
  assert.equal(recovered.ok, true);

  // clear() evicts every remaining entry via onEvict.
  cache.clear();
  assert.equal(cache.size(), 0);
  assert.deepEqual(evicted.map((v) => v.handle).sort(), ["H0", "H1", "H2", "H3"]);
});

test("a decoder throwing an opaque value leaves the chunk retryable", async () => {
  const cache = createChunkCache({ directory: "snippets" });
  const loc = { chunkName: "decls-r1.json", revision: "r1", recordKey: "A" };
  const fetchJson = async () => ({ records: [] });
  for (const value of [undefined, null, Object.create(null), { get message() { throw Error("getter"); } }]) {
    const result = await cache.load(loc, { fetchJson, decode() { throw value; } });
    assert.equal(result.ok, false);
    assert.equal(result.error, "Unknown error");
    assert.equal(cache.size(), 0);
  }
  assert.equal((await cache.load(loc, { fetchJson, decode: data => data })).ok, true);
});

test("createChunkCache drops stale pre-clear in-flight loads without decoding or overwriting fresh entries", async () => {
  const cache = createChunkCache({ directory: "snippets", maxEntries: 8 });
  const loc = { chunkName: "decls-race-r1.json", revision: "r1", recordKey: "Race" };

  /** @type {(v: unknown) => void} */
  let resolveStale = () => {};
  const staleGate = new Promise((resolve) => {
    resolveStale = resolve;
  });
  let decodeCalls = 0;

  // 1. Start stale load.
  const stalePromise = cache.load(loc, {
    urlResolver: (name) => "https://custom.example/data/snippets/" + name,
    fetchJson: () => staleGate,
    decode: (raw) => {
      decodeCalls += 1;
      return { tag: "stale", raw };
    },
  });

  // 2. Clear cache before stale load completes.
  cache.clear();

  // 3. Load fresh value for the same key and let it settle cleanly.
  const freshResult = await cache.load(loc, {
    urlResolver: (name) => "https://custom.example/data/snippets/" + name,
    fetchJson: async () => ({ version: "fresh" }),
    decode: (raw) => {
      decodeCalls += 1;
      return { tag: "fresh", raw };
    },
  });
  assert.equal(freshResult.ok, true);
  assert.equal(freshResult.value.tag, "fresh");
  assert.equal(decodeCalls, 1);

  // 4. Complete the original stale fetch -> must NOT decode and must NOT overwrite fresh entry!
  resolveStale({ version: "stale" });
  const staleResult = await stalePromise;
  assert.equal(staleResult.ok, false);
  assert.equal(decodeCalls, 1);

  // 5. Verify cache still holds the fresh value.
  const after = await cache.load(loc, {
    urlResolver: (name) => "https://custom.example/data/snippets/" + name,
    fetchJson: async () => {
      throw new Error("should hit cache");
    },
  });
  assert.equal(after.ok, true);
  assert.equal(after.value.tag, "fresh");
});

test("createChunkCache bounds more than 8 distinct chunks and rejects malformed payloads", async () => {
  const evicted = [];
  const cache = createChunkCache({
    directory: "snippets",
    maxEntries: 8,
    onEvict: (entry) => evicted.push(entry.revision),
  });
  const malformed = await cache.load(
    { chunkName: "decls-bad-r0.json", revision: "r0", recordKey: "Bad" },
    { fetchJson: async () => "not-an-object" },
  );
  assert.equal(malformed.ok, false);
  assert.equal(cache.size(), 0);

  for (let i = 0; i < 10; i++) {
    const res = await cache.load(
      { chunkName: `decls-${i}-r${i}.json`, revision: `r${i}`, recordKey: `D${i}` },
      { fetchJson: async () => ({ idx: i }), decode: (raw) => raw },
    );
    assert.equal(res.ok, true);
  }
  assert.equal(cache.size(), 8);
  assert.deepEqual(evicted, ["r0", "r1"]);
});

test("page preview shares one private data context for custom dataBaseUrl, fetchJson, and texPrelude", async () => {
  const seenUrls = [];
  const customFetchJson = async (url) => {
    seenUrls.push(String(url));
    if (String(url).endsWith("blueprint-manifest.json")) {
      return {
        vbpInternalSchemaVersion: 45, offsiteOrder: [],
        nodes: [],
        previews: [],
        groups: [],
        realizationDocuments: [],
        sourceDocuments: [],
        texPrelude: "\\newcommand{\\R}{\\mathbb{R}}",
        frontier: { uses: [], requirements: [], relations: [], actions: [], sourceDiagnostics: [] },
      };
    }
    return { records: {} };
  };
  const { dataApi } = createPagePreview({
    dataBaseUrl: "https://cdn.example/site/-verso-data/",
    fetchJson: customFetchJson,
  });
  assert.ok(dataApi && typeof dataApi.dataUrl === "function");
  assert.equal(typeof dataApi.fetchJson, "function");
  assert.equal(typeof dataApi.readManifestTexPrelude, "function");
  assert.equal(
    dataApi.dataUrl("snippets/decls-0-r1.json"),
    "/site/-verso-data/snippets/decls-0-r1.json",
  );
  assert.equal(dataApi.manifestEntry("cold"), undefined);
  await dataApi.loadManifest();
  assert.equal(dataApi.readManifestTexPrelude(), "\\newcommand{\\R}{\\mathbb{R}}");
  assert.equal(seenUrls[0], "/site/-verso-data/blueprint-manifest.json");
  const fetchedSnippet = await dataApi.fetchJson(dataApi.dataUrl("snippets/decls-0-r1.json"));
  assert.deepEqual(fetchedSnippet, { records: {} });
  assert.equal(seenUrls[1], "/site/-verso-data/snippets/decls-0-r1.json");
});

test("an in-flight preview keeps its site's manifest and body together", async () => {
  const key = "alpha--statement";
  const site = title => ({
    manifest: {
      previews: [{ key, title, label: "alpha", targetKind: "block", sourceLocation: { ok: false } }],
      groups: [], nodes: [],
    },
    cache: { entries: [{ key, html: "<p>" + title + "</p>" }] },
  });
  const first = site("first");
  const second = site("second");
  let finishBody;
  const calls = [];
  const options = {
    fetchJson(url) {
      calls.push(url);
      if (url.endsWith("manifest.json")) return first.manifest;
      return new Promise(resolve => { finishBody = resolve; });
    },
  };
  const page = createPagePreview(options);
  await page.dataApi.loadManifest();
  const pending = resolveBlueprintPreview(key, page.dataApi);
  options.fetchJson = url => url.endsWith("manifest.json") ? second.manifest : second.cache;
  const other = createPagePreview(options);
  const sameRequest = resolveBlueprintPreview(key, page.dataApi);
  assert.equal((await resolveBlueprintPreview(key, other.dataApi)).html, "<p>second</p>");
  finishBody(first.cache);
  assert.equal((await pending).html, "<p>first</p>");
  assert.equal((await sameRequest).html, "<p>first</p>");
  assert.equal((await page.dataApi.loadManifestEntry(key)).title, "first");
  assert.equal((await other.dataApi.loadManifestEntry(key)).title, "second");
  assert.equal(calls.length, 2);
});

test("a synchronous provider error does not poison the next manifest load", async () => {
  let attempts = 0;
  const { dataApi } = createPagePreview({ fetchJson() {
    if (++attempts === 1) throw Error("offline");
    return { previews: [], groups: [], nodes: [] };
  } });
  await dataApi.loadManifest();
  assert.equal(dataApi.readManifestStatus().lastError, "offline");
  await dataApi.loadManifest();
  assert.equal(dataApi.readManifestStatus().state, "ready");
  assert.equal(attempts, 2);
});

test("every cache record requires a nonempty rendered fragment", () => {
  const decode = entry => {
    try {
      decodeBlueprintHtmlCache({ entries: [entry] });
      return "accepted";
    } catch (error) {
      return error.message;
    }
  };
  assert.equal(decode({ key: "rich", html: "<pre>code</pre>" }), "accepted");
  assert.equal(decode({ key: "typed" }),
    "Blueprint HTML cache entry 0 (typed) has empty html");
  assert.equal(decode({ key: "typed", html: null }),
    "Blueprint HTML cache entry 0 (typed) has empty html");
});

test("a direct preview lookup skips defaults and unrelated catalogs", async () => {
  const entry = {
    key: "alpha--statement", label: "alpha", targetKind: "block", sourceLocation: { ok: false },
    get defaultPreview() { assert.fail("unexpected default validation"); },
  };
  const { dataApi } = createPagePreview({
    fetchJson: async () => ({
      previews: [entry],
      get groups() { assert.fail("unexpected group catalog read"); },
      get nodes() { assert.fail("unexpected node catalog read"); },
      get sourceDocuments() { assert.fail("unexpected source document catalog read"); },
    }),
  });
  assert.equal(await dataApi.loadManifestEntry(entry.key), entry);
});
