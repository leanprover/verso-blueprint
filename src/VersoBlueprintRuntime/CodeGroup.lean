/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
-/
module

public import VersoBlueprint.Lib.BrowserString
public import VersoBlueprint.Util.Array

public section

namespace Informal.PreviewManifest

inductive EntryKind where
  | block
  | leanDecl
  | inlineLeanCode
  | citation
  | externalMarkup
deriving Inhabited, Repr, BEq

def EntryKind.isBlueprintNodeTarget (kind : EntryKind) : Bool :=
  kind == .block || kind == .externalMarkup

def EntryKind.isLeanCodePreview (kind : EntryKind) : Bool :=
  kind == .leanDecl || kind == .inlineLeanCode

/-- Visit each panel once in first-occurrence order. A code-only group needs
every member. Panels supplementing prose are optional. The caller supplies
the local index and decides what constitutes a usable body. -/
def collectCodePanels {m : Type → Type} [Monad m] {α β : Type}
    (parent : String) (keys : Array String) (required : Bool)
    (lookup : String → m (Option (EntryKind × α)))
    (load : String → EntryKind → α → m (Except String β)) :
    m (Except String (Array β)) := do
  if required && keys.isEmpty then return .error "no Lean code preview keys"
  let resolve (key : String) : m (Except String β) := do
    if BrowserString.isBlank key then return .error "empty code preview key"
    if key == parent then return .error s!"{key} (references itself)"
    let some (kind, member) ← lookup key | return .error s!"{key} (missing from manifest)"
    unless kind.isLeanCodePreview do return .error s!"{key} (not a Lean code preview entry)"
    load key kind member
  let mut panels := #[]
  for key in uniqueInOrder keys do
    match ← resolve key with
    | .ok value => panels := panels.push value
    | .error reason => if required then return .error reason
  return .ok panels

end Informal.PreviewManifest
