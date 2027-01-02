/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public meta import Lean.Elab.InfoTree.Types
public meta import VersoManual
public meta import VersoBlueprint.Data
public meta import VersoBlueprint.DependencyAnalysis
public meta import VersoBlueprint.DirectiveArgParsing
public meta import VersoBlueprint.Docstring.Compiled
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.ExternalModuleSource
public meta import VersoBlueprint.Informal.ExternalCode
public meta import VersoBlueprint.Informal.LabelArg
public meta import VersoBlueprint.Informal.UseConfig
public meta import VersoBlueprint.LabelNameParsing

public meta section

namespace Informal

open Verso Doc Elab
open Verso.ArgParse
open Lean Elab

/--
Raw configuration accepted by informal block directives.

This is the parser boundary for block options such as `(lean := ...)`,
`(tags := ...)`, and metadata-only dependency edges written as
`(uses := "label1, label2")`. The optional `(uses_origin := ...)` and
`(uses_intent := ...)` strings are parsed here with the same accepted values as
inline `{uses ...}` metadata. Invalid dependency metadata is retained so
`resolveForDirective` can report block-specific diagnostics at the user-written
label while still recovering with default metadata.
-/
structure Config where
  /-- The block label used for environment registration and diagnostics. -/
  label : Data.Label
  /-- Syntax node of the original label argument. -/
  labelSyntax : Syntax := Syntax.missing
  /-- Optional short human-readable title shown beside the statement heading. -/
  title : Option String := none
  /-- Canonical declaration from the Lean attachment whose own comment supplies the statement. -/
  leanDocstring : Option String := none
  /-- Optional local override for automatic dependency inference. -/
  autoDeps : Option Bool := none
  /-- Optional parent node label. -/
  parent : Option Data.Parent := none
  /-- Raw priority option, normalized during directive resolution. -/
  priority : Option String := none
  /-- Optional author id for statement metadata. -/
  owner : Option Data.AuthorId := none
  /-- Normalized tag names, deduplicated in source order. -/
  tags : Array String := #[]
  policyOptOuts : Option String := none
  /-- Raw effort option, normalized during directive resolution. -/
  effort : Option String := none
  /-- Optional PR URL associated with this statement. -/
  prUrl : Option String := none
  /-- Optional tracking-issue URL associated with this statement. -/
  issueUrl : Option String := none
  /-- Metadata-only dependency edges declared with `(uses := ...)`. -/
  metadataUses : Array Data.UseRef := #[]
  /-- Invalid block-level dependency origin string, when present. -/
  invalidMetadataUseOrigin : Option String := none
  /-- Invalid block-level dependency intent string, when present. -/
  invalidMetadataUseIntent : Option String := none
  /-- Authored declaration list, parsed as a unit at directive resolution. -/
  externalCode : Option String := none
--  hide : Bool := false

private def normalizePriority? (raw : String) : Option String :=
  match raw.trimAscii.toString.toLower with
  | "high" => some "high"
  | "medium" => some "medium"
  | "low" => some "low"
  | _ => none

private def normalizeEffort? (raw : String) : Option String :=
  match raw.trimAscii.toString.toLower with
  | "small" | "s" => some "small"
  | "medium" | "m" => some "medium"
  | "large" | "l" => some "large"
  | _ => none

private def normalizeTags (raw : String) : Array String :=
  DirectiveArgParsing.splitCommaSeparatedList raw
    |>.map (fun tag => tag.trimAscii.toString.toLower)
    |>.foldl (init := #[]) fun acc tag => if acc.contains tag then acc else acc.push tag

section
variable [Monad m] [MonadInfoTree m] [MonadResolveName m] [MonadLiftT CoreM m] [MonadEnv m]
    [MonadError m] [MonadFileMap m] [MonadLog m] [AddMessageContext m] [MonadOptions m]

def Config.parse : ArgParse m Config :=
  (fun (labelArg : Verso.ArgParse.WithSyntax String) title lean leanDocstring autoDeps parent priority owner tags effort prUrl
      issueUrl uses usesOrigin usesIntent optOuts =>
    let parsedLabel := LabelArg.parse labelArg
    let useMetadata := UseConfig.parseMetadata usesOrigin usesIntent
    {
      label := parsedLabel.label
      labelSyntax := parsedLabel.labelSyntax
      title
      leanDocstring
      autoDeps := autoDeps
      parent := parent.map LabelNameParsing.parse
      priority := priority
      owner := owner.map LabelNameParsing.parse
      tags := normalizeTags (tags.getD "")
      policyOptOuts := optOuts
      effort := effort
      prUrl := prUrl.map (·.trimAscii.toString)
      issueUrl := issueUrl.map (·.trimAscii.toString)
      metadataUses := UseConfig.refsForLabels (UseConfig.parseLabels uses) useMetadata
      invalidMetadataUseOrigin := useMetadata.invalidOrigin
      invalidMetadataUseIntent := useMetadata.invalidIntent
      externalCode := lean
    }) <$> .positional `label (.withSyntax .string) <*> .named `title .string true
        <*> .named `lean .string true
        <*> .named `leanDocstring .string true <*> .named' `autoDeps true
        <*> .named `parent .string true <*> .named `priority .string true <*> .named `owner .string true
        <*> .named `tags .string true <*> .named `effort .string true <*> .named `pr_url .string true
        <*> .named `issue_url .string true
        <*> .named `uses .string true <*> .named `uses_origin .string true <*> .named `uses_intent .string true
        <*> .named `policyOptOuts .string true

instance : FromArgs Config m where
  fromArgs := Config.parse

end

private def resolvePriority? {m}
    [Monad m] [MonadOptions m] [MonadLog m] [AddMessageContext m] [MonadFileMap m]
    (cfg : Config) (isProof : Bool) : m (Option String) := do
  match cfg.priority with
  | none => pure none
  | some raw =>
    match normalizePriority? raw with
    | some normalized =>
      if isProof then
        logErrorAt cfg.labelSyntax m!"Label {cfg.label} cannot use '(priority := ...)' in a proof block"
        pure none
      else
        pure (some normalized)
    | none =>
      logErrorAt cfg.labelSyntax m!"Label {cfg.label} has invalid '(priority := \"{raw}\")'; expected one of \"high\", \"medium\", \"low\""
      pure none

private def resolveOwner? {m}
    [Monad m] [MonadEnv m] [MonadOptions m] [MonadLog m] [AddMessageContext m]
    [MonadFileMap m]
    (cfg : Config) (isProof : Bool) : m (Option Data.AuthorId) := do
  match cfg.owner with
  | none => pure none
  | some owner =>
    if isProof then
      logErrorAt cfg.labelSyntax m!"Label {cfg.label} cannot use '(owner := ...)' in a proof block"
      pure none
    else if (← Environment.getAuthor? owner).isNone then
      logErrorAt cfg.labelSyntax m!"Label {cfg.label} references unknown owner '{owner}'; declare it first with ':::author'"
      pure none
    else
      pure (some owner)

private def resolveTitle? {m}
    [Monad m] [MonadOptions m] [MonadLog m] [AddMessageContext m] [MonadFileMap m]
    (cfg : Config) (isProof : Bool) : m (Option String) := do
  match cfg.title with
  | none => pure none
  | some raw =>
    if isProof then
      logErrorAt cfg.labelSyntax m!"Label {cfg.label} cannot use '(title := ...)' in a proof block"
      pure none
    else
      let trimmed := raw.trimAscii.toString
      if trimmed.isEmpty then
        logErrorAt cfg.labelSyntax m!"Label {cfg.label} has empty '(title := \"{raw}\")'; expected a nonempty title"
        pure none
      else
        pure (some trimmed)

private def resolveEffort? {m}
    [Monad m] [MonadOptions m] [MonadLog m] [AddMessageContext m] [MonadFileMap m]
    (cfg : Config) (isProof : Bool) : m (Option String) := do
  match cfg.effort with
  | none => pure none
  | some raw =>
    match normalizeEffort? raw with
    | some normalized =>
      if isProof then
        logErrorAt cfg.labelSyntax m!"Label {cfg.label} cannot use '(effort := ...)' in a proof block"
        pure none
      else
        pure (some normalized)
    | none =>
      logErrorAt cfg.labelSyntax m!"Label {cfg.label} has invalid '(effort := \"{raw}\")'; expected one of \"small\", \"medium\", \"large\""
      pure none

private def resolveTags {m}
    [Monad m] [MonadOptions m] [MonadLog m] [AddMessageContext m] [MonadFileMap m]
    (cfg : Config) (isProof : Bool) : m (Array String) := do
  if isProof && !cfg.tags.isEmpty then
    logErrorAt cfg.labelSyntax m!"Label {cfg.label} cannot use '(tags := ...)' in a proof block"
    pure #[]
  else
    pure cfg.tags

/--
Validate a URL-valued statement option such as `pr_url`. Proof blocks reject the
option; a blank value counts as absent; anything else must be an http(s) URL and
is kept as written after trimming.
-/
private def resolveHttpUrlOption? {m}
    [Monad m] [MonadOptions m] [MonadLog m] [AddMessageContext m] [MonadFileMap m]
    (cfg : Config) (isProof : Bool) (optionName : String) (value : Option String) :
    m (Option String) := do
  if isProof then
    if value.isSome then
      logErrorAt cfg.labelSyntax m!"Label {cfg.label} cannot use '({optionName} := ...)' in a proof block"
    pure none
  else
    match value with
    | some url =>
      let url := url.trimAscii.toString
      if url.isEmpty then
        pure none
      else if url.startsWith "http://" || url.startsWith "https://" then
        pure (some url)
      else
        logErrorAt cfg.labelSyntax m!"Label {cfg.label} has invalid '({optionName} := \"{url}\")'; expected an http(s) URL"
        pure none
    | none => pure none

private def docstringSelection (refs : Array Data.ExternalRef) (name : String) (isProof : Bool) :
    CoreM (SourceData.AdoptedDocstring × Name) := do
  if isProof then throwError "'leanDocstring' belongs on a statement directive"
  let name := name.trimAscii.toString
  let canonical := name.toName
  unless !canonical.isAnonymous && canonical.toString == name &&
      refs.any (fun r => r.canonical == canonical && r.present) do
    throwError "'leanDocstring' must select the canonical name of one present declaration in 'lean'"
  let env ← getEnv
  let some idx := env.getModuleIdxFor? canonical
    | throwError "'leanDocstring' requires an imported declaration"
  let some moduleName := ExternalModuleSource.moduleNameAt? env idx
    | throwError "'leanDocstring' could not determine the imported declaration's module"
  let (format, directUses) := match Docstring.directCompiled env canonical with
    | .ok doc => (Docstring.format doc, Docstring.directUses doc)
    | .error .missing => (`markdown, #[])
    | .error .ambiguous => (`verso, #[])
  return ({
    consumerModule := env.mainModule, canonical, moduleName, directUses
    package := env.getModulePackageByIdx? idx }, format)

/--
Resolve a directive config for environment registration.

This keeps argument normalization and proof-vs-statement validation out of the
block expander. Invalid metadata logs diagnostics; the surrounding directive
transaction rejects the registration if resolution logged any errors.
-/
def Config.resolveForDirective {m}
    [Monad m] [MonadResolveName m] [MonadOptions m] [MonadLiftT CoreM m] [MonadEnv m]
    [MonadLog m] [AddMessageContext m] [MonadFileMap m] [MonadError m]
    (cfg : Config) (kind : Data.NodeKind) (isProof hasAuthoredBody : Bool) : m Environment.DirectiveDraft := do
  let names ← match ExternalCode.parseExternalCodeList cfg.externalCode with
    | .error msg => throwErrorAt cfg.labelSyntax m!"Label {cfg.label}: invalid '(lean := ...)' list: {msg}"
    | .ok names => pure names
  let resolvedExternalCode ← ExternalCode.resolveExternalCodeList cfg.label cfg.labelSyntax names
  let adoption ← cfg.leanDocstring.mapM fun name =>
    liftM <| docstringSelection resolvedExternalCode name isProof
  let hasExternalRaw := !resolvedExternalCode.isEmpty
  if let some raw := cfg.invalidMetadataUseOrigin then
    logErrorAt cfg.labelSyntax m!"Label {cfg.label} has invalid '(uses_origin := \"{raw}\")'; expected one of {UseConfig.allowedOriginValues}"
  if let some raw := cfg.invalidMetadataUseIntent then
    logErrorAt cfg.labelSyntax m!"Label {cfg.label} has invalid '(uses_intent := \"{raw}\")'; expected one of {UseConfig.allowedIntentValues}"
  let priority ← resolvePriority? cfg isProof
  let owner ← resolveOwner? cfg isProof
  let authoredTitle ← resolveTitle? cfg isProof
  let effort ← resolveEffort? cfg isProof
  let tags ← resolveTags cfg isProof
  let prUrl ← resolveHttpUrlOption? cfg isProof "pr_url" cfg.prUrl
  let issueUrl ← resolveHttpUrlOption? cfg isProof "issue_url" cfg.issueUrl
  let autoDeps ←
    if hasExternalRaw && DependencyAnalysis.enabled (← getOptions) cfg.autoDeps then
      let expandHelpers := DependencyAnalysis.verso.blueprint.autoDeps.expandUntagged.get (← getOptions)
      liftM (m := CoreM) do
        let mut specs : Array SourceData.AutoDepSpec := #[]
        for reference in resolvedExternalCode do
          if reference.present then
            let (base, _) ← Environment.nativeOwner cfg.label reference.canonical
            let decls ← DependencyAnalysis.autoDepDecls #[reference.canonical]
            if !decls.isEmpty then
              specs := specs.push { base, decls, expandHelpers }
        pure specs
    else pure #[]
  let policyOptOuts ← match cfg.policyOptOuts with
    | none => pure #[]
    | some json =>
      match (Json.parse json).bind (fromJson? (α := Array Data.PolicyOptOut)) with
      | .ok values =>
        if values.any (fun value => value.targetOrigin.any Name.isAnonymous || value.targetFormat.any Name.isAnonymous)
        then throwError "Policy opt-out targets must be nonempty"
        else pure values
      | .error message => throwError "Invalid policyOptOuts: {message}"
  pure {
    label := cfg.label
    kind := if isProof then none else some kind
    hasAuthoredBody
    adoption
    externalRefs := resolvedExternalCode
    parent := cfg.parent
    priority
    owner
    tags
    policyOptOuts
    authoredTitle
    effort
    prUrl
    issueUrl
    autoDeps
    metadataUses := cfg.metadataUses
  }

end Informal
