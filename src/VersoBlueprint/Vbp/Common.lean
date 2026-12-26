/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Std.Data.HashMap
public import VersoBlueprint.PreviewManifest

public section

namespace VersoBlueprint.Vbp

open Lean
open System

abbrev ManifestFile := Informal.PreviewManifest.File
abbrev Entry := Informal.PreviewManifest.Entry
abbrev RelatedEntry := Informal.PreviewManifest.RelatedEntry
abbrev GroupRelation := Informal.PreviewManifest.GroupRelation
abbrev NodeRow := Informal.PreviewManifest.NodeRow
abbrev NodeOccurrenceMetadata := Informal.PreviewManifest.NodeOccurrenceMetadata
abbrev ManifestIndex := Informal.PreviewManifest.Index

def defaultSite : FilePath := "_out" / "site"

def defaultOutput : FilePath := defaultSite

def apiStability : String := "unstable"

def responseJson (fields : List (String × Json)) : Json :=
  Json.mkObj (("apiStability", Json.str apiStability) :: fields)

private def isHtmlMultiDir (site : FilePath) : Bool :=
  match site.components.reverse.dropWhile (fun seg => seg.isEmpty || seg == ".") with
  | "html-multi" :: _ => true
  | _ => false

def htmlDirForSite (site : FilePath) : IO FilePath := do
  if ← (site / "-verso-data" / Informal.PreviewManifest.manifestFilename).pathExists then
    pure site
  else if ← (site / "html-multi" / "-verso-data" / Informal.PreviewManifest.manifestFilename).pathExists then
    pure (site / "html-multi")
  else if isHtmlMultiDir site then
    pure site
  else
    pure (site / "html-multi")

def formatSiteArtifactPath (path : FilePath) : IO String := do
  if path.isAbsolute then
    pure path.toString
  else
    let cwd ← IO.currentDir
    pure s!"{path} (resolved: {cwd / path})"

def dataDirForSite (site : FilePath) : IO FilePath := do
  pure ((← htmlDirForSite site) / "-verso-data")

def manifestPathForSite (site : FilePath) : IO FilePath := do
  pure ((← dataDirForSite site) / Informal.PreviewManifest.manifestFilename)

def htmlCachePathForSite (site : FilePath) : IO FilePath := do
  pure ((← dataDirForSite site) / Informal.PreviewManifest.htmlCacheFilename)

namespace Internal

/-- Only included nodes with captured assessments enter the native work queue. -/
def workQueueAssessment? (stageMap : NameMap String) (row : NodeRow) :
    Option (Informal.Validation.NodeAssessment × String) := do
  return (← row.assessment, ← stageMap.get? row.label)

def nameJson (name : Name) : Json :=
  Json.str (Informal.PreviewManifest.labelString name)

def optionStringJson : Option String → Json
  | none => Json.null
  | some value => Json.str value

def optionNameJson : Option Name → Json
  | none => Json.null
  | some value => nameJson value

def optionNatJson : Option Nat → Json
  | none => Json.null
  | some value => Json.num value

def stringArrayJson (values : Array String) : Json :=
  Json.arr (values.map Json.str)

def incrementCount (counts : Std.HashMap String Nat) (key : String) : Std.HashMap String Nat :=
  counts.insert key ((counts.getD key 0) + 1)

def countsJson (counts : Std.HashMap String Nat) : Json :=
  let pairs := counts.toArray.qsort (fun a b => a.1 < b.1)
  Json.mkObj (pairs.toList.map fun (key, count) => (key, Json.num count))

def kindString : Option Informal.Data.NodeKind → String
  | none => "unknown"
  | some kind => (toString kind).toLower

def allNodeKinds : List Informal.Data.NodeKind := [
  .definition, .proposition, .lemma, .theorem, .corollary
]

private theorem allNodeKinds_complete (kind : Informal.Data.NodeKind) :
    kind ∈ allNodeKinds := by
  cases kind <;> decide

def validNodeKinds : List String :=
  allNodeKinds.map (fun kind => kindString (some kind)) ++ [kindString none]

def useRefJson (useRef : Informal.Data.UseRef) : Json :=
  Json.mkObj [
    ("label", nameJson useRef.label),
    ("origin", Json.str (toString useRef.origin)),
    ("intent", Json.str (toString useRef.intent))
  ]

def relatedEntryJson (entry : RelatedEntry) : Json :=
  Json.mkObj [
    ("label", nameJson entry.label),
    ("title", Json.str entry.title),
    ("href", optionStringJson entry.href),
    ("previewKey", toJson entry.previewKey),
    ("dependencies", toJson entry.dependencies)
  ]

def groupRelationJson (group : GroupRelation) : Json :=
  Json.mkObj [
    ("label", nameJson group.label),
    ("title", Json.str group.title),
    ("declared", Json.bool group.declared),
    ("entries", Json.arr (group.entries.map relatedEntryJson))
  ]

def jsonField? (json : Json) (field : String) : Option Json :=
  (json.getObjVal? field).toOption

def jsonStringField? (json : Json) (field : String) : Option String :=
  (json.getObjValAs? String field).toOption

def jsonBoolField? (json : Json) (field : String) : Option Bool :=
  (json.getObjValAs? Bool field).toOption

def jsonArrayField? (json : Json) (field : String) : Option (Array Json) :=
  match jsonField? json field with
  | some (.arr values) => some values
  | _ => none

/-- One manifest node row paired with its resolved occurrence metadata and optional
primary entry, constructed once from `(index, row)` so summary builders cannot receive
mismatched metadata or stale override fields. -/
structure ResolvedNode where
  private mk ::
  row : NodeRow
  node : NodeOccurrenceMetadata
  entry : Option Entry

def resolveNode? (index : ManifestIndex) (row : NodeRow) : Option ResolvedNode := do
  let node ← index.nodeMetadata? row
  return { row, node, entry := index.primaryEntry? row }

private def occurrenceSummaryFields (index : ManifestIndex) (node : NodeOccurrenceMetadata)
    (entry : Option Entry) (title : String) (href? : Option String) :
    List (String × Json) := [
    ("key", optionStringJson (entry.map (·.key))),
    ("label", nameJson node.label),
    ("authoredLabel", Json.str node.authoredLabel),
    ("title", Json.str title),
    ("kind", toJson node.kind),
    ("facet", toJson (entry.map (·.facet))),
    ("href", optionStringJson href?),
    ("parent", optionNameJson node.parent),
    ("parentTitle", optionStringJson (index.parentTitle? node)),
    ("owner", optionNameJson node.owner),
    ("ownerDisplayName", optionStringJson node.ownerDisplayName),
    ("tags", stringArrayJson node.tags),
    ("priority", optionStringJson node.priority),
    ("effort", optionStringJson node.effort),
    ("prUrl", optionStringJson node.prUrl),
    ("issueUrl", optionStringJson node.issueUrl),
    ("issueNumber", optionNatJson (entry.bind (·.issueNumber))),
    ("leanCodePreviewKeys", stringArrayJson ((entry.map (·.leanCodePreviewKeys)).getD #[]))
  ]

/-- Full node summary for a resolved catalog row, resolving canonical `title` and `href`
from `resolved.row.reference?` internally so callers cannot supply mismatched inputs. -/
def nodeSummaryFields (index : ManifestIndex) (resolved : ResolvedNode) :
    List (String × Json) :=
  let (title, href?) := index.canonicalReferenceOf resolved.row resolved.node
  occurrenceSummaryFields index resolved.node resolved.entry title href?

/-- Full summary for an explicit facet `Entry` (such as `node.proof`), retaining
that facet resource's own title and anchor `href`. -/
def entrySummaryFields (index : ManifestIndex) (entry : Entry) : List (String × Json) :=
  occurrenceSummaryFields index entry.toNodeOccurrenceMetadata (some entry) entry.title entry.href

/-- Compact node summary for multi-node list queries (`labels`, `work-queue`,
`prose-backlog`, `metadata`, `search`, `code`), omitting unset triage fields,
redundant `authoredLabel` when equal to `label`, default `statement` facet,
and internal preview keys, while keeping canonical `title` and `href`. -/
def compactNodeSummaryFields (index : ManifestIndex) (resolved : ResolvedNode) :
    List (String × Json) :=
  let node := resolved.node
  let entry := resolved.entry
  let (title, href?) := index.canonicalReferenceOf resolved.row node
  let labelStr := Informal.PreviewManifest.labelString node.label
  let optField {α : Type} [ToJson α] (name : String) : Option α → List (String × Json)
    | some value => [(name, toJson value)]
    | none => []
  let optNameField (name : String) : Option Name → List (String × Json)
    | some value => [(name, nameJson value)]
    | none => []
  [("label", nameJson node.label)] ++
  (if !node.authoredLabel.isEmpty && node.authoredLabel != labelStr then
    [("authoredLabel", Json.str node.authoredLabel)] else []) ++
  [("title", Json.str title)] ++
  optField "kind" node.kind ++
  (match entry with
   | some e => if e.facet == .statement then [] else [("facet", toJson e.facet)]
   | none => []) ++
  optField "href" href? ++
  optNameField "parent" node.parent ++
  optField "parentTitle" (index.parentTitle? node) ++
  optNameField "owner" node.owner ++
  optField "ownerDisplayName" node.ownerDisplayName ++
  (if node.tags.isEmpty then [] else [("tags", stringArrayJson node.tags)]) ++
  optField "priority" node.priority ++
  optField "effort" node.effort ++
  optField "prUrl" node.prUrl ++
  optField "issueUrl" node.issueUrl ++
  optField "issueNumber" (entry.bind (·.issueNumber))

end Internal

end VersoBlueprint.Vbp
