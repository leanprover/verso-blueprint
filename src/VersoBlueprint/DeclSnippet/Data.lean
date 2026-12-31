/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import SubVerso.Highlighting.Export
public import VersoBlueprintRuntime.DeclSnippet
public import VersoBlueprint.ChunkStore
public import VersoBlueprint.Docstring.Manual
public import VersoBlueprint.ExternalDeclRender
public import Vir.Package.JsonSafeWriter
public import Vir.Package.JsonSafeReader
meta import Vir.Compiler.Interface.JsonSafeWriter
meta import Vir.Compiler.Interface.JsonSafeReader
public import VersoBlueprint.Lib.VersoCast

public section

/-!
Native capture types, declaration packing and VIR codecs for Verso Manual blocks
and dense `SubVerso.Highlighting.Export` tables. Chapter capture produces a payload
per declaration. Only the merged chunks and popup rows cross the browser boundary.
The native and browser readers share the same `json-safe-v1` codecs.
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
  DeclKind, Visibility, DeclModifier, DeclSectionKind, ChunkLocator, DeclHeaderBadge

run_elab do
  let row := Lean.mkConst ``DeclPopupItem
  Vir.Interface.JsonSafeWriter.generateJson `VersoBlueprint.DeclSnippet.writeDeclPopupItemJson row
  Vir.Interface.JsonSafeReader.generate `VersoBlueprint.DeclSnippet.readDeclPopupItemJson row

/-- The browser and native readers share the manifest's JSON-safe row format. -/
instance : Lean.ToJson DeclPopupItem where
  toJson := writeDeclPopupItemJson

instance : Lean.FromJson DeclPopupItem where
  fromJson? := readDeclPopupItemJson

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
  discard <| snippet.remapCodeIds fun codeId => do
    exports.checkCodeRoot codeId maxDepth
    return codeId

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

-- Auto-generated VIR wire codecs (`json-safe-v1`) directly from the concrete Lean types.
run_elab do
  let chunk := Lean.mkConst ``VersoBlueprint.DeclSnippet.ManualDeclChunk
  Vir.Interface.JsonSafeWriter.generate `VersoBlueprint.DeclSnippet.encodeDeclChunk chunk
  Vir.Interface.JsonSafeReader.generate `VersoBlueprint.DeclSnippet.readDeclChunk chunk

end VersoBlueprint.DeclSnippet

namespace Informal.DeclSnippet

open Lean
open SubVerso.Highlighting
open VersoBlueprint (ChunkLocator)
open VersoBlueprint.DeclSnippet

/-- Static rendering and the browser writer share the same structured chunk. -/
abbrev EmittedDeclChunk := VersoBlueprint.NamedChunk ManualDeclChunk

/-- Encode the chunk into VIR `json-safe-v1` wire format for `-verso-data/snippets/`. -/
def EmittedDeclChunk.json (c : EmittedDeclChunk) : String :=
  encodeDeclChunk c.chunk

/-- Project-scoped bundle of packed declaration snippet chunks and their per-declaration locators. -/
structure RenderExternalDeclSnippets where
  locators : Array (Name × ChunkLocator) := #[]
  chunks : Array EmittedDeclChunk := #[]
deriving Repr, Inhabited, BEq, ToJson, FromJson

/-- Access to the two parts of a declaration snippet store. Rendering a single
block can use the traversal index directly. A site build can share decoded
chunks across all of its panels. -/
structure Lookup where
  locator? : Name → Option ChunkLocator
  chunk? : String → Option EmittedDeclChunk

/-- Index a batch of already decoded chunks once, preserving the supplied
name resolution (including the original structured Lean names). -/
def Lookup.ofChunks (locator? : Name → Option ChunkLocator)
    (chunks : Array EmittedDeclChunk) : Lookup :=
  let index := chunks.foldl (init := ({} : Std.HashMap String EmittedDeclChunk))
    fun acc chunk => acc.insert chunk.chunkName chunk
  { locator?, chunk? := index.get? }

/-- Resolve exactly the revision and record selected by the popup row. -/
def Lookup.resolve? (lookup : Lookup) (loc : ChunkLocator) :
    Option (DenseSubVersoExport × ManualDeclSnippet) := do
  let emitted ← lookup.chunk? loc.chunkName
  guard (emitted.chunkName == loc.chunkName && emitted.revision == loc.revision)
  pure (emitted.chunk.exports, ← emitted.chunk.record? loc.recordKey)

def Lookup.snippet? (lookup : Lookup) (decl : Name) :
    Option (DenseSubVersoExport × ManualDeclSnippet) :=
  (lookup.locator? decl).bind lookup.resolve?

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

/-- Merge one sorted batch, interning highlighted code across its payloads. -/
private def mergeDeclPayloads (payloads : Array (Name × ManualDeclPayload)) :
    Except String ManualDeclChunk := do
  let (records, st) ← (go payloads).run {}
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
    for (decl, payload) in sorted do
      let exp := payload.exports
      let fuel := exp.code.size + exp.messageContents.size + exp.goals.size + 2
      let remap := payload.snippet.remapCodeIds (mergeCode exp fuel)
      let (snippet, _) ← remap.run (PayloadRemapCache.empty exp)
      records := records.push (decl.toString, snippet)
    return records

/-- Pack each canonical declaration once. Keep the structured name in the
native lookup and use its printed form as the record key on disk. -/
def RenderExternalDeclSnippets.ofPayloads
    (payloads : Array (Name × ManualDeclPayload)) (maxDeclsPerChunk : Nat := 32) :
    Except String RenderExternalDeclSnippets := do
  let mut seen : Std.HashSet String := {}
  let mut unique := #[]
  for (decl, payload) in payloads do
    let canonical := decl.eraseMacroScopes
    let key := canonical.toString
    if seen.contains key then continue
    seen := seen.insert key
    unique := unique.push (canonical, payload)
  let (chunks, locators) ← VersoBlueprint.declSnippetStore.packM Name.toString
    mergeDeclPayloads encodeDeclChunk unique maxDeclsPerChunk
  return { locators, chunks }

end Informal.DeclSnippet
