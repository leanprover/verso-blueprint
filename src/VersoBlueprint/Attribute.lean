/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public meta import Lean
public meta import Lean.DocString.Extension
public meta import VersoManual
public meta import VersoBlueprint.DependencyAnalysis
public meta import VersoBlueprint.Docstring.References
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.ExternalRefSnapshot
public meta import VersoBlueprint.LabelNameParsing

public section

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

end Informal

end

public meta section

namespace Informal

open Lean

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

private def resolveManualTargets (base : Realizations.RealizationBase) (currentDecl : Name)
    (demand : Realizations.UseDemand) (targets : Array AutoDepTarget) :
    CoreM (Array Realizations.AuthoredTarget) := do
  let selected ← targets.flatMapM fun target => do
    match target with
    | .label label => pure #[.bare label demand]
    | .decl decl =>
      let decl := decl.eraseMacroScopes
      let bases ← if decl == currentDecl then pure #[base] else Environment.attachmentsForLeanDecl decl
      if bases.isEmpty then
        throwError "Blueprint dependency declaration '{decl}' has no registered Blueprint attachment; use a string label or tag it with '[blueprint]' first"
      return bases.map fun target => .reachedBase target demand
  return Realizations.canonical selected

private def splitExclusions (targets : Array AutoDepTarget) : Array Name × Array Name :=
  targets.foldl (init := (#[], #[])) fun (labels, decls) target =>
    match target with
    | .label label =>
      (if labels.contains label then labels else labels.push label, decls)
    | .decl decl =>
      let decl := decl.eraseMacroScopes
      (labels, if decls.contains decl then decls else decls.push decl)

private def resolveAttributeDeps (decl : Name) (base : Realizations.RealizationBase)
    (context : Realizations.Context)
    (roles : Array Validation.NativeLean.NativeRole) (cfg : BlueprintAttrConfig)
    (docstring : Option (Name × Array Data.UseRef)) :
    CoreM (Array Realizations.AuthoredUse × Array SourceData.AutoDepSpec) := do
  let opts ← getOptions
  let autoDepsEnabled := DependencyAnalysis.enabled opts cfg.autoDeps
  let (excludedStatementLabels, excludedStatementDecls) := splitExclusions cfg.uses.exclude
  let (excludedProofLabels, excludedProofDecls) := splitExclusions cfg.proofUses.exclude
  let statement ← resolveManualTargets base decl .statement cfg.uses.add
  let proof ← resolveManualTargets base decl .complete cfg.proofUses.add
  let statementLabelExclusions := excludedStatementLabels.map (Realizations.AuthoredTarget.bare · .statement)
  let proofLabelExclusions := excludedProofLabels.map (Realizations.AuthoredTarget.bare · .complete)
  let configured (role : Name) (targets labelExcluded : Array Realizations.AuthoredTarget) :=
    (targets.filter (SourceData.allowsDependency base labelExcluded)).map fun target =>
      { source := base.keyFor role, target : Realizations.AuthoredUse }
  let bodyRole := Validation.NativeLean.roleForAxis roles `proof
  let proofRole := if bodyRole == .statement then `proof else bodyRole.toName
  let docs := docstring.toArray.flatMap fun (format, references) =>
    let source := ({ base with format := Realizations.docstringFormat format }).keyFor `statement
    (SourceData.usesFor source .statement references).filter
      (SourceData.allowsDependency base statementLabelExclusions ·.target)
  let statementUses := configured `statement statement statementLabelExclusions ++ docs
  let proofUses := configured proofRole proof proofLabelExclusions
  let staticStatement := if excludedStatementDecls.isEmpty then statementUses else #[]
  let staticProof := if excludedProofDecls.isEmpty then proofUses else #[]
  let dynamicStatement := if excludedStatementDecls.isEmpty then #[] else statementUses
  let dynamicProof := if excludedProofDecls.isEmpty then #[] else proofUses
  let staticUses := staticStatement ++ staticProof
  let dynamicUses := dynamicStatement ++ dynamicProof
  let inferredDecls : Array SourceData.AutoDepDecl :=
    if autoDepsEnabled then #[{ name := decl, bodyRole := bodyRole.toName }] else #[]
  let autoDeps : Array SourceData.AutoDepSpec :=
    if !inferredDecls.isEmpty || !dynamicUses.isEmpty then
      let proofPlanning? :=
        if !roles.contains .proof && dynamicProof.any (fun use => use.source == base.keyFor `proof) then
          some context
        else none
      #[{
        base
        decls := inferredDecls
        expandHelpers := DependencyAnalysis.verso.blueprint.autoDeps.expandUntagged.get opts
        authoredUses := dynamicUses
        proofPlanning?
        excludedStatementLabels := if inferredDecls.isEmpty then #[] else excludedStatementLabels
        excludedProofLabels := if inferredDecls.isEmpty then #[] else excludedProofLabels
        excludedStatementDecls := if inferredDecls.isEmpty && dynamicStatement.isEmpty then #[] else excludedStatementDecls
        excludedProofDecls := if inferredDecls.isEmpty && dynamicProof.isEmpty then #[] else excludedProofDecls }]
    else #[]
  return (staticUses, autoDeps)

private def registerBlueprintDecl (decl : Name) (cfg : BlueprintAttrConfig) (ref : Syntax) : CoreM Unit := withoutExporting do
  -- Attributes inspect the completed local declaration, not the public axiom
  -- view of a non-exposed definition/theorem. This does not expose its body.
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
  let (manualUses, autoDeps) ← resolveAttributeDeps decl base context roles cfg docstring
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
    planning := if manualUses.any (fun use => use.source == base.keyFor `proof) && !roles.contains .proof then
      #[⟨base.keyFor `proof, context⟩] else #[]
    uses := manualUses
    autoDeps }
  Data.NodeInfo.save ref label (decl? := some decl)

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
