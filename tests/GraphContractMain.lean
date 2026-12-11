import VersoBlueprint.PreviewManifest

open Lean Informal Validation

/-- Emit the full assessment/stage projection matrix and independent graph wire tuples. -/
def main (args : List String) : IO Unit := do
  let [output] := args
    | throw <| IO.userError "Usage: GraphContractMain.lean OUTPUT.json"
  let node : Graph.NodeData := {
    label := `case, title := "Case", displayLabel := "Case", visual := { fillcolor := "#fff" } }
  let wireGraph := toJson (({ nodes := #[node] } : Graph.GraphModel).finish "wire-contract" {})
  let accepts (raw : Json) :=
    (fromJson? (α := Graph.GraphData) (wireGraph.setObjVal! "nodes" (.arr #[raw]))).isOk
  let retiredNode := (toJson node).setObjVal! "assessment" (Json.mkObj [("details", .str "retired payload")])
  if accepts retiredNode then
    throw <| IO.userError "Lean accepted a retired graph-node assessment"
  let standings := #[none] ++ Standing.all.map some
  let stages := #[none] ++ Frontier.actionableStages.map some
  let mut projections := #[]
  for statement in standings do
    for implementation in standings do
      for proof in standings do
        for axiomLike in #[false, true] do
          let assessment : NodeAssessment := { statement, implementation, proof, axiomLike }
          unless (fromJson? (α := NodeAssessment) (toJson assessment)).toOption == some assessment do
            throw <| IO.userError "Lean assessment failed to round-trip"
          for actionableStage in stages do
            let (statementStatus, proofStatus) := Graph.statusesForAssessment assessment actionableStage
            let raw := toJson { node with statementStatus, proofStatus, actionableStage }
            -- Projections are total, but a synthetic stage can contradict its
            -- assessment. Real frontier actions must name locally open roles.
            let coherentPair := match actionableStage with
              | none => true
              | some "statement" => statement.any (!·.isLocallyComplete)
              | some "implementation" => implementation.any (!·.isLocallyComplete)
              | some "proof" => proof.any (!·.isLocallyComplete)
              | _ => false
            let accepted := accepts raw
            if coherentPair && !accepted then
              throw <| IO.userError s!"Incoherent projection for {repr assessment}, {actionableStage}: {raw.compress}"
            unless (statementStatus == .unassessed) == (proofStatus == .unassessed) &&
                (proofStatus != .formalizedWithAncestors || statementStatus == .formalized) do
              throw <| IO.userError s!"Invalid status pair for {repr assessment}, {actionableStage}"
            projections := projections.push (Json.mkObj [
              ("assessment", toJson assessment), ("node", raw), ("coherentPair", toJson coherentPair),
              ("accepted", toJson accepted)])
  let statements : Array Graph.StatementStatus := #[.unassessed, .blocked, .ready, .formalized]
  let proofs : Array Graph.ProofStatus := #[.unassessed, .none, .incomplete, .formalized, .formalizedWithAncestors]
  let mut wireCases := #[]
  for statementStatus in statements do
    for proofStatus in proofs do
      for actionableStage in stages.push (some "invalid") do
        let raw := toJson { node with statementStatus, proofStatus, actionableStage }
        wireCases := wireCases.push (Json.mkObj [("node", raw), ("accepted", toJson (accepts raw))])
  IO.FS.writeFile output <| (Json.mkObj [
    ("schema", PreviewManifest.schemaJson), ("projections", toJson projections),
    ("wireGraph", wireGraph), ("wireCases", toJson wireCases),
    ("assessment", toJson ({} : NodeAssessment))
  ]).compress
