/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoCast.Manual.Codec
public meta import VersoCast.Manual.Preview.Server

/-! Native Manual codecs and checked page access for non-module Blueprint clients. -/

namespace Informal.Widget

public abbrev ManualPage := Verso.Doc.Part Verso.Genre.Manual

/-- The active `#doc` context is available before its final declaration.
Local `#docs` terms and imported chapters do not enter that context. -/
public meta def inManual (env : Lean.Environment) : Bool :=
  (Verso.Doc.Concrete.docEnvironmentExt.getState env).ctx.genre.consumeMData.isConstOf
    ``Verso.Genre.Manual

/-- Cast maps an inclusion's heading to the local module name. Retain the
part path too so a jump from imported prose can use that same local range. -/
private meta partial def includedParts (part : Verso.Doc.Elab.FinishedPart)
    (path : String) (acc : Array String) : Array String :=
  match part with
  | .included _ => acc.push path
  | .mk _ _ _ _ _ _ children _ =>
    children.zipIdx.foldl (fun acc (child, i) =>
      includedParts child (VersoCast.RenderPath.child path "part" i) acc) acc

public meta def documentSources (env : Lean.Environment) (text : Lean.FileMap) :
    VersoCast.SourceMap × Array String :=
  let state := Verso.Doc.Concrete.docEnvironmentExt.getState env
  let part := state.partState.partContext.toPartFrame.close text.source.rawEndPos
  (⟨VersoCast.SourceMap.Concrete.entries text part⟩, includedParts part VersoCast.RenderPath.root #[])

end Informal.Widget
