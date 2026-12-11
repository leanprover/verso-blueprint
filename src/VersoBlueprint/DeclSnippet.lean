/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Verso
import VersoManual
import SubVerso.Highlighting.Export
import VersoBlueprintRuntime.DeclSnippet
import VersoBlueprint.Docstring.Manual
import VersoBlueprint.ExternalDeclRender
import Vir.Package.JsonSafeWriter
import Vir.Compiler.Interface.JsonSafeWriter
import Vir.Compiler.Interface.LibraryAdapters

/-!
Lean `MetaM` producer, deterministic bounded chunk packer, and auto-generated VIR
`JsonSafeWriter` codecs for `VersoBlueprint.DeclSnippet` payloads over native Verso
Manual blocks (`Verso.Doc.Block Verso.Genre.Manual`) and dense
`SubVerso.Highlighting.Export` tables.

Captures directly inside `Informal.withCanonicalDeclRenderContext` (zero parallel
prose/code IR, zero hand-written JSON codecs), preserving `#549` declaration
metadata (`originalKind?`, `bodyHidden`, visibility, modifiers), Decision 3A
wide/narrow signatures, Verso Manual docstrings via `Informal.Docstring.manualBlocks`,
and structure/inductive sections with resolved inherited field projections.
-/

namespace VersoBlueprint.DeclSnippet

open SubVerso.Highlighting

/-- Concrete dense `SubVerso.Highlighting.Export` table. -/
abbrev DenseSubVersoExport :=
  DenseExport Token Export.MessageContents Export.Goal Export.Highlighted

/-- Concrete Blueprint declaration snippet over `Verso.Doc.Block Verso.Genre.Manual`. -/
abbrev ManualDeclMember := DeclMember (Verso.Doc.Block Verso.Genre.Manual)
abbrev ManualDeclSection := DeclSection (Verso.Doc.Block Verso.Genre.Manual)
abbrev ManualDeclSnippet := DeclSnippet (Verso.Doc.Block Verso.Genre.Manual)
abbrev ManualDeclPayload := DeclPayload DenseSubVersoExport (Verso.Doc.Block Verso.Genre.Manual)
abbrev ManualDeclChunk := DeclChunk DenseSubVersoExport (Verso.Doc.Block Verso.Genre.Manual)

deriving instance Lean.ToJson, Lean.FromJson for
  DeclKind, Visibility, DeclModifier, DeclSectionKind, DeclSnippetLocator, DeclHeaderBadge

run_elab do
  Vir.Interface.JsonSafeWriter.generateJson
    `VersoBlueprint.DeclSnippet.writeDeclPopupItemJson
    (Lean.mkConst ``DeclPopupItem)

private def fromJsonSafeOption [Lean.FromJson α] (j : Lean.Json) : Except String (Option α) := do
  match ← j.getObjValAs? String "kind" with
  | "none" => pure none
  | "some" => some <$> j.getObjValAs? α "value"
  | other => throw s!"unexpected json-safe Option kind: {other}"

private def fromJsonSafeDeclHeaderOrigin (j : Lean.Json) : Except String DeclHeaderOrigin := do
  let origin ← j.getObjValAs? String "origin"
  let text ← j.getObjValAs? String "text"
  let href? ← fromJsonSafeOption (α := String) (← j.getObjVal? "href?")
  pure { origin, text, href? }

/-- `DeclPopupItem` serializes directly in VIR `json-safe-v1` wire format via
`Vir.Interface.JsonSafeWriter.generateJson`, so browser callers decode manifest
entries with the matching auto-generated VIR decoder. -/
instance : Lean.ToJson DeclPopupItem where
  toJson := writeDeclPopupItemJson

instance : Lean.FromJson DeclPopupItem where
  fromJson? j := do
    match ← j.getObjValAs? String "kind" with
    | "snippet" =>
      let fields ← j.getObjVal? "fields"
      let locator ← fields.getObjValAs? DeclSnippetLocator "locator"
      let badge ← fromJsonSafeOption (α := DeclHeaderBadge) (← fields.getObjVal? "badge")
      let originJson ← fields.getObjVal? "origin"
      let origin ← match ← originJson.getObjValAs? String "kind" with
        | "none" => pure none
        | "some" => some <$> fromJsonSafeDeclHeaderOrigin (← originJson.getObjVal? "value")
        | other => throw s!"unexpected json-safe Option kind: {other}"
      pure (.snippet locator badge origin)
    | "missing" =>
      pure (.missing (← j.getObjValAs? String "value"))
    | "renderError" =>
      let fields ← j.getObjVal? "fields"
      let written ← fields.getObjValAs? String "written"
      let message ← fields.getObjValAs? String "message"
      let sourceHref ← fromJsonSafeOption (α := String) (← fields.getObjVal? "sourceHref")
      pure (.renderError written message sourceHref)
    | other => throw s!"unexpected DeclPopupItem kind: {other}"

#guard
  let samples : Array DeclPopupItem := #[
    .snippet { chunkName := "decls-0-abc.json", revision := "abc", recordKey := "Foo.bar" }
      (some { className := "bp_external_decl_ok", markSuffix := "proved", symbol := "✓", title := "complete" })
      (some { origin := "Lean core", text := "Init/Prelude.lean", href? := some "https://example.com" }),
    .snippet { chunkName := "decls-0-abc.json", revision := "abc", recordKey := "Foo.baz" } none none,
    .missing "MissingDecl",
    .renderError "BrokenDecl" "exception" (some "https://example.com"),
    .renderError "BrokenDecl2" "unavailable" none
  ]
  samples.all fun item => (Lean.fromJson? (α := DeclPopupItem) (Lean.toJson item)).toOption == some item

instance [Lean.ToJson T] [Lean.ToJson M] [Lean.ToJson G] [Lean.ToJson C] :
    Lean.ToJson (DenseExport T M G C) where
  toJson e := Lean.Json.mkObj [
    ("tokens", Lean.toJson e.tokens),
    ("messageContents", Lean.toJson e.messageContents),
    ("goals", Lean.toJson e.goals),
    ("code", Lean.toJson e.code)
  ]

instance [Lean.FromJson T] [Lean.FromJson M] [Lean.FromJson G] [Lean.FromJson C] :
    Lean.FromJson (DenseExport T M G C) where
  fromJson? j := do
    return {
      tokens := ← j.getObjValAs? (Array T) "tokens"
      messageContents := ← j.getObjValAs? (Array M) "messageContents"
      goals := ← j.getObjValAs? (Array G) "goals"
      code := ← j.getObjValAs? (Array C) "code"
    }

deriving instance Lean.ToJson, Lean.FromJson for DeclMember, DeclSection, DeclSnippet, DeclPayload, DeclChunk

namespace DenseSubVersoExport

/-- Remap a `SubVerso.Highlighting.Export` (`HashMap`-keyed) into dense 0-based arrays,
failing cleanly on any dangling cross-table key. Returns both the dense table and a
key remapper for `code` roots. -/
def ofExport (src : SubVerso.Highlighting.Export) :
    Except String (DenseSubVersoExport × (Export.Key → Option Nat)) := do
  let remapTable {α : Type} (m : SubVerso.Compat.HashMap Export.Key α) :
      Array α × Std.HashMap Export.Key Nat := Id.run do
    let sorted := m.toArray.qsort fun a b => a.1 < b.1
    let mut out : Array α := Array.mkEmpty sorted.size
    let mut idx : Std.HashMap Export.Key Nat := {}
    for (k, v) in sorted do
      idx := idx.insert k out.size
      out := out.push v
    return (out, idx)
  let lookupKey (label : String) (idx : Std.HashMap Export.Key Nat) (k : Export.Key) :
      Except String Nat :=
    match idx[k]? with
    | some id => pure id
    | none => throw s!"dangling SubVerso.Export {label} key: {k}"
  let (tokens, tokIdx) := remapTable src.tokens
  let (rawGoals, goalIdx) := remapTable src.goals
  let (rawMsgs, msgIdx) := remapTable src.messageContents
  let (rawCode, codeIdx) := remapTable src.code
  let rTok := lookupKey "token" tokIdx
  let rGoal := lookupKey "goal" goalIdx
  let rMsg := lookupKey "messageContents" msgIdx
  let rCode := lookupKey "code" codeIdx
  let goals ← rawGoals.mapM fun g => do
    let hypotheses ← g.hypotheses.mapM fun h => do
      return { h with
        names := ← h.names.mapM rTok
        typeAndVal := ← rCode h.typeAndVal }
    return { g with hypotheses, conclusion := ← rCode g.conclusion }
  let messageContents ← rawMsgs.mapM fun
    | .text s => pure (.text s)
    | .goal g => .goal <$> rGoal g
    | .term c => .term <$> rCode c
    | .trace cls m ch col => return .trace cls (← rMsg m) (← ch.mapM rMsg) col
    | .append xs => .append <$> xs.mapM rMsg
  let code ← rawCode.mapM fun
    | .token t => .token <$> rTok t
    | .text s => pure (.text s)
    | .seq xs => .seq <$> xs.mapM rCode
    | .span info c => do
      let info' ← info.mapM fun (s, m) => return (s, ← rMsg m)
      return .span info' (← rCode c)
    | .tactics gs a b c => return .tactics (← gs.mapM rGoal) a b (← rCode c)
    | .point s m => return .point s (← rMsg m)
    | .unparsed s => pure (.unparsed s)
  return ({ tokens, messageContents, goals, code }, fun k => codeIdx[k]?)

private inductive VisitTarget where
  | code (id : Nat)
  | msg (id : Nat)
  | goal (id : Nat)

private def checkReachable (e : DenseSubVersoExport) : Nat → VisitTarget → Except String Unit
  | 0, _ => throw "DenseSubVersoExport validation exceeded depth/cycle bound"
  | fuel + 1, .code id => do
    let some node := e.code[id]?
      | throw s!"out-of-bounds code index: {id} (size {e.code.size})"
    match node with
    | .token tokId =>
      if e.tokens[tokId]?.isNone then
        throw s!"out-of-bounds token index: {tokId} (size {e.tokens.size})"
    | .text _ | .unparsed _ => pure ()
    | .seq xs =>
      for x in xs do
        checkReachable e fuel (.code x)
    | .span info c =>
      for (_, m) in info do
        checkReachable e fuel (.msg m)
      checkReachable e fuel (.code c)
    | .tactics gs _ _ c =>
      for g in gs do
        checkReachable e fuel (.goal g)
      checkReachable e fuel (.code c)
    | .point _ m =>
      checkReachable e fuel (.msg m)
  | fuel + 1, .msg id => do
    let some node := e.messageContents[id]?
      | throw s!"out-of-bounds messageContents index: {id} (size {e.messageContents.size})"
    match node with
    | .text _ => pure ()
    | .goal g => checkReachable e fuel (.goal g)
    | .term c => checkReachable e fuel (.code c)
    | .trace _ m ch _ =>
      checkReachable e fuel (.msg m)
      for c in ch do
        checkReachable e fuel (.msg c)
    | .append xs =>
      for x in xs do
        checkReachable e fuel (.msg x)
  | fuel + 1, .goal id => do
    let some g := e.goals[id]?
      | throw s!"out-of-bounds goal index: {id} (size {e.goals.size})"
    for h in g.hypotheses do
      for t in h.names do
        if e.tokens[t]?.isNone then
          throw s!"out-of-bounds hypothesis token index: {t} (size {e.tokens.size})"
      checkReachable e fuel (.code h.typeAndVal)
    checkReachable e fuel (.code g.conclusion)

/-- Validate that a `code` root index is in-bounds and acyclic within `maxDepth`. -/
def checkCodeRoot (e : DenseSubVersoExport) (root : Nat) (maxDepth : Nat := 128) :
    Except String Unit :=
  checkReachable e (maxDepth + 1) (.code root)

mutual
  private def toMessageContentsAux (e : DenseSubVersoExport) :
      Nat → Nat → Except String (Highlighted.MessageContents Highlighted)
    | 0, id => throw s!"DenseSubVersoExport.toHighlighted: depth/cycle overflow at message {id}"
    | fuel + 1, id => do
      let some node := e.messageContents[id]?
        | throw s!"DenseSubVersoExport.toHighlighted: missing messageContents index {id}"
      match node with
      | .text s => pure (.text s)
      | .goal g => .goal <$> toGoalAux e fuel g
      | .term c => .term <$> toHighlightedAux e fuel c
      | .trace cls m ch col =>
        return .trace cls (← toMessageContentsAux e fuel m)
          (← ch.mapM (toMessageContentsAux e fuel)) col
      | .append xs => .append <$> xs.mapM (toMessageContentsAux e fuel)

  private def toGoalAux (e : DenseSubVersoExport) :
      Nat → Nat → Except String (Highlighted.Goal Highlighted)
    | 0, id => throw s!"DenseSubVersoExport.toHighlighted: depth/cycle overflow at goal {id}"
    | fuel + 1, id => do
      let some g := e.goals[id]?
        | throw s!"DenseSubVersoExport.toHighlighted: missing goal index {id}"
      let hyps ← g.hypotheses.mapM fun h => do
        let names ← h.names.mapM fun t =>
          match e.tokens[t]? with
          | some tok => pure tok
          | none => throw s!"DenseSubVersoExport.toHighlighted: missing token index {t}"
        return { names, typeAndVal := ← toHighlightedAux e fuel h.typeAndVal, ppType := h.ppType }
      return {
        name := g.name
        goalPrefix := g.goalPrefix
        hypotheses := hyps
        conclusion := ← toHighlightedAux e fuel g.conclusion
      }

  private def toHighlightedAux (e : DenseSubVersoExport) :
      Nat → Nat → Except String Highlighted
    | 0, id => throw s!"DenseSubVersoExport.toHighlighted: depth/cycle overflow at code {id}"
    | fuel + 1, id => do
      let some node := e.code[id]?
        | throw s!"DenseSubVersoExport.toHighlighted: missing code index {id}"
      match node with
      | .token t =>
        match e.tokens[t]? with
        | some tok => pure (.token tok)
        | none => throw s!"DenseSubVersoExport.toHighlighted: missing token index {t}"
      | .text s => pure (.text s)
      | .unparsed s => pure (.unparsed s)
      | .seq xs => .seq <$> xs.mapM (toHighlightedAux e fuel)
      | .span info c =>
        let info' ← info.mapM fun (k, m) => return (k, ← toMessageContentsAux e fuel m)
        return .span info' (← toHighlightedAux e fuel c)
      | .tactics gs s endPos c =>
        return .tactics (← gs.mapM (toGoalAux e fuel)) s endPos (← toHighlightedAux e fuel c)
      | .point k m => .point k <$> toMessageContentsAux e fuel m
end

/-- Reconstruct a `SubVerso.Highlighting.Highlighted` tree from a dense export table. -/
def toHighlighted (e : DenseSubVersoExport) (root : Nat) (maxDepth : Nat := 256) :
    Except String Highlighted :=
  toHighlightedAux e (maxDepth + 1) root

end DenseSubVersoExport

/-- Validate declaration metadata and check all referenced `code` roots against `exports`. -/
def validateManualSnippet (exports : DenseSubVersoExport) (snippet : ManualDeclSnippet)
    (maxDepth : Nat := 128) : Except String Unit := do
  if snippet.decl.isEmpty then
    throw "DeclSnippet.decl must not be empty"
  for codeId in snippet.rootCodeIds do
    exports.checkCodeRoot codeId maxDepth

/-- Validate a standalone declaration payload. -/
def validateManualPayload (payload : ManualDeclPayload) (maxDepth : Nat := 128) :
    Except String Unit :=
  validateManualSnippet payload.exports payload.snippet maxDepth

/-- Validate key ordering, key/decl consistency, and every snippet's `code` roots in a chunk. -/
def validateManualChunk (chunk : ManualDeclChunk) (maxDepth : Nat := 128) :
    Except String Unit := do
  let mut prevKey? : Option String := none
  for (key, snippet) in chunk.records do
    if key.isEmpty then
      throw "DeclChunk record key must not be empty"
    if key != snippet.decl then
      throw s!"DeclChunk record key '{key}' does not match snippet.decl '{snippet.decl}'"
    if let some prev := prevKey? then
      if !(prev < key) then
        throw s!"DeclChunk records must be strictly sorted and unique ('{prev}' vs '{key}')"
    prevKey? := some key
    validateManualSnippet chunk.exports snippet maxDepth

/-- Checked codec adapter for `Verso.Genre.Manual.Block.properties : Verso.NameMap String`. -/
def manualPropertiesFromEntries (entries : Array (Lean.Name × String)) :
    Except String (Verso.NameMap String) := do
  let mut map : Verso.NameMap String := {}
  for (key, value) in entries do
    if h : Verso.NameMap.isPublic key then
      map := map.insert key value h
    else
      throw "Manual properties require a nonempty all-string Name chain"
  return map

/-- Serialize `Verso.NameMap String` entries preserving `Lean.Name` components. -/
def manualPropertiesToEntries (map : Verso.NameMap String) : Array (Lean.Name × String) := Id.run do
  let mut entries := #[]
  for (key, value) in map do
    entries := entries.push (key, value)
  return entries

run_meta do
  let .forallE _ wire outcome _ := (← Lean.getConstInfo ``manualPropertiesFromEntries).type
    | Lean.throwError "unexpected property decoder type"
  let #[_, source] := outcome.getAppArgs
    | Lean.throwError "unexpected property decoder result"
  Vir.Interface.registerClosedLibraryAdapter source wire
    ``manualPropertiesFromEntries ``manualPropertiesToEntries

-- Auto-generated VIR wire codecs (`json-safe-v1`) directly from the concrete Lean types.
run_elab do
  Vir.Interface.JsonSafeWriter.generate `VersoBlueprint.DeclSnippet.encodeDeclPayload
    (Lean.mkConst ``VersoBlueprint.DeclSnippet.ManualDeclPayload)
  Vir.Interface.JsonSafeWriter.generate `VersoBlueprint.DeclSnippet.encodeDeclChunk
    (Lean.mkConst ``VersoBlueprint.DeclSnippet.ManualDeclChunk)

/-- Deterministic 64-bit FNV-1a hex content hash for revisioned chunk filenames and locators. -/
def contentRevisionHex (payload : String) : String :=
  let h : UInt64 := payload.toUTF8.foldl
    (init := (14695981039346656037 : UInt64))
    fun acc b => (acc ^^^ b.toUInt64) * (1099511628211 : UInt64)
  String.ofList (Nat.toDigits 16 h.toNat)

/-- A serialized, content-hashed declaration chunk ready to emit to `-verso-data/snippets/`. -/
structure PackedDeclChunk where
  chunkName : String
  revision : String
  json : String
  chunk : ManualDeclChunk
deriving Repr, BEq

end VersoBlueprint.DeclSnippet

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

private def captureDeclSnippetInContext
    (decl : Name) (cinfo : ConstantInfo) (st : Exporting) :
    MetaM (ManualDeclSnippet × Exporting) := do
  let env ← getEnv
  let decl := decl.eraseMacroScopes
  let declType ←
    withOptions (verso.docstring.allowMissing.set · true) <|
      Verso.Genre.Manual.Block.Docstring.DeclType.ofName decl (hideStructureConstructor := true)
  let sig ← Verso.Genre.Manual.Signature.forName decl
  let docstring? ← lookupDocstringBlocks? env decl none

  let mut exp := st
  let (signatureWide, exp1) := exportHighlighted sig.wide exp
  exp := exp1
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

/-- Capture one declaration into a `ManualDeclSnippet` interning highlighted code into `st`
inside `Informal.withCanonicalDeclRenderContext`. -/
def captureDeclSnippetInExport
    (decl : Name) (cinfo : ConstantInfo) (st : Exporting := {}) :
    MetaM (Except ExternalDeclRenderError (ManualDeclSnippet × Exporting)) := do
  try
    let res ← Informal.withCanonicalDeclRenderContext decl <|
      captureDeclSnippetInContext decl cinfo st
    return .ok res
  catch ex =>
    return .error (.exception decl (← ex.toMessageData.toString))

private def finalizeSnippet (remap : Export.Key → Option Nat) (snippet : ManualDeclSnippet) :
    Except String ManualDeclSnippet :=
  snippet.remapCodeIds fun k =>
    match remap k with
    | some denseId => pure denseId
    | none => throw s!"missing remapped SubVerso.Export code key: {k}"

/-- Capture a single declaration as a validated `ManualDeclPayload` with dense `SubVerso` arrays. -/
def captureDeclPayload (decl : Name) (cinfo : ConstantInfo) :
    MetaM (Except ExternalDeclRenderError ManualDeclPayload) := do
  match ← captureDeclSnippetInExport decl cinfo {} with
  | .error err => return .error err
  | .ok (rawSnippet, exp) =>
    match DenseSubVersoExport.ofExport exp.toExport with
    | .error msg => return .error (.exception decl msg)
    | .ok (exports, remap) =>
      match finalizeSnippet remap rawSnippet with
      | .error msg => return .error (.exception decl msg)
      | .ok snippet =>
        let payload : ManualDeclPayload := { exports, snippet }
        match validateManualPayload payload with
        | .ok () => return .ok payload
        | .error msg => return .error (.exception decl s!"invalid DeclPayload: {msg}")

/-- Capture a batch of declarations into one validated `ManualDeclChunk` sharing a single
deduplicated `DenseSubVersoExport` table, in deterministic sorted record order. -/
def captureDeclChunk (decls : Array (Name × ConstantInfo)) :
    MetaM (Except ExternalDeclRenderError ManualDeclChunk) := do
  let sorted := decls.qsort fun a b => a.1.eraseMacroScopes.toString < b.1.eraseMacroScopes.toString
  let mut exp : Exporting := {}
  let mut rawRecords : Array (String × ManualDeclSnippet) := #[]
  let mut seen : Std.HashSet String := {}
  for (decl, cinfo) in sorted do
    let key := decl.eraseMacroScopes.toString
    if seen.contains key then
      continue
    seen := seen.insert key
    match ← captureDeclSnippetInExport decl cinfo exp with
    | .error err => return .error err
    | .ok (snippet, nextExp) =>
      exp := nextExp
      rawRecords := rawRecords.push (key, snippet)
  match DenseSubVersoExport.ofExport exp.toExport with
  | .error msg => return .error (.exception .anonymous msg)
  | .ok (exports, remap) =>
    let mut records : Array (String × ManualDeclSnippet) := Array.mkEmpty rawRecords.size
    for (key, rawSnippet) in rawRecords do
      match finalizeSnippet remap rawSnippet with
      | .error msg => return .error (.exception .anonymous msg)
      | .ok snippet => records := records.push (key, snippet)
    let chunk : ManualDeclChunk := { exports, records }
    match validateManualChunk chunk with
    | .ok () => return .ok chunk
    | .error msg => return .error (.exception .anonymous s!"invalid DeclChunk: {msg}")

/-- Revisioned declaration snippet chunk carried in `RenderModel` and `TraverseState`.
Both server-side static HTML rendering and browser `-verso-data/snippets/` chunk emission
consume this single structured payload (`EmittedDeclChunk.json` encodes to VIR `json-safe-v1`). -/
structure EmittedDeclChunk where
  chunkName : String
  revision : String
  chunk : ManualDeclChunk
deriving Repr, Inhabited, BEq, ToJson, FromJson

/-- Encode the chunk into VIR `json-safe-v1` wire format for `-verso-data/snippets/`. -/
def EmittedDeclChunk.json (c : EmittedDeclChunk) : String :=
  encodeDeclChunk c.chunk

/-- Project-scoped bundle of packed declaration snippet chunks and their per-declaration locators. -/
structure RenderExternalDeclSnippets where
  locators : Array (Name × DeclSnippetLocator) := #[]
  chunks : Array EmittedDeclChunk := #[]
deriving Repr, Inhabited, BEq, ToJson, FromJson

def RenderExternalDeclSnippets.lookupLocator?
    (store : RenderExternalDeclSnippets) (decl : Name) : Option DeclSnippetLocator :=
  let key := decl.eraseMacroScopes
  (store.locators.find? (·.1 == key)).map (·.2)

def RenderExternalDeclSnippets.lookupSnippet?
    (store : RenderExternalDeclSnippets) (decl : Name) :
    Option (DenseSubVersoExport × ManualDeclSnippet) := do
  let loc ← store.lookupLocator? decl
  let emitted ← store.chunks.find? (·.chunkName == loc.chunkName)
  let (_, snippet) ← emitted.chunk.records.find? (·.1 == loc.recordKey)
  pure (emitted.chunk.exports, snippet)

private structure ChunkMergeState where
  tokens : Array Token := #[]
  tokenIds : Std.HashMap Token Nat := {}
  messageContents : Array Export.MessageContents := #[]
  msgIds : Std.HashMap Export.MessageContents Nat := {}
  goals : Array Export.Goal := #[]
  goalIds : Std.HashMap Export.Goal Nat := {}
  code : Array Export.Highlighted := #[]
  codeIds : Std.HashMap Export.Highlighted Nat := {}

private abbrev ChunkMergeM := StateT ChunkMergeState (Except String)

private def internToken (tok : Token) : ChunkMergeM Nat := do
  let st ← get
  if let some id := st.tokenIds.get? tok then
    return id
  let id := st.tokens.size
  set { st with tokens := st.tokens.push tok, tokenIds := st.tokenIds.insert tok id }
  return id

private def internMsg (msg : Export.MessageContents) : ChunkMergeM Nat := do
  let st ← get
  if let some id := st.msgIds.get? msg then
    return id
  let id := st.messageContents.size
  set { st with messageContents := st.messageContents.push msg, msgIds := st.msgIds.insert msg id }
  return id

private def internGoal (goal : Export.Goal) : ChunkMergeM Nat := do
  let st ← get
  if let some id := st.goalIds.get? goal then
    return id
  let id := st.goals.size
  set { st with goals := st.goals.push goal, goalIds := st.goalIds.insert goal id }
  return id

private def internCode (hl : Export.Highlighted) : ChunkMergeM Nat := do
  let st ← get
  if let some id := st.codeIds.get? hl then
    return id
  let id := st.code.size
  set { st with code := st.code.push hl, codeIds := st.codeIds.insert hl id }
  return id

private structure PayloadRemapCache where
  tokens : Array (Option Nat)
  msgs : Array (Option Nat)
  goals : Array (Option Nat)
  code : Array (Option Nat)

private def PayloadRemapCache.empty (exp : DenseSubVersoExport) : PayloadRemapCache := {
  tokens := Array.replicate exp.tokens.size none
  msgs := Array.replicate exp.messageContents.size none
  goals := Array.replicate exp.goals.size none
  code := Array.replicate exp.code.size none
}

private abbrev PayloadMergeM := StateT PayloadRemapCache ChunkMergeM

private def mergeToken (exp : DenseSubVersoExport) (idx : Nat) : PayloadMergeM Nat := do
  let cache ← get
  if let some (some mapped) := cache.tokens[idx]? then
    return mapped
  let some tok := exp.tokens[idx]?
    | throw s!"mergeDeclPayloads: missing token index {idx}"
  let mapped ← liftM <| internToken tok
  modify fun c => { c with tokens := c.tokens.set! idx (some mapped) }
  return mapped

mutual
  private def mergeMsg (exp : DenseSubVersoExport) : Nat → Nat → PayloadMergeM Nat
    | 0, idx => throw s!"mergeDeclPayloads: cycle or depth overflow in message {idx}"
    | fuel + 1, idx => do
      let cache ← get
      if let some (some mapped) := cache.msgs[idx]? then
        return mapped
      let some raw := exp.messageContents[idx]?
        | throw s!"mergeDeclPayloads: missing messageContents index {idx}"
      let remapped : Export.MessageContents ← match raw with
        | .text s => pure (.text s)
        | .goal g => .goal <$> mergeGoal exp fuel g
        | .term c => .term <$> mergeCode exp fuel c
        | .trace cls msg children collapsed =>
          pure (.trace cls (← mergeMsg exp fuel msg)
            (← children.mapM (mergeMsg exp fuel)) collapsed)
        | .append parts => .append <$> parts.mapM (mergeMsg exp fuel)
      let mapped ← liftM <| internMsg remapped
      modify fun c => { c with msgs := c.msgs.set! idx (some mapped) }
      return mapped

  private def mergeGoal (exp : DenseSubVersoExport) : Nat → Nat → PayloadMergeM Nat
    | 0, idx => throw s!"mergeDeclPayloads: cycle or depth overflow in goal {idx}"
    | fuel + 1, idx => do
      let cache ← get
      if let some (some mapped) := cache.goals[idx]? then
        return mapped
      let some raw := exp.goals[idx]?
        | throw s!"mergeDeclPayloads: missing goal index {idx}"
      let hyps ← raw.hypotheses.mapM fun h => do
        let names ← h.names.mapM (mergeToken exp)
        let typeAndVal ← mergeCode exp fuel h.typeAndVal
        pure ({ h with names, typeAndVal } : Export.Hypothesis)
      let conclusion ← mergeCode exp fuel raw.conclusion
      let mapped ← liftM <| internGoal { raw with hypotheses := hyps, conclusion }
      modify fun c => { c with goals := c.goals.set! idx (some mapped) }
      return mapped

  private def mergeCode (exp : DenseSubVersoExport) : Nat → Nat → PayloadMergeM Nat
    | 0, idx => throw s!"mergeDeclPayloads: cycle or depth overflow in code {idx}"
    | fuel + 1, idx => do
      let cache ← get
      if let some (some mapped) := cache.code[idx]? then
        return mapped
      let some raw := exp.code[idx]?
        | throw s!"mergeDeclPayloads: missing code index {idx}"
      let remapped : Export.Highlighted ← match raw with
        | .token t => .token <$> mergeToken exp t
        | .text s => pure (.text s)
        | .unparsed s => pure (.unparsed s)
        | .seq parts => .seq <$> parts.mapM (mergeCode exp fuel)
        | .span info body =>
          let info ← info.mapM fun (k, m) => return (k, ← mergeMsg exp fuel m)
          pure (.span info (← mergeCode exp fuel body))
        | .tactics info s e body =>
          let info ← info.mapM (mergeGoal exp fuel)
          pure (.tactics info s e (← mergeCode exp fuel body))
        | .point k m => .point k <$> mergeMsg exp fuel m
      let mapped ← liftM <| internCode remapped
      modify fun c => { c with code := c.code.set! idx (some mapped) }
      return mapped
end

/-- Merge pre-captured single-declaration `ManualDeclPayload`s into one deduplicated,
validated `ManualDeclChunk` without requiring `MetaM` or an `Environment`. -/
def mergeDeclPayloads (payloads : Array (Name × ManualDeclPayload)) :
    Except String ManualDeclChunk := do
  let sorted := payloads.qsort fun a b => a.1.eraseMacroScopes.toString < b.1.eraseMacroScopes.toString
  let (records, st) ← (go sorted).run {}
  let exports : DenseSubVersoExport := {
    tokens := st.tokens
    messageContents := st.messageContents
    goals := st.goals
    code := st.code
  }
  let chunk : ManualDeclChunk := { exports, records }
  validateManualChunk chunk
  return chunk
where
  go (sorted : Array (Name × ManualDeclPayload)) :
      ChunkMergeM (Array (String × ManualDeclSnippet)) := do
    let mut records : Array (String × ManualDeclSnippet) := #[]
    let mut seen : Std.HashSet String := {}
    for (decl, payload) in sorted do
      let key := decl.eraseMacroScopes.toString
      if seen.contains key then
        continue
      seen := seen.insert key
      let exp := payload.exports
      let fuel := exp.code.size + exp.messageContents.size + exp.goals.size + 2
      let (remapped, _) ← (remapSnippet exp fuel payload.snippet).run (PayloadRemapCache.empty exp)
      records := records.push (key, remapped)
    return records

  remapSnippet (exp : DenseSubVersoExport) (fuel : Nat) (snippet : ManualDeclSnippet) :
      PayloadMergeM ManualDeclSnippet := do
    let signatureWide ← mergeCode exp fuel snippet.signatureWide
    let signatureNarrow? ← snippet.signatureNarrow?.mapM (mergeCode exp fuel)
    let sections ← snippet.sections.mapM fun sec => do
      let parents ← sec.parents.mapM (mergeCode exp fuel)
      let members ← sec.members.mapM fun m => do
        return { m with signature := ← mergeCode exp fuel m.signature }
      return { sec with parents, members }
    return { snippet with signatureWide, signatureNarrow?, sections }

/-- Deterministically pack pre-captured `ManualDeclPayload`s into bounded,
content-hashed, VIR `json-safe-v1`-encoded chunks and manifest locators. -/
def packDeclPayloads (payloads : Array (Name × ManualDeclPayload)) (maxDeclsPerChunk : Nat := 32) :
    Except String (Array PackedDeclChunk × Array (Name × DeclSnippetLocator)) := do
  let limit := max 1 maxDeclsPerChunk
  let sorted := payloads.qsort fun a b => a.1.eraseMacroScopes.toString < b.1.eraseMacroScopes.toString
  let mut deduped : Array (Name × ManualDeclPayload) := #[]
  let mut seen : Std.HashSet String := {}
  for (decl, payload) in sorted do
    let canonical := decl.eraseMacroScopes
    let key := canonical.toString
    if !seen.contains key then
      seen := seen.insert key
      deduped := deduped.push (canonical, payload)
  let mut chunks : Array PackedDeclChunk := #[]
  let mut locators : Array (Name × DeclSnippetLocator) := #[]
  let mut start := 0
  let mut chunkIdx := 0
  while start < deduped.size do
    let stop := min deduped.size (start + limit)
    let slice := deduped.extract start stop
    let chunk ← mergeDeclPayloads slice
    let json := encodeDeclChunk chunk
    let revision := contentRevisionHex json
    let chunkName := s!"decls-{chunkIdx}-{revision}.json"
    chunks := chunks.push { chunkName, revision, json, chunk }
    for (decl, _) in slice do
      let key := decl.toString
      locators := locators.push (decl, { chunkName, revision, recordKey := key })
    start := stop
    chunkIdx := chunkIdx + 1
  return (chunks, locators)

/-- Build a `RenderExternalDeclSnippets` bundle from pre-captured declaration payloads. -/
def RenderExternalDeclSnippets.ofPayloads
    (payloads : Array (Name × ManualDeclPayload)) (maxDeclsPerChunk : Nat := 32) :
    Except String RenderExternalDeclSnippets := do
  let (packed, locators) ← packDeclPayloads payloads maxDeclsPerChunk
  let chunks := packed.map fun c => {
    chunkName := c.chunkName
    revision := c.revision
    chunk := c.chunk
  }
  return { locators, chunks }

/-- Partition declarations deterministically into bounded, content-hashed `PackedDeclChunk`s
(encoded via VIR `encodeDeclChunk`) and return the corresponding manifest locators. -/
def packDeclChunks (decls : Array (Name × ConstantInfo)) (maxDeclsPerChunk : Nat := 32) :
    MetaM (Except ExternalDeclRenderError (Array PackedDeclChunk × Array (String × DeclSnippetLocator))) := do
  let limit := max 1 maxDeclsPerChunk
  let sorted := decls.qsort fun a b => a.1.eraseMacroScopes.toString < b.1.eraseMacroScopes.toString
  let mut deduped : Array (Name × ConstantInfo) := #[]
  let mut seen : Std.HashSet String := {}
  for (decl, cinfo) in sorted do
    let key := decl.eraseMacroScopes.toString
    if !seen.contains key then
      seen := seen.insert key
      deduped := deduped.push (decl, cinfo)
  let mut chunks : Array PackedDeclChunk := #[]
  let mut locators : Array (String × DeclSnippetLocator) := #[]
  let mut start := 0
  let mut chunkIdx := 0
  while start < deduped.size do
    let stop := min deduped.size (start + limit)
    let slice := deduped.extract start stop
    match ← captureDeclChunk slice with
    | .error err => return .error err
    | .ok chunk =>
      let json := encodeDeclChunk chunk
      let revision := contentRevisionHex json
      let chunkName := s!"decls-{chunkIdx}-{revision}.json"
      chunks := chunks.push { chunkName, revision, json, chunk }
      for (key, _) in chunk.records do
        locators := locators.push (key, { chunkName, revision, recordKey := key })
    start := stop
    chunkIdx := chunkIdx + 1
  return .ok (chunks, locators)

section StaticHtml

open Verso.Output (Html)

private def highlightedHtmlContext : Verso.Code.HighlightHtmlM.Context Verso.Genre.Manual := {
  linkTargets := {}
  traverseContext := {}
  definitionIds := {}
  options := {}
}

private def highlightedRootToHtml [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport) (root : Nat) : m Html := do
  match exports.toHighlighted root with
  | .error _ => pure .empty
  | .ok hl =>
    let hoverState ← get
    let (html, hoverState) := ((hl.toHtml (g := Verso.Genre.Manual)).run highlightedHtmlContext).run hoverState
    set hoverState
    pure html

private def bpMathClasses (mode : Lean.Doc.MathMode) : String :=
  match mode with
  | .inline => "bp_math inline"
  | .display => "bp_math display"

private partial def renderManualDocstringInline :
    Verso.Doc.Inline Verso.Genre.Manual → Html
  | .text s => .text s
  | .emph xs => .element "em" #[] (.seq (xs.map renderManualDocstringInline))
  | .bold xs => .element "strong" #[] (.seq (xs.map renderManualDocstringInline))
  | .code s => .element "code" #[] (.text s)
  | .math mode s =>
    .element "code" #[("class", bpMathClasses mode), ("data-bp-tex-prelude-id", "default")] (.text s)
  | .linebreak _ => .element "br" #[] .empty
  | .link xs url => .element "a" #[("href", url)] (.seq (xs.map renderManualDocstringInline))
  | .footnote _ xs => .seq (xs.map renderManualDocstringInline)
  | .image alt url => .element "img" #[("src", url), ("alt", alt)] .empty
  | .concat xs => .seq (xs.map renderManualDocstringInline)
  | .other ext xs =>
    if ext.name == `Informal.Math.Inline.bpMath then
      match ext.data.getObjValAs? Lean.Doc.MathMode "mode", ext.data.getObjValAs? String "source" with
      | .ok mode, .ok source =>
        .element "code" #[("class", bpMathClasses mode), ("data-bp-tex-prelude-id", "default")] (.text source)
      | _, _ => .seq (xs.map renderManualDocstringInline)
    else if ext.name == `Informal.Docstring.Inline.bpExternalImage then
      match ext.data.getObjValAs? String "url", ext.data.getObjValAs? String "alt" with
      | .ok url, .ok alt => .element "img" #[("src", url), ("alt", alt)] .empty
      | _, _ => .seq (xs.map renderManualDocstringInline)
    else if ext.name == `Informal.Inline.informal then
      if xs.isEmpty then
        match ext.data.getObjValAs? Lean.Name "label" with
        | .ok label => .element "code" #[] (.text (label.toString (escape := false)))
        | .error _ =>
          match ext.data.getObjValAs? String "label" with
          | .ok label => .element "code" #[] (.text label)
          | .error _ => .empty
      else
        .seq (xs.map renderManualDocstringInline)
    else
      .seq (xs.map renderManualDocstringInline)

private partial def renderManualDocstringBlock :
    Verso.Doc.Block Verso.Genre.Manual → Html
  | .para xs => .element "p" #[] (.seq (xs.map renderManualDocstringInline))
  | .code s => .element "pre" #[] (.element "code" #[] (.text s))
  | .ul items =>
    .element "ul" #[] <| .seq <| items.map fun item =>
      .element "li" #[] (.seq (item.contents.map renderManualDocstringBlock))
  | .ol start items =>
    let attrs := if start == 1 then #[] else #[("start", toString start)]
    .element "ol" attrs <| .seq <| items.map fun item =>
      .element "li" #[] (.seq (item.contents.map renderManualDocstringBlock))
  | .dl items =>
    .element "dl" #[] <| .seq <| items.flatMap fun item =>
      #[.element "dt" #[] (.seq (item.term.map renderManualDocstringInline)),
        .element "dd" #[] (.seq (item.desc.map renderManualDocstringBlock))]
  | .blockquote xs => .element "blockquote" #[] (.seq (xs.map renderManualDocstringBlock))
  | .concat xs | .other _ xs => .seq (xs.map renderManualDocstringBlock)

/-- Render captured Manual docstring blocks into `<div class="docstring">...</div>`
(or `.empty` when absent/empty), using project-wide `data-bp-tex-prelude-id="default"`. -/
def renderDocstringBlocksHtml (blocks? : Option (Array (Verso.Doc.Block Verso.Genre.Manual))) : Html :=
  match blocks? with
  | none => .empty
  | some blocks =>
    if blocks.isEmpty then .empty
    else .element "div" #[("class", "docstring")] (.seq (blocks.map renderManualDocstringBlock))

private def renderSignatureVariant [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport) (declName : Name) (keywordText : String) (codeRoot : Nat) :
    m Html := do
  let raw ← highlightedRootToHtml exports codeRoot
  let signatureHtml := Informal.muteSignatureNamespace declName raw
  pure <| .element "pre" #[("class", "bp_external_decl_signature signature hl lean block")] <|
    .seq #[
      .element "span" #[("class", "keyword token")] (.text keywordText),
      .text " ",
      signatureHtml
    ]

private def renderSignatureHtml [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport) (declName : Name) (keywordText : String)
    (snippet : ManualDeclSnippet) : m Html := do
  let wide ← renderSignatureVariant exports declName keywordText snippet.signatureWide
  let narrow ← renderSignatureVariant exports declName keywordText
    (snippet.signatureNarrow?.getD snippet.signatureWide)
  pure <| .element "div" #[("class", "bp_external_decl_signature_wrap")] <|
    .seq #[
      .element "div" #[("class", "wide-only")] wide,
      .element "div" #[("class", "narrow-only")] narrow
    ]

private def renderMemberHtml [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport) (kind : DeclSectionKind) (member : ManualDeclMember) : m Html := do
  let sigHtml ← highlightedRootToHtml exports member.signature
  let docs : Html := .element "div" #[("class", "docs")] (renderDocstringBlocksHtml member.docstring?)
  match kind with
  | .constructors =>
    pure <| .element "div" #[("class", "constructor")] <|
      .seq #[
        .element "pre" #[("class", "name-and-type hl lean")] sigHtml,
        docs
      ]
  | _ =>
    let visHtml : Html := match member.visibility with
      | .«private» => .seq #[.element "span" #[("class", "keyword")] (.text "private"), .text " "]
      | .«public» | .«protected» => .empty
    let inheritedInfo : Html :=
      if member.inheritedFrom.isEmpty then
        .empty
      else
        let rows : Array Html := member.inheritedFrom.map fun parent =>
          .element "li" #[] (.element "code" #[] (.text parent))
        .element "div" #[("class", "inheritance docs")] <|
          .seq #[.text "Inherited from ", .element "ol" #[] (.seq rows)]
    pure <| .element "section" #[("class", "subdocs")] <|
      .seq #[
        .element "pre" #[("class", "name-and-type hl lean")] (.seq #[visHtml, sigHtml]),
        inheritedInfo,
        docs
      ]

private def renderSectionHtml? [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport) (declName : Name) (sec : ManualDeclSection) :
    m (Option Html) := do
  let labelId := Informal.externalDeclSectionLabelId declName sec.label
  let heading : Html :=
    .element "p" #[("class", "bp_external_decl_section_label"), ("id", labelId)] (.text sec.label)
  let groupAttrs := #[("class", "bp_external_decl_section"), ("role", "group"), ("aria-labelledby", labelId)]
  if !sec.parents.isEmpty then
    let rows ← sec.parents.mapM fun rootId => do
      let parentHtml ← highlightedRootToHtml exports rootId
      pure <| .element "li" #[] (.element "code" #[("class", "hl lean inline")] parentHtml)
    pure <| some <| .element "div" groupAttrs <|
      .seq #[heading, .element "ul" #[("class", "extends")] (.seq rows)]
  else if sec.members.isEmpty then
    pure none
  else
    let rows ← sec.members.mapM (renderMemberHtml exports sec.kind)
    pure <| some <| .element "div" groupAttrs <| .seq (#[heading] ++ rows)

/-- Render a captured `(DenseSubVersoExport, ManualDeclSnippet)` directly into static HTML,
registering highlighted-code hovers straight into the destination `Verso.Code.Hover.State`
(zero intermediate hover markers or HTML comment slot splicing). -/
def renderDeclSnippetHtmlWithHovers [Monad m] [MonadStateOf (Verso.Code.Hover.State Html) m]
    (exports : DenseSubVersoExport)
    (snippet : ManualDeclSnippet)
    (badge? : Option Informal.ExternalDeclHeaderBadge := none)
    (origin? : Option Informal.ExternalDeclHeaderSource := none) : m Html := do
  let declName := snippet.decl.toName
  let pres := snippet.presentation
  let signatureHtml ← renderSignatureHtml exports declName pres.keywordText snippet
  let docstring := renderDocstringBlocksHtml snippet.docstring?
  let mut sections : Array Html := #[]
  for sec in snippet.sections do
    if let some secHtml ← renderSectionHtml? exports declName sec then
      sections := sections.push secHtml
  let badgeHtml : Html := match badge? with
    | some badge => badge.renderHtml
    | none => .empty
  let originHtml : Html := match origin? with
    | some src => Informal.codeOriginHtml src.origin src.text src.href?
    | none => .empty
  let body : Html :=
    if sections.isEmpty then docstring else .seq (#[docstring] ++ sections)
  pure <| .element "div" #[
      ("class", s!"declaration decl {pres.kindClass}"),
      ("data-decl", snippet.decl),
      ("data-kind", pres.kindMarker)
    ] <| .seq #[
      .element "div" #[("class", "bp_external_decl_line")] <| .seq #[
        signatureHtml,
        .element "span" #[("class", "bp_external_decl_end")] (.seq #[badgeHtml, originHtml])
      ],
      .element "div" #[("class", "bp_external_decl_body")] body
    ]

/-- Inline hover payloads directly into an `Output.Html` tree for isolated callers that have
no surrounding page or cache hover table. -/
private def inlineHoverPayloads (html : Html) (dedup : Verso.Code.Hover.Dedup Html) : Html :=
  Id.run <| html.rewritePostM fun
    | .element name attrs contents => do
      let mut hover? : Option Html := none
      let mut attrs' : Array (String × String) := #[]
      for attr in attrs do
        match attr with
        | ("data-verso-hover", value) =>
          match value.toNat?.bind dedup.get? with
          | some payload => hover? := some payload
          | none => attrs' := attrs'.push attr
        | other => attrs' := attrs'.push other
      let contents := match hover? with
        | some payload => contents ++ .element "span" #[("class", "hover-info")] payload
        | none => contents
      pure <| .element name attrs' contents
    | other => pure other

/-- Render a captured `(DenseSubVersoExport, ManualDeclSnippet)` as self-contained HTML
with inlined `<span class="hover-info">` tooltips (for isolated previews without a hover table). -/
def renderDeclSnippetSelfContained
    (exports : DenseSubVersoExport)
    (snippet : ManualDeclSnippet)
    (badge? : Option Informal.ExternalDeclHeaderBadge := none)
    (origin? : Option Informal.ExternalDeclHeaderSource := none) : Html :=
  let (html, hoverState) :=
    (renderDeclSnippetHtmlWithHovers (m := StateM (Verso.Code.Hover.State Html))
      exports snippet badge? origin?).run {}
  inlineHoverPayloads html hoverState.dedup

end StaticHtml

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
