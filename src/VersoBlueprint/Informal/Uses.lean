/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Commands.Common
public import VersoBlueprint.Data
public import VersoBlueprint.Informal.CodeSummary
public import VersoBlueprint.Informal.Reference
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.Lib.HoverRender
public import VersoBlueprint.Lib.PreviewResources
public import VersoBlueprint.RenderingResolution
public import VersoBlueprint.TeX
public import VersoBlueprint.TraversalIndex

public meta import VersoManual
public meta import VersoBlueprint.Data
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.Informal.LabelArg
public meta import VersoBlueprint.Informal.UseConfig
public meta import VersoBlueprint.Profiling

public section

open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse
open Lean Lean.Elab

namespace Informal

def usesAssetBundle : Informal.Commands.BlueprintAssetBundle :=
  Informal.Commands.previewPanelAssetBundle

/-- A prose reference previews its target block, named and marked as its heading is: the
popup's header is the target itself, linked, with its label in the tooltip. Native HTML and
typed preview bodies emit the same trigger. -/
def RenderingResolution.Reference.previewTarget
    (reference : RenderingResolution.Reference) (state : TraverseState) (label : Data.Label)
    (key : PreviewKey) : HoverRender.InlinePreviewTarget :=
  let id := s!"bp-uses-{HoverRender.previewKey (toString key)}"
  let status? := (Informal.TraversalIndex.Nodes.capturedData? state label).map fun data =>
    let visual := CodeSummary.blockStatusVisual data
    (visual.symbol, visual.classSuffix, statusMeaning visual.symbol)
  { HoverRender.InlinePreviewTarget.withLookupKey id reference.title (toString key) with
    headerLabel? := some (Data.Label.publicString label)
    headerHref? := reference.href
    status? }

open Verso.Doc.Html in
/-- Render authored references with checked semantics and the selected output's
preview availability. Direct rendering retains traversal candidates by default. -/
private def informalReferenceToHtml (renderPreview : PreviewResources.Render := PreviewResources.immediate) :
    InlineToHtml Manual (ReaderT Multi.AllRemotes (ReaderT ExtensionImpls (BuildLogT IO))) :=
    fun goI _id data inlines => do
      let some { label } ← ExtensionDecode.decode? (α := InlineData) data
          (fun _ => "Malformed data in Inline.informal.toHtml")
        | pure .empty
      let state ← HtmlT.state
      let some reference ← ExtensionDecode.report? (RenderingResolution.reference state label)
        | pure .empty
      let content ← if inlines.isEmpty then pure #[.text reference.title] else inlines.mapM goI
      let node := HoverRender.referenceLink (label.toString (escape := false)) reference.href (.seq content)
      let content := PreviewResources.select renderPreview reference.previewKeys
        (fun key => HoverRender.inlinePreviewTargetNode node (reference.previewTarget state label key))
        (fun _ => node)
        (defaultOnly := true)
      return html%{<span>{content}</span>}

@[inline_extension Inline.informal]
def Inline.informal.descr : InlineDescr where
  usePackages := Informal.TeX.standardMathUsePackages
  traverse _id data _contents := do
    let some reference ← ExtensionDecode.decode? (α := InlineData) data
        (fun _ => s!"Malformed data in Inline.informal traversal: {data}")
      | pure none
    if let .error message := TraversalIndex.Nodes.required (← get) reference.label then
      Verso.reportError message
    pure none
  extraCss := usesAssetBundle.css
  extraJs := usesAssetBundle.js
  toHtml := some (informalReferenceToHtml PreviewResources.immediate)
  toTeX :=
    open Verso.Output.TeX in
    some <| fun goI _id data inlines => do
      let .ok inlineData := fromJson? (α := InlineData) data
        | Verso.reportError s!"Malformed data in Inline.informal.toTeX: {data}"
          pure .empty
      let some reference ← ExtensionDecode.report?
          (RenderingResolution.reference (← Verso.Doc.TeX.state) inlineData.label)
        | pure .empty
      if inlines.isEmpty then
        pure <| .text reference.title
      else
        inlines.mapM goI

/-- Bind the standard reference HTML renderer's presentation hook.
Traversal validation, TeX, and the other supplied extension hooks are retained. -/
def Inline.withPreviewRendering (impls : ExtensionImpls)
    (renderPreview : PreviewResources.Render) : ExtensionImpls :=
  match impls.getInline? ``Inline.informal with
  | none => impls
  | some descriptor =>
    impls.insertInline ``Inline.informal
      { descriptor with toHtml := some (informalReferenceToHtml renderPreview) }

/-- Resolve authored page references immediately against prepared resources. -/
def Inline.withPreviewAvailability (impls : ExtensionImpls)
    (available : PreviewKey → Bool) : ExtensionImpls :=
  Inline.withPreviewRendering impls (PreviewResources.immediate available)

end Informal

end

public meta section

open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse
open Lean

namespace Informal

/--
Arguments accepted by the inline `{uses ...}` role.

This role renders a reference and registers a dependency edge from the enclosing
block. Its `origin` and `intent` options share the same metadata semantics as
block-level `(uses_origin := ...)` and `(uses_intent := ...)`.
-/
structure UsesConfig where
  label : Data.Label
  labelSyntax : Syntax := Syntax.missing
  origin : Data.UseOrigin := .manual
  invalidOrigin : Option String := none
  intent : Data.UseIntent := .regular
  invalidIntent : Option String := none

/--
Arguments accepted by the inline `{bpref ...}` role.

`bpref` renders the same kind of hoverable Blueprint reference as `{uses ...}`,
but deliberately does not accept dependency metadata or register a use edge.
-/
structure BprefConfig where
  label : Data.Label

section
variable [Monad m] [MonadError m]

def UsesConfig.ofArgs (labelArg : Verso.ArgParse.WithSyntax String)
    (origin intent : Option String) : UsesConfig :=
  let parsedLabel := LabelArg.parse labelArg
  let metadata := UseConfig.parseMetadata origin intent
  {
    label := parsedLabel.label
    labelSyntax := parsedLabel.labelSyntax
    origin := metadata.origin
    invalidOrigin := metadata.invalidOrigin
    intent := metadata.intent
    invalidIntent := metadata.invalidIntent
  }

def UsesConfig.parse : ArgParse m UsesConfig :=
  UsesConfig.ofArgs <$> .positional `label (.withSyntax .string)
        <*> .named `origin .string true <*> .named `intent .string true

instance : FromArgs UsesConfig m where
  fromArgs := UsesConfig.parse

def BprefConfig.parse : ArgParse m BprefConfig :=
  (fun (labelArg : Verso.ArgParse.WithSyntax String) =>
    let parsedLabel := LabelArg.parse labelArg
    {
      label := parsedLabel.label
    }) <$> .positional `label (.withSyntax .string)

instance : FromArgs BprefConfig m where
  fromArgs := BprefConfig.parse

end

def UsesConfig.useRef? (cfg : UsesConfig) : Option Data.UseRef :=
  if cfg.invalidOrigin.isNone && cfg.invalidIntent.isNone then
    some { label := cfg.label, origin := cfg.origin, intent := cfg.intent }
  else none

def UsesConfig.validate [Monad m] [MonadLog m] [AddMessageContext m] [MonadOptions m]
    (cfg : UsesConfig) : m (Option Data.UseRef) := do
  if let some raw := cfg.invalidOrigin then
    logErrorAt cfg.labelSyntax m!"uses reference to {cfg.label} has invalid '(origin := \"{raw}\")'; expected one of {UseConfig.allowedOriginValues}"
  if let some raw := cfg.invalidIntent then
    logErrorAt cfg.labelSyntax m!"uses reference to {cfg.label} has invalid '(intent := \"{raw}\")'; expected one of {UseConfig.allowedIntentValues}"
  return cfg.useRef?

def nodeReferenceTerm (label : Data.Label) (contents : Array Term) : CoreM Term :=
  ``(nodeReference $(quote label) #[$contents,*])

@[role]
def uses : RoleExpanderOf UsesConfig
  | cfg, contents => do
    Profile.withDocElab "role" "uses" <| do
      let dependency? ← cfg.validate
      let term ← nodeReferenceTerm cfg.label (← contents.mapM elabInline)
      let useRef ← getRef
      if let some dependency := dependency? then
        Environment.addUse useRef dependency
      pure term

/-- Reference a Blueprint node without registering a dependency edge. -/
@[role]
def bpref : RoleExpanderOf BprefConfig
  | cfg, contents => do
    Profile.withDocElab "role" "bpref" <|
      nodeReferenceTerm cfg.label (← contents.mapM elabInline)

end Informal
