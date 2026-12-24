import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { spawnSync } from "node:child_process";

import { createBlueprintDataApi, decodeBlueprintManifestFile } from "../src/VersoBlueprint/Commands/preview-runtime-data.mjs";

const fixtureUrl = new URL("./fixtures/runtime-manifest-resolver.json", import.meta.url);
const fixture = JSON.parse(await readFile(fixtureUrl, "utf8"));
const [nativeBinary, campaignFlag, ...extra] = process.argv.slice(2);
assert.ok(nativeBinary, "the campaign requires the native oracle path");
assert.equal(extra.length, 0, "unexpected arguments");
assert.ok(campaignFlag === undefined || campaignFlag === "--emit-campaign", "unexpected campaign flag");

function nativeLookup(manifest, request) {
  const run = spawnSync(nativeBinary, [], {
    input: JSON.stringify({ abiVersion: fixture.abiVersion, manifest, requests: [request] }) + "\n",
    encoding: "utf8", maxBuffer: 8 * 1024 * 1024, timeout: 30000,
  });
  assert.ifError(run.error);
  assert.equal(run.status, 0, run.stderr);
  const output = JSON.parse(run.stdout);
  assert.equal(output.ok, true, output.error);
  return output.results[0];
}

const createData = manifest => createBlueprintDataApi({
  fetchJson(url) {
    if (!url.endsWith("blueprint-manifest.json")) {
      throw new Error(`unexpected fixture URL: ${url}`);
    }
    return Promise.resolve(manifest);
  }
});

function unavailableSourceLocation(message) {
  return { ok: false, location: null, error: message };
}

async function resolveRequest(data, request, manifest = fixture.manifest) {
  const value = request.value.trim();
  switch (request.kind) {
    case "preview": {
      const manifestEntry = value ? await data.loadManifestEntry(value) : null;
      return {
        ok: !!manifestEntry,
        key: value,
        reason: value ? (manifestEntry ? "" : "manifest-entry-missing") : "missing-key",
        manifestEntry,
        href: manifestEntry?.href || "",
        sourceLocation:
          manifestEntry?.sourceLocation || unavailableSourceLocation("preview key missing")
      };
    }
    case "label":
      // These policies now have one Lean authority. Static fixture expectations
      // guard semantics; Chromium compares the actual browser API to this oracle.
      return nativeLookup(manifest, request);
    default:
      throw new Error(`unsupported fixture request kind: ${request.kind}`);
  }
}

function snapshot(request, result) {
  const sourceLocation = result.sourceLocation || result.manifestEntry?.sourceLocation || null;
  return {
    id: request.id,
    kind: request.kind,
    ok: !!result.ok,
    key: result.key || "",
    reason: result.reason || "",
    label: Object.hasOwn(result, "label") ? result.label : null,
    facet: Object.hasOwn(result, "facet") ? result.facet : null,
    valueIdentity: result.manifestEntry?.key || "",
    href: result.href || "",
    sourceLocationOk: !!sourceLocation?.ok
  };
}

const actual = [];
const actualDomain = [];
const data = createData(fixture.manifest);
const nativeCases = [];
for (const request of fixture.requests) {
  const result = await resolveRequest(data, request);
  actualDomain.push(result);
  actual.push(snapshot(request, result));
}

assert.deepEqual(actual, fixture.expected);
nativeCases.push({ id: "baseline", manifest: fixture.manifest, requests: fixture.requests,
  expected: actual, domain: actualDomain });

for (const testCase of fixture.invalidCases) {
  const invalidData = createBlueprintDataApi({
    fetchJson() {
      return Promise.resolve(testCase.manifest);
    }
  });
  const manifest = await invalidData.loadManifest();
  const status = invalidData.readManifestStatus();
  assert.equal(manifest.size, 0, testCase.id);
  assert.equal(status.state, "error", testCase.id);
  assert.match(status.lastError, new RegExp(testCase.errorIncludes), testCase.id);
  nativeCases.push(testCase);
}

// Canonical defaults are checked on native production and reads. Direct
// browser loads of private generated data do not scan semantic fields.
nativeCases.push(...fixture.invalidDefaults);

for (const testCase of fixture.parityCases) {
  if (testCase.errorIncludes) {
    assert.throws(() => decodeBlueprintManifestFile(testCase.manifest),
      error => error.message.includes(testCase.errorIncludes), testCase.id);
    nativeCases.push(testCase);
    continue;
  }
  decodeBlueprintManifestFile(testCase.manifest);
  const caseData = createData(testCase.manifest);
  const expected = [];
  const domain = [];
  for (const request of testCase.requests) {
    const result = await resolveRequest(caseData, request, testCase.manifest);
    domain.push(result);
    expected.push(snapshot(request, result));
  }
  assert.equal(expected.length, testCase.expected.length, testCase.id);
  for (let i = 0; i < expected.length; i++) {
    for (const [key, value] of Object.entries(testCase.expected[i])) {
      assert.deepEqual(expected[i][key], value, `${testCase.id}: ${key}`);
    }
  }
  nativeCases.push({ ...testCase, expected, domain });
}

// Cover the complete ECMAScript trim set, plus characters trim must preserve.
const whitespace = [9, 10, 11, 12, 13, 32, 160, 5760,
  ...Array.from({ length: 11 }, (_, i) => 8192 + i), 8232, 8233, 8239, 8287, 12288, 65279];
for (const code of [...whitespace, 0, 133, 6158, 8203, 128512]) {
  const edge = String.fromCodePoint(code);
  const requests = [{ id: "label", kind: "label", value: edge + "alpha" + edge }];
  const domain = [await resolveRequest(data, requests[0])];
  const expected = [snapshot(requests[0], domain[0])];
  assert.equal(expected[0].ok, whitespace.includes(code), `trim U+${code.toString(16)}`);
  nativeCases.push({ id: `trim-${code}`, manifest: fixture.manifest, requests, expected, domain });
}

let campaign;
if (nativeBinary) {
  const inputs = nativeCases.map(testCase => JSON.stringify({
    abiVersion: fixture.abiVersion, manifest: testCase.manifest, requests: testCase.requests || []
  }));
  inputs.push("not json", JSON.stringify({ abiVersion: fixture.abiVersion + 1,
    manifest: fixture.manifest, requests: [] }));
  const input = inputs.join("\n") + "\n";
  const run = spawnSync(nativeBinary, [], {
    input, encoding: "utf8", maxBuffer: 8 * 1024 * 1024, timeout: 30000
  });
  assert.ifError(run.error);
  assert.equal(run.status, 0, run.stderr);
  const outputs = run.stdout.trim().split("\n").map(line => JSON.parse(line));
  assert.equal(outputs.length, inputs.length);
  for (let i = 0; i < nativeCases.length; i++) {
    const testCase = nativeCases[i], output = outputs[i];
    assert.equal(output.abiVersion, fixture.abiVersion, testCase.id);
    if (testCase.errorIncludes) {
      assert.equal(output.ok, false, testCase.id);
      assert.ok(output.error.includes(testCase.errorIncludes), `${testCase.id}: ${output.error}`);
      assert.deepEqual(output.results, [], testCase.id);
    } else {
      assert.equal(output.ok, true, `${testCase.id}: ${output.error}`);
      assert.equal(output.error, "", testCase.id);
      assert.deepEqual(output.results.map((result, j) => snapshot(testCase.requests[j], result)),
        testCase.expected, testCase.id);
      for (let j = 0; j < testCase.domain.length; j++) {
        assert.deepEqual(output.results[j].manifestEntry, testCase.domain[j].manifestEntry,
          `${testCase.id}: raw manifest entry`);
      }
    }
  }
  for (const output of outputs.slice(nativeCases.length)) {
    assert.equal(output.ok, false);
    assert.ok(output.error.length > 0);
    assert.deepEqual(output.results, []);
  }
  assert.equal(outputs.at(-1).error, `unsupported manifest resolver ABI version ${fixture.abiVersion + 1}`);
  campaign = inputs.map((input, i) => ({
    id: nativeCases[i]?.id || `invalid-envelope-${i - nativeCases.length}`,
    input, expected: outputs[i]
  }));
}
console.log(campaignFlag ? JSON.stringify(campaign) :
  `manifest resolver reference campaign verified (${nativeCases.length} cases)`);
