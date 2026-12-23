/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Slides.Node.Attrs
public meta import Verso.Doc.ArgParse
public meta import Verso.Doc.Elab
public meta import VersoBlueprint.Graft.Node
public meta import VersoBlueprint.Slides.Node.Attrs
public meta import VersoBlueprint.Slides.VersoBridge

public meta section

namespace Informal.Slides

open Lean
open Verso Doc Elab ArgParse

instance : FromArgs SideBySideConfig DocElabM where
  fromArgs :=
    SideBySideConfig.mk <$>
      .flag `boxed false

def blueprintNodeBlock (cfg : Informal.Graft.BlueprintNodeConfig) : DocElabM Term := do
  let node := cfg.toNode
  let attrs := blueprintNodeAttrs node
  let fallback := node.fallbackText
  Informal.Slides.VersoBridge.wrapFallbackBlock attrs fallback

def slidesGenreTerm : DocElabM Term :=
  Informal.Slides.VersoBridge.slidesGenreTerm

def sideBySideBlock (cfg : SideBySideConfig) (contents : Array Term) : DocElabM Term :=
  Informal.Slides.VersoBridge.wrapBlocks cfg.attrs contents

end Informal.Slides
