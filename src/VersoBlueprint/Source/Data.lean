/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Source.Path

public section

namespace Informal.Source

open Lean

/-- Broad kind of an original source document. -/
inductive DocumentKind where
  | pdf
  | text
deriving Inhabited, Repr, BEq, DecidableEq, FromJson, ToJson, Quote

/-- Metadata written in a `:::source_document` directive. -/
structure DocumentMetadata where
  title : String := ""
  kind : DocumentKind := .pdf
  pdf : Option String := none
  pageRoot : Option String := none
  imageRoot : Option String := none
  /-- The directory, relative to the project root, that this document's text span paths
  are relative to. Spans with a text range require it: the build checks each path and
  line range against the files there, and links them to their pinned lines when the
  directory is in a GitHub checkout. -/
  textRoot : Option String := none
deriving Inhabited, Repr, BEq, DecidableEq, FromJson, ToJson, Quote

/-- A source document known to the Blueprint. -/
structure Document extends DocumentMetadata where
  id : String
  /-- The pinned URL of `textRoot`, read from its git checkout when the directive is
  elaborated, such as `https://github.com/owner/repo/blob/<commit>/<root>/`. -/
  textUrl : Option String := none
deriving Inhabited, Repr, BEq, DecidableEq, FromJson, ToJson, Quote

def DocumentMetadata.toDocument (id : String) (metadata : DocumentMetadata) : Document := {
  metadata with
  id
}

/-- Structured validation errors for source-document and source-span metadata. -/
inductive ValidationError where
  | emptyField (field : String)
  | pdfDocumentMissingPath
  | textStartLineNotOneBased
  | textEndLineNotOneBased
  | textStartLineAfterEndLine
  | textCharacterRangeEmpty
  | textCharacterRangeIncomplete
  | pdfBoxScaleNonPositive
  | pdfBoxPageWidthNonPositive
  | pdfBoxPageHeightNonPositive
  | pdfBoxInvalidXRange
  | pdfBoxInvalidYRange
  | pdfBoxXMaxBeyondPageWidth
  | pdfBoxYMaxBeyondPageHeight
  | spanMissingLocation
  | refMissingSpan
  | pathNotRelative (field path : String)
deriving Inhabited, Repr, BEq, DecidableEq

def ValidationError.message : ValidationError → String
  | .emptyField field => s!"{field} must be non-empty"
  | .pdfDocumentMissingPath => "PDF source documents require a pdf path"
  | .textStartLineNotOneBased => "source text startLine must be 1-based"
  | .textEndLineNotOneBased => "source text endLine must be 1-based"
  | .textStartLineAfterEndLine => "source text startLine must be less than or equal to endLine"
  | .textCharacterRangeEmpty => "source text character range must be non-empty"
  | .textCharacterRangeIncomplete => "source text character range requires both startCharacter and endCharacter"
  | .pdfBoxScaleNonPositive => "source PDF box scale must be positive"
  | .pdfBoxPageWidthNonPositive => "source PDF box pageWidth must be positive"
  | .pdfBoxPageHeightNonPositive => "source PDF box pageHeight must be positive"
  | .pdfBoxInvalidXRange => "source PDF box xMin must be less than xMax"
  | .pdfBoxInvalidYRange => "source PDF box yMin must be less than yMax"
  | .pdfBoxXMaxBeyondPageWidth => "source PDF box xMax must be within pageWidth"
  | .pdfBoxYMaxBeyondPageHeight => "source PDF box yMax must be within pageHeight"
  | .spanMissingLocation =>
      "source spans require a page, source anchor, text range, or PDF location"
  | .refMissingSpan => "source metadata must include at least one source span"
  | .pathNotRelative field path =>
      s!"{field} '{path}' must be a relative path that stays inside its root (no leading '/' and no '..')"

instance : ToString ValidationError where
  toString := ValidationError.message

private def nonEmptyField (field value : String) : Array ValidationError :=
  if value.trimAscii.isEmpty then #[.emptyField field] else #[]

private def addIf (errors : Array ValidationError) (condition : Bool)
    (error : ValidationError) : Array ValidationError :=
  if condition then errors.push error else errors

private def addOptional {α : Type} (errors : Array ValidationError) (value? : Option α)
    (validationErrors : α → Array ValidationError) : Array ValidationError :=
  match value? with
  | some value => errors ++ validationErrors value
  | none => errors

private def addMany {α : Type} (errors : Array ValidationError) (values : Array α)
    (validationErrors : α → Array ValidationError) : Array ValidationError :=
  values.foldl (fun errors value => errors ++ validationErrors value) errors

/-- A non-empty relative path with forward slashes and no `..` component, so it stays inside its root. -/
private def relativePathField (field path : String) : Array ValidationError :=
  let trimmed := path.trimAscii.toString
  if trimmed.isEmpty then #[.emptyField field]
  else if SourcePath.isHostAbsoluteOrFileUri trimmed ||
      trimmed.contains '\\' ||
      (trimmed.splitOn "/").any (· == "..") then
    #[.pathNotRelative field path]
  else #[]

/-- A portable asset path or `http://`/`https://` URL, rejecting host filesystem paths and `file:` URIs. -/
private def portableAssetPathField (field path : String) : Array ValidationError :=
  let trimmed := path.trimAscii.toString
  let lower := trimmed.toLower
  if lower.startsWith "http://" || lower.startsWith "https://" then #[]
  else relativePathField field path

def Document.validationErrors (document : Document) : Array ValidationError :=
  let errors := nonEmptyField "source document id" document.id
  let errors := addOptional errors document.pdf (portableAssetPathField "source document pdf")
  let errors := addIf errors (document.kind == .pdf && document.pdf.isNone) .pdfDocumentMissingPath
  let errors := addOptional errors document.pageRoot (portableAssetPathField "source document pageRoot")
  let errors := addOptional errors document.imageRoot (portableAssetPathField "source document imageRoot")
  addOptional errors document.textRoot (relativePathField "source document textRoot")

/-- Text-line range for a source span. Lines are 1-based and inclusive. -/
structure TextRange where
  path : String
  startLine : Nat
  endLine : Nat
  startCharacter : Option Nat := none
  endCharacter : Option Nat := none
deriving Inhabited, Repr, BEq, DecidableEq, FromJson, ToJson, Quote

/-- The range's lines under a document's `textUrl`, marked with a GitHub-style
`#L<start>-L<end>` fragment. -/
def TextRange.url (range : TextRange) (textUrl : String) : String :=
  let base := if textUrl.endsWith "/" then textUrl else textUrl ++ "/"
  let lines :=
    if range.startLine == range.endLine then s!"L{range.startLine}"
    else s!"L{range.startLine}-L{range.endLine}"
  s!"{base}{range.path}#{lines}"

def TextRange.validationErrors (range : TextRange) : Array ValidationError :=
  let errors := relativePathField "source text path" range.path
  let errors := addIf errors (range.startLine == 0) .textStartLineNotOneBased
  let errors := addIf errors (range.endLine == 0) .textEndLineNotOneBased
  let errors := addIf errors (range.startLine > range.endLine) .textStartLineAfterEndLine
  match range.startCharacter, range.endCharacter with
  | some startCharacter, some endCharacter =>
      addIf errors (range.startLine == range.endLine && startCharacter >= endCharacter)
        .textCharacterRangeEmpty
  | some _, none | none, some _ =>
      errors.push .textCharacterRangeIncomplete
  | none, none =>
      errors

/-- Scaled source-PDF crop box in top-left page coordinates. -/
structure PdfBox where
  scale : Nat
  pageWidth : Nat
  pageHeight : Nat
  xMin : Nat
  yMin : Nat
  xMax : Nat
  yMax : Nat
deriving Inhabited, Repr, BEq, DecidableEq, FromJson, ToJson, Quote

def PdfBox.validationErrors (box : PdfBox) : Array ValidationError :=
  let errors : Array ValidationError := #[]
  let errors := addIf errors (box.scale == 0) .pdfBoxScaleNonPositive
  let errors := addIf errors (box.pageWidth == 0) .pdfBoxPageWidthNonPositive
  let errors := addIf errors (box.pageHeight == 0) .pdfBoxPageHeightNonPositive
  let errors := addIf errors (box.xMin >= box.xMax) .pdfBoxInvalidXRange
  let errors := addIf errors (box.yMin >= box.yMax) .pdfBoxInvalidYRange
  let errors := addIf errors (box.pageWidth != 0 && box.xMax > box.pageWidth)
    .pdfBoxXMaxBeyondPageWidth
  addIf errors (box.pageHeight != 0 && box.yMax > box.pageHeight)
    .pdfBoxYMaxBeyondPageHeight

/-- PDF/page-image data for a source span. -/
structure PdfSpan where
  path : String
  image : Option String := none
  box : Option PdfBox := none
deriving Inhabited, Repr, BEq, DecidableEq, FromJson, ToJson, Quote

def PdfSpan.validationErrors (span : PdfSpan) : Array ValidationError :=
  let errors := portableAssetPathField "source PDF path" span.path
  let errors := addOptional errors span.image (portableAssetPathField "source PDF image")
  addOptional errors span.box PdfBox.validationErrors

/-- One source span attached to a Blueprint node. -/
structure Span where
  /-- Optional source-local page identifier. Text sources do not need one. -/
  page : Option String := none
  /-- Stable source-native identifier, such as a TeX `\label`. -/
  anchor : Option String := none
  /-- Human-readable source-native reference, such as `Lemma 2.1(1)`. -/
  citation : Option String := none
  text : Option TextRange := none
  pdf : Option PdfSpan := none
deriving Inhabited, Repr, BEq, DecidableEq, FromJson, ToJson, Quote

def Span.validationErrors (span : Span) : Array ValidationError :=
  let errors : Array ValidationError := #[]
  let errors := addOptional errors span.page (nonEmptyField "source span page")
  let errors := addOptional errors span.anchor (nonEmptyField "source span anchor")
  let errors := addOptional errors span.citation (nonEmptyField "source span citation")
  let hasPage := span.page.any fun page => !page.trimAscii.isEmpty
  let hasAnchor := span.anchor.any fun anchor => !anchor.trimAscii.isEmpty
  let errors := addIf errors
    (!hasPage && !hasAnchor && span.text.isNone && span.pdf.isNone)
    .spanMissingLocation
  let errors := addOptional errors span.text TextRange.validationErrors
  addOptional errors span.pdf PdfSpan.validationErrors

/-- Source provenance for a Blueprint node. -/
structure Ref where
  document : String := ""
  spans : Array Span := #[]
deriving Inhabited, Repr, BEq, DecidableEq, FromJson, ToJson, Quote

def Ref.isEmpty (ref : Ref) : Bool :=
  ref.document.trimAscii.isEmpty && ref.spans.isEmpty

def Ref.validationErrors (ref : Ref) : Array ValidationError :=
  let errors := nonEmptyField "source document reference" ref.document
  let errors := addIf errors ref.spans.isEmpty .refMissingSpan
  addMany errors ref.spans Span.validationErrors

/--
Input-only metadata shape accepted at the beginning of Blueprint node directives.

The default empty `source` lets authors omit source metadata without writing
`some { ... }`; `source?` converts the input sentinel to the semantic optional
reference stored by Blueprint.
-/
structure NodeMetadataInput where
  source : Ref := {}
deriving Inhabited, Repr, BEq, DecidableEq, FromJson, ToJson, Quote

def NodeMetadataInput.source? (metadata : NodeMetadataInput) : Option Ref :=
  if metadata.source.isEmpty then none else some metadata.source

end Informal.Source
