/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintPreviewWiring.Shared

open Verso
open Verso.Genre.Manual
open Verso.VersoBlueprintTests.Blueprint.Support
open Informal

set_option doc.verso true

def hasAllSubstr (s : String) (needles : List String) : Bool :=
  needles.all fun needle => hasSubstr s needle

def lacksAllSubstr (s : String) (needles : List String) : Bool :=
  needles.all fun needle => !hasSubstr s needle

def hasTemplatePreviewDescriptor
    (html panelClass templateSelector triggerSelector : String)
    (allowHtmlCache : Bool := false) : Bool :=
  hasAllSubstr html ([
    "data-bp-template-preview-root=\"true\"",
    "data-bp-template-preview-panel-class=\"" ++ panelClass ++ "\"",
    "data-bp-template-preview-template-selector=\"" ++ templateSelector ++ "\"",
    "data-bp-template-preview-trigger-selector=\"" ++ triggerSelector ++ "\"",
    "data-bp-template-preview-mode=\"hover\"",
    "data-bp-template-preview-placement=\"anchored\""
  ] ++ if allowHtmlCache then [
    "data-bp-template-preview-allow-html-cache=\"true\""
  ] else [])

def findInlinePreviewJs? (st : TraverseState) : Option String :=
  findExtraJsContaining? st "const triggerSelector = \".bp_inline_preview_ref[data-bp-preview-id]\""

def findMathPreludeJs? (st : TraverseState) : Option String :=
  findExtraJsContaining? st "window.bpTexPreludeTable"

def findRemovedTemplatePreviewBinderJs? (st : TraverseState) : Option String :=
  findExtraJsContaining? st "previewUtils.bindTemplatePreviewRoots({"

def findRelationPanelJs? (st : TraverseState) : Option String :=
  findExtraJsContaining? st "previewUtils.registerPreviewHydrator(\"relationPanel\""

def findGraphPreviewJs? (st : TraverseState) : Option String :=
  findExtraJsContaining? st "document.querySelectorAll(\".bp_graph_fullwidth\")"

def manualImpls : ExtensionImpls := extension_impls%

tex_prelude r#"
\newcommand{\previewmacro}{\mathsf{Preview}}
"#

#docs (Genre.Manual) previewWiringDoc "Blueprint Preview Wiring" :=
:::::::
:::definition "def:preview.base"
Base statement using $`\previewmacro` in summary and graph previews.
:::

:::lemma_ "lem:preview.next"
Depends on {uses "def:preview.base"}[].
:::

{blueprint_graph}

{blueprint_summary}
:::::::

#test_blueprint "preview-wiring"
  previewWiringDoc.toPart

#docs (Genre.Manual) usedByPreviewDoc "Blueprint Used-By Preview Wiring" :=
:::::::
:::definition "def:used.target"
Target statement with associated Lean code.
:::

```lean "def:used.target"
def usedByPreviewTarget : Nat := 0
```

:::lemma_ "lem:used.statement"
Statement depends on {uses "def:used.target" (origin := "automatic") (intent := "technical")}[].
:::

:::theorem "thm:used.proof"
Separate theorem with a proof-only dependency.
:::

:::proof "thm:used.proof"
Proof depends on {uses "def:used.target" (intent := "auxiliary")}[].
:::
:::::::

#test_blueprint "used-by-preview"
  usedByPreviewDoc.toPart

#docs (Genre.Manual) usesPreviewDoc "Blueprint Uses Preview Wiring" :=
:::::::
:::definition "def:uses.hidden"
Metadata-only dependency target.
:::

:::definition "def:uses.inline"
Inline dependency target.
:::

:::definition "def:uses.proof"
Proof dependency target.
:::

:::definition "def:uses.proof.extra"
Proof metadata-only dependency target.
:::

:::theorem "thm:uses.panel" (uses := "def:uses.hidden") (uses_origin := "automatic") (uses_intent := "technical")
Statement depends on {uses "def:uses.inline" (intent := "auxiliary")}[].
:::

:::proof "thm:uses.panel" (uses := "def:uses.proof.extra")
Proof depends on {uses "def:uses.proof"}[].
:::
:::::::

#docs (Genre.Manual) usedBySinglePreviewDoc "Blueprint Used-By Single Preview Wiring" :=
:::::::
:::definition "def:used.single"
Target statement with exactly one reverse dependency.
:::

:::lemma_ "lem:used.single.next"
Statement depends on {uses "def:used.single"}[].
:::
:::::::

#test_blueprint "used-by-single-preview"
  usedBySinglePreviewDoc.toPart

#docs (Genre.Manual) leanStatusChipDoc "Blueprint Lean Status Chip Wiring" :=
:::::::
:::definition "def:status.proved"
Statement with proved Lean code.
:::

```lean "def:status.proved"
def previewStatusProved : Nat := 0
```

:::definition "def:status.sorry"
Statement with Lean code containing sorry.
:::

```lean "def:status.sorry"
theorem previewStatusSorry : True := by
  sorry
```

:::definition "def:status.axiom"
Statement with axiom-like Lean code.
:::

```lean "def:status.axiom"
axiom previewStatusAxiom : True
```

:::definition "def:status.none"
Statement without Lean code.
:::
:::::::

#test_blueprint "lean-status-chip"
  leanStatusChipDoc.toPart

/-- info: #[] -/
#guard_msgs in
#eval
  withCapturedModel fun model => do
    let (out, st) ← renderManualDocHtmlStringAndState manualImpls leanStatusChipDoc (model := model)
    let removedTemplateBinderJs? := findRemovedTemplatePreviewBinderJs? st
    let assessmentFor? (label : String) :=
      (model.nodes.find? (·.label == Lean.Name.mkSimple label)).bind (·.assessment)
    let isCapturedComplete (label : String) := (assessmentFor? label).any fun assessment =>
      assessment.hasNative && assessment.statementLocallyComplete &&
        assessment.implementation == some .complete && assessment.isComplete
    let isCapturedIncomplete (label : String) := (assessmentFor? label).any fun assessment =>
      assessment.hasNative && assessment.proof.any (!·.isLocallyComplete) && !assessment.isComplete
    let isCapturedAxiom (label : String) := (assessmentFor? label).any fun assessment =>
      assessment.hasNative && assessment.axiomLike
    let isNativeFree (label : String) := (assessmentFor? label).any fun assessment =>
      !assessment.hasNative
    let checks : Array (String × Bool) := #[
      ("complete source has an actual captured native validation", isCapturedComplete "def:status.proved"),
      ("sorry source remains unfinished in native validation", isCapturedIncomplete "def:status.sorry"),
      ("axiom-like classification comes from current provider inventory", isCapturedAxiom "def:status.axiom"),
      ("prose-only source remains native-unassessed", isNativeFree "def:status.none"),
      ("captured incomplete source is warning", hasSubstr out "bp_code_link_status_warning"),
      ("captured complete source is proved", hasSubstr out "bp_code_link_status_proved"),
      ("axiom classification is displayed", hasSubstr out "bp_code_link_status_axiom"),
      ("code-free node stays absent", hasSubstr out "bp_code_link_status_absent"),
      ("axiom classification stays in source display", hasSubstr out "bp_code_decl_status_axiom"),
      ("preview root", hasSubstr out "bp_code_summary_preview_root"),
      ("preview trigger", hasSubstr out "bp_code_summary_preview_wrap_active"),
      ("preview template", hasSubstr out "bp_code_summary_preview_tpl"),
      ("preview panel class", hasSubstr out "data-bp-template-preview-panel-class=\"bp_code_summary_preview_panel\""),
      ("preview eyebrow", hasSubstr out "data-bp-template-preview-eyebrow=\"Lean code\""),
      ("no per-block panel markup", !hasSubstr out "<aside"),
      ("preview id", hasSubstr out "data-bp-preview-id=\"bp-code-summary\""),
      ("keyboard trigger", hasSubstr out "tabindex=\"0\""),
      ("incomplete glyph", hasSubstr out ">⚠</span>"),
      ("completed native validation glyph", hasSubstr out ">✓</span>"),
      ("axiom classification glyph", hasSubstr out ">A</span>"),
      ("absent glyph", hasSubstr out ">○</span>"),
      ("preview CSS", hasExtraCss st ".bp_code_summary_preview_panel"),
      ("preview descriptor", hasTemplatePreviewDescriptor out
        "bp_code_summary_preview_panel"
        "template.bp_code_summary_preview_tpl[data-bp-preview-id]"
        ".bp_code_summary_preview_wrap_active[data-bp-preview-id]"),
      ("preview title attribute", hasSubstr out "data-bp-template-preview-title-attr=\"data-bp-preview-title\""),
      ("legacy preview binder absent", removedTemplateBinderJs?.isNone)]
    pure <| checks.filterMap fun (name, ok) => if ok then none else some name

#docs (Genre.Manual) leanCodeLinkPreviewDoc "Blueprint Lean Code Link Preview Wiring" :=
:::::::
:::definition "def:code.preview" (lean := "Nat.add")
Statement with an associated Lean declaration link in the summary.
:::

{blueprint_summary}
:::::::

#test_blueprint "lean-code-link-preview"
  leanCodeLinkPreviewDoc.toPart

namespace ShortExternalPreview

def openedSummaryDecl : Nat := 0

end ShortExternalPreview

open ShortExternalPreview

#docs (Genre.Manual) shortExternalNamePreviewDoc "Blueprint Short External Name Preview Wiring" :=
:::::::
:::definition "def:code.short_external" (lean := "openedSummaryDecl")
Statement with a namespace-opened external declaration name.
:::
:::::::

/-- External declaration docstring dedup marker for repeated preview refs. -/
def externalDocstringDedupDecl : Nat := 0

#docs (Genre.Manual) externalDocstringDedupDoc "External Docstring Dedup Wiring" :=
:::::::
:::definition "def:external.docstring.one" (lean := "Verso.VersoBlueprintTests.BlueprintPreviewWiring.Shared.externalDocstringDedupDecl")
First statement with a repeated external declaration preview target.
:::

:::definition "def:external.docstring.two" (lean := "Verso.VersoBlueprintTests.BlueprintPreviewWiring.Shared.externalDocstringDedupDecl")
Second statement with the same external declaration preview target.
:::

{blueprint_summary}
:::::::

#docs (Genre.Manual) proofFallbackSummaryDoc "Blueprint Proof Fallback Summary Wiring" :=
:::::::
:::theorem "thm:preview.proof_fallback"
:::

:::proof "thm:preview.proof_fallback"
Proof fallback body for summary wiring.
:::

{blueprint_summary}
:::::::

#docs (Genre.Manual) groupPreviewDoc "Blueprint Group Preview Wiring" :=
:::::::
:::group "grp:preview"
Preview group title.
:::

:::definition "def:group.target" (parent := "grp:preview")
Target statement in a declared group.
:::

:::lemma_ "lem:group.peer.one" (parent := "grp:preview")
First peer in the same group.
:::

:::lemma_ "lem:group.peer.two" (parent := "grp:preview")
Second peer in the same group.
:::

:::lemma_ "lem:group.user"
Statement depends on {uses "def:group.target"}[].
:::
:::::::

#test_blueprint "group-preview"
  groupPreviewDoc.toPart

#docs (Genre.Manual) missingGroupPreviewDoc "Blueprint Missing Group Preview Wiring" :=
:::::::
:::definition "def:group.missing.target" (parent := "grp:missing")
Target statement in an undeclared group.
:::

:::lemma_ "lem:group.missing.peer" (parent := "grp:missing")
Peer statement sharing the undeclared parent.
:::
:::::::

#test_blueprint "missing-group-preview"
  missingGroupPreviewDoc.toPart

#docs (Genre.Manual) singleDeclaredGroupDoc "Blueprint Single Declared Group Wiring" :=
:::::::
:::group "grp:solo"
Solo group title.
:::

:::definition "def:group.solo" (parent := "grp:solo")
Only entry in its declared group.
:::
:::::::

#test_blueprint "single-declared-group"
  singleDeclaredGroupDoc.toPart

end Verso.VersoBlueprintTests.BlueprintPreviewWiring.Shared
