/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import SubVerso.Highlighting
public import VersoBlueprint.DeclarationRoles
public import VersoBlueprintRuntime.DeclSnippet

public section

open Lean Meta

namespace Informal

inductive ExternalDeclRenderError where
  | moduleUnavailable (decl : Name)
  | exception (decl : Name) (message : String)
  deriving Repr, Inhabited, DecidableEq, Lean.ToJson, Lean.FromJson, Lean.Quote

def ExternalDeclRenderError.message : ExternalDeclRenderError → String
  | .moduleUnavailable decl => s!"module unavailable for {decl}"
  | .exception decl message => s!"{decl}: {message}"

/-- Run a declaration capture with deterministic snippet-local binder names (`_uniq.<N>`)
and restore the caller's `Core.State.ngen` afterwards (RAII). -/
private def withDeterministicDeclNameGen (decl : Name) (k : MetaM α) : MetaM α := do
  let saved ← getNGen
  setNGen { namePrefix := Name.str `_bp_render decl.eraseMacroScopes.toString, idx := 1 }
  try
    k
  finally
    setNGen saved

/-- Pin options, namespace, open declarations, and fresh-name generation so capturing
a declaration depends only on `(decl, ConstantInfo)` in the environment and never on
chapter-local `pp.*` options, `open` directives, or earlier elaboration state.
Setting `currNamespace` to the declaration's own defining namespace keeps sibling
and self-references (such as inductive constructor return types) concise while
remaining purely a function of `decl`. -/
def withCanonicalDeclRenderContext (decl : Name) (k : MetaM α) : MetaM α := do
  let currentOpts ← getOptions
  let mut canonicalOpts : Options := {}
  if let some maxHb := currentOpts.find? `maxHeartbeats then
    canonicalOpts := canonicalOpts.insert `maxHeartbeats maxHb
  if let some maxRd := currentOpts.find? `maxRecDepth then
    canonicalOpts := canonicalOpts.insert `maxRecDepth maxRd
  let declNs := decl.eraseMacroScopes.getPrefix
  withOptions (fun _ => canonicalOpts) <|
    withTheReader Core.Context
      (fun ctx => { ctx with currNamespace := declNs, openDecls := [] }) <|
      withDeterministicDeclNameGen decl k

/-- A declaration row's status: its mark, as headings and the Lean code popup show it,
and a tooltip saying what the mark means. Shared with the VIR browser renderer. -/
abbrev ExternalDeclHeaderBadge := VersoBlueprint.DeclSnippet.DeclHeaderBadge

/-- Where a declaration comes from: a short origin label, its source path and its link.
Shared with the VIR browser renderer. -/
abbrev ExternalDeclHeaderSource := VersoBlueprint.DeclSnippet.DeclHeaderOrigin

deriving instance Lean.ToJson, Lean.FromJson for VersoBlueprint.DeclSnippet.DeclHeaderOrigin

/-- `name` written relative to `parent` wherever a token spells it out in full. The token
keeps its hover, so the full name is one hover away. -/
partial def relativeConstName (parent name : Name) :
    SubVerso.Highlighting.Highlighted → SubVerso.Highlighting.Highlighted
  | .token tok =>
    if tok.content == name.toString then
      .token { tok with content := (name.replacePrefix parent .anonymous).toString }
    else .token tok
  | .seq hs => .seq (hs.map (relativeConstName parent name))
  | .span info h => .span info (relativeConstName parent name h)
  | .tactics info startPos endPos h => .tactics info startPos endPos (relativeConstName parent name h)
  | h => h

end Informal
