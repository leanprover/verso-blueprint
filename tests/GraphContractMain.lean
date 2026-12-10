import VersoBlueprint.PreviewManifest

open Lean Informal

/-- Emit finalized graph rows covering every input to the status and actionability projections. -/
def main (args : List String) : IO Unit := do
  let [output] := args
    | throw <| IO.userError "Usage: GraphContractMain.lean OUTPUT.json"
  let proofRoles : Array (Option Bool) := #[none, some false, some true]
  let mut nodes : Array Graph.NodeData := #[]
  for mask in [0:64] do
    for proofRoleComplete in proofRoles do
      let assessment : Realizations.NodeAssessment := {
        hasNativeDeclarations := mask.testBit 0
        nativeStatementComplete := mask.testBit 1
        hasNativeBodyRequirement := mask.testBit 2
        nativeBodyComplete := mask.testBit 3
        statementDependenciesComplete := mask.testBit 4
        proofDependenciesComplete := mask.testBit 5
        proofRoleComplete }
      let label := s!"case_{nodes.size}"
      let (statementStatus, proofStatus) := Graph.statusesForAssessment assessment
      nodes := nodes.push {
        label := Name.mkSimple label, title := label, displayLabel := label
        visual := { fillcolor := "#fff" }
        statementStatus, proofStatus
        actionableStage := Graph.actionableStageForAssessment? assessment }
  let graph := toJson (({ nodes } : Graph.GraphModel).finish "graph-contract" {})
  let .ok (_ : Graph.GraphData) := fromJson? graph
    | throw <| IO.userError "Lean rejected its own assessment projections"
  let node := nodes[0]!
  let wireGraph := toJson (({ nodes := #[node] } : Graph.GraphModel).finish "wire-contract" {})
  let retiredNode := (toJson node).setObjVal! "assessment" (Json.mkObj [("details", .str "retired payload")])
  if (fromJson? (α := Graph.GraphData) (wireGraph.setObjVal! "nodes" (.arr #[retiredNode]))).isOk then
    throw <| IO.userError "Lean accepted a retired graph-node assessment"
  let statements : Array Graph.StatementStatus := #[.unassessed, .blocked, .ready, .formalized]
  let proofs : Array Graph.ProofStatus := #[.unassessed, .none, .incomplete, .formalized, .formalizedWithAncestors]
  let mut wireCases := #[]
  for statementStatus in statements do
    for proofStatus in proofs do
      for actionableStage in #[none, some "statement", some "proof", some "invalid"] do
        let raw := toJson { node with statementStatus, proofStatus, actionableStage }
        let accepted := (fromJson? (α := Graph.GraphData) (wireGraph.setObjVal! "nodes" (.arr #[raw]))).isOk
        wireCases := wireCases.push (Json.mkObj [("node", raw), ("accepted", toJson accepted)])
  IO.FS.writeFile output <| (Json.mkObj [
    ("schema", PreviewManifest.schemaJson), ("graph", graph),
    ("wireGraph", wireGraph), ("wireCases", toJson wireCases),
    ("assessment", toJson ({} : Realizations.NodeAssessment))
  ]).compress
