/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprintRuntime.BlockHeading
public import VersoBlueprint.Realizations.PreparedBlocks
public import Lean
public import VersoBlueprint.Data
public import VersoBlueprint.PreviewCache
public import VersoBlueprint.Source.Data
public import VersoBlueprint.Validation
public import VersoBlueprint.Realizations.Progress

public section

namespace Informal

open Lean

/-- Which broad numbering scheme should informal blocks use? -/
inductive NumberingMode where
  | sub
  | global
  | local
deriving Repr, Inhabited, BEq, FromJson, ToJson, Quote

/-- Which numbered ancestors should appear before the local sub-number? -/
inductive SubNumberingPrefix where
  | full
  | first
deriving Repr, Inhabited, BEq, FromJson, ToJson, Quote

/-- Which counter should be appended after the rendered sub-numbering prefix? -/
inductive SubNumberingCounter where
  | prefix
  | document
deriving Repr, Inhabited, BEq, FromJson, ToJson, Quote

def NumberingMode.parse? (raw : String) : Option NumberingMode :=
  match raw.trimAscii.toString.toLower with
  | "sub" | "chapter" | "section" | "subnumber" | "sub-number" => some .sub
  | "global" => some .global
  | "local" => some .local
  | _ => none

def SubNumberingPrefix.parse? (raw : String) : Option SubNumberingPrefix :=
  match raw.trimAscii.toString.toLower with
  | "full" | "path" | "section" | "sections" => some .full
  | "first" | "top" | "chapter" => some .first
  | _ => none

def SubNumberingCounter.parse? (raw : String) : Option SubNumberingCounter :=
  match raw.trimAscii.toString.toLower with
  | "prefix" | "section" | "sections" | "local" => some .prefix
  | "document" | "global" => some .document
  | _ => none

register_option verso.blueprint.numbering : String := {
  defValue := "sub"
  descr := "Numbering mode for blueprint informal blocks: `sub` (default; prefix according to sub-numbering options), `global`, or `local`"
}

register_option verso.blueprint.subNumberingPrefix : String := {
  defValue := "full"
  descr := "Prefix used by `verso.blueprint.numbering = sub`: `full` (default; full numbered part path) or `first` (first numbered ancestor)"
}

register_option verso.blueprint.subNumberingCounter : String := {
  defValue := "prefix"
  descr := "Counter used by `verso.blueprint.numbering = sub`: `prefix` (default; reset for each rendered prefix) or `document` (document-order count)"
}

def numberingMode (opts : Lean.Options) : NumberingMode :=
  match NumberingMode.parse? (verso.blueprint.numbering.get opts) with
  | some mode => mode
  | none => .sub

def subNumberingPrefix (opts : Lean.Options) : SubNumberingPrefix :=
  match SubNumberingPrefix.parse? (verso.blueprint.subNumberingPrefix.get opts) with
  | some mode => mode
  | none => .full

def subNumberingCounter (opts : Lean.Options) : SubNumberingCounter :=
  match SubNumberingCounter.parse? (verso.blueprint.subNumberingCounter.get opts) with
  | some mode => mode
  | none => .prefix

structure CodeDeclData where
  name : Name
  kind : Data.DeclarationKind
  commandIndex : Nat := 0
  weight : Nat := 1
  provedStatus : Data.ProvedStatus := .incomplete {}
  sourceLocation : Data.SourceLocationResult :=
    Data.SourceLocationResult.unavailable "inline Lean declaration source location unavailable"
deriving Repr, Inhabited, FromJson, ToJson, Quote

def CodeDeclData.ofLiterateDef (d : Data.LiterateDef)
    (sourceLocation : Data.SourceLocationResult :=
      Data.SourceLocationResult.unavailable "inline Lean declaration source location unavailable") :
    CodeDeclData :=
  {
    name := d.name
    kind := d.kind
    commandIndex := d.commandIndex
    weight := max d.commandLines 1
    provedStatus := d.provedStatus
    sourceLocation
  }

def CodeDeclData.ofLiterateThm (d : Data.LiterateThm)
    (sourceLocation : Data.SourceLocationResult :=
      Data.SourceLocationResult.unavailable "inline Lean declaration source location unavailable") :
    CodeDeclData :=
  {
    name := d.name
    kind := d.kind
    commandIndex := d.commandIndex
    weight := max d.commandLines 1
    provedStatus := d.provedStatus
    sourceLocation
  }

/-- Declaration facts independent of whether the document includes their code panels. -/
structure LiterateDeclarations where
  definedDefs : Array CodeDeclData := #[]
  definedTheorems : Array CodeDeclData := #[]
deriving Repr, Inhabited, FromJson, ToJson, Quote

def LiterateDeclarations.declarations (code : LiterateDeclarations) : Array CodeDeclData :=
  code.definedDefs ++ code.definedTheorems

def LiterateDeclarations.isEmpty (code : LiterateDeclarations) : Bool :=
  code.definedDefs.isEmpty && code.definedTheorems.isEmpty

def LiterateDeclarations.ofCodes (codes : Array Data.Code) : LiterateDeclarations := {
  definedDefs := codes.flatMap fun code => code.definedDefs.map CodeDeclData.ofLiterateDef
  definedTheorems := codes.flatMap fun code => code.definedTheorems.map CodeDeclData.ofLiterateThm
}

structure InlineCodeData extends LiterateDeclarations where
  /-- Source-module and source-position identity of this code block. -/
  blockId : Name
  label : Data.Label
  /-- Owning Lean module that elaborated this inline code block. -/
  sourceModule? : Option Name := none
  foldCodeBlock : Bool := false
  foldProofs : Bool := true
deriving Repr, Inhabited, FromJson, ToJson, Quote

def InlineCodeData.declarations (code : InlineCodeData) : Array CodeDeclData :=
  code.toLiterateDeclarations.declarations

/-- Refresh inline declaration statuses from the node's captured `LiterateDeclarations`
when available, so inline code blocks elaborated inside `module` chapters display
capture-time proof statuses instead of exported-import unverified placeholders. -/
def InlineCodeData.withCapturedStatuses (captured : LiterateDeclarations)
    (code : InlineCodeData) : InlineCodeData :=
  let refresh (pool : Array CodeDeclData) (decl : CodeDeclData) : CodeDeclData :=
    match pool.find? (·.name == decl.name) with
    | some found => { decl with provedStatus := found.provedStatus }
    | none => decl
  { code with
    definedDefs := code.definedDefs.map (refresh captured.definedDefs)
    definedTheorems := code.definedTheorems.map (refresh captured.definedTheorems) }

/-- The distinct literate blocks associated with one informal label, in document order. -/
abbrev InlineCodeBlocks := Array InlineCodeData

def InlineCodeBlocks.definedDefs (blocks : InlineCodeBlocks) : Array CodeDeclData :=
  blocks.flatMap (·.definedDefs)

def InlineCodeBlocks.definedTheorems (blocks : InlineCodeBlocks) : Array CodeDeclData :=
  blocks.flatMap (·.definedTheorems)

def InlineCodeBlocks.declarations (blocks : InlineCodeBlocks) : Array CodeDeclData :=
  blocks.flatMap (·.declarations)

def InlineCodeBlocks.literateDeclarations (blocks : InlineCodeBlocks) : LiterateDeclarations := {
  definedDefs := blocks.definedDefs
  definedTheorems := blocks.definedTheorems
}

/-- Each entry identifies an external declaration selected for checking in a
facet. A missing result records that the capture could not check it. -/
abbrev ExternalDeclarationChecks := Array (Name × Option Data.ProvedStatus)

/-- Semantic Lean associations. Visible panels and their preview identities live in traversal. -/
structure BlockCodeData where
  literateDeclarations : LiterateDeclarations := {}
  externalDecls : Array Data.ExternalRef := #[]
  externalChecks : ExternalDeclarationChecks := #[]
  /-- The declaration whose docstring this block shows as its statement, so its code
  panel need not repeat that docstring. -/
  adoptedDocstring : Option Name := none
deriving Repr, Inhabited, FromJson, ToJson, Quote

def BlockCodeData.displayExternalDecls (code : BlockCodeData) : Array Data.ExternalRef :=
  let checked := code.externalChecks.foldl (init := ({} : NameMap (Option Data.ProvedStatus)))
    fun checks (name, status) =>
      checks.insert name (Data.ExternalRef.mergeStatus (checks.getD name none) status)
  code.externalDecls.map fun decl =>
    if !decl.present then decl else
    match checked.get? decl.canonical with
    | none => decl
    | some status => { decl with provedStatus := some (status.getD (.incomplete {})) }

def BlockCodeData.isEmpty (code : BlockCodeData) : Bool :=
  code.literateDeclarations.isEmpty && code.externalDecls.isEmpty

/-- A panel's own declaration facts, for panel-local status and tooltips. -/
def BlockCodeData.ofInlineBlocks (blocks : InlineCodeBlocks) : BlockCodeData :=
  { literateDeclarations := blocks.literateDeclarations }

/-- Collect facts for the code previews included in a composite panel. -/
def BlockCodeData.append (left right : BlockCodeData) : BlockCodeData := {
  literateDeclarations := {
    definedDefs := left.literateDeclarations.definedDefs ++ right.literateDeclarations.definedDefs
    definedTheorems := left.literateDeclarations.definedTheorems ++ right.literateDeclarations.definedTheorems }
  externalDecls := left.externalDecls ++ right.externalDecls
  externalChecks := left.externalChecks ++ right.externalChecks
}

/-- Omit empty presentation inputs without selecting between association categories. -/
def BlockCodeData.nonempty? (code : BlockCodeData) : Option BlockCodeData :=
  if code.isEmpty then none else some code

/-- Prefer the inline display source when an external association names the same constant. -/
def BlockCodeData.summaryExternalDecls (code : BlockCodeData) : Array Data.ExternalRef :=
  let names := code.literateDeclarations.declarations.foldl
    (fun (names : NameSet) decl => names.insert decl.name.eraseMacroScopes) {}
  (Data.ExternalRef.mergeSnapshots #[] code.displayExternalDecls).filter fun decl =>
    !names.contains decl.canonical.eraseMacroScopes

/-- Canonical inline summary entries retain external and repeated inline status
observations even when the corresponding external display entry is omitted. -/
def BlockCodeData.summaryLiterateDeclarations (code : BlockCodeData) : LiterateDeclarations := Id.run do
  let observations := code.displayExternalDecls.filterMap
      (fun ref => ref.observedStatus.map (ref.canonical, ·)) ++
    code.literateDeclarations.declarations.map (fun decl => (decl.name, decl.provedStatus))
  let statuses := Data.ProvedStatus.indexByName observations
  let mut seen : NameSet := {}
  let mut definitions := #[]
  let mut theorems := #[]
  for decl in code.literateDeclarations.definedDefs do
    let name := decl.name.eraseMacroScopes
    unless seen.contains name do
      seen := seen.insert name
      definitions := definitions.push { decl with provedStatus := statuses.getD name decl.provedStatus }
  for decl in code.literateDeclarations.definedTheorems do
    let name := decl.name.eraseMacroScopes
    unless seen.contains name do
      seen := seen.insert name
      theorems := theorems.push { decl with provedStatus := statuses.getD name decl.provedStatus }
  return { definedDefs := definitions, definedTheorems := theorems }

/-- Shared semantic metadata; occurrence numbering, sources, and folding live separately. -/
structure BlockMetadata where
  /-- Canonical target label: informal label, Lean declaration name, citation label, or external-markup witness label. -/
  label : Data.Label
  /-- Parent/group label for this informal node, if any. -/
  parent : Option Data.Parent := none
  /-- Structured statement use metadata, preserving origin and intent tags. -/
  statementUses : Array Data.UseRef := #[]
  /-- Structured proof use metadata, preserving origin and intent tags. -/
  proofUses : Array Data.UseRef := #[]
  /-- Assigned owner identifier, if any. -/
  owner : Option Data.AuthorId := none
  /-- Resolved display name of the assigned owner, if available. -/
  ownerDisplayName : Option String := none
  /-- Link to the assigned owner, if available. -/
  ownerUrl : Option String := none
  /-- Image URL for the assigned owner, if available. -/
  ownerImageUrl : Option String := none
  /-- Normalized tags attached to this informal node. -/
  tags : Array String := #[]
  /-- Declared effort estimate for this informal node, if any. -/
  effort : Option String := none
  /-- Declared triage priority for this informal node, if any. -/
  priority : Option String := none
  /-- Pull request associated with this informal node, if any. -/
  prUrl : Option String := none
  /-- Tracking issue associated with this informal node, if any. -/
  issueUrl : Option String := none
deriving Inhabited, Repr, BEq, FromJson, ToJson, Quote

/--
The trailing path segment of an http(s) URL when it is all digits, as written.
The query and fragment are dropped first and the authority is never a segment,
so `https://host/issues/109#discussion` yields `109` and `https://109` yields
`none`. Renderers caption issue links with it; the manifest derives
`issueNumber` from it.
-/
def issueNumberSegment? (url : String) : Option String :=
  let noFragment := (url.splitOn "#").headD ""
  let noQuery := (noFragment.splitOn "?").headD ""
  let afterScheme :=
    match noQuery.splitOn "://" with
    | [_, rest] => rest
    | _ => noQuery
  match afterScheme.splitOn "/" with
  | _authority :: path =>
    match (path.filter (· != "")).getLast? with
    | some segment => if segment.all Char.isDigit then some segment else none
    | none => none
  | [] => none

/-- Source and presentation settings belonging to one document occurrence. -/
structure BlockPresentation where
  /-- Optional original-source provenance attached with directive-local metadata. -/
  sourceRef : Option Source.Ref := none
  /-- Source location for this rendered occurrence, ordinarily the user-written label token. -/
  sourceLocation : Data.SourceLocationResult :=
    Data.SourceLocationResult.unavailable "label source location unavailable"
  /-- Owning Lean module that elaborated this document occurrence. -/
  sourceModule? : Option Name := none
  foldProofBlock : Bool := false
  foldCodeBlock : Bool := false
  /-- Relation popups open on hover rather than on click
  (`verso.blueprint.relationPanels.openOnHover`). -/
  relationPanelsOpenOnHover : Bool := false
  /--
  Elaboration-assigned source-local count. Zero requests generated allocation.
  Traversal offsets authored counts only for preceding generated placements in
  the same source, reserving a fresh number if reordering causes a collision,
  before applying the configured numbering policy.
  -/
  count : Nat
  numberingMode : NumberingMode := .sub
  /-- Prefix policy for `numberingMode = .sub`. -/
  subNumberingPrefix : SubNumberingPrefix := .full
  /-- Counter policy for `numberingMode = .sub`. -/
  subNumberingCounter : SubNumberingCounter := .prefix
  /--
  Rendered part prefix assigned during traversal (for example `3`, `A`, or `1.3`).

  This is stored as `String` rather than `Manual.Numbering` because it is a
  render-facing cache: the upstream part numbering may be numeric or alphabetic,
  and all downstream consumers need here is the final display prefix that should
  appear in cross-page references and HTML labels.
  -/
  partPrefix : Option String := none
  /-- Document-order global index assigned during traversal. -/
  globalCount : Option Nat := none
deriving FromJson, ToJson, Quote

/-- A compiled document occurrence: identity and presentation, without copied node semantics. -/
structure BlockOccurrence extends BlockPresentation where
  label : Data.Label
  /-- Exact registration that supplied this directive's own prose, if any. -/
  bodySource : Option PreviewCache.BodySource := none
  role : OccurrenceRole := .authoredStatement
deriving FromJson, ToJson, Quote

def BlockOccurrence.isProof (occurrence : BlockOccurrence) : Bool :=
  occurrence.role.isProof

/-- The selected statement body. Compiled docstrings share the traversal store. -/
inductive StatementBlocksRef where
  | none
  | authored (prepared : Realizations.Capture.PreparedBlocks)
  | docstring (key : String)
deriving Inhabited, FromJson, ToJson

def StatementBlocksRef.resolve? (ref : StatementBlocksRef)
    (lookup : String → Option Realizations.Capture.PreparedBlocks) :
    Option Realizations.Capture.PreparedBlocks :=
  match ref with
  | .none => Option.none
  | .authored prepared => some prepared
  | .docstring key => lookup key

/-- A docstring adopted as the statement, shown because capture verified its bytes. -/
structure AdoptedStatement where
  /-- Selection key of the prepared docstring blocks. -/
  key : String
  /-- The declaration whose docstring is adopted. -/
  decl : Name
deriving Repr, Inhabited, BEq, FromJson, ToJson

/--
The shared node record used by capture, traversal, and manifest construction.
Traversal supplies the canonical occurrence; semantic metadata is captured once.
-/
structure RenderNode extends BlockMetadata where
  /-- Current captured realization assessment. `none` means this rendering
  projection has no captured snapshot; consumers must never infer completion
  from the legacy declaration display payload in that case. -/
  assessment : Option Validation.NodeAssessment := none
  /-- Requested work is independent of the native role summary. -/
  completion : Option Realizations.Assessment.Completion.Counts := none
  kind : Data.NodeKind := .lemma
  hasAuthoredStatement : Bool := false
  defaultStatement : StatementBlocksRef := .none
  /-- The verified adopted statement, if any. -/
  adoptedStatement : Option AdoptedStatement := none
  externalRefs : Array Data.ExternalRef := #[]
  proofExternalRefs : Array Data.ExternalRef := #[]
  statementExternalChecks : ExternalDeclarationChecks := #[]
  proofExternalChecks : ExternalDeclarationChecks := #[]
  literateDeclarations : LiterateDeclarations := {}
  initialCount : Nat := 0
  occurrence : Option BlockOccurrence := none
deriving FromJson, ToJson

/-- A resolved rendering view, assembled from a node and a document occurrence. -/
structure BlockData extends BlockMetadata, BlockPresentation where
  /-- Current captured realization assessment. `none` means this rendering
  projection has no captured snapshot; consumers must never infer completion
  from the legacy declaration display payload in that case. -/
  assessment : Option Validation.NodeAssessment := none
  /-- Requested work is independent of the native role summary. -/
  completion : Option Realizations.Assessment.Completion.Counts := none
  /-- Mathematical kind, independent of the rendered facet. -/
  kind : Data.NodeKind := .lemma
  role : OccurrenceRole := .authoredStatement
  codeData : Option BlockCodeData := none
deriving FromJson, ToJson

def BlockData.isProof (data : BlockData) : Bool :=
  data.role.isProof

/-- The declaration whose docstring this block shows as its statement. -/
def BlockData.shownAdoptedDocstring? (data : BlockData) : Option Name :=
  data.codeData.bind (·.adoptedDocstring)

/-- Explicit allow-list of public cross-reference metadata emitted into
`xref.json` for the find page. Intentionally does NOT extend
`BlockMetadata` or `BlockPresentation`, so build-machine paths
(`sourceLocation`), source refs, folding/numbering config, `codeData`,
`defaultStatement`, `adoptedStatement`, and internal occurrence roles cannot leak into
public cross-reference exports. -/
structure PublicXrefData where
  label : Data.Label
  kind : Data.NodeKind := .lemma
  facet : String := "statement"
  parent : Option Data.Label := none
  owner : Option Data.Label := none
  ownerDisplayName : Option String := none
  ownerUrl : Option String := none
  ownerImageUrl : Option String := none
  tags : Array String := #[]
  effort : Option String := none
  priority : Option String := none
  prUrl : Option String := none
  issueUrl : Option String := none
  count : Nat := 0
  partPrefix : Option String := none
  globalCount : Option Nat := none
  assessment : Option Validation.NodeAssessment := none
deriving FromJson, ToJson

def BlockData.toPublicXrefData (data : BlockData) : PublicXrefData := {
  label := data.label
  kind := data.kind
  facet := if data.isProof then "proof" else "statement"
  parent := data.parent
  owner := data.owner
  ownerDisplayName := data.ownerDisplayName
  ownerUrl := data.ownerUrl
  ownerImageUrl := data.ownerImageUrl
  tags := data.tags
  effort := data.effort
  priority := data.priority
  prUrl := data.prUrl
  issueUrl := data.issueUrl
  count := data.count
  partPrefix := data.partPrefix
  globalCount := data.globalCount
  assessment := data.assessment
}

/-- Match the same association selected by the facet's snapshot fold.
Look up checks through the association's realization and full declaration
identity before reducing the check to a name local to this facet. -/
private def externalChecksOn (node : Data.NodeInventory) (placement : Name)
    (acceptedStatuses : Std.HashMap (Realizations.RealizationKey × Realizations.ObjectKey) Data.ProvedStatus) :
    ExternalDeclarationChecks := Id.run do
  let mut selected : NameMap SourceData.NativeAssociation := {}
  for association in node.nativeAssociations do
    if association.placement == placement then
      let name := association.reference.canonical.eraseMacroScopes
      let previous := selected.get? name
      if previous.isNone || (association.reference.present && !previous.any (·.reference.present)) then
        selected := selected.insert name association
  return selected.toArray.map fun (name, association) =>
    let object : Realizations.ObjectKey := ⟨association.context, name.toString⟩
    let status := if association.reference.present then
      Validation.NativeLean.NativeRole.all.findSome? fun role =>
        acceptedStatuses.get? (association.keyFor role.toName, object)
      else some .missing
    (name, status)

private def docstringKey? (verified : Realizations.DocumentKey → Bool)
    (source : SourceData.SourceSelection) : Option String := do
  let key := source.selectedDocumentKey
  guard (verified key)
  return Realizations.Capture.docstringBlockKey key

private def selectDefaultStatement (node : Data.NodeInventory)
    (verified : Realizations.DocumentKey → Bool) : StatementBlocksRef :=
  if !node.hasAttributeAssociations then .none
  else if node.hasAuthoredStatementBody then
    ((node.authoredProseView `statement).map fun body =>
      StatementBlocksRef.authored (.ofBlocks body.blocks)).getD .none
  else
    let key := (node.defaultCuratedSource? `statement).bind (docstringKey? verified)
    (key.map StatementBlocksRef.docstring).getD .none

private def literateDeclarationsOf (node : Data.NodeInventory)
    (nativeChecks : Option (Std.HashMap (Realizations.RealizationKey × Realizations.ObjectKey) Data.ProvedStatus)) :
    LiterateDeclarations := Id.run do
  let statusFor (source : SourceData.SourceSelection) (name : Name) (original : Data.ProvedStatus) :
      Data.ProvedStatus :=
    match nativeChecks with
    | none => original
    | some accepted =>
      let object : Realizations.ObjectKey := ⟨source.context, name.eraseMacroScopes.toString⟩
      match Validation.NativeLean.NativeRole.all.findSome? fun role =>
          accepted.get? (source.destination.realization.keyFor role.toName, object) with
      | some captured => captured.preserveDirectRefCounts original
      | none => original
  let mut definedDefs := #[]
  let mut definedTheorems := #[]
  for source in node.sources do
    let .leanInline code := source.payload | continue
    for decl in code.definedDefs do
      let entry := CodeDeclData.ofLiterateDef decl
      definedDefs := definedDefs.push { entry with provedStatus := statusFor source decl.name entry.provedStatus }
    for decl in code.definedTheorems do
      let entry := CodeDeclData.ofLiterateThm decl
      definedTheorems := definedTheorems.push { entry with provedStatus := statusFor source decl.name entry.provedStatus }
  return { definedDefs, definedTheorems }

/-- Project a node using native statuses accepted by each association's realization. -/
def RenderNode.ofNode (label : Data.Label) (node : Data.NodeInventory)
    (author : Option Data.AuthorInfo := none)
    (assessment : Option Validation.NodeAssessment := none)
    (nativeChecks : Option (Std.HashMap (Realizations.RealizationKey × Realizations.ObjectKey) Data.ProvedStatus) :=
      none)
    (verifiedDocstring : Realizations.DocumentKey → Bool := fun _ => false)
    (usesOn : Name → Array Data.UseRef := node.usesOn) : RenderNode :=
  let adoption := node.adoptedStatement?
  {
    label
    kind := node.kind
    hasAuthoredStatement := node.hasAuthoredStatementBody
    defaultStatement := selectDefaultStatement node verifiedDocstring
    adoptedStatement := adoption.bind fun source => do
      let adopted ← source.adoption
      return { key := ← docstringKey? verifiedDocstring source, decl := adopted.canonical }
    initialCount := node.count
    externalRefs := node.nativeRefsOn `statement
    proofExternalRefs := node.nativeRefsOn `proof
    statementExternalChecks := (nativeChecks.map (externalChecksOn node `statement)).getD #[]
    proofExternalChecks := (nativeChecks.map (externalChecksOn node `proof)).getD #[]
    literateDeclarations := literateDeclarationsOf node nativeChecks
    parent := node.parent
    statementUses := usesOn `statement
    proofUses := usesOn `proof
    owner := node.owner
    ownerDisplayName := author.map (·.displayName)
    ownerUrl := author.bind (·.url)
    ownerImageUrl := author.bind (·.imageUrl)
    tags := node.tags
    effort := node.effort
    priority := node.priority
    prUrl := node.prUrl
    issueUrl := node.issueUrl
    assessment
  }

def BlockData.toOccurrence (data : BlockData) : BlockOccurrence := {
  label := data.label
  role := data.role
  toBlockPresentation := data.toBlockPresentation
}

def RenderNode.resolve (node : RenderNode) (occurrence : BlockOccurrence) : BlockData := {
  assessment := node.assessment
  completion := node.completion
  toBlockMetadata := node.toBlockMetadata
  kind := node.kind
  role := occurrence.role
  codeData := ({
    externalDecls := if occurrence.isProof then node.proofExternalRefs else node.externalRefs
    externalChecks := if occurrence.isProof then node.proofExternalChecks else node.statementExternalChecks
    literateDeclarations := if occurrence.isProof then {} else node.literateDeclarations
    adoptedDocstring := if occurrence.role == .adoptedStatement then
      node.adoptedStatement.map (·.decl) else none
  } : BlockCodeData).nonempty?
  toBlockPresentation := occurrence.toBlockPresentation
}

/-- Default statement occurrence role derived from the node's own provenance
(shared by `RenderNode.toBlockData` and `RenderingResolution.Facet.ofNode`). -/
def RenderNode.defaultStatementRole (node : RenderNode) : OccurrenceRole :=
  if node.adoptedStatement.isSome && !node.hasAuthoredStatement then
    .adoptedStatement
  else .authoredStatement

def RenderNode.toBlockData (node : RenderNode) : BlockData :=
  node.resolve (node.occurrence.getD {
    label := node.label
    count := node.initialCount
    role := node.defaultStatementRole
  })

/-- Whether this block's informal statement/proof shell should be collapsed. -/
def BlockData.foldInformalShell (data : BlockData) : Bool :=
  data.isProof && data.foldProofBlock

/-- Build a synthetic rendering node explicitly, without requiring a Lean environment. -/
def RenderNode.ofBlockData (data : BlockData) : RenderNode := {
  assessment := data.assessment
  completion := data.completion
  toBlockMetadata := data.toBlockMetadata
  kind := data.kind
  hasAuthoredStatement := data.role == .authoredStatement
  externalRefs := if data.isProof then #[] else data.codeData.map (·.externalDecls) |>.getD #[]
  proofExternalRefs := if data.isProof then data.codeData.map (·.externalDecls) |>.getD #[] else #[]
  statementExternalChecks := if data.isProof then #[] else data.codeData.map (·.externalChecks) |>.getD #[]
  proofExternalChecks := if data.isProof then data.codeData.map (·.externalChecks) |>.getD #[] else #[]
  literateDeclarations := if data.isProof then {} else data.codeData.map (·.literateDeclarations) |>.getD {}
  initialCount := data.count
  occurrence := some data.toOccurrence
}

/-- Resolved node identity for UI, with a number only when the document has an occurrence. -/
structure NodeDisplay where
  label : Data.Label
  kind : Data.NodeKind
  number? : Option String := none

/-- A proof shares the numbered heading of its statement. Only a document
occurrence supplies a number. -/
def NodeDisplay.numberedHeading? (display : NodeDisplay) : Option BlockHeading :=
  display.number?.map fun number => { caption := toString display.kind, displayLabel := number }

def NodeDisplay.title (display : NodeDisplay) : String :=
  display.numberedHeading?.map (·.title) |>.getD (display.label.toString (escape := false))

def NodeDisplay.proofTitle (display : NodeDisplay) : String :=
  s!"Proof of {display.title}"

def BlockData.statementDeps (data : BlockData) : Array Data.Label :=
  Data.UseRef.labels data.statementUses

/-- Adjacency card-join flags for `.bp_wrapper[data-bp-owner]` siblings with the same owner. -/
structure BlockPartJoin where
  continues : Bool := false
  joined : Bool := false
deriving Repr, Inhabited, BEq, FromJson, ToJson

def BlockPartJoin.isEmpty (join : BlockPartJoin) : Bool :=
  !join.continues && !join.joined

def BlockPartJoin.merge (a b : BlockPartJoin) : BlockPartJoin :=
  { continues := a.continues || b.continues, joined := a.joined || b.joined }

end Informal
