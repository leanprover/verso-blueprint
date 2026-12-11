/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.DeclSnippet

/-! Pure `Init`-only Blueprint block header types and presentation tables shared
between the static HTML site renderer (`Informal.Block.Render`), `PreviewManifest`,
and the browser/VS Code VIR widget (`VersoBlueprintVir.Widget`).

Keeps one source of truth for Blueprint kind labels, CSS class tokens, statement/proof
heading formatting, and attached Lean declaration status pills (`DeclHeaderBadge`). -/

public section
namespace VersoBlueprint.BlockHeader

/-- Semantic block kind for a Blueprint statement or proof header. -/
inductive BlockKind where
  | definition
  | proposition
  | lemma
  | theorem
  | corollary
  | proof
deriving Repr, Inhabited, BEq, DecidableEq

/-- Canonical display text and CSS class tokens for each Blueprint block kind. -/
structure BlockKindStyle where
  kindText : String
  showLabel : Bool := true
  kindCss : String
  wrapperCss : String
  headingCss : String
  captionCss : String
  labelCss : String
  contentCss : String
deriving Repr, Inhabited, BEq, DecidableEq

def BlockKindStyle.ofKind : BlockKind → BlockKindStyle
  | .proof =>
    {
      kindText := "Proof"
      showLabel := false
      kindCss := "proof"
      wrapperCss := "proof_wrapper bp_kind_proof bp_style_proof"
      headingCss := "proof_heading"
      captionCss := "proof_caption"
      labelCss := "proof_label"
      contentCss := "proof_content"
    }
  | .definition =>
    {
      kindText := "Definition"
      kindCss := "definition"
      wrapperCss := "definition_thmwrapper theorem-style-definition bp_kind_definition bp_style_definition"
      headingCss := "definition_thmheading"
      captionCss := "definition_thmcaption"
      labelCss := "definition_thmlabel"
      contentCss := "definition_thmcontent"
    }
  | .proposition =>
    {
      kindText := "Proposition"
      kindCss := "proposition"
      wrapperCss := "proposition_thmwrapper theorem-style-plain bp_kind_proposition bp_style_plain"
      headingCss := "proposition_thmheading"
      captionCss := "proposition_thmcaption"
      labelCss := "proposition_thmlabel"
      contentCss := "proposition_thmcontent"
    }
  | .theorem =>
    {
      kindText := "Theorem"
      kindCss := "theorem"
      wrapperCss := "theorem_thmwrapper theorem-style-plain bp_kind_theorem bp_style_plain"
      headingCss := "theorem_thmheading"
      captionCss := "theorem_thmcaption"
      labelCss := "theorem_thmlabel"
      contentCss := "theorem_thmcontent"
    }
  | .lemma =>
    {
      kindText := "Lemma"
      kindCss := "lemma"
      wrapperCss := "lemma_thmwrapper theorem-style-plain bp_kind_lemma bp_style_plain"
      headingCss := "lemma_thmheading"
      captionCss := "lemma_thmcaption"
      labelCss := "lemma_thmlabel"
      contentCss := "lemma_thmcontent"
    }
  | .corollary =>
    {
      kindText := "Corollary"
      kindCss := "corollary"
      wrapperCss := "corollary_thmwrapper theorem-style-plain bp_kind_corollary bp_style_plain"
      headingCss := "corollary_thmheading"
      captionCss := "corollary_thmcaption"
      labelCss := "corollary_thmlabel"
      contentCss := "corollary_thmcontent"
    }

/-- Editor navigation target (0-based LSP coordinates) for a declaration or statement source. -/
structure BlockHeaderLocation where
  uri : String
  line : Nat
  character : Nat := 0
  endLine : Nat := line
  endCharacter : Nat := character
deriving Repr, Inhabited, BEq, DecidableEq

/-- Attached Lean declaration pill shown in a Blueprint block header. -/
structure BlockHeaderDecl where
  name : String
  badge? : Option VersoBlueprint.DeclSnippet.DeclHeaderBadge := none
  location? : Option BlockHeaderLocation := none
deriving Repr, Inhabited, BEq, DecidableEq

/-- Shared header model for a Blueprint statement or proof card across web and Infoview. -/
structure BlockHeader where
  label : String
  kind : BlockKind := .lemma
  numberText? : Option String := none
  captionText? : Option String := none
  proofOf? : Option String := none
  /-- Zero-based per-label proof occurrence indices (in document pre-order) that are detached.
  When `none`, every proof occurrence uses `proofTitle`; when `some indices`, only occurrences
  whose 0-based index is listed render `"Proof of …"` while attached occurrences render `"Proof"`. -/
  detachedProofIndices? : Option (Array Nat) := none
  statementLocation? : Option BlockHeaderLocation := none
  decls : Array BlockHeaderDecl := #[]
  proofDecls : Array BlockHeaderDecl := #[]
deriving Repr, Inhabited, BEq, DecidableEq

def BlockHeader.style (header : BlockHeader) : BlockKindStyle :=
  BlockKindStyle.ofKind header.kind

def BlockHeader.effectiveCaption (header : BlockHeader) : String :=
  header.captionText?.getD header.style.kindText

/-- Statement display heading (e.g. `"Theorem 1.2"` when numbered, else `"Theorem"`). -/
def BlockHeader.displayTitle (header : BlockHeader) : String :=
  let cap := header.effectiveCaption
  match header.numberText? with
  | some n => if n.isEmpty then cap else s!"{cap} {n}"
  | none => cap

/-- Proof display heading (e.g. `"Proof of Theorem 1.2"` when detached, else `"Proof"`). -/
def BlockHeader.proofTitle (header : BlockHeader) : String :=
  match header.proofOf? with
  | some target => if target.isEmpty then "Proof" else s!"Proof of {target}"
  | none => "Proof"

/-- Proof display heading for the 0-based per-label proof occurrence index `occIdx`. -/
def BlockHeader.proofTitleForOccurrence (header : BlockHeader) (occIdx : Nat) : String :=
  match header.detachedProofIndices? with
  | some indices => if indices.contains occIdx then header.proofTitle else "Proof"
  | none => header.proofTitle

end VersoBlueprint.BlockHeader
