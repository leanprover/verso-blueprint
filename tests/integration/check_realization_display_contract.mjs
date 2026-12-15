import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
const label = "n";
const prose = { node: label, origin: "P", format: "verso", role: "statement" };
const lean = { ...prose, format: "lean" };
const translation = { project: "P", name: "alignment" };
const refKey = { subject: { realization: { key: prose } }, name: "review" };
const requirement = {
  ref: { key: refKey, node: label, kind: "realization", subject: "verso.statement", declaration: "", claim: "", name: "review" },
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
    name: "alignment", kind: "correspondence", standing: "awaiting-review", hasCorrespondenceContract: true,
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
  proofTargets: [{
    ...requirement, name: "expectedProof", kind: "proof", specifications: ["P.Preserves"],
    ref: { ...requirement.ref, name: "expectedProof", subject: "n/P/lean/proof",
      key: { name: "expectedProof", subject: { realization: { key: { ...lean, role: "proof" } } } } },
  }],
  prerequisites: [{
    ...requirement, waitsOn: [requirement.ref],
    ref: { ...requirement.ref, kind: "declaration", subject: "lean.statement", declaration: "Checked",
      key: { ...refKey, subject: { declaration: { key: lean, object: {
        context: { project: "P", system: "lean" }, native: "Checked",
      } } } } },
  }],
};
const missing = { status: "pending", codes: ["witness-unavailable"], blockedBy: [] };
const manifest = {
  vbpInternalSchemaVersion: 35,
  completion: { blueprint: { satisfied: 1, total: 3 }, nodes: { satisfied: 0, total: 1 }, unassessedNodes: 0 },
  graphs: [], groups: [], previews: [], sourceDocuments: [], texPrelude: "",
  frontier: {
    uses: [], actions: [], sourceDiagnostics: [],
    requirements: [{
      key: display.proofTargets[0].ref.key, status: "pending", prerequisites: [], ordinaryNative: false,
      openReasons: { codes: missing.codes, blockedBy: [] },
    }],
    relations: [{
      key: translation, kind: "correspondence", source: [prose], target: [lean], standing: "awaiting-review",
      openRequests: { correspondence: { ...missing, codes: ["no-current-review"] } },
    }],
  },
  nodes: [{
    label, primaryKey: null,
    bodyless: {
      label, authoredLabel: label, kind: "theorem", title: "Schema control", href: null,
      parent: null, parentTitle: null, owner: null, ownerDisplayName: null, ownerUrl: null, ownerImageUrl: null,
      issueUrl: null, prUrl: null, priority: null, effort: null, tags: [], statementUses: [], proofUses: [],
      uses: [], usedBy: [],
    },
    completion: { satisfied: 1, total: 2 },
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
  function query(candidate, args = ["node-compact", label]) {
    writeFileSync(join(dataDir, "blueprint-manifest.json"), JSON.stringify(candidate));
    const result = spawnSync("./scripts/lean-low-priority", [".lake/build/bin/vbp", "query",
      "--site", site, ...args], { cwd: new URL("../../", import.meta.url), encoding: "utf8" });
    assert.ifError(result.error);
    return result;
  }
  for (const [coverageResult, correspondenceResult] of [[null, "pending"], ["blocked", "complete"], [null, null]]) {
    const candidate = structuredClone(manifest);
    Object.assign(candidate.nodes[0].realizations.links[0], { coverageResult, correspondenceResult });
    const result = query(candidate);
    assert.equal(result.status, 0, result.stderr);
    const status = JSON.parse(result.stdout).status;
    assert.equal(status.state, "incomplete");
    assert.equal(status.nativeState, "prose-only");
    assert.deepEqual(status.completion, candidate.nodes[0].completion);
    const compact = status.proseCorrespondence;
    assert.deepEqual(status.proofTargets, [{
      key: display.proofTargets[0].ref.key, specifications: ["P.Preserves"], status: "pending",
    }]);
    assert.equal(compact.hasVerifiedCorrespondence, correspondenceResult === "complete");
    assert.equal(compact.translations[0].coverageResult, coverageResult);
    assert.equal(compact.translations[0].correspondenceResult, correspondenceResult);
  }

  const emptyDisplay = { realizations: [], links: [], views: [], proofTargets: [], prerequisites: [] };
  const emptyCandidate = structuredClone(manifest);
  emptyCandidate.nodes[0].realizations = structuredClone(emptyDisplay);
  const emptyResult = query(emptyCandidate);
  assert.equal(emptyResult.status, 0, emptyResult.stderr);

  let validProgress = 0, invalidProgress = 0;
  function expectProgress(candidate, expected) {
    const result = query(candidate);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(JSON.parse(result.stdout).status.state, expected);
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
  rejectProgress(pending, (_, row) => { row.realizations.proofTargets[0].status = "complete"; });
  rejectProgress(pending, (_, row) => { row.assessment = row.completion = null; });
  const falseOwner = structuredClone(emptyCandidate);
  falseOwner.nodes[0].assessment = falseOwner.nodes[0].completion = null;
  assert.match(query(falseOwner, ["outstanding"]).stderr, /Outstanding requests disagree/);
  const hiddenOwner = structuredClone(falseOwner);
  hiddenOwner.frontier.requirements[0].key.subject.realization.key.node = "hidden";
  expectProgress(hiddenOwner, "uncaptured");
  assert.equal(response(hiddenOwner, "prose-backlog").asOf, "captured-build");
  const wrongGoal = structuredClone(manifest);
  wrongGoal.nodes[0].realizations.proofTargets[0].ref.key = { ...refKey, name: "unrelated" };
  assert.match(query(wrongGoal).stderr, /Invalid proof target/);
  for (const extra of [null, { label: " " }, structuredClone(manifest.nodes[0])]) {
    const malformed = structuredClone(manifest);
    malformed.nodes.push(extra);
    assert.equal(query(malformed).status, 1);
  }
  rejectProgress(pending, (_, row) => { row.assessment.statement = "waiting"; });
  rejectProgress(pending, (_, row) => { row.completion = { satisfied: 0, total: 1 }; });

  // One complete and one incomplete node. Swapping their counts preserves
  // both project totals, but contradicts the unfinished native proof.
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
  rejectProgress(pair, ({ nodes }) => {
    [nodes[0].completion, nodes[1].completion] = [nodes[1].completion, nodes[0].completion];
  });
  rejectProgress(pair, ({ completion }) => { completion.blueprint = { satisfied: 2, total: 3 }; });
  rejectProgress(pair, candidate => {
    candidate.completion = null;
    for (const row of candidate.nodes) row.completion = null;
  });

  // Account for hidden nodes independently on each side. Leave room for
  // obligations that belong to the blueprint alone.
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
  assert.equal(response(twoTargets, "stats").readyProseCount, 1);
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
  assert.equal(response(mixed, "stats").readyProseCount, 1);
  const partial = structuredClone(pending);
  partial.frontier.actions = [twoTargets.frontier.actions[1]];
  const partialStats = response(partial, "stats");
  assert.equal(partialStats.proseOnlyCount, 0);
  assert.equal(partialStats.readyProseCount, 1);

  // The same anchor can carry two distinct selected judgments. Only the
  // policy destination contributes them to a node's local counts.
  const delivery = structuredClone(manifest);
  const relation = delivery.frontier.relations[0];
  relation.kind = "formalization";
  relation.openRequests.delivery = { slot: "statement", target: { node: label, origin: "P", format: "lean" } };
  relation.openRequests.coverage = { ...missing, status: "blocked", codes: ["missing-realization"] };
  delivery.completion.blueprint.total = delivery.nodes[0].completion.total = 4;
  const judgments = response(delivery, "why-not-complete", label).outstanding;
  assert.equal(judgments.length, 3);
  assert.deepEqual(judgments.filter(row => row.policySlot === "statement").map(row => row.kind).sort(),
    ["correspondence", "coverage"]);
  assert.equal(judgments.find(row => row.kind === "coverage").status, "blocked");
  // Attribute only a recorded delivery that matches the actual endpoints.
  // All these corruptions preserve the node and project counts.
  for (const mutate of [
    row => { row.openRequests.delivery.slot = "proof"; },
    row => { row.openRequests.delivery.target.origin = "Other"; },
    row => { row.kind = "correspondence"; },
    row => { row.source = []; },
    row => { row.source[0].node = "other"; },
    row => { row.source.push(prose); },
    row => { row.source[0].format = "lean"; },
  ]) {
    const invalid = structuredClone(delivery);
    mutate(invalid.frontier.relations[0]);
    assert.match(query(invalid).stderr, /Policy delivery disagrees/);
  }
  const explicit = structuredClone(manifest);
  explicit.frontier.relations[0].kind = "formalization";
  const review = response(explicit, "outstanding").outstanding.find(row => row.kind === "correspondence");
  assert.equal(review.policySlot, undefined);
  assert.equal(review.node, undefined);
  relation.kind = "proves";
  assert.match(query(delivery).stderr, /Invalid outstanding judgments/);

  rejectProgress(hidden, ({ completion }) => { completion.blueprint = { satisfied: 1, total: 5 }; });
  rejectProgress(hidden, ({ completion }) => { completion.blueprint = { satisfied: 2, total: 3 }; });
  rejectProgress(hidden, ({ completion }) => { completion.nodes = { satisfied: 9999, total: 10004 }; });
  rejectProgress(manifest, ({ completion }) => { completion.nodes = { satisfied: 1, total: 1 }; });

  const unassessed = structuredClone(emptyCandidate);
  unassessed.frontier.relations = unassessed.frontier.requirements = [];
  unassessed.completion = { blueprint: { satisfied: 0, total: 0 }, nodes: { satisfied: 0, total: 0 }, unassessedNodes: 1 };
  unassessed.nodes[0].completion = { satisfied: 0, total: 0 };
  expectProgress(unassessed, "unassessed");
  rejectProgress(unassessed, (_, row) => { row.assessment.proof = "complete"; });
  const sourceOnly = structuredClone(unassessed);
  sourceOnly.nodes[0].assessment = sourceOnly.nodes[0].completion = sourceOnly.completion = null;
  expectProgress(sourceOnly, "uncaptured");
  assert.equal(response(sourceOnly, "outstanding").outstandingCount, null);
  assert.equal(response(unassessed, "outstanding").outstandingCount, 0);
  rejectProgress(sourceOnly, (_, row) => { row.completion = { satisfied: 0, total: 0 }; });

  for (const counts of [null, { satisfied: 3, total: 2 }, { satisfied: 1, total: 1 },
      { satisfied: -1, total: 2 }, { satisfied: 0, total: 5 }]) {
    rejectProgress(manifest, (_, row) => { row.completion = counts; });
  }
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
      ["missing proof targets", rows => { delete rows.proofTargets; }],
      ["missing proof specifications", rows => { delete rows.proofTargets[0].specifications; }],
      ["invalid proof specification", rows => { rows.proofTargets[0].specifications = [false]; }],
      ["invalid proof targets", rows => { rows.proofTargets = [{}]; }],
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
  }
  console.log(`Realization display contract: ${4 + validProgress} valid and ${invalidNodeCases.length + invalidProgress} invalid CLI fixtures passed`);
} finally {
  rmSync(site, { recursive: true, force: true });
}
