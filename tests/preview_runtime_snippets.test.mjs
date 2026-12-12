import assert from "node:assert/strict";
import test from "node:test";
import {
  createDeclSnippetChunkCache,
  normalizeDeclSnippetLocator,
  snippetChunkUrl,
} from "../src/VersoBlueprint/Commands/preview-runtime-snippets.mjs";

test("normalizeDeclSnippetLocator rejects invalid and path-traversal locators", () => {
  assert.equal(normalizeDeclSnippetLocator(null), null);
  assert.equal(normalizeDeclSnippetLocator({ chunkName: "", revision: "abc", recordKey: "Foo" }), null);
  assert.equal(
    normalizeDeclSnippetLocator({ chunkName: "../evil.json", revision: "abc", recordKey: "Foo" }),
    null,
  );
  assert.equal(
    normalizeDeclSnippetLocator({ chunkName: "sub/chunk.json", revision: "abc", recordKey: "Foo" }),
    null,
  );
  assert.deepEqual(
    normalizeDeclSnippetLocator({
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

test("snippetChunkUrl resolves under -verso-data/snippets/", () => {
  const url = snippetChunkUrl("decls-0-1234.json", "https://example.org/site/-verso-data/");
  assert.equal(url, "/site/-verso-data/snippets/decls-0-1234.json");
});

test("createDeclSnippetChunkCache deduplicates in-flight fetches, enforces LRU with RAII onEvict, and does not cache failures", async () => {
  const evicted = [];
  const cache = createDeclSnippetChunkCache({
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
