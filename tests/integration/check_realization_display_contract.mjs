import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  createBlueprintDataApi, decodeBlueprintManifestFile,
} from "../../src/VersoBlueprint/Commands/preview-runtime-data.mjs";

const label = "n";
const prose = { node: label, origin: "P", format: "verso", role: "statement" };
const lean = { ...prose, format: "lean" };
const translation = { project: "P", name: "alignment" };
const refKey = { subject: { realization: { key: prose } }, name: "review" };
const requirement = {
  ref: { key: refKey, node: label, kind: "realization", subject: "verso.statement", declaration: "", link: "", claim: "", name: "review" },
  name: "review", kind: "review", declaration: "", validator: "", criterion: "alignment", reviewer: "reviewer",
  witness: "", status: "pending", localStatus: "pending", reviewOutOfDate: false, reasons: [],
  waitsOn: [], inCycle: false, evidence: [],
};
const display = {
  realizations: [{
    key: prose, system: null, planned: false, slug: "verso.statement", language: "verso", project: "P",
    role: "statement", declarations: [], documents: [], standing: "awaiting-review",
    requirements: [{ ...requirement }], reasons: [], checkedThrough: [],
  }],
  links: [{
    key: translation, coverageResult: null, correspondenceResult: "pending",
    name: "alignment", slug: "alignment", kind: "correspondence", standing: "awaiting-review", hasCorrespondenceContract: true,
    source: [{ key: prose, system: null, node: label, slug: "verso.statement", role: "target" }],
    target: [{ key: lean, system: "lean", node: label, slug: "lean.statement", role: "target" }],
    reviewers: [], requirements: [{
      ...requirement,
      ref: { ...requirement.ref, kind: "link", subject: translation.name,
        key: { ...refKey, subject: { translation: { key: translation } } } },
    }], reasons: [],
    claims: [{ name: "claim", interpretation: "The statements agree", assumptions: [],
      standing: "awaiting-review", reviewers: [], requirements: [{
        ...requirement,
        ref: { ...requirement.ref, kind: "claim", subject: translation.name, claim: "claim",
          key: { ...refKey, subject: { claim: { key: { translation, name: "claim" } } } } },
      }] }],
  }],
  views: [{ language: "verso", realizations: ["verso.statement"], standing: "awaiting-review", role: "", through: [] }],
  prerequisites: [{
    ...requirement, waitsOn: [requirement.ref],
    ref: { ...requirement.ref, kind: "declaration", subject: "lean.statement", declaration: "Checked",
      key: { ...refKey, subject: { declaration: { key: lean, object: {
        context: { project: "P", system: "lean" }, native: "Checked",
      } } } } },
  }],
};
const manifest = {
  vbpInternalSchemaVersion: 33,
  graphs: [], groups: [], previews: [], sourceDocuments: [], texPrelude: "",
  frontier: { uses: [], requirements: [], relations: [], actions: [], sourceDiagnostics: [] },
  nodes: [{
    label, primaryKey: null,
    bodyless: {
      label, authoredLabel: label, kind: "theorem", title: "Schema control", href: null,
      parent: null, parentTitle: null, owner: null, ownerDisplayName: null, ownerUrl: null, ownerImageUrl: null,
      issueUrl: null, prUrl: null, priority: null, effort: null, tags: [], statementUses: [], proofUses: [],
      uses: [], usedBy: [],
    },
    assessment: {
      statement: null, implementation: null, proof: null, axiomLike: false,
    },
    realizations: display,
  }],
};

const site = mkdtempSync(join(tmpdir(), "vbp-display-contract-"));
try {
  const dataDir = join(site, "-verso-data");
  mkdirSync(dataDir);
  function query(candidate) {
    writeFileSync(join(dataDir, "blueprint-manifest.json"), JSON.stringify(candidate));
    const result = spawnSync("./scripts/lean-low-priority", [".lake/build/bin/vbp", "query",
      "--site", site, "node-compact", label], { cwd: new URL("../../", import.meta.url), encoding: "utf8" });
    assert.ifError(result.error);
    return result;
  }
  for (const [coverageResult, correspondenceResult] of [[null, "pending"], ["blocked", "complete"], [null, null]]) {
    const candidate = structuredClone(manifest);
    Object.assign(candidate.nodes[0].realizations.links[0], { coverageResult, correspondenceResult });
    const result = query(candidate);
    assert.equal(result.status, 0, result.stderr);
    const compact = JSON.parse(result.stdout).status.proseCorrespondence;
    assert.equal(compact.hasVerifiedCorrespondence, correspondenceResult === "complete");
    assert.equal(compact.translations[0].coverageResult, coverageResult);
    assert.equal(compact.translations[0].correspondenceResult, correspondenceResult);
    const api = createBlueprintDataApi({ fetchJson: async () => candidate });
    assert.deepEqual((await api.loadManifestNode(label)).realizations, candidate.nodes[0].realizations);
  }

  const emptyDisplay = { realizations: [], links: [], views: [], prerequisites: [] };
  const emptyCandidate = structuredClone(manifest);
  emptyCandidate.nodes[0].realizations = structuredClone(emptyDisplay);
  const emptyResult = query(emptyCandidate);
  assert.equal(emptyResult.status, 0, emptyResult.stderr);
  const emptyApi = createBlueprintDataApi({ fetchJson: async () => emptyCandidate });
  assert.deepEqual((await emptyApi.loadManifestNode(label)).realizations, emptyDisplay);

  const invalidNodeCases = [
    ["omitted realizations", node => { delete node.realizations; }],
    ["null realizations", node => { node.realizations = null; }],
    ["incomplete view", node => { node.realizations.views = [{ standing: "complete" }]; }],
    ["missing view role", node => { delete node.realizations.views[0].role; }],
    ["missing view through", node => { delete node.realizations.views[0].through; }],
    ["non-string view realization slug", node => { node.realizations.views[0].realizations = [1]; }],
    ...([
      ["missing realization key", rows => { delete rows.realizations[0].key; }],
      ["malformed realization key", rows => { rows.realizations[0].key = []; }],
      ["missing requirement reference key", rows => { delete rows.realizations[0].requirements[0].ref.key; }],
      ["missing requirement reference node", rows => { delete rows.realizations[0].requirements[0].ref.node; }],
      ["invalid obligation subject", rows => { rows.prerequisites[0].ref.key.subject = { declaration: {} }; }],
      ["missing prerequisite reference key", rows => { delete rows.prerequisites[0].waitsOn[0].key; }],
      ["invalid realization standing", rows => { rows.realizations[0].standing = "pending"; }],
      ["missing link key", rows => { delete rows.links[0].key; }],
      ["missing source key", rows => { delete rows.links[0].source[0].key; }],
      ["missing target key", rows => { delete rows.links[0].target[0].key; }],
      ["invalid link standing", rows => { rows.links[0].standing = "pending"; }],
      ["invalid claim standing", rows => { rows.links[0].claims[0].standing = "pending"; }],
      ["invalid view standing", rows => { rows.views[0].standing = "pending"; }],
      ["invalid realization requirement status", rows => { rows.realizations[0].requirements[0].status = "waiting"; }],
      ["invalid claim requirement status", rows => { rows.links[0].claims[0].requirements[0].localStatus = []; }],
      ["invalid link requirement status", rows => { rows.links[0].requirements[0].status = 1; }],
      ["invalid prerequisite status", rows => { rows.prerequisites[0].localStatus = false; }],
      ...["coverageResult", "correspondenceResult"].flatMap(field => [
        [`tagged ${field}`, rows => { rows.links[0][field] = { complete: false }; }],
        [`omitted ${field}`, rows => { delete rows.links[0][field]; }],
      ]),
    ].map(([name, mutate]) => [name, node => mutate(node.realizations)])),
  ];
  for (const [name, mutate] of invalidNodeCases) {
    const candidate = structuredClone(manifest);
    mutate(candidate.nodes[0]);
    const result = query(candidate);
    assert.equal(result.status, 1, `${name}: ${result.stderr}`);
    assert.match(result.stderr, /could not decode Blueprint manifest/, name);
    assert.throws(() => decodeBlueprintManifestFile(candidate), /node n has invalid realizations display/, name);
    const api = createBlueprintDataApi({ fetchJson: async () => candidate });
    assert.equal(await api.loadManifestNode(label), null, name);
    assert.equal(api.readManifestStatus().state, "error", name);
    assert.match(api.readManifestStatus().lastError, /node n has invalid realizations display/, name);
  }

  const inherited = structuredClone(manifest);
  const link = inherited.nodes[0].realizations.links[0];
  delete link.correspondenceResult;
  Object.setPrototypeOf(link, { correspondenceResult: "complete" });
  assert.throws(() => decodeBlueprintManifestFile(inherited), /node n has invalid realizations display/);
  const inheritedRealizations = structuredClone(manifest);
  delete inheritedRealizations.nodes[0].realizations;
  Object.setPrototypeOf(inheritedRealizations.nodes[0], { realizations: emptyDisplay });
  assert.throws(() => decodeBlueprintManifestFile(inheritedRealizations), /node n has invalid realizations display/);
  const uncaptured = structuredClone(manifest);
  delete uncaptured.nodes[0].assessment;
  uncaptured.nodes[0].realizations.views[0].standing = "pending";
  assert.throws(() => decodeBlueprintManifestFile(uncaptured), /node n has invalid realizations display/);
  console.log(`Realization display contract: 4 valid and ${invalidNodeCases.length} invalid shared CLI/JS fixtures passed`);
} finally {
  rmSync(site, { recursive: true, force: true });
}
