/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintBlockFolding

open Verso
open Verso.Genre.Manual
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support

private def manualImpls : ExtensionImpls := extension_impls%

set_option doc.verso true

#docs (Genre.Manual) defaultProofBlockDoc "Default Proof Block" :=
:::::::
:::definition "folding.default.proof"
Default proof statement.
:::

:::proof "folding.default.proof"
Default proof body.
:::
:::::::

#docs (Genre.Manual) proofTargetTitleDoc "Proof Target Title" :=
:::::::
:::lemma_ "display.lemma.proof"
Lemma statement.
:::

:::proof "display.lemma.proof"
Lemma proof body.
:::
:::::::

#docs (Genre.Manual) blockKindDisplayDoc "Block Kind Display" :=
:::::::
:::proposition "display.proposition"
Proposition statement.
:::
:::::::

#docs (Genre.Manual) clickRelationDoc "Click Relations" :=
:::::::
:::definition "relations.click.target"
Click target.
:::

:::theorem "relations.click.user"
Uses {uses "relations.click.target"}[].
:::
:::::::

set_option verso.blueprint.relationPanels.openOnHover true

#docs (Genre.Manual) hoverRelationDoc "Hover Relations" :=
:::::::
:::definition "relations.hover.target"
Hover target.
:::

:::theorem "relations.hover.user"
Uses {uses "relations.hover.target"}[].
:::
:::::::

set_option verso.blueprint.relationPanels.openOnHover false

set_option verso.blueprint.foldProofBlocks true

#docs (Genre.Manual) foldedProofBlockDoc "Folded Proof Block" :=
:::::::
:::definition "folding.folded.proof"
Folded proof statement.
:::

:::proof "folding.folded.proof"
Folded proof body.
:::

{blueprint_node "folding.folded.proof" (facet := "proof")}
:::::::

set_option verso.blueprint.foldProofBlocks false

#docs (Genre.Manual) defaultCodeBlockDoc "Default Code Block" :=
:::::::
```lean "folding.default.lean"
def defaultCodeBlockWitness : Nat := 1
```
:::::::

#docs (Genre.Manual) openCodeBlockDoc "Open Code Blocks" :=
:::::::
```lean "folding.open.lean"
def openCodeBlockWitness : Nat := 1
```

```rust "folding.open.rust"
pub fn open_rust_block() -> i32 {
    1
}
```
:::::::

set_option verso.blueprint.foldCodeBlocks true

#docs (Genre.Manual) foldedCodeBlockDoc "Folded Code Blocks" :=
:::::::
```lean "folding.folded.lean"
def foldedCodeBlockWitness : Nat := 1
```
:::::::

set_option verso.blueprint.foldCodeBlocks false

/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let out ← renderManualDocHtmlString manualImpls defaultProofBlockDoc (model := model)
  pure <|
    hasSubstr out "<div class=\"bp_wrapper bp_kind_proof_wrapper" &&
    !hasSubstr out "<details class=\"bp_wrapper bp_kind_proof_wrapper" &&
    hasSubstr out "Default proof body."

/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let out ← renderManualDocHtmlString manualImpls proofTargetTitleDoc (model := model)
  pure <|
    -- "Proof", then "of Lemma 1", which hides when the proof joins its statement.
    hasSubstr out ">Proof<span class=\"bp_proof_of\"> of Lemma" &&
    hasSubstr out "Lemma proof body."

/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let out ← renderManualDocHtmlString manualImpls blockKindDisplayDoc (model := model)
  pure <|
    hasSubstr out "bp_kind_proposition_wrapper" &&
    hasSubstr out "Proposition"

/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let out ← renderManualDocHtmlString manualImpls foldedProofBlockDoc (model := model)
  pure <|
    countSubstr out "<details class=\"bp_wrapper bp_kind_proof_wrapper" == 2 &&
    hasSubstr out "class=\"bp_graft_node_blueprint\"" &&
    hasSubstr out "<summary class=\"bp_heading bp_kind_proof_heading" &&
    hasSubstr out "Folded proof body."

/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let out ← renderManualDocHtmlString manualImpls defaultCodeBlockDoc (model := model)
  pure <|
    hasSubstr out "class=\"bp_code_block bp_code_panel\"" &&
    hasSubstr out "data-bp-proof-fold=\"on\"" &&
    hasSubstr out "open=\"open\""

/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let out ← renderManualDocHtmlString manualImpls openCodeBlockDoc (model := model)
  pure <|
    countSubstr out "class=\"bp_code_block bp_code_panel\"" == 2 &&
    countSubstr out "open=\"open\"" == 2 &&
    hasSubstr out "openCodeBlockWitness" &&
    hasSubstr out "open_rust_block"

/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let out ← renderManualDocHtmlString manualImpls foldedCodeBlockDoc (model := model)
  pure <|
    hasSubstr out "class=\"bp_code_block bp_code_panel\"" &&
    hasSubstr out "foldedCodeBlockWitness" &&
    !hasSubstr out "open=\"open\""

-- Relation popups open on click unless the document asks for hover; both the uses
-- chip and the used-by chip follow the option in effect where the block is written.
/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let click ← renderManualDocHtmlString manualImpls clickRelationDoc (model := model)
  let hover ← renderManualDocHtmlString manualImpls hoverRelationDoc (model := model)
  pure <|
    countSubstr click "data-bp-preview-mode=\"pinned\"" == 2 &&
    !hasSubstr click "data-bp-preview-mode=\"hover\"" &&
    countSubstr hover "data-bp-preview-mode=\"hover\"" == 2 &&
    !hasSubstr hover "data-bp-preview-mode=\"pinned\""

end Verso.VersoBlueprintTests.BlueprintBlockFolding
