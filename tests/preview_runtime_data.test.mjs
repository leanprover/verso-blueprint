import assert from "node:assert/strict";
import test from "node:test";
import { createPagePreview } from "../src/VersoBlueprint/Commands/preview-runtime-api.mjs";
import { decodeBlueprintHtmlCache, decodeBlueprintManifestFile } from "../src/VersoBlueprint/Commands/preview-runtime-data.mjs";

test("page preview shares one private data context for custom dataBaseUrl, fetchJson, and texPrelude", async () => {
  const seenUrls = [];
  const customFetchJson = async (url) => {
    seenUrls.push(String(url));
    if (String(url).endsWith("blueprint-manifest.json")) {
      return {
        previews: [],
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

test("either the caller or the page can cancel a native chunk fetch", async t => {
  const requests = [];
  t.mock.method(globalThis, "fetch", async (_url, options) => {
    requests.push(options);
    return { ok: true, json: async () => ({}) };
  });
  const caller = new AbortController();
  const firstPage = new AbortController();
  const secondPage = new AbortController();
  const { dataApi } = createPagePreview({
    fetchOptions: { signal: caller.signal, credentials: "include" },
  });
  await dataApi.fetchJson("chunk.json", firstPage.signal);
  await dataApi.fetchJson("chunk.json", secondPage.signal);
  assert.equal(requests[0].credentials, "include");
  firstPage.abort();
  assert.equal(requests[0].signal.aborted, true);
  assert.equal(requests[1].signal.aborted, false);
  caller.abort();
  assert.equal(requests[1].signal.aborted, true);
  assert.equal(secondPage.signal.aborted, false);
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
  const pending = page.dataApi.loadHtmlCacheEntry(key);
  options.fetchJson = url => url.endsWith("manifest.json") ? second.manifest : second.cache;
  const other = createPagePreview(options);
  const sameRequest = page.dataApi.loadHtmlCacheEntry(key);
  assert.equal((await other.dataApi.loadHtmlCacheEntry(key)).html, "<p>second</p>");
  finishBody(first.cache);
  assert.equal((await pending).html, "<p>first</p>");
  assert.equal((await sameRequest).html, "<p>first</p>");
  assert.equal((await page.dataApi.loadManifestEntry(key)).title, "first");
  assert.equal((await other.dataApi.loadManifestEntry(key)).title, "second");
  assert.equal(calls.length, 2);
});

for (const [method, data] of [
  ["loadManifestEntry", {previews: []}],
  ["loadHtmlCacheEntry", {entries: []}],
]) {
  test(method + " preserves a shared failure across a successful retry", async () => {
    let attempts = 0;
    const cause = {message: "offline"};
    const { dataApi } = createPagePreview({ fetchJson() {
      if (++attempts === 1) throw cause;
      return data;
    } });
    const first = dataApi[method]("alpha");
    const delayed = dataApi[method]("beta").catch(error => error);
    const failure = await first.catch(error => error);
    assert.equal(failure.message, "offline");
    assert.equal(failure.cause, cause);
    assert.equal(attempts, 1);
    assert.equal(await dataApi[method]("alpha"), null);
    assert.equal(await delayed, failure);
    assert.equal(await dataApi[method]("beta"), null);
    assert.equal(attempts, 2);
  });
}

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

test("manifest keys identify exactly one row", () => {
  const decode = (...previews) => decodeBlueprintManifestFile({previews});
  const entry = {key: "alpha"};
  assert.throws(() => decode(entry, {key: " alpha "}), /duplicate key alpha/);
  assert.throws(() => decode({key: "\u00a0"}), /missing key/);
  assert.equal(decode(entry).previews.get("alpha"), entry);
});

test("a direct preview lookup skips defaults and unrelated catalogs", async () => {
  const entry = {
    key: "alpha--statement",
    get sourceLocation() { assert.fail("unexpected source metadata read"); },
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
  assert.equal(dataApi.manifestEntries()[0], entry);
});
