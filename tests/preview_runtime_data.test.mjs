import assert from "node:assert/strict";
import test from "node:test";
import { createPagePreview } from "../src/VersoBlueprint/Commands/page-ui-vir.mjs";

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
  assert.equal(dataApi.readManifestTexPrelude(), null);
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
  const pending = page.dataApi.loadFragments();
  options.fetchJson = url => url.endsWith("manifest.json") ? second.manifest : second.cache;
  const other = createPagePreview(options);
  const sameRequest = page.dataApi.loadFragments();
  assert.equal(pending, sameRequest);
  assert.equal(await other.dataApi.loadFragments(), second.cache.entries);
  finishBody(first.cache);
  assert.equal(await pending, first.cache.entries);
  assert.equal(await page.dataApi.loadManifest(), first.manifest.previews);
  assert.equal(await other.dataApi.loadManifest(), second.manifest.previews);
  assert.equal(calls.length, 2);
});

for (const [method, data] of [
  ["loadManifest", {previews: []}],
  ["loadFragments", {entries: []}],
]) {
  test(method + " preserves a shared failure across a successful retry", async () => {
    let attempts = 0;
    const cause = {message: "offline"};
    const { dataApi } = createPagePreview({ fetchJson() {
      if (++attempts === 1) throw cause;
      return data;
    } });
    const first = dataApi[method]();
    const delayed = dataApi[method]().catch(error => error);
    const failure = await first.catch(error => error);
    assert.equal(failure.message, "offline");
    assert.equal(failure.cause, cause);
    assert.equal(attempts, 1);
    assert.deepEqual(await dataApi[method](), []);
    assert.equal(await delayed, failure);
    assert.deepEqual(await dataApi[method](), []);
    assert.equal(attempts, 2);
  });
  test(method + " retries after an invalid envelope", async () => {
    let payload = {texPrelude: "unusable"};
    const { dataApi } = createPagePreview({ fetchJson: () => payload });
    await assert.rejects(dataApi[method](), /is missing .* array/);
    assert.equal(dataApi.readManifestTexPrelude(), null);
    payload = data;
    assert.deepEqual(await dataApi[method](), []);
  });
}

test("transport keeps both arrays intact and skips unrelated catalogs", async () => {
  const entry = {
    get key() { assert.fail("unexpected key read"); },
    get html() { assert.fail("unexpected fragment read"); },
    get sourceLocation() { assert.fail("unexpected source metadata read"); },
    get defaultPreview() { assert.fail("unexpected default validation"); },
  };
  const previews = [entry], entries = [entry];
  const { dataApi } = createPagePreview({
    fetchJson: async () => ({
      previews, entries,
      get groups() { assert.fail("unexpected group catalog read"); },
      get nodes() { assert.fail("unexpected node catalog read"); },
      get sourceDocuments() { assert.fail("unexpected source document catalog read"); },
    }),
  });
  assert.equal(await dataApi.loadManifest(), previews);
  assert.equal(await dataApi.loadFragments(), entries);
});
