import type {
  BlueprintGraphData,
  BlueprintGraphNode,
  BlueprintGraphNodeVisual,
} from "../../src/VersoBlueprint/blueprint-api-types.mjs";
import {
  getGraphData, type graphDataSchemaVersion, type proofStatuses, type statementStatuses,
} from "../../src/VersoBlueprint/blueprint-graph-core.mjs";

type Equal<A, B> = (<T>() => T extends A ? 1 : 2) extends (<T>() => T extends B ? 1 : 2) ? true : false;
type Assert<T extends true> = T;

// The integration test checks the runtime constants against Lean. Check that
// the types in the internal graph adapter describe those same constants.
type SchemaVersion = Assert<Equal<BlueprintGraphData["schemaVersion"], typeof graphDataSchemaVersion>>;
type StatementStatus = Assert<Equal<BlueprintGraphNode["statementStatus"], (typeof statementStatuses)[number]>>;
type ProofStatus = Assert<Equal<BlueprintGraphNode["proofStatus"], (typeof proofStatuses)[number]>>;
type GraphOmitsAssessment = Assert<Equal<Extract<keyof BlueprintGraphNode, "assessment">, never>>;

const visual: BlueprintGraphNodeVisual = {
  shape: "box", style: "filled", fillcolor: "#fff", color: "#000",
  penwidth: "1", fontcolor: "#000", peripheries: 1,
};

const graph = getGraphData(document);
if (graph) {
  const schemaVersion: typeof graphDataSchemaVersion = graph.schemaVersion;
  const legends: ("full" | "group")[] = graph.legends.map((legend) => legend.kind);
  const tooltip: string | null | undefined = graph.nodes[0]?.visual.tooltip;
  const stage: "statement" | "implementation" | "proof" | null | undefined = graph.nodes[0]?.actionableStage;
  const variant = graph.variants[0];
  const mapping: [string, string][] = variant.previewKeyByNodeId;
  const pack: boolean = variant.options.pack;
  void [visual, schemaVersion, legends, tooltip, stage, mapping, pack];
}
