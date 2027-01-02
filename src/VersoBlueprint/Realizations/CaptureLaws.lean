/-
Copyright (c) 2027 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.Realizations.Capture
import all VersoBlueprint.Realizations.Capture
import all VersoBlueprint.SourceData
import all VersoBlueprint.SourcePayload

public section

namespace Informal.Realizations.Capture
open Lean SourceData

/-- Adding an unresolved request anywhere, even with the exact spelling of
a selected declaration, cannot change the source reads or checks scheduled
for a base. The other inputs, including the agreed context, are fixed. -/
theorem planDeclarations_insert_unresolved (context : Context)
    (before after : Array NativeAssociation) (sources : Array SourceSelection)
    (a : NativeAssociation) (h : a.reference.binding? = none) :
    planDeclarations context (before.push a ++ after) sources =
      planDeclarations context (before ++ after) sources := by
  have href : a.reference.boundName? = none := by simp [Data.ExternalRef.boundName?, h]
  have hreq : NativeRequest.ofAssociation? a = none := by simp [NativeRequest.ofAssociation?, h]
  simp [planDeclarations, nativeNames, href, hreq]

/-- Even fallback classification of a selected declaration is independent
of a namesake with no binding. -/
theorem declarationRoles_insert_unresolved (before after : Array NativeAssociation)
    (sources : Array SourceSelection) (classified : Array Name) (name : Name)
    (a : NativeAssociation) (h : a.reference.binding? = none) :
    declarationRoles (before.push a ++ after) sources classified name =
      declarationRoles (before ++ after) sources classified name := by
  have href : a.reference.boundName? = none := by simp [Data.ExternalRef.boundName?, h]
  simp [declarationRoles, href]

/-- A proof placement cannot introduce or mask a statement blocker. -/
theorem unresolvedFor_insert_other (before after : Array NativeAssociation)
    (a : NativeAssociation) (role : Name) (h : a.placement ≠ role) :
    unresolvedFor (before.push a ++ after) role = unresolvedFor (before ++ after) role := by
  simp [unresolvedFor, h]

end Informal.Realizations.Capture
