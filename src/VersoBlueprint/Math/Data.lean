/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoManual
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.Macros.Data
public import VersoBlueprint.TeX

public section

open Verso Doc Elab
open Verso.Genre Manual

namespace Informal.Math

open Lean Syntax

instance : Quote MathMode where
  quote
    | .inline => mkCApp ``Lean.Doc.MathMode.inline #[]
    | .display => mkCApp ``Lean.Doc.MathMode.display #[]

structure BpMathData where
  mode : MathMode
  source : String
deriving FromJson, ToJson, Quote

/-- Classes the browser's math step selects. -/
def mathClasses (mode : MathMode) : String :=
  "bp_math " ++ match mode with
    | .inline => "inline"
    | .display => "display"

private def displayMathEnvironments : List String := [
  "align",
  "align*",
  "alignat",
  "alignat*",
  "equation",
  "equation*",
  "flalign",
  "flalign*",
  "gather",
  "gather*",
  "multline",
  "multline*"
]

private def isDisplayMathSource (source : String) : Bool :=
  let source := source.trimAscii.toString
  source.startsWith "\\[" ||
    displayMathEnvironments.any fun env =>
      source.startsWith ("\\begin{" ++ env ++ "}")

private def mathHtmlAssets (prelude : String) : HtmlAssets :=
  { extraJs :=
      (if prelude.trimAscii.isEmpty then [] else [Macros.texPreludeTableJs prelude]) ++
        [Macros.blueprintMathJs] }

private def projectPreludeKey : Name := `Informal.Math.projectPrelude
private def hasProjectPreludeKey : Name := `Informal.Math.hasProjectPrelude

/-- Install the project's math assets and ordered prelude in the traversal state. -/
def installProjectPrelude (state : TraverseState) (chunks : Array String) : TraverseState :=
  let prelude := Macros.joinChunks chunks
  let state := state.set projectPreludeKey chunks (by unfold projectPreludeKey; grind)
  let state := state.set hasProjectPreludeKey (!prelude.trimAscii.isEmpty) (by unfold hasProjectPreludeKey; grind)
  state.modifyHtmlAssets (·.combine (mathHtmlAssets prelude))

/-- Record whether the project has a TeX prelude without installing it, for rendering
math outside the site that owns the prelude. -/
def withProjectPreludeFlag (state : TraverseState) (hasPrelude : Bool) : TraverseState :=
  state.set hasProjectPreludeKey hasPrelude (by unfold hasProjectPreludeKey; grind)

def projectPreludeChunks? (state : TraverseState) : Option (Array String) :=
  (state.get? projectPreludeKey).bind Except.toOption

def projectPrelude? (state : TraverseState) : Option String :=
  (projectPreludeChunks? state).map Macros.joinChunks

private def mathToTeX (mode : MathMode) (source : String) : Verso.Output.TeX :=
  match mode with
  | .inline => .raw s!"${source}$"
  | .display =>
    if isDisplayMathSource source then .raw s!"\n{source.trimAscii.toString}\n"
    else .raw s!"\\[{source}\\]"

private def mathToHtml (mode : MathMode) (source : String) (preludeKey : Option String) : Output.Html :=
  let attrs := #[("class", mathClasses mode)] ++
    (preludeKey.map ("data-bp-tex-prelude-id", ·)).toArray
  .element "code" attrs (.text source)

inline_extension Inline.bpMath (data : BpMathData) where
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse := fun _ _ _ => pure none
  toTeX :=
    open Verso.Output.TeX in
    some <| fun _go _id data _contents => do
      let some { mode, source } ← Informal.ExtensionDecode.decode? (α := BpMathData) data
          (fun _ => s!"Malformed blueprint math payload: {data}")
        | pure .empty
      pure (mathToTeX mode source)
  toHtml :=
    open Verso.Doc.Html in
    some <| fun _goI _id data _contents => do
      let some math ← Informal.ExtensionDecode.decode? (α := BpMathData) data
          (fun _ => s!"Malformed blueprint math payload: {data}")
        | pure .empty
      let state ← HtmlT.state
      let hasPrelude : Bool := match (state.get? (α := Bool) hasProjectPreludeKey).bind Except.toOption with
        | some hasPrelude => hasPrelude
        | none => (projectPrelude? state).any (! ·.trimAscii.isEmpty)
      pure (mathToHtml math.mode math.source (if hasPrelude then some "default" else none))

/-- The shared Manual extension node for Blueprint math. -/
def bpMathInline (data : BpMathData) : Verso.Doc.Inline Verso.Genre.Manual :=
  .other (Inline.bpMath data) #[]

end Informal.Math
