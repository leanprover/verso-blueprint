import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  decodeGraphData, graphDataSchemaVersion, isAssessmentSummary, isNodeAssessment, proofStatuses,
  statementStatuses,
} from "../../src/VersoBlueprint/blueprint-graph-core.mjs";

const tmp = mkdtempSync(join(tmpdir(), "vbp-graph-contract-"));
try {
  const fixture = "tests/GraphContractMain.lean";
  const output = join(tmp, "graph-contract.json");
  execFileSync("./scripts/lean-low-priority", ["lake", "lean", fixture, "--", "--run", fixture, output], {
    cwd: new URL("../../", import.meta.url),
    stdio: "inherit",
  });
  const { schema, graph } = JSON.parse(readFileSync(output, "utf8"));
  const defs = schema.$defs;
  assert.equal(defs["Informal.Graph.GraphData"].properties.schemaVersion.type, "integer");
  assert.equal(graphDataSchemaVersion, graph.schemaVersion);
  assert.deepEqual([...statementStatuses].sort(), [...defs["Informal.Graph.StatementStatus"].enum].sort());
  assert.deepEqual([...proofStatuses].sort(), [...defs["Informal.Graph.ProofStatus"].enum].sort());

  assert.equal(graph.nodes.length, 192);
  assert.equal(new Set(graph.nodes.map((node) => JSON.stringify(node.assessment))).size, 192);
  assert.ok(decodeGraphData(graph), "JS rejected the finalized Lean graph");
  const singleNodeGraph = (node) => ({ ...graph, nodes: [node] });
  for (const node of graph.nodes) {
    const valid = singleNodeGraph(node);
    assert.ok(decodeGraphData(valid), `JS rejected Lean projection for ${node.label}`);
    for (const [field, choices] of [
      ["statementStatus", statementStatuses],
      ["proofStatus", proofStatuses],
      ["actionableStage", [null, "statement", "proof"]],
    ]) {
      for (const choice of choices) {
        assert.equal(decodeGraphData(singleNodeGraph({ ...node, [field]: choice })) !== null,
          choice === node[field], `JS disagrees on ${node.label}.${field} = ${choice}`);
      }
    }
  }

  const node = graph.nodes[0];
  const summarySchema = defs["Informal.Realizations.AssessmentSummary"];
  assert.equal(summarySchema.additionalProperties, false);
  assert.deepEqual(Object.keys(node.assessment).sort(), [...summarySchema.required].sort());
  assert.deepEqual(Object.keys(node.assessment).sort(), Object.keys(summarySchema.properties).sort());
  assert.equal(Object.prototype.hasOwnProperty.call(node.assessment, "details"), false,
    "Graph node assessment summary must omit details");
  const sampleMatchesSchema = (shape, type, sample) => {
    const alternatives = shape.anyOf ?? [shape];
    return alternatives.some((alternative) => {
      if (alternative.type !== type) return false;
      if (typeof alternative.minimum === "number" && typeof sample === "number") {
        return sample >= alternative.minimum;
      }
      return true;
    });
  };
  const sampleValues = [
    ["boolean", false], ["integer", 0], ["integer", -1], ["number", 1.5], ["string", "invalid"],
    ["object", { example: true }], ["array", []], ["null", null],
  ];
  for (const [field, shape] of Object.entries(summarySchema.properties)) {
    const missing = { ...node.assessment };
    delete missing[field];
    assert.equal(isAssessmentSummary(missing), false, `JS accepts missing summary.${field}`);
    assert.equal(isAssessmentSummary({ ...missing, unexpected: null }), false,
      `JS accepts an unexpected field in place of summary.${field}`);
    for (const [type, sample] of sampleValues) {
      assert.equal(isAssessmentSummary({ ...node.assessment, [field]: sample }),
        sampleMatchesSchema(shape, type, sample),
        `JS disagrees with the schema on summary.${field} = ${JSON.stringify(sample)}`);
    }
  }
  assert.equal(summarySchema.properties.selectedLeanUseCount.minimum, 0);
  assert.equal(isAssessmentSummary({ ...node.assessment, unexpected: null }), false);
  assert.equal(isAssessmentSummary({ ...node.assessment, details: null }), false);
  assert.equal(isAssessmentSummary({ ...node.assessment, details: { example: true } }), false);
  assert.equal(
    decodeGraphData(singleNodeGraph({
      ...node,
      assessment: { ...node.assessment, details: null },
    })),
    null,
    "JS must reject null assessment.details on finalized graph nodes",
  );
  assert.equal(
    decodeGraphData(singleNodeGraph({
      ...node,
      assessment: { ...node.assessment, details: { example: true } },
    })),
    null,
    "JS must reject non-null assessment.details on finalized graph nodes",
  );

  const fullAssessment = { ...node.assessment, details: null };
  const assessmentSchema = defs["Informal.Realizations.NodeAssessment"];
  assert.equal(assessmentSchema.additionalProperties, false);
  assert.deepEqual(Object.keys(fullAssessment).sort(), [...assessmentSchema.required].sort());
  assert.deepEqual(Object.keys(fullAssessment).sort(), Object.keys(assessmentSchema.properties).sort());
  for (const [field, shape] of Object.entries(assessmentSchema.properties)) {
    const missing = { ...fullAssessment };
    delete missing[field];
    assert.equal(isNodeAssessment(missing), false, `JS accepts missing assessment.${field}`);
    assert.equal(isNodeAssessment({ ...missing, unexpected: null }), false,
      `JS accepts an unexpected field in place of assessment.${field}`);
    for (const [type, sample] of sampleValues) {
      assert.equal(isNodeAssessment({ ...fullAssessment, [field]: sample }),
        sampleMatchesSchema(shape, type, sample),
        `JS disagrees with the schema on assessment.${field} = ${JSON.stringify(sample)}`);
    }
  }
  assert.equal(assessmentSchema.properties.selectedLeanUseCount.minimum, 0);
  assert.equal(isNodeAssessment({ ...fullAssessment, unexpected: null }), false);
  assert.equal(decodeGraphData({ ...singleNodeGraph(node), schemaVersion: graph.schemaVersion + 1 }), null);
  assert.equal(decodeGraphData(singleNodeGraph({ ...node, statementStatus: "mathlib" })), null);
  for (const warnings of [
    {}, { unknownRef: "false" }, { unknownRef: false, missingExternalDecl: false },
    { unknownRef: false, futureWarning: true },
    { unknownRef: false, unexpected: true },
  ]) {
    assert.equal(decodeGraphData(singleNodeGraph({ ...node, warnings })), null);
  }
  const missingProofRole = { ...node.assessment };
  delete missingProofRole.proofRoleComplete;
  const inheritedSummary = Object.assign(
    Object.create({ proofRoleComplete: null }),
    missingProofRole,
    { unexpected: 1 }
  );
  assert.equal(isAssessmentSummary(inheritedSummary), false);
  assert.equal(decodeGraphData(singleNodeGraph({ ...node, assessment: inheritedSummary })), null);
  const inheritedAssessment = Object.assign(
    Object.create({ proofRoleComplete: null }),
    missingProofRole,
    { details: null, unexpected: 1 }
  );
  assert.equal(isNodeAssessment(inheritedAssessment), false);
  const inheritedWarnings = Object.assign(Object.create({ unknownRef: false }), { unexpected: 1 });
  assert.equal(decodeGraphData(singleNodeGraph({ ...node, warnings: inheritedWarnings })), null);
  const { warnings: _droppedWarnings, ...nodeWithoutOwnWarnings } = node;
  const inheritedWarningsField = Object.assign(
    Object.create({ warnings: { unknownRef: false } }),
    nodeWithoutOwnWarnings
  );
  assert.equal(decodeGraphData(singleNodeGraph(inheritedWarningsField)), null);
  const nonEnumSummary = { ...node.assessment, displayLabel: "extra" };
  delete nonEnumSummary.proofRoleComplete;
  Object.defineProperty(nonEnumSummary, "proofRoleComplete", { value: null, enumerable: false });
  assert.equal(isAssessmentSummary(nonEnumSummary), false);
  assert.equal(decodeGraphData(singleNodeGraph({ ...node, assessment: nonEnumSummary })), null);
  const nonEnumAssessment = { ...fullAssessment, displayLabel: "extra" };
  delete nonEnumAssessment.details;
  Object.defineProperty(nonEnumAssessment, "details", { value: null, enumerable: false });
  assert.equal(isNodeAssessment(nonEnumAssessment), false);
  const nonEnumWarnings = { futureWarning: true };
  Object.defineProperty(nonEnumWarnings, "unknownRef", { value: false, enumerable: false });
  assert.equal(decodeGraphData(singleNodeGraph({ ...node, warnings: nonEnumWarnings })), null);
  const nullProtoSummary = Object.assign(Object.create(null), node.assessment);
  const nullProtoAssessment = Object.assign(Object.create(null), fullAssessment);
  const nullProtoWarnings = Object.assign(Object.create(null), { unknownRef: false });
  assert.equal(isAssessmentSummary(nullProtoSummary), true);
  assert.equal(isNodeAssessment(nullProtoAssessment), true);
  assert.ok(decodeGraphData(singleNodeGraph({
    ...node,
    assessment: nullProtoSummary,
    warnings: nullProtoWarnings,
  })));
  assert.ok(decodeGraphData(singleNodeGraph({ ...node, warnings: { unknownRef: true } })));
  console.log(`Graph contract: schema fields, status choices, and ${graph.nodes.length} Lean/browser projections passed`);
} finally {
  rmSync(tmp, { recursive: true, force: true });
}
