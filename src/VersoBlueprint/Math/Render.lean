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
public import VersoBlueprint.Macros.Render
public import VersoBlueprint.Math.Data
public import VersoBlueprint.Site.EmbeddedAssets
public import VersoBlueprint.TeX

public section

namespace Informal.Macros

def blueprintMathJs : String := Informal.Site.EmbeddedAssets.blueprintMathJs

end Informal.Macros

namespace Informal.Math

open Verso Doc Elab
open Verso.Genre Manual

private def mathClasses (mode : MathMode) : String :=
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

/-- Install the project's math HTML/JS assets in the traversal state. -/
def installProjectPreludeAssets (state : TraverseState) (chunks : Array String) : TraverseState :=
  state.modifyHtmlAssets (·.combine (mathHtmlAssets (Macros.joinChunks chunks)))

/-- Install the project's math assets and ordered prelude in the traversal state. -/
def installProjectPrelude (state : TraverseState) (chunks : Array String) : TraverseState :=
  installProjectPreludeAssets (installProjectPreludeData state chunks) chunks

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

@[inline_extension Inline.bpMath]
public def Inline.bpMath.descr : InlineDescr where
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

end Informal.Math
