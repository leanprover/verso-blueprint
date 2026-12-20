import VersoBlueprint.PreviewManifest

/- Advisory manifest field inventory. Run with scripts/lean-low-priority lake lean scripts/manifest-fields.lean.
The schema traversal reports declarations. The small classification below records
the semantic decisions for the dependency pilot. Unclassified fields are visible. -/

open Lean Informal Informal.PreviewManifest

private def classify (field : Name) : String × String :=
  if field == ``NodeRow.label || field == ``Entry.key then ("key", "")
  else if field == ``Frontier.Work.uses then ("owned", "assessment")
  else if field == ``BlockMetadata.parent then ("owned", "group membership")
  else if field == ``BlockMetadata.statementUses || field == ``BlockMetadata.proofUses then
    ("projection", "frontier.uses by source and axis")
  else if field == ``NodeOccurrenceMetadata.uses || field == ``NodeOccurrenceMetadata.usedBy then
    ("derived", "visible forward and reverse dependencies")
  else if field == ``GroupRelation.entries then ("derived", "node parent links in site order")
  else if field == ``RelatedEntry.title || field == ``RelatedEntry.href || field == ``RelatedEntry.previewKey then
    ("projection", "target occurrence and default preview")
  else ("unclassified", "")

run_meta do
  let fields ← schemaFieldSources
  IO.println "record\tkey\tdeclaration\trole\tsource"
  for (record, key, projection) in fields.qsort (fun a b =>
      if a.1 == b.1 then a.2.1 < b.2.1 else a.1.toString < b.1.toString) do
    let (role, source) := classify projection
    IO.println s!"{record}\t{key}\t{projection}\t{role}\t{source}"
