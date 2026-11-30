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
      let label := s!"case_{nodes.size}"
      nodes := nodes.push {
        label := Name.mkSimple label
        title := label
        displayLabel := label
        visual := { fillcolor := "#fff" }
        assessment := some {
          hasNativeDeclarations := mask.testBit 0
          nativeStatementComplete := mask.testBit 1
          hasNativeBodyRequirement := mask.testBit 2
          nativeBodyComplete := mask.testBit 3
          statementDependenciesComplete := mask.testBit 4
          proofDependenciesComplete := mask.testBit 5
          proofRoleComplete } }
  let graph := ({ nodes } : Graph.GraphModel).finish "graph-contract" {}
  IO.FS.writeFile output <| (Json.mkObj [
    ("schema", PreviewManifest.schemaJson), ("graph", toJson graph)
  ]).compress
