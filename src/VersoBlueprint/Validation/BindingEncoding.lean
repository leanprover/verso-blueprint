/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/


module

public import Init
public import Lean.Data.Json
public import VersoBlueprint.Validation
public import Vir.Package.Name

public section

/-! Injective structural encodings for values that participate in validation
binding identities. Every Lean `Name` is encoded with `Vir.nameKey`; compound
`ToJson` and `Repr` output is deliberately not used because Name display text
is not an injective identity encoding.
-/

namespace Informal.Validation.BindingEncoding

open Lean Realizations

private def name (value : Name) : Json := Json.str (Vir.nameKey value)

private def tagged (tag : String) (parts : Array Json) : Json :=
  Json.arr (#[Json.str tag] ++ parts)

def context (value : Context) : Json :=
  tagged "context" #[(value.system.map name).getD .null, name value.project]

def objectKey (value : ObjectKey) : Json :=
  tagged "object-key" #[context value.context, Json.str value.native]

def documentKey (value : DocumentKey) : Json :=
  tagged "document-key" #[context value.context, Json.str value.path]

def realizationKey (value : RealizationKey) : Json :=
  tagged "realization-key" #[name value.node, name value.origin, name value.format, name value.role]

/- v6 approved the old structural names, including their order in prerequisite
sets. Reconstruct them only at the hash boundary. Authored names under either
formerly reserved prefix are new inputs. A numeric suffix separates them from
every generated value (which always ends in a string component). -/
private def v6Authored (domain value : Name) : Name :=
  if domain.isPrefixOf value then .num value 0 else value

private def v6Generated (domain : Name) (fields : Array Name) : Name :=
  fields.foldl (fun n field => .str n ("k" ++ (Vir.nameKey field).replace "/" "_")) domain

private def v6TranslationName : TranslationKey → Name
  | .authored _ id => v6Authored `blueprint.policy.obligation id
  | .policy o =>
    let kind := match o.kind with
      | .formalization => `formalization
      | .informalization => `informalization
    let slot := match o.slot with
      | .statement => `statement
      | .proof => `proof
      | .proofCoverage => `proofCoverage
    v6Generated `blueprint.policy.obligation #[kind, o.source.node, o.source.origin, o.source.format,
      o.source.role, o.target.node, o.target.origin, o.target.format, slot]

private def v6RequirementName : RequirementKey → Name
  | .named _ id => v6Authored `blueprint.policy.review id
  | .policyReview _ criterion reviewer => v6Generated `blueprint.policy.review #[criterion, reviewer]

private def v6OrderKey (key : RequirementKey) : RequirementKey :=
  let relation (t : TranslationKey) := TranslationKey.authored t.project (v6TranslationName t)
  let projected := match key.subject with
    | .translation t => Subject.translation (relation t)
    | .claim c => .claim { c with translation := relation c.translation }
    | other => other
  .named projected (v6RequirementName key)

private def v6Prerequisites (keys : Array RequirementKey) : Array RequirementKey :=
  let order := fun a b => compare (v6OrderKey a) (v6OrderKey b)
  letI : Ord RequirementKey := ⟨order⟩
  canonical keys

def translationKey (value : TranslationKey) : Json :=
  tagged "translation-key" #[name value.project, name (v6TranslationName value)]

def claimKey (value : ClaimKey) : Json :=
  tagged "claim-key" #[translationKey value.translation, name value.name]

def subject : Subject → Json
  | .realization key => tagged "realization-subject" #[realizationKey key]
  | .declaration key object =>
    tagged "declaration-subject" #[realizationKey key, objectKey object]
  | .translation key => tagged "translation-subject" #[translationKey key]
  | .claim key => tagged "claim-subject" #[claimKey key]

def requirementKey (value : RequirementKey) : Json :=
  tagged "requirement-key" #[subject value.subject, name (v6RequirementName value)]

/-- Encode producer provenance separately from realization origin. -/
def provenance (value : Provenance) : Json :=
  tagged "provenance" #[name value.id, name value.moduleName, .str value.source, .bool value.generated]

private def useOriginTag : Data.UseOrigin → String
  | .manual => "manual"
  | .automatic => "automatic"

private def useIntentTag : Data.UseIntent → String
  | .regular => "regular"
  | .auxiliary => "auxiliary"
  | .technical => "technical"

def authoredTarget : AuthoredTarget → Json
  | .bare label demand => tagged "bare" #[name label, name demand.axis]
  | .reachedBase base demand =>
    tagged "reached-base" #[name base.node, name base.origin, name base.format, name demand.axis]
  | .exact key => tagged "exact" #[realizationKey key]

def authoredUse (use : AuthoredUse) : Json :=
  tagged "authored-use" #[realizationKey use.source, authoredTarget use.target,
    .str (useOriginTag use.origin), .str (useIntentTag use.intent)]

/-- Preserve the v6 native selection fields for a Lean label or reached Lean
base. Exact selectors also bind their full destination. -/
def selectedUse (base : RealizationBase) (role : Option Name) (sourceContext : Context)
    (axis : Name) (target : AuthoredTarget) (origin : Data.UseOrigin) (intent : Data.UseIntent)
    (selected : Except Diagnostic (Array RequirementKey)) : Json :=
  let selection := match selected with
    | .ok keys => tagged "selected" #[.arr (keys.map requirementKey)]
    | .error diagnostic => tagged "unresolved" #[.str diagnostic.code, .arr (diagnostic.provenance.map provenance)]
  let targetOrigin := match target with
    | .bare .. => base.origin
    | .reachedBase reached _ => reached.origin
    | .exact key => key.origin
  let exact := match target with
    | .exact _ => #[authoredTarget target]
    | .reachedBase reached _ => if reached.format == `lean then #[] else #[authoredTarget target]
    | .bare .. => #[]
  tagged "selected-use" (#[
    name base.node, name base.origin, context sourceContext,
    tagged "realization" #[name base.origin, name base.format, (role.map name).getD .null],
    name axis, name target.node, name targetOrigin,
    .str (useOriginTag origin), .str (useIntentTag intent), selection] ++ exact)

def document (value : Document) : Json :=
  tagged "document" #[documentKey value.key, name value.format, Json.str value.text]

def goal (value : Goal) : Json :=
  tagged "goal" #[context value.context, Json.str value.fingerprint,
    Json.arr (value.documents.map documentKey)]

def expectation : Expectation → Json
  | .proofTarget expected => tagged "proof-target" #[goal expected]
  | .proof expected witness => tagged "proof-expectation" #[goal expected, objectKey witness]
  | .proves witness => tagged "own-type-expectation" #[objectKey witness]
  | .review criterion reviewer => tagged "review-expectation" #[name criterion, name reviewer]
  | .check validator => tagged "check-expectation" #[name validator]

private def coverage : Coverage → Json
  | .subject => tagged "coverage" #[Json.str "subject"]
  | .dependencyClosure => tagged "coverage" #[Json.str "dependency-closure"]

def requirement (value : Requirement) : Json :=
  tagged "requirement" #[requirementKey value.key, expectation value.expected,
    coverage value.coverage, Json.arr ((v6Prerequisites value.prerequisites).map requirementKey)]

def contentScope : ContentScope → Json
  | .statement => tagged "content-scope" #[Json.str "statement"]
  | .implementation => tagged "content-scope" #[Json.str "implementation"]

def claim (key : ClaimKey) (interpretation : String) (assumptions : Array String) : Json :=
  tagged "claim" #[claimKey key, Json.str interpretation, Json.arr (assumptions.map Json.str)]

def bindingInput (value : BindingInput) : Json :=
  -- Subject inputs keep their existing shape. The extra field identifies a
  -- contract input and binds its exact owner.
  tagged "binding-input" (#[subject value.subject, name value.name, Json.str value.content] ++
    value.requirement.toArray.map requirementKey)

end Informal.Validation.BindingEncoding
