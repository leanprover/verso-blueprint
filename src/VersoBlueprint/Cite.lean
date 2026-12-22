/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Cite.Data
public meta import Lean
public meta import VersoManual.Bibliography
public meta import VersoBlueprint.Cite.Data

public section

namespace Informal.Cite

syntax (name := bib) "bib" ppSpace str : attr

end Informal.Cite

end

public meta section

open Lean Elab Command
open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse

namespace Informal.Cite

open Verso.Genre.Manual.Bibliography

private def labelFromAttr (stx : Syntax) : CoreM Name := do
  match stx with
  | `(attr| bib $lbl:str) => pure (parseBibLabel lbl.getString)
  | _ => throwError "invalid syntax for '[bib]' attribute"

open Lean in
initialize
  registerBuiltinAttribute {
    name := `bib
    ref := by exact decl_name%
    applicationTime := .afterCompilation
    add := fun decl stx kind => do
      unless kind == AttributeKind.global do
        throwError "invalid attribute '[bib]', must be global"
      unless ((← getEnv).getModuleIdxFor? decl).isNone do
        throwError "invalid attribute '[bib]', declaration is in an imported module"
      let label ← labelFromAttr stx
      let decl := decl.eraseMacroScopes
      let prev? := (bibExt.getState (← getEnv)).find? label
      if let some prev := prev? then
        unless prev == decl do
          throwError "duplicate '[bib]' label '{label}': already assigned to '{prev}'"
      modifyEnv fun env =>
        bibExt.addEntry env (label, decl)
    descr := "Registers a Citable declaration with a bibliography label for Informal citation roles"
  }


structure CiteConfig where
  citations : List (Verso.ArgParse.WithSyntax String)
  kind : Option CitePartKind := none
  index : Option String := none

section
variable [Monad m] [MonadInfoTree m] [MonadLiftT CoreM m] [MonadEnv m] [MonadError m] [MonadFileMap m]

private def stringOrName : ValDesc m String := {
  description := "citation label (identifier or string)"
  signature := .String ∪ .Ident
  get := fun
    | .str s => pure s.getString
    | .name n => pure n.getId.toString
    | other => throwError "Expected citation label, got {toMessageData other}"
}

private def citePartKind : ValDesc m CitePartKind := {
  description := "citation sub-part kind (`lemma`, `section`, `theorem`, ...)"
  signature := .String ∪ .Ident
  get := fun
    | .name n =>
      let key := n.getId.toString
      match CitePartKind.parse? key with
      | some kind => pure kind
      | none => throwError "Unknown citation kind '{key}'"
    | .str s =>
      let key := s.getString
      match CitePartKind.parse? key with
      | some kind => pure kind
      | none => throwError "Unknown citation kind '{key}'"
    | other => throwError "Expected citation kind, got {toMessageData other}"
}

private def citePartIndex : ValDesc m String := {
  description := "citation sub-part index (`8`, `4.2`, ...)"
  signature := .Num ∪ .String ∪ .Ident
  get := fun
    | .num n => pure (toString n.getNat)
    | .str s => pure s.getString
    | .name n => pure n.getId.toString
}

partial def CiteConfig.parse : ArgParse m CiteConfig :=
  CiteConfig.mk
    <$> many1 (.positional `citation (.withSyntax stringOrName))
    <*> .named `kind citePartKind true
    <*> .named `index citePartIndex true
where
  many1 p := (· :: ·) <$> p <*> .many p

instance : FromArgs CiteConfig m where
  fromArgs := CiteConfig.parse

end

private def fallbackDecl? (env : Environment) (label : String) : Option Name :=
  let n := parseBibLabel label
  if env.find? n |>.isSome then some n else none

def resolveCitation (stx : Syntax) (label : String) : DocElabM (String × Name) := do
  let env ← getEnv
  if let some decl := lookupDecl? env label then
    return (normalizeLabel label, decl)
  if let some decl := fallbackDecl? env label then
    return (normalizeLabel label, decl)
  throwErrorAt stx "Unknown bibliography label '{label}'"


end Informal.Cite

namespace Informal

open Verso.Genre.Manual.Bibliography

private def mkItems (config : Cite.CiteConfig) : DocElabM (Array (TSyntax `term)) := do
  let citations ← config.citations.mapM (fun c => Cite.resolveCitation c.syntax c.val)
  citations.toArray.mapM fun (label, decl) =>
    `(Informal.Cite.CiteItem.mk $(quote label) $(mkIdent decl))

private def citeRoleImpl (style : Cite.CitationStyle) (config : Cite.CiteConfig)
    (extra : Array (Lean.Doc.VersoInline)) : DocElabM Term := do
  let items ← mkItems config
  let inlines ← extra.mapM elabInline
  ``(Verso.Doc.Inline.other
    (Informal.Cite.Inline.bpCite
      ([$items,*] : List Informal.Cite.CiteItem)
      $(quote style)
      $(quote config.kind)
      $(quote config.index))
    #[$inlines,*])

@[role]
def citep : RoleExpanderOf Cite.CiteConfig
  | config, extra => citeRoleImpl .parenthetical config extra

@[role]
def citet : RoleExpanderOf Cite.CiteConfig
  | config, extra => citeRoleImpl .textual config extra

@[role]
def citehere : RoleExpanderOf Cite.CiteConfig
  | config, extra => citeRoleImpl .here config extra

end Informal

end
