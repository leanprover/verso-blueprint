import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  decodeGraphData, graphDataSchemaVersion, proofStatuses,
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
  const { schema, projections, wireGraph, wireCases, assessment } = JSON.parse(readFileSync(output, "utf8"));
  const defs = schema.$defs;
  assert.equal(defs["Informal.Graph.GraphData"].properties.schemaVersion.type, "integer");
  assert.equal(graphDataSchemaVersion, wireGraph.schemaVersion);
  assert.deepEqual([...statementStatuses].sort(), [...defs["Informal.Graph.StatementStatus"].enum].sort());
  assert.deepEqual([...proofStatuses].sort(), [...defs["Informal.Graph.ProofStatus"].enum].sort());

  const assessmentSchema = defs["Informal.Validation.NodeAssessment"];
  const graphNodeSchema = defs["Informal.Graph.NodeData"];
  assert.ok(graphNodeSchema.required.includes("actionableStage"));
  assert.ok(!Object.hasOwn(graphNodeSchema.properties, "assessment"));
  const singleNodeGraph = (node) => ({ ...wireGraph, nodes: [node] });
  assert.equal(projections.length, 8000);
  assert.equal(projections.filter(({ coherentPair }) => coherentPair).length, 6200);
  for (const { assessment: projectedAssessment, node, accepted } of projections) {
    // Check native projections against the emitted schema without shipping a second decoder.
    assert.deepEqual(Object.keys(projectedAssessment).sort(), [...assessmentSchema.required].sort());
    for (const [field, value] of Object.entries(projectedAssessment)) {
      const shape = assessmentSchema.properties[field];
      const alternatives = shape.anyOf ?? [shape];
      assert.ok(alternatives.some(alt =>
        alt.type === (value === null ? "null" : typeof value) && (!alt.enum || alt.enum.includes(value))
      ), `Invalid projection for ${field}: ${JSON.stringify(value)}`);
    }
    assert.ok(!Object.hasOwn(node, "assessment"));
    assert.equal(decodeGraphData(singleNodeGraph(node)) !== null, accepted,
      `JS disagrees with Lean for ${JSON.stringify(projectedAssessment)} at ${node.actionableStage}`);
  }
  assert.equal(wireCases.length, statementStatuses.length * proofStatuses.length * 5);
  assert.equal(wireCases.filter(({ accepted }) => accepted).length, 16);
  for (const { node, accepted } of wireCases) {
    assert.equal(decodeGraphData(singleNodeGraph(node)) !== null, accepted,
      `JS disagrees with Lean on ${node.statementStatus}/${node.proofStatus}/${node.actionableStage}`);
  }
  const [node] = wireGraph.nodes;
  const retiredAssessment = { assessment: { details: "retired payload" } };
  assert.equal(decodeGraphData(singleNodeGraph({ ...node, ...retiredAssessment })), null);
  assert.equal(decodeGraphData(singleNodeGraph(Object.assign(Object.create(retiredAssessment), node))), null);
  const { actionableStage: _actionableStage, ...missingStage } = node;
  assert.equal(decodeGraphData(singleNodeGraph(missingStage)), null);
  assert.equal(assessmentSchema.additionalProperties, false);
  assert.deepEqual(Object.keys(assessment).sort(), [...assessmentSchema.required].sort());
  assert.deepEqual(Object.keys(assessment).sort(), Object.keys(assessmentSchema.properties).sort());
  assert.equal(Object.prototype.hasOwnProperty.call(assessment, "details"), false,
    "Node assessment must omit retired details");
  assert.equal(decodeGraphData({ ...singleNodeGraph(node), schemaVersion: wireGraph.schemaVersion + 1 }), null);
  assert.equal(decodeGraphData(singleNodeGraph({ ...node, statementStatus: "mathlib" })), null);
  for (const warnings of [
    {}, { unknownRef: "false" }, { unknownRef: false, missingExternalDecl: false },
    { unknownRef: false, futureWarning: true },
    { unknownRef: false, unexpected: true },
  ]) {
    assert.equal(decodeGraphData(singleNodeGraph({ ...node, warnings })), null);
  }
  const inheritedWarnings = Object.assign(Object.create({ unknownRef: false }), { unexpected: 1 });
  assert.equal(decodeGraphData(singleNodeGraph({ ...node, warnings: inheritedWarnings })), null);
  const { warnings: _droppedWarnings, ...nodeWithoutOwnWarnings } = node;
  const inheritedWarningsField = Object.assign(
    Object.create({ warnings: { unknownRef: false } }),
    nodeWithoutOwnWarnings
  );
  assert.equal(decodeGraphData(singleNodeGraph(inheritedWarningsField)), null);
  const nonEnumWarnings = { futureWarning: true };
  Object.defineProperty(nonEnumWarnings, "unknownRef", { value: false, enumerable: false });
  assert.equal(decodeGraphData(singleNodeGraph({ ...node, warnings: nonEnumWarnings })), null);
  const nullProtoWarnings = Object.assign(Object.create(null), { unknownRef: false });
  assert.ok(decodeGraphData(singleNodeGraph({ ...node, warnings: nullProtoWarnings })));
  assert.ok(decodeGraphData(singleNodeGraph({ ...node, warnings: { unknownRef: true } })));
  console.log(`Graph contract: ${projections.length} Lean/JS projections and ${wireCases.length} Lean/JS wire cases passed`);
} finally {
  rmSync(tmp, { recursive: true, force: true });
}
