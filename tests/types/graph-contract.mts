import type {
  BlueprintGraphData,
  BlueprintGraphNode,
  BlueprintManifestNode,
  BlueprintNodeAssessment,
} from "../../src/VersoBlueprint/blueprint-api-types.mjs";
import type {
  graphDataSchemaVersion, proofStatuses, statementStatuses,
} from "../../src/VersoBlueprint/blueprint-graph-core.mjs";

type Equal<A, B> = (<T>() => T extends A ? 1 : 2) extends (<T>() => T extends B ? 1 : 2) ? true : false;
type Assert<T extends true> = T;

// The integration test checks the runtime constants against Lean. Check that
// the types in the internal graph adapter describe those same constants.
type SchemaVersion = Assert<Equal<BlueprintGraphData["schemaVersion"], typeof graphDataSchemaVersion>>;
type StatementStatus = Assert<Equal<BlueprintGraphNode["statementStatus"], (typeof statementStatuses)[number]>>;
type ProofStatus = Assert<Equal<BlueprintGraphNode["proofStatus"], (typeof proofStatuses)[number]>>;
type GraphOmitsAssessment = Assert<Equal<Extract<keyof BlueprintGraphNode, "assessment">, never>>;
type ManifestAssessment = Assert<Equal<BlueprintManifestNode["assessment"], BlueprintNodeAssessment | null>>;

type AssessmentFields = Assert<Equal<keyof BlueprintNodeAssessment, "statement" | "implementation" | "proof" | "axiomLike">>;
