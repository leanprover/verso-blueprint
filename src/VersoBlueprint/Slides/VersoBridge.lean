/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoSlides
public import Verso.Doc.Elab

/-! Module-system bridge to `VersoSlides` for non-module Blueprint files. -/

namespace Informal.Slides.VersoBridge

open Lean
open Verso Doc Elab

public meta def slidesGenreTerm : DocElabM Term :=
  `(VersoSlides.Slides)

public meta def wrapFallbackBlock (attrs : Array (String × String)) (fallback : String) :
    DocElabM Term :=
  ``(Verso.Doc.Block.other (VersoSlides.BlockExt.wrap $(quote attrs))
      #[Verso.Doc.Block.para #[Verso.Doc.Inline.text $(quote fallback)]])

public meta def wrapBlocks (attrs : Array (String × String)) (contents : Array Term) :
    DocElabM Term :=
  ``(Verso.Doc.Block.other
      (VersoSlides.BlockExt.wrap $(quote attrs))
      #[$contents,*])

end Informal.Slides.VersoBridge
