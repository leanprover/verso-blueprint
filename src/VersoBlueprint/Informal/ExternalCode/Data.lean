/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoBlueprint.DirectiveArgParsing
public import VersoBlueprint.ExternalDeclRender
public import VersoBlueprint.ExternalRefSnapshot.Data
public import VersoBlueprint.LeanNameParsing
public import VersoBlueprintRuntime.DeclSnippet

public section

/-!
Parsing and data-level resolution for external Lean declarations attached to an
informal block via `(lean := "...")`. HTML panel rendering lives in
`Informal.ExternalCode.Render`.
-/

namespace Informal

/--
If enabled, unresolved or ambiguous external Lean names in `(lean := "...")` are treated as
errors instead of warnings.
-/
register_option verso.blueprint.externalCode.strictResolve : Bool := {
  defValue := false
  descr := "Treat unresolved or ambiguous `(lean := ...)` external references as errors"
}

namespace ExternalCode

open Lean

/--
Parse and normalize `(lean := "a,b,c")` directive values into canonical external refs.

Returns `(refs, invalidEntries)` where invalid entries keep the original token plus parse error.
-/
def parseExternalCodeList (lean : Option String) :
    Array Data.ExternalRef × Array String :=
  match lean with
  | none => (#[], #[])
  | some s =>
    (DirectiveArgParsing.splitCommaSeparatedList s).foldl (init := (#[], #[])) fun (acc, invalid) ref =>
      match LeanNameParsing.parseE ref with
      | .ok name =>
        let extRef := Data.ExternalRef.ofName name .directiveLean
        (acc.push extRef, invalid)
      | .error err =>
        (acc, invalid.push s!"{ref} ({err})")

/-- An explicit capture failure takes precedence over any available payload. -/
private def resolvePresentSnippet (lookup : Name → Option α) (decl : Data.ExternalRef) :
    Except ExternalDeclRenderError α := do
  if let some err := decl.renderError? then throw err
  let some snippet := lookup decl.canonical | throw (.moduleUnavailable decl.canonical)
  return snippet

/-- Headings and folded panels need the same failure decision as individual rows. -/
def withResolvedRenderError (hasSnippet : Name → Bool)
    (decl : Data.ExternalRef) : Data.ExternalRef :=
  if !decl.present then decl else
  match resolvePresentSnippet (fun name => guard (hasSnippet name)) decl with
  | .ok _ => decl
  | .error err => { decl with renderError? := some err }

/-- Compute the declaration header status badge for one external reference
occurrence (shared by live page/panel rendering and native grafts). -/
def headerBadgeForDecl (decl : Data.ExternalRef) : VersoBlueprint.DeclSnippet.DeclHeaderBadge :=
  Data.declarationBadge decl.provedStatus decl.present

/-- Resolve an occurrence once, using a locator for the manifest or a decoded
snippet for static output. Missing names and failures need no rendering resources. -/
def resolveDeclRow (lookup : Name → Option α) (decl : Data.ExternalRef) (Inline : Type := Empty) :
    VersoBlueprint.DeclSnippet.DeclRow α Inline :=
  if !decl.present then .missing decl.written.toString else
  match resolvePresentSnippet lookup decl with
  | .error err => .renderError decl.written.toString err.message decl.sourceHref?
  | .ok snippet => .snippet snippet (some (headerBadgeForDecl decl)) (externalDeclHeaderOriginOfRef? decl)

end ExternalCode
end Informal
