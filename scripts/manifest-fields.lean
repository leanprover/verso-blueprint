import VersoBlueprint.PreviewManifest

/- Advisory manifest field inventory. Run with scripts/lean-low-priority lake lean scripts/manifest-fields.lean.
The schema traversal reports declarations. The small classification below records
the semantic decisions for the dependency pilot. Unclassified fields are visible. -/

open Lean Informal Informal.PreviewManifest

private def classify (field : Name) : String × String :=
  if field == ``NodeRow.label || field == ``Entry.key then ("key", "")
  else if field == ``Frontier.Layout.Work.uses then ("owned", "assessment")
  else if field == ``BlockMetadata.parent then ("owned", "group membership")
  else if field == ``BlockMetadata.statementUses || field == ``BlockMetadata.proofUses then
    ("projection", "frontier.uses by source and axis")
  else if field == ``Relation.GroupMetadata.label then ("key", "")
  else if field == ``NodeRow.primaryKey then ("owned", "primary resource selection")
  else if field == ``NodeRow.reference? then ("owned", "exceptional click destination")
  else if field == ``Contents.offsiteOrder then ("owned", "off-site positions in traversal")
  else if field == ``Entry.defaultPreview then ("owned", "popup selection")
  else ("unclassified", "")

run_meta do
  let fields ← schemaFieldSources
  IO.println "record\tkey\tdeclaration\trole\tsource"
  for (record, key, projection) in fields.qsort (fun a b =>
      if a.1 == b.1 then a.2.1 < b.2.1 else a.1.toString < b.1.toString) do
    let (role, source) := classify projection
    IO.println s!"{record}\t{key}\t{projection}\t{role}\t{source}"
