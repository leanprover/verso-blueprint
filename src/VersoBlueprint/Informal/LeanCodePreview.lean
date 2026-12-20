/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Verso
import VersoManual
import VersoManual.InlineLean.Block
import VersoBlueprint.Data
import VersoBlueprint.Informal.LeanCodePreviewKey
import VersoBlueprint.Informal.ExternalCode
import VersoBlueprint.PreviewRender
import VersoBlueprint.TraversalIndex

namespace Informal.LeanCodePreview

open Lean

/-- Lean blocks preserved by traversal and rendered by Cast in code previews. -/
def isLeanBlock (container : Verso.Genre.Manual.Block) : Bool :=
  container.name == ``Verso.Genre.Manual.InlineLean.Block.lean ||
    container.name == ``Verso.Genre.Manual.Block.lean

abbrev ManualBlock := Verso.Doc.Block Verso.Genre.Manual

/-- Cast reads highlighted Lean from the extension payload. Verso may also
supply the raw source as one code child. Preserve any richer content by
leaving that panel to the native renderer. -/
def supportsCast (blocks : Array ManualBlock) : Bool :=
  !blocks.isEmpty && blocks.all fun
    | .other ext #[] | .other ext #[.code _] => isLeanBlock ext
    | _ => false

/--
Dedicated traversal domain for Lean code previews emitted as preview data.

Unlike `PreviewCache`, this domain is only for Lean-code preview bodies.
External entries target Lean declarations; inline entries target the individual
source code-block identity.
-/
def domainName : Name := Informal.LeanCodePreviewKey.domainName
/--
Canonical internal preview target for one external Lean declaration.

The external preview namespace mirrors regular Lean names so declaration
previews can be shared across references.
-/
def targetName (decl : Name) : Name :=
  Informal.LeanCodePreviewKey.targetName decl

def lookupKey (decl : Name) : String :=
  Informal.LeanCodePreviewKey.lookupKey decl

inductive Source where
  | inlineBlocks (label : Name) (blocks : Array ManualBlock) (sourceLocation : Informal.Data.SourceLocationResult)
  | externalDecl (decl : Informal.Data.ExternalRef)
deriving Inhabited, Repr, ToJson, FromJson

/--
Canonical Lean-code preview payload.

External declaration previews use the declaration name as the target. Inline
code previews use the source code-block identity as the target, so multiple
declarations from the same inline block share one preview entry.
-/
structure Entry where
  target : Name
  source : Source
  sourceModule? : Option Name := none
deriving Inhabited, Repr, ToJson, FromJson

def Entry.ofInlineBlocks
    (target label : Name)
    (blocks : Array ManualBlock)
    (sourceLocation : Informal.Data.SourceLocationResult)
    (sourceModule? : Option Name := none) : Entry :=
  { target := target.eraseMacroScopes, source := .inlineBlocks label blocks sourceLocation, sourceModule? }

def Entry.ofExternalDecl (target : Name) (decl : Informal.Data.ExternalRef) : Entry :=
  { target := target.eraseMacroScopes, source := .externalDecl decl }

/-- Normalize an external declaration reference for the shared canonical preview:
always use the canonical name, and do not let one occurrence's explicit render error
poison the shared hover when a canonical snippet payload is available in `state`. -/
def canonicalExternalDeclRef (state : Verso.Genre.Manual.TraverseState)
    (decl : Informal.Data.ExternalRef) : Informal.Data.ExternalRef :=
  let hasStoredSnippet := Informal.TraversalIndex.ExternalDeclSnippets.hasSnippet state decl.canonical
  { decl with
    written := decl.canonical
    renderError? := if decl.present && hasStoredSnippet then none else decl.renderError? }

/-- True when `incoming` strictly improves an existing stored canonical preview
(absent -> present, or errored -> error-free). -/
def shouldUpgradeExternalDecl (existing? : Option Informal.Data.ExternalRef)
    (incoming : Informal.Data.ExternalRef) : Bool :=
  match existing? with
  | none => true
  | some existing =>
    (!existing.present && incoming.present) ||
    (existing.present && incoming.present && existing.renderError?.isSome && incoming.renderError?.isNone)

def title (decl : Name) : String :=
  s!"Lean declaration {decl}"

def renderWithState
    (entry : Entry)
    (impls : Verso.Genre.Manual.ExtensionImpls)
    (state : Verso.Genre.Manual.TraverseState)
    (lookupSnippet : ExternalCode.DeclSnippetLookup)
    (logError : String → IO Unit := fun _ => pure ())
    (hoverState : Verso.Code.Hover.State Verso.Output.Html := {}) :
    IO Informal.RenderedManualHtml := do
  match entry.source with
  | .inlineBlocks _label blocks _sourceLocation =>
    Informal.renderManualBlocksHtmlWithStateAndHovers blocks impls state
      (logError := logError) (hoverState := hoverState)
  | .externalDecl decl =>
    let (html, hoverState) := Informal.ExternalCode.renderPreviewHtmlWithCacheHovers #[decl] hoverState
      lookupSnippet
    pure { html, hoverState }

end Informal.LeanCodePreview

namespace Informal.TraversalIndex.LeanCodePreviews

/-- Decode one Lean-code preview entry while retaining malformed-entry diagnostics. -/
def decodedEntry? (state : Verso.Genre.Manual.TraverseState) (previewKey : String) :
    Option (Except Informal.TraversalIndex.DecodeError
      (Informal.TraversalIndex.StoredEntry Informal.LeanCodePreview.Entry)) := do
  let obj ← object? state previewKey
  pure <| Informal.TraversalIndex.decodeObjectData obj

/-- Decode one Lean-code preview entry, returning `none` when the entry is missing or malformed. -/
def entry? (state : Verso.Genre.Manual.TraverseState) (previewKey : String) :
    Option Informal.LeanCodePreview.Entry := do
  let decoded ← decodedEntry? state previewKey
  match decoded with
  | .error _ => none
  | .ok stored => some stored.data

/-- Decode every Lean-code preview store entry, preserving per-entry decode errors. -/
def entries (state : Verso.Genre.Manual.TraverseState) :
    Array (Except Informal.TraversalIndex.DecodeError
      (Informal.TraversalIndex.StoredEntry Informal.LeanCodePreview.Entry)) :=
  Informal.TraversalIndex.decodeStoreEntries state domainName

end Informal.TraversalIndex.LeanCodePreviews
