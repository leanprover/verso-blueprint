/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.DeclSnippet.Data
public meta import Lean
public meta import Verso
public meta import VersoManual
public meta import SubVerso.Highlighting.Export
public meta import VersoBlueprintRuntime.DeclSnippet
public meta import VersoBlueprint.DeclSnippet.Data
public meta import VersoBlueprint.Docstring.Manual
public meta import VersoBlueprint.ExternalDeclRender

public meta section

namespace Informal.DeclSnippet

open Lean Meta
open SubVerso.Highlighting
open VersoBlueprint.DeclSnippet

private def declKindOfConstantKind : ConstantKind → DeclKind
  | .thm => .«theorem»
  | .defn => .«def»
  | .opaque => .«opaque»
  | .axiom => .«axiom»
  | .induct => .«inductive»
  | .ctor => .ctor
  | .recursor => .recursor
  | .quot => .primitive

private def declKindOfDeclType (cinfo : ConstantInfo) :
    Verso.Genre.Manual.Block.Docstring.DeclType → DeclKind
  | .theorem => .«theorem»
  | .axiom _ => .«axiom»
  | .opaque _ => .«opaque»
  | .def _ =>
    match cinfo with
    | .defnInfo defn => if defn.hints.isAbbrev then .«abbrev» else .«def»
    | _ => .«def»
  | .structure true .. => .«class»
  | .structure false .. => .«structure»
  | .inductive .. => .«inductive»
  | .ctor .. => .ctor
  | .recursor _ => .recursor
  | .quotPrim _ => .primitive
  | .other =>
    match cinfo with
    | .defnInfo defn => if defn.hints.isAbbrev then .«abbrev» else .«def»
    | _ => .«def»

private def visibilityOfDocstring : Verso.Genre.Manual.Block.Docstring.Visibility → Visibility
  | .public => .«public»
  | .private => .«private»
  | .protected => .«protected»

private def visibilityOfDecl (env : Environment) (decl : Name) : Visibility :=
  if isPrivateName decl then .«private»
  else if isProtected env decl then .«protected»
  else .«public»

private def modifiersOfDecl (env : Environment) (decl : Name) (cinfo : ConstantInfo) :
    Array DeclModifier := Id.run do
  let mut mods : Array DeclModifier := #[]
  match cinfo with
  | .defnInfo d =>
    match d.safety with
    | .unsafe => mods := mods.push .«unsafe»
    | .partial => mods := mods.push .«partial»
    | .safe => pure ()
  | .opaqueInfo o => if o.isUnsafe then mods := mods.push .«unsafe»
  | .axiomInfo a => if a.isUnsafe then mods := mods.push .«unsafe»
  | .inductInfo i => if i.isUnsafe then mods := mods.push .«unsafe»
  | .ctorInfo c => if c.isUnsafe then mods := mods.push .«unsafe»
  | .recInfo r => if r.isUnsafe then mods := mods.push .«unsafe»
  | .thmInfo _ | .quotInfo _ => pure ()
  if Lean.isNoncomputable env decl then
    mods := mods.push .«noncomputable»
  return mods

private def lookupDocstringBlocks? (env : Environment) (decl : Name)
    (fallback? : Option String) : MetaM (Option (Array (Verso.Doc.Block Verso.Genre.Manual))) := do
  let doc? ← liftM <| findInternalDocString? env decl
  match doc? <|> fallback?.map .inl with
  | none => return none
  | some doc =>
    let blocks := Informal.Docstring.manualBlocks doc
    return if blocks.isEmpty then none else some blocks

private def exportHighlighted (hl : Highlighted) (st : Exporting) : Export.Key × Exporting :=
  (Highlighted.export hl).run st

/-- Extract a declaration's `Verso.Genre.Manual.Block.Docstring.DeclType` without
emitting Verso's missing-docstring warnings or recording `verso.docstring.missing`
code-quality entries.

`DeclType.ofName` inspects structure parents, fields, and inductive constructors
through `Verso.Genre.Manual.getDocString?`, which under
`verso.docstring.allowMissing := true` still logs warnings to `Core.State.messages`
and mutates `Lean.Linter.codeQualityLogExt` in the `Environment`. Declaration
snippets treat missing docstrings as ordinary, so isolate both the `Environment`
and `MessageLog` around this read-only inspection while preserving prior messages
and lint entries. -/
private def extractDeclTypeQuietly (decl : Name) :
    MetaM Verso.Genre.Manual.Block.Docstring.DeclType := do
  let savedMessages ← Core.getMessageLog
  try
    withoutModifyingEnv <|
      withOptions (verso.docstring.allowMissing.set · true) <|
        Verso.Genre.Manual.Block.Docstring.DeclType.ofName decl (hideStructureConstructor := true)
  finally
    Core.setMessageLog savedMessages

private def captureDeclSnippetInContext
    (decl : Name) (cinfo : ConstantInfo) :
    MetaM (ManualDeclSnippet × Exporting) := do
  let env ← getEnv
  let decl := decl.eraseMacroScopes
  let declType ← extractDeclTypeQuietly decl
  let sig ← Verso.Genre.Manual.Signature.forName decl
  let docstring? ← lookupDocstringBlocks? env decl none

  let (signatureWide, initial) := exportHighlighted sig.wide {}
  let mut exp := initial
  let signatureNarrow? ←
    if sig.narrow == sig.wide then
      pure none
    else
      let (narrowId, exp2) := exportHighlighted sig.narrow exp
      exp := exp2
      pure (if narrowId == signatureWide then none else some narrowId)

  let mut sections : Array ManualDeclSection := #[]

  -- 1. Structure / class constructor (when not hidden by `DeclType.ofName`).
  if let .structure isClass (some ctor) _ _ _ _ := declType then
    let ctorHl := Informal.relativeConstName decl ctor.name ctor.signature
    let (ctorSigId, exp') := exportHighlighted ctorHl exp
    exp := exp'
    let ctorDoc? ← lookupDocstringBlocks? env ctor.name ctor.docstring?
    sections := sections.push {
      kind := .constructors
      label := if isClass then "Instance Constructor" else "Constructor"
      members := #[{
        owner := decl.toString
        name := ctor.name.toString
        signature := ctorSigId
        docstring? := ctorDoc?
      }]
    }

  -- 2. Structure / class parents (`Extends`).
  if let .structure _ _ _ _ parents _ := declType then
    if !parents.isEmpty then
      let mut parentIds : Array Nat := #[]
      for parent in parents do
        let (pid, exp') := exportHighlighted parent.parent exp
        exp := exp'
        parentIds := parentIds.push pid
      sections := sections.push {
        kind := .parents
        label := "Extends"
        parents := parentIds
      }

  -- 3. Structure fields / class methods (excluding subobject projections).
  if let .structure isClass _ _ fieldInfo _ _ := declType then
    let visibleFields := fieldInfo.filter fun f => f.subobject?.isNone
    if !visibleFields.isEmpty then
      let mut members : Array ManualDeclMember := #[]
      for field in visibleFields do
        let fieldHl : Highlighted := .seq #[field.fieldName, .text " : ", field.type]
        let (fieldSigId, exp') := exportHighlighted fieldHl exp
        exp := exp'
        let resolvedProjFn : Name :=
          if !field.projFn.isAnonymous then
            field.projFn
          else
            let rawName := field.fieldName.toString.trimAscii.toString
            let fname := Name.mkSimple rawName
            match Lean.findField? env decl fname >>= (Lean.getProjFnForField? env · fname) with
            | some proj => proj
            | none => decl ++ fname
        let fieldDoc? ← lookupDocstringBlocks? env resolvedProjFn field.docString?
        members := members.push {
          owner := decl.toString
          name := resolvedProjFn.toString
          visibility := visibilityOfDocstring field.visibility
          signature := fieldSigId
          inheritedFrom := field.fieldFrom.toArray.map (·.name.toString)
          docstring? := fieldDoc?
        }
      sections := sections.push {
        kind := if isClass then .methods else .fields
        label := if isClass then "Methods" else "Fields"
        members
      }

  -- 4. Inductive constructors (named relative to the inductive type).
  if let .inductive ctors _ _ := declType then
    if !ctors.isEmpty then
      let mut members : Array ManualDeclMember := #[]
      for ctor in ctors do
        let ctorHl := Informal.relativeConstName decl ctor.name ctor.signature
        let (ctorSigId, exp') := exportHighlighted ctorHl exp
        exp := exp'
        let ctorDoc? ← lookupDocstringBlocks? env ctor.name ctor.docstring?
        members := members.push {
          owner := decl.toString
          name := ctor.name.toString
          signature := ctorSigId
          docstring? := ctorDoc?
        }
      sections := sections.push {
        kind := .constructors
        label := "Constructors"
        members
      }

  let declKind := declKindOfDeclType cinfo declType
  let originalKind? :=
    if cinfo.isAxiom then
      (Informal.Data.ConstantInfo.originalKind env cinfo).map declKindOfConstantKind
    else
      none
  let bodyHidden := cinfo.isAxiom && originalKind?.any (· != .«axiom»)
  let snippet : ManualDeclSnippet := {
    decl := decl.toString
    declKind
    originalKind?
    bodyHidden
    visibility := visibilityOfDecl env decl
    modifiers := modifiersOfDecl env decl cinfo
    signatureWide
    signatureNarrow?
    docstring?
    sections
  }
  return (snippet, exp)

/-- Resolve a single declaration's highlighted roots into its dense export table. -/
private def finalizePayload (raw : ManualDeclSnippet) (exp : Exporting) :
    Except String ManualDeclPayload := do
  let (exports, remap) ← DenseSubVersoExport.ofExport exp.toExport
  let snippet ← raw.remapCodeIds fun k =>
    match remap k with
    | some denseId => pure denseId
    | none => throw s!"missing remapped SubVerso.Export code key: {k}"
  let payload : ManualDeclPayload := { exports, snippet }
  validateManualPayload payload |>.mapError (s!"invalid DeclPayload: {·}")
  return payload

/-- Capture one declaration, preserving its original kind and visibility, modifiers,
wide and narrow signatures, Manual docstrings and inherited field projections. -/
def captureDeclPayload (decl : Name) (cinfo : ConstantInfo) :
    MetaM (Except ExternalDeclRenderError ManualDeclPayload) := do
  try
    let (raw, exp) ← Informal.withCanonicalDeclRenderContext decl <|
      captureDeclSnippetInContext decl cinfo
    return (finalizePayload raw exp).mapError (.exception decl ·)
  catch ex =>
    return .error (.exception decl (← ex.toMessageData.toString))

end Informal.DeclSnippet

namespace Informal

open Lean Meta

/-- Render one declaration directly from the in-memory `Environment` via the canonical
`DeclSnippet` capture and static HTML renderer (no database, no source parsing). -/
def renderDeclHtmlNodeDirect? (decl : Name) : MetaM (Option ExternalDeclHtml) := do
  let decl := decl.eraseMacroScopes
  try
    let env ← getEnv
    let some cinfo := env.find? decl
      | return none
    match ← Informal.DeclSnippet.captureDeclPayload decl cinfo with
    | .ok payload =>
      return some (Informal.DeclSnippet.renderDeclSnippetSelfContained payload.exports payload.snippet)
    | .error err =>
      logError m!"External declaration rendering failed for {decl}: {err.message}"
      return none
  catch ex =>
    logError m!"External declaration rendering failed for {decl}: {← ex.toMessageData.toString}"
    return none

end Informal
