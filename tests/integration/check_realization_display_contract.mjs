import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
// `vbp` rejects other versions, so the fixture takes the current one from its Lean definition.
const [, schemaVersion] = readFileSync(
  new URL("../../src/VersoBlueprint/PreviewManifest/Data.lean", import.meta.url), "utf8",
).match(/^def manifestInternalSchemaVersion : Nat := (\d+)$/m);
const label = "n";
const prose = { node: label, origin: "P", format: "verso", role: "statement" };
const lean = { ...prose, format: "lean" };
const refKey = { subject: { realization: { key: prose } }, name: "review" };
const proofKey = { name: "expectedProof", subject: { realization: { key: { ...lean, role: "proof" } } } };
const check = {
  key: refKey, contract: { review: { criterion: "alignment", reviewer: "reviewer" } },
  status: "pending", localStatus: "pending", prerequisites: [], blockedBy: [],
  issues: [], evidence: [], ordinaryNative: false,
};
const missing = { status: "pending", codes: ["witness-unavailable"], blockedBy: [] };
const manifest = {
  vbpInternalSchemaVersion: Number(schemaVersion), offsiteOrder: [],
  completion: { blueprint: { satisfied: 1, total: 3 }, nodes: { satisfied: 0, total: 1 }, unassessedNodes: 0 },
  groups: [], tags: [], previews: [], realizationDocuments: [], sourceDocuments: [], texPrelude: "",
  frontier: {
    uses: [], actions: [], sourceDiagnostics: [],
    realizations: [{
      key: prose, system: null, planned: false, project: "P", declarations: [],
      documents: [{ name: "Notes", format: "verso", selection: "fixture", digest: null }],
      standing: "awaiting-review", required: [refKey], issues: [], witnesses: [],
    }],
    proofTargets: [{ key: proofKey, specifications: ["P.Preserves"] }],
    requirements: [{ ...check, key: proofKey, contract: "proofTarget", openCodes: missing.codes }, check],
    relations: [{
      spec: { authored: {
        project: "P", name: "alignment", kind: "correspondence", delivery: null,
        source: [{ realization: prose, role: "target" }], target: [{ realization: lean, role: "target" }],
      } },
      standing: "awaiting-review",
      required: [], issues: [], coverageResult: null,
      correspondenceResult: { status: "pending", openReasons: { codes: ["no-current-review"], blockedBy: [] } },
      claims: [{ name: "claim", interpretation: "The statements agree", assumptions: [],
        standing: "awaiting-review", required: [] }],
    }],
  },
  nodes: [{
    label, primaryKey: null,
    bodyless: {
      label, authoredLabel: label, kind: "theorem", title: "Schema control", href: null,
      parent: null, owner: null, ownerDisplayName: null, ownerUrl: null, ownerImageUrl: null,
      issueUrl: null, prUrl: null, priority: null, effort: null, tags: [], statementUses: [], proofUses: [],
    },
    completion: { satisfied: 1, total: 2 },
    assessment: {
      statement: null, implementation: null, proof: null, axiomLike: false,
    },
  }],
};

const site = mkdtempSync(join(tmpdir(), "vbp-display-contract-"));
try {
  const dataDir = join(site, "-verso-data");
  mkdirSync(dataDir);
  function query(candidate, args = ["node-compact", label]) {
    writeFileSync(join(dataDir, "blueprint-manifest.json"), JSON.stringify(candidate));
    const result = spawnSync("./scripts/lean-low-priority", [".lake/build/bin/vbp", "query",
      "--site", site, ...args], { cwd: new URL("../../", import.meta.url), encoding: "utf8" });
    assert.ifError(result.error);
    return result;
  }
  for (const [coverageResult, correspondenceResult] of [[null, "pending"], ["blocked", "complete"], [null, null]]) {
    const candidate = structuredClone(manifest);
    const row = candidate.frontier.relations[0];
    if (coverageResult) row.coverageResult = { status: coverageResult, openReasons: { codes: [], blockedBy: [] } };
    if (correspondenceResult === "complete") row.correspondenceResult = { status: correspondenceResult };
    if (!correspondenceResult) {
      row.correspondenceResult = null;
      candidate.completion.blueprint.total--;
    }
    const result = query(candidate);
    assert.equal(result.status, 0, result.stderr);
    const status = JSON.parse(result.stdout).status;
    assert.equal(status.completionState, "incomplete");
    assert.equal(status.nativeState, "prose-only");
    assert.deepEqual(status.completion, candidate.nodes[0].completion);
    const compact = status.proseCorrespondence;
    assert.deepEqual(status.proofTargets, [{
      key: proofKey, specifications: ["P.Preserves"], status: "pending",
    }]);
    assert.equal(compact.hasVerifiedCorrespondence, correspondenceResult === "complete");
    assert.equal(compact.translations[0].coverageResult, coverageResult);
    assert.equal(compact.translations[0].correspondenceResult, correspondenceResult);
  }

  // Both modes derive language views from the same stored facts.
  for (const full of [[], ["--full"]]) {
    const result = query(manifest, ["realizations", label, ...full]);
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(JSON.parse(result.stdout).realizations.views, [{
      language: "verso", realizations: ["verso.statement"], standing: "awaiting-review", role: "", through: [],
    }]);
  }

  const emptyCandidate = structuredClone(manifest);
  emptyCandidate.frontier.realizations = [];
  emptyCandidate.frontier.proofTargets = [];
  emptyCandidate.frontier.relations = [];
  emptyCandidate.completion.blueprint = { satisfied: 1, total: 2 };
  const emptyResult = query(emptyCandidate);
  assert.equal(emptyResult.status, 0, emptyResult.stderr);

  let validProgress = 0, invalidProgress = 0;
  function expectProgress(candidate, expected) {
    const result = query(candidate);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(JSON.parse(result.stdout).status.completionState, expected);
    validProgress++;
  }
  function rejectProgress(base, mutate) {
    const candidate = structuredClone(base);
    mutate(candidate, candidate.nodes[0]);
    const result = query(candidate);
    assert.equal(result.status, 1, JSON.stringify(candidate.completion));
    assert.match(result.stderr, /could not decode Blueprint manifest/);
    invalidProgress++;
  }

  // A checked native statement and an independent pending proof.
  const pending = structuredClone(manifest);
  pending.nodes[0].assessment.statement = "complete";
  expectProgress(pending, "incomplete");
  // A requirement can belong to a node that the site does not include.
  const hiddenOwner = structuredClone(emptyCandidate);
  hiddenOwner.nodes[0].assessment = hiddenOwner.nodes[0].completion = null;
  hiddenOwner.frontier.requirements[0].key.subject.realization.key.node = "hidden";
  expectProgress(hiddenOwner, "uncaptured");
  assert.equal(response(hiddenOwner, "prose-backlog").asOf, "captured-build");
  for (const extra of [null, { label: " " }, structuredClone(manifest.nodes[0])]) {
    const malformed = structuredClone(manifest);
    malformed.nodes.push(extra);
    assert.equal(query(malformed).status, 1);
  }

  // One complete and one incomplete node.
  const pair = structuredClone(emptyCandidate);
  const first = pair.nodes[0];
  Object.assign(first.assessment, { statement: "complete", proof: "unfinished" });
  const second = structuredClone(first);
  second.label = second.bodyless.label = second.bodyless.authoredLabel = "other";
  second.assessment.proof = "complete";
  second.completion = { satisfied: 2, total: 2 };
  pair.nodes.push(second);
  pair.frontier.relations = [];
  pair.completion.nodes = { satisfied: 1, total: 2 };
  pair.completion.blueprint = { satisfied: 3, total: 4 };
  expectProgress(pair, "incomplete");

  // A hidden node can own outstanding work, and some work belongs to the
  // blueprint alone.
  const hidden = structuredClone(manifest);
  hidden.frontier.openRealizations = [{ ...missing, key: { ...lean, node: "hidden" } }];
  hidden.completion.nodes = { satisfied: 1, total: 3 };
  hidden.completion.blueprint = { satisfied: 2, total: 5 };
  expectProgress(hidden, "incomplete");

  // A page boundary must neither hide project-only work nor assign the
  // correspondence to a node merely because that node is its target.
  function response(candidate, ...args) {
    const result = query(candidate, args);
    assert.equal(result.status, 0, result.stderr);
    return JSON.parse(result.stdout);
  }
  const firstPage = response(hidden, "outstanding", "--limit", "2");
  assert.equal(firstPage.nextOffset, 2);
  assert.equal(firstPage.outstandingCount, 3);
  const lastPage = response(hidden, "outstanding", "--offset", String(firstPage.nextOffset));
  assert.equal(lastPage.nextOffset, null);
  const requests = firstPage.outstanding.concat(lastPage.outstanding);
  assert.deepEqual(requests, response(hidden, "outstanding").outstanding);
  assert.equal(requests.find(row => row.kind === "realization").node, "hidden");
  const shared = requests.find(row => row.kind === "correspondence");
  assert.deepEqual(shared.targets, [lean]);
  assert.equal(shared.node, undefined);
  const local = response(hidden, "why-not-complete", label);
  assert.equal(local.scope, "node");
  assert.deepEqual(local.outstanding, requests.filter(row => row.node === label));
  assert.equal(local.outstanding.length, 1);
  assert.equal(local.outstanding[0].kind, "requirement");
  assert.deepEqual(local.outstanding[0].codes, ["witness-unavailable"]);
  assert.equal(local.outstanding[0].policySlot, undefined);

  // No action and no citation do not erase an independent proof target.
  for (const flags of [[], ["--full"]]) {
    const held = response(pending, "prose-backlog", ...flags);
    assert.equal(held.totalCount, 1);
    assert.equal(held.readyCount, 0);
    assert.deepEqual(held.entries[0].targetCandidates.map(t => t.readyToCreate), [false]);
    assert.deepEqual(response(pending, "prose-backlog", "--ready-only", ...flags).entries, []);
  }
  const twoTargets = structuredClone(manifest);
  twoTargets.frontier.actions = ["statement", "proof"].map(role => ({
    action: { createTarget: { target: { ...lean, role } } }, anchors: [prose],
  }));
  for (const flags of [[], ["--full"]]) {
    const backlog = response(twoTargets, "prose-backlog", "--ready-only", ...flags);
    assert.equal(backlog.readyCount, 1);
    assert.deepEqual(backlog.entries[0].targetCandidates.map(t => t.readyToCreate), [true, true]);
  }
  assert.equal(response(twoTargets, "stats").ready.createTarget, 1);
  // Mixed readiness: a ready statement with a blocked proof keeps the node in
  // the ready-only backlog, and only the statement may be dispatched.
  const mixed = structuredClone(manifest);
  mixed.frontier.actions = [twoTargets.frontier.actions[0]];
  const targetRole = candidate => Array.isArray(candidate.target) ? candidate.target[3] : candidate.target.role;
  for (const flags of [[], ["--full"]]) {
    const backlog = response(mixed, "prose-backlog", "--ready-only", ...flags);
    assert.equal(backlog.readyCount, 1);
    assert.deepEqual(backlog.entries[0].targetCandidates.map(t => [targetRole(t), t.readyToCreate]).sort(),
      [["proof", false], ["statement", true]]);
  }
  assert.equal(response(mixed, "stats").ready.createTarget, 1);
  const partial = structuredClone(pending);
  partial.frontier.actions = [twoTargets.frontier.actions[1]];
  const partialStats = response(partial, "stats");
  assert.equal(partialStats.proseOnlyCount, 0);
  assert.equal(partialStats.ready.createTarget, 1);

  // The same anchor can carry two distinct selected judgments. Only the
  // policy destination contributes them to a node's local counts.
  const delivery = structuredClone(manifest);
  const relation = delivery.frontier.relations[0];
  relation.spec.authored.kind = "formalization";
  relation.spec.authored.delivery = { slot: "statement", target: { node: label, origin: "P", format: "lean" } };
  relation.coverageResult = { status: "blocked", openReasons: { codes: ["missing-realization"], blockedBy: [] } };
  delivery.completion.blueprint.total = delivery.nodes[0].completion.total = 4;
  const judgments = response(delivery, "why-not-complete", label).outstanding;
  assert.equal(judgments.length, 3);
  assert.deepEqual(judgments.filter(row => row.policySlot === "statement").map(row => row.kind).sort(),
    ["correspondence", "coverage"]);
  assert.equal(judgments.find(row => row.kind === "coverage").status, "blocked");
  const generated = structuredClone(delivery);
  generated.frontier.relations[0].spec = { policy: {
    obligation: { kind: "formalization", source: prose, ...relation.spec.authored.delivery },
    roles: ["statement", "implementation"],
  } };
  const generatedReview = response(generated, "why-not-complete", label).outstanding
    .find(row => row.kind === "correspondence");
  assert.deepEqual(generatedReview.sources, [prose]);
  assert.deepEqual(generatedReview.targets, [lean, { ...lean, role: "implementation" }]);
  assert.equal(generatedReview.policySlot, "statement");
  const explicit = structuredClone(manifest);
  explicit.frontier.relations[0].spec.authored.kind = "formalization";
  const review = response(explicit, "outstanding").outstanding.find(row => row.kind === "correspondence");
  assert.equal(review.policySlot, undefined);
  assert.equal(review.node, undefined);

  // Expected review bindings exported on RequirementRow flow into outstanding
  // correspondence and realization items, preserving local issue codes.
  const withBinding = structuredClone(manifest);
  withBinding.frontier.requirements[1].binding = "vbp-binding-sha256-v6:fixture";
  withBinding.frontier.requirements[1].issues = [{ code: "review-not-accepted", message: "Mismatch" }];
  withBinding.frontier.relations[0].required = [refKey];
  withBinding.frontier.openRealizations = [{ ...missing, key: prose }];
  withBinding.completion.blueprint.total++;
  withBinding.nodes[0].completion.total++;
  const boundOut = response(withBinding, "outstanding").outstanding;
  const expectedReviewBindings = [{
    requirement: refKey, criterion: "alignment", reviewer: "reviewer",
    binding: "vbp-binding-sha256-v6:fixture",
    codes: ["review-not-accepted"],
  }];
  assert.deepEqual(boundOut.find(row => row.kind === "correspondence").reviewBindings, expectedReviewBindings);
  assert.deepEqual(boundOut.find(row => row.kind === "realization").reviewBindings, expectedReviewBindings);

  const unassessed = structuredClone(emptyCandidate);
  unassessed.frontier.relations = unassessed.frontier.requirements = [];
  unassessed.completion = { blueprint: { satisfied: 0, total: 0 }, nodes: { satisfied: 0, total: 0 }, unassessedNodes: 1 };
  unassessed.nodes[0].completion = { satisfied: 0, total: 0 };
  expectProgress(unassessed, "unassessed");
  const sourceOnly = structuredClone(unassessed);
  sourceOnly.nodes[0].assessment = sourceOnly.nodes[0].completion = sourceOnly.completion = null;
  expectProgress(sourceOnly, "uncaptured");
  assert.equal(response(sourceOnly, "outstanding").outstandingCount, null);
  assert.equal(response(unassessed, "outstanding").outstandingCount, 0);

  // Full queries read texts from the copied site's document store. The manifest must
  // locate each selected digest exactly once, and the located chunk must be there.
  const copy = structuredClone(manifest);
  const digest = createHash("sha256").update("").digest("hex");
  copy.frontier.realizations[0].documents[0].digest = digest;
  const full = ["realizations", label, "--full"];
  const chunkName = "documents-0-1.json";
  const locator = { chunkName, revision: "1", recordKey: digest, byteCount: 0 };
  for (const [locators, expected] of [
    [[], /missing realization document/],
    [[locator, locator], /duplicate or unreferenced realization document/],
    [[locator], new RegExp(chunkName)],
  ]) {
    copy.realizationDocuments = locators;
    const result = query(copy, full);
    assert.equal(result.status, 1);
    assert.equal(result.stdout, "");
    assert.match(result.stderr, expected);
  }
  // Listing the documents needs no chunk, so only the full answer failed above.
  const listed = query(copy, full.slice(0, 2));
  assert.equal(listed.status, 0, listed.stderr);
  assert.equal(JSON.parse(listed.stdout).realizations.realizations[0].documents[0].byteCount, 0);
  mkdirSync(join(dataDir, "documents"), { recursive: true });
  writeFileSync(join(dataDir, "documents", chunkName),
    JSON.stringify({ records: [{ fst: digest, snd: "" }] }));
  const restored = query(copy, full);
  assert.equal(restored.status, 0, restored.stderr);
  assert.equal(JSON.parse(restored.stdout).realizations.realizations[0].documents[0].text, "");

  // Copied sites must be able to supply exactly the work their pages advertise.
  rejectProgress(hidden, site => { site.completion.blueprint.total++; });
  rejectProgress(hidden, (_, row) => { row.completion.total++; });
  rejectProgress(hidden, site => {
    site.frontier.openRealizations.push(site.frontier.openRealizations[0]);
    site.completion.blueprint.total++;
  });
  for (const counts of [{ satisfied: -1, total: 2 }, { satisfied: "1", total: 2 }]) {
    rejectProgress(manifest, (_, row) => { row.completion = counts; });
  }
  const invalidRecords = [
    ["missing realization key", rows => { delete rows.realizations[0].key; }],
    ["invalid realization standing", rows => { rows.realizations[0].standing = "pending"; }],
    ["missing proof specifications", rows => { delete rows.proofTargets[0].specifications; }],
    ["invalid proof target", rows => { rows.proofTargets = [{}]; }],
    ["invalid contract", rows => { rows.requirements[0].contract = "bogus"; }],
    ["invalid blocker key", rows => { rows.requirements[0].blockedBy = [{}]; }],
    ["invalid local status", rows => { rows.requirements[0].localStatus = "waiting"; }],
    ["invalid review binding", rows => { rows.requirements[1].binding = 42; }],
    ["missing source role", rows => { delete rows.relations[0].spec.authored.source[0].role; }],
    ["missing endpoint", rows => { delete rows.relations[0].spec.authored.target[0].realization; }],
    ["invalid claim standing", rows => { rows.relations[0].claims[0].standing = "pending"; }],
    ["invalid claim membership", rows => { rows.relations[0].claims[0].required = [false]; }],
  ];
  for (const [name, mutate] of invalidRecords) {
    const candidate = structuredClone(manifest);
    mutate(candidate.frontier);
    const result = query(candidate);
    assert.equal(result.status, 1, `${name}: ${result.stderr}`);
    assert.match(result.stderr, /could not decode Blueprint manifest/, name);
  }
  console.log(`Realization display contract: ${5 + validProgress} valid and ${invalidRecords.length + invalidProgress + 2} invalid CLI fixtures passed`);
} finally {
  rmSync(site, { recursive: true, force: true });
}
