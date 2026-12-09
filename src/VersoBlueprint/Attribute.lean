/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Lean.DocString.Extension
import VersoManual
import VersoBlueprint.DependencyAnalysis
import VersoBlueprint.Docstring.References
import VersoBlueprint.Environment
import VersoBlueprint.ExternalRefSnapshot
import VersoBlueprint.LabelNameParsing

namespace Informal

open Lean

syntax blueprintDepTerm := "-"? (ident <|> str)
syntax blueprintDepList := "[" blueprintDepTerm,* "]"
declare_syntax_cat blueprintAttrOption
syntax (name := blueprintAutoDepsAttrOption) "(" &"autoDeps" " := " ident ")" : blueprintAttrOption
syntax (name := blueprintDocstringAttrOption) "(" &"docstring" " := " ident ")" : blueprintAttrOption
syntax (name := blueprintUsesAttrOption) "(" &"uses" " := " blueprintDepList ")" : blueprintAttrOption
syntax (name := blueprintProofUsesAttrOption) "(" &"proofUses" " := " blueprintDepList ")" : blueprintAttrOption
syntax (name := blueprint) "blueprint" (ppSpace str)? (ppSpace blueprintAttrOption)* : attr

private inductive AutoDepTarget where
  | label (label : Data.Label)
  | decl (decl : Name)
deriving Repr

private structure AutoDepEntries where
  add : Array AutoDepTarget := #[]
  exclude : Array AutoDepTarget := #[]
deriving Inhabited, Repr

private def AutoDepEntries.append (current incoming : AutoDepEntries) : AutoDepEntries :=
  {
    add := current.add ++ incoming.add
    exclude := current.exclude ++ incoming.exclude
  }

private structure BlueprintAttrConfig where
  label : Data.Label
  autoDeps : Option Bool := none
  docstring : Bool := true
  uses : AutoDepEntries := {}
  proofUses : AutoDepEntries := {}
deriving Inhabited, Repr

private def validateDeclKind (decl : Name) (info : ConstantInfo) : CoreM Unit :=
  match Informal.Data.ConstantInfo.blueprintNodeKind? info with
  | some _ => pure ()
  | none =>
    throwError "invalid '[blueprint]' target '{decl}': expected a definition-like declaration or theorem, got {Informal.Data.ConstantInfo.blueprintKindText info}"

private def manualUseRef (label : Data.Label) : Data.UseRef :=
  { label }

private def pushTargetUnique (targets : Array AutoDepTarget) (target : AutoDepTarget) :
    Array AutoDepTarget :=
  match target with
  | .label label =>
    if targets.any (fun
      | .label existing => existing == label
      | _ => false) then targets else targets.push target
  | .decl decl =>
    let decl := decl.eraseMacroScopes
    if targets.any (fun
      | .decl existing => existing.eraseMacroScopes == decl
      | _ => false) then targets else targets.push (.decl decl)

private def parseLabel (label : String) : Data.Label :=
  LabelNameParsing.parse label

/--
Use a declaration's fully qualified spelling as an opaque Blueprint label.

The `Name.mkSimple` representation is deliberate: string-authored Blueprint
references use the same opaque-label parser rather than Lean namespace
resolution.
-/
private def defaultLabelForDecl (decl : Name) : Data.Label :=
  parseLabel decl.eraseMacroScopes.toString

private def parseDepList : TSyntax ``blueprintDepList → CoreM AutoDepEntries
  | `(blueprintDepList| [$[$deps:blueprintDepTerm],*]) => do
    deps.foldlM (init := {}) fun cfg dep => do
      match dep with
      | `(blueprintDepTerm| $id:ident) =>
        let decl ← Lean.Elab.realizeGlobalConstNoOverloadWithInfo id
        return { cfg with add := pushTargetUnique cfg.add (.decl decl) }
      | `(blueprintDepTerm| -$id:ident) =>
        let decl ← Lean.Elab.realizeGlobalConstNoOverloadWithInfo id
        return { cfg with exclude := pushTargetUnique cfg.exclude (.decl decl) }
      | `(blueprintDepTerm| $label:str) =>
        return { cfg with add := pushTargetUnique cfg.add (.label (parseLabel label.getString)) }
      | `(blueprintDepTerm| -$label:str) =>
        return { cfg with exclude := pushTargetUnique cfg.exclude (.label (parseLabel label.getString)) }
      | _ => throwError "unsupported dependency syntax in '[blueprint]' attribute"
  | _ => throwError "unsupported dependency list syntax in '[blueprint]' attribute"

private def elabBlueprintOptions
    (cfg : BlueprintAttrConfig)
    (opts : Array (TSyntax `blueprintAttrOption)) :
    CoreM BlueprintAttrConfig := do
  let mut cfg := cfg
  for opt in opts do
    match opt with
    | `(blueprintAttrOption| (autoDeps := $value:ident)) =>
      match value.getId.eraseMacroScopes with
      | `true => cfg := { cfg with autoDeps := some true }
      | `false => cfg := { cfg with autoDeps := some false }
      | _ => throwErrorAt value "'autoDeps' expects 'true' or 'false'"
    | `(blueprintAttrOption| (docstring := $value:ident)) =>
      match value.getId.eraseMacroScopes with
      | `true => cfg := { cfg with docstring := true }
      | `false => cfg := { cfg with docstring := false }
      | _ => throwErrorAt value "'docstring' expects 'true' or 'false'"
    | `(blueprintAttrOption| (uses := $deps:blueprintDepList)) =>
      let deps ← parseDepList deps
      cfg := { cfg with uses := cfg.uses.append deps }
    | `(blueprintAttrOption| (proofUses := $deps:blueprintDepList)) =>
      let deps ← parseDepList deps
      cfg := { cfg with proofUses := cfg.proofUses.append deps }
    | _ => throwError "unsupported option syntax in '[blueprint]' attribute"
  return cfg

private def elabBlueprintConfig (decl : Name) : Syntax → CoreM BlueprintAttrConfig
  | `(attr| blueprint $label:str $[$opts:blueprintAttrOption]*) =>
    elabBlueprintOptions { label := parseLabel label.getString } opts
  | `(attr| blueprint $[$opts:blueprintAttrOption]*) =>
    elabBlueprintOptions { label := defaultLabelForDecl decl } opts
  | _ => throwError "invalid syntax for '[blueprint]' attribute"

private def resolveManualTargets (base : Realizations.RealizationBase)
    (currentDecl : Name) (targets : Array AutoDepTarget) : CoreM (Array Data.UseRef) := do
  targets.foldlM (init := #[]) fun acc target => do
    match target with
    | .label label => return pushUnique acc (manualUseRef label)
    | .decl decl =>
      let decl := decl.eraseMacroScopes
      let bases ← if decl == currentDecl then pure #[base] else Environment.attachmentsForLeanDecl decl
      if bases.isEmpty then
        throwError "Blueprint dependency declaration '{decl}' has no registered Blueprint attachment; use a string label or tag it with '[blueprint]' first"
      return bases.foldl (fun acc target => pushUnique acc {
        label := target.node, targetOrigin := some target.origin }) acc

private def allowsDependency (origin : Name) (excluded : Array Data.UseRef) (ref : Data.UseRef) : Bool :=
  !excluded.any fun exclusion =>
    exclusion.label == ref.label && exclusion.targetOrigin.all (· == ref.targetOrigin.getD origin)

private def collectAxisDeps (base : Realizations.RealizationBase) (currentDecl axis role : Name)
    (inferred : Array SourceData.UseDeclaration) (manual : AutoDepEntries) :
    CoreM (Array SourceData.UseDeclaration × Array Data.UseRef) := do
  let explicit ← resolveManualTargets base currentDecl manual.add
  let excluded ← resolveManualTargets base currentDecl manual.exclude
  let excluded := excluded.push { label := base.node, targetOrigin := some base.origin }
  let allows := allowsDependency base.origin excluded
  let inferred := inferred.filter fun use => use.axis == axis && allows use.reference
  let deferredOwner := !Validation.NativeLean.roleOwnsAxis role axis
  let owner := Realizations.UseOwner.realization base.origin base.format
    (some (if deferredOwner then axis else role))
  let manualUses := (SourceData.usesFor base.node owner axis (explicit.filter allows)).map
    fun use => { use with deferredOwner }
  return (inferred ++ manualUses, excluded)

private def resolveAutoDeps (decl : Name) (base : Realizations.RealizationBase)
    (roles : Array Validation.NativeLean.NativeRole) (cfg : BlueprintAttrConfig) (docstring : Option (Name × Array Data.UseRef)) :
    CoreM (Array SourceData.UseDeclaration) := do
  let inferred ←
    if DependencyAnalysis.enabled (← getOptions) cfg.autoDeps then
      DependencyAnalysis.inferDeclUses base #[decl]
    else
      pure #[]
  let (statement, excluded) ← collectAxisDeps base decl `statement `statement inferred cfg.uses
  let role := Validation.NativeLean.roleForAxis roles `proof
  let (proof, _) ← collectAxisDeps base decl `proof role.toName inferred cfg.proofUses
  let docs := docstring.toArray.flatMap fun (format, references) =>
    SourceData.usesFor base.node (.realization base.origin (Realizations.docstringFormat format)
      (some `statement)) `statement (references.filter (allowsDependency base.origin excluded))
  return statement ++ proof ++ docs

private def registerBlueprintDecl (decl : Name) (cfg : BlueprintAttrConfig) (ref : Syntax) : CoreM Unit := do
  let decl := decl.eraseMacroScopes
  let label := cfg.label.eraseMacroScopes
  let env ← getEnv
  let some info := env.find? decl
    | throwError "unknown declaration '{decl}'"
  validateDeclKind decl info
  let docstring := if cfg.docstring then
    match Docstring.directCompiled env decl with
    | .ok doc => if Docstring.isNonEmpty doc then some (Docstring.format doc, Docstring.directUses doc) else none
    | .error .ambiguous => some (`verso, #[])
    | .error .missing => none
    else none
  let (base, context) ← Environment.nativeOwner label decl
  let roles ← Validation.NativeLean.declarationRoles info
  let deps ← resolveAutoDeps decl base roles cfg docstring
  let opts ← getOptions
  let extRef ←
    registerExternalRefAtCurrentDir opts (Data.ExternalRef.ofName decl .blueprintAttr)

  let some position := ref.getPos?
    | throwError "'[blueprint]' attributes require a stable source position"
  let source ← Data.SourceLocation.ofSyntax? ref
  let moduleName ← getMainModule
  let fact : Contributions.Record := {
    id := {
      moduleName
      producer := `blueprint.attribute
      subject := decl
      site := position.byteIdx
      slot := 0 }
    label
    nativeAssociations := #[{
      realization := base, context
      placement := `statement, reference := extRef }]
    priority := none
    source }
  let sources ← docstring.toArray.mapM fun (format, directUses) =>
    Environment.sourceAt label base.origin (some `statement) none (Realizations.docstringFormat format)
      (.ownDocstring { moduleName, canonical := decl, directUses }) ref
  discard <| Environment.contributeAttribute fact {
    introduces := true
    sources
    uses := deps }

open Lean in
initialize
  registerBuiltinAttribute {
    name := `blueprint
    ref := by exact decl_name%
    applicationTime := .afterCompilation
    add := fun decl stx kind => do
      unless kind == AttributeKind.global do
        throwError "invalid attribute '[blueprint]', must be global"
      unless ((← getEnv).getModuleIdxFor? decl).isNone do
        throwError "invalid attribute '[blueprint]', declaration is in an imported module"
      let cfg ← elabBlueprintConfig decl stx
      registerBlueprintDecl decl cfg stx
    descr := "Registers a compiled declaration as a Blueprint node, using its qualified declaration name as the default label; supports opt-in automatic dependency inference"
  }

end Informal
