/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Data
public import VersoBlueprint.Informal.Reference

public meta import VersoManual
public meta import VersoBlueprint.Data
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.Informal.LabelArg
public meta import VersoBlueprint.Informal.UseConfig
public meta import VersoBlueprint.Profiling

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
