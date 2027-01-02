/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.SourcePayload

public section

namespace Informal.LeanCodePreviewKey

open Lean

def domainName : Name := Name.mkSimple "Informal.LeanCodePreview"

private def namespaceRoot : Name :=
  Name.str (Name.str .anonymous "Informal") "LeanCodePreview"

private def inlineNamespaceRoot : Name :=
  Name.str namespaceRoot "Inline"

private partial def appendName (rootName : Name) (suffixName : Name) : Name :=
  match suffixName with
  | .anonymous => rootName
  | .str parent component => .str (appendName rootName parent) component
  | .num parent component => .num (appendName rootName parent) component

def targetName (decl : Name) : Name :=
  appendName namespaceRoot decl.eraseMacroScopes

def lookupKey (decl : Name) : String :=
  (targetName decl).toString

/-- Unresolved rows cannot share a declaration panel even when their spelling
matches the canonical name of a resolved reference elsewhere on the site. -/
def externalKey (decl : Informal.Data.ExternalRef) : String :=
  match decl.boundName? with
  | some name => lookupKey name
  | none => "Informal.MissingLeanCodePreview." ++ decl.written.toString

def inlineTargetName (blockId : Name) : Name :=
  appendName inlineNamespaceRoot blockId.eraseMacroScopes

def inlineLookupKey (blockId : Name) : String :=
  (inlineTargetName blockId).toString

end Informal.LeanCodePreviewKey
