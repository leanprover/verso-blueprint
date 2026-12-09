/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

/-!
Shared Lean-owned DOM/CSS contract for external declaration rendering
(Spec v2 §7.2).

Pure leaf module with zero imports outside `Init`, shared directly by
`VersoBlueprint` (static HTML emission) and `VersoBlueprintVir` (React /
`verso-cast` popup and infoview rendering) so one Blueprint stylesheet styles
both identically without class or namespace-splitting drift.
-/

public section

namespace VersoBlueprint.Runtime.ExternalDeclDom

def declWrapperClass (kindClass : String) : String :=
  s!"declaration decl {kindClass}"

def declLineClass : String := "bp_external_decl_line"
def declEndClass : String := "bp_external_decl_end"
def declBodyClass : String := "bp_external_decl_body"
def declNamespaceClass : String := "bp_decl_namespace"
def signatureWrapClass : String := "bp_external_decl_signature_wrap"
def signaturePreClass : String := "bp_external_decl_signature signature hl lean block"
def wideOnlyClass : String := "wide-only"
def narrowOnlyClass : String := "narrow-only"
def sectionClass : String := "bp_external_decl_section"
def sectionLabelClass : String := "bp_external_decl_section_label"
def codeOriginClass : String := "bp_code_origin"
def statusBadgePrefix : String := "bp_external_status_badge bp_external_decl_header_status"
def statusSymbolClass : String := "bp_code_status_symbol"
def constructorClass : String := "constructor"
def subdocsClass : String := "subdocs"
def nameAndTypeClass : String := "name-and-type hl lean"
def inheritanceClass : String := "inheritance docs"
def extendsListClass : String := "extends"
def docsWrapClass : String := "docs"
def docstringClass : String := "docstring"

def statusBadgeClass (declStatusClass markSuffix : String) : String :=
  s!"{statusBadgePrefix} {declStatusClass} bp_code_link_status_{markSuffix}"

def sectionTitleConstructor : String := "Constructor"
def sectionTitleInstanceConstructor : String := "Instance Constructor"
def sectionTitleExtends : String := "Extends"
def sectionTitleFields : String := "Fields"
def sectionTitleMethods : String := "Methods"
def sectionTitleConstructors : String := "Constructors"

/-- Split a qualified Lean declaration name string into `(namespaceSegments, shortName)`
while respecting French-guillemet escaped components (`«...»`).

Returns `none` for unqualified names (no top-level `.` separator) or malformed
empty segments. Used by both static HTML and React renderers to emit muted
`.bp_decl_namespace` prefixes with `<wbr>` break opportunities after each dot. -/
def splitDeclNamespace? (fullDecl : String) : Option (Array String × String) := Id.run do
  let mut segments : Array String := #[]
  let mut current := ""
  let mut inGuillemet := false
  for c in fullDecl.toList do
    if c == '«' then
      inGuillemet := true
      current := current.push c
    else if c == '»' then
      inGuillemet := false
      current := current.push c
    else if c == '.' && !inGuillemet then
      if current.isEmpty then
        return none
      segments := segments.push current
      current := ""
    else
      current := current.push c
  if segments.isEmpty || current.isEmpty then
    return none
  return some (segments, current)

end VersoBlueprint.Runtime.ExternalDeclDom
