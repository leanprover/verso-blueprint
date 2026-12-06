/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import VersoManual
import VersoBlueprint.Lib.ExtensionDecode
import VersoBlueprint.MathLint
import VersoBlueprint.Macros
import VersoBlueprint.TeX

open Verso Doc Elab
open Verso.Genre Manual

namespace Informal.Math

open Lean Elab Syntax

instance : Quote MathMode where
  quote
    | .inline => mkCApp ``Lean.Doc.MathMode.inline #[]
    | .display => mkCApp ``Lean.Doc.MathMode.display #[]

structure BpMathData where
  mode : MathMode
  source : String
  /-- An explicit prelude for programmatically constructed math. -/
  texPrelude : String := ""
  /-- Elaboration retains whole prelude chunks for exact TeX deduplication. -/
  texPreludeChunks : Array String := #[]
deriving FromJson, ToJson, Repr, Quote

def BpMathData.preludeChunks (data : BpMathData) : Array String :=
  if data.texPrelude.trimAscii.isEmpty then data.texPreludeChunks
  else #[data.texPrelude] ++ data.texPreludeChunks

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

/-- Narrow the warning site from the whole math literal down to the offending source slice when possible. -/
private def lintWarningRef? [Monad m]
    (code : Lean.Doc.VersoCode) (failure : Informal.MathLint.Failure) : m (Option Syntax) := do
  let some sourceSpan := (match failure.site with
    | .source source _katexInput => some source
    | _ => none)
    | return none
  let mut lines := #[]
  for line in code.getVersoCodeLines do
    let some start := line.raw.getPos?
      | return none
    lines := lines.push (line.getVersoCodeLine, start)
  let some (start, stop) := Informal.MathLint.codeLinesRawRangeOfDecodedSpan? lines sourceSpan
    | return none
  return some <| Syntax.ofRange { start, stop }

/-- Run the KaTeX lint check during elaboration and log a warning immediately instead of waiting for final HTML render. -/
private def lintBpMathTerm [Monad m] [MonadLiftT IO m] [MonadOptions m]
    [MonadRef m] [MonadLog m] [AddMessageContext m]
    (code : Lean.Doc.VersoCode) (mode : MathMode) (source texPrelude : String) : m Unit := do
  unless Informal.MathLint.enabled (← getOptions) do
    return
  let lintMode :=
    match mode with
    | .inline => Informal.MathLint.Mode.inline
    | .display => Informal.MathLint.Mode.display
  match ← liftM <| Informal.MathLint.lint? { mode := lintMode, source, texPrelude } with
  | some failure =>
    let warningRef ← lintWarningRef? code failure
    logWarningAt (warningRef.getD code.raw) failure.toMessageData
  | none => pure ()

private def mathHtmlAssets (texPrelude : String) : HtmlAssets :=
  {
    extraJs := [
      Informal.Macros.texPreludeTableJs texPrelude,
      Informal.Macros.blueprintMathJs
    ]
  }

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
  traverse _id data _contents := do
    let some math ← Informal.ExtensionDecode.decode? (α := BpMathData) data
        (fun _ => s!"Malformed blueprint math payload during traversal: {data}")
      | pure none
    modify fun st =>
      st.modifyHtmlAssets fun assets =>
        assets.combine (mathHtmlAssets (Macros.joinChunks math.preludeChunks))
    pure none
  toTeX :=
    open Verso.Output.TeX in
    some <| fun _go _id data _contents => do
      let some { mode, source, .. } ← Informal.ExtensionDecode.decode? (α := BpMathData) data
          (fun _ => s!"Malformed blueprint math payload: {data}")
        | pure .empty
      pure (mathToTeX mode source)
  toHtml :=
    open Verso.Doc.Html in
    some <| fun _goI _id data _contents => do
      let some math ← Informal.ExtensionDecode.decode? (α := BpMathData) data
          (fun _ => s!"Malformed blueprint math payload: {data}")
        | pure .empty
      pure (mathToHtml math.mode math.source (if math.preludeChunks.isEmpty then none else some "default"))

structure ProjectMathData where
  mode : MathMode
  source : String
  hasPrelude : Bool
deriving FromJson, ToJson

def projectPreambleMarker : String := "% Blueprint compiled docstring TeX prelude"
def projectPreambleEndMarker : String := "% End Blueprint compiled docstring TeX prelude"

private def projectPreludeKey : Name := `Informal.Math.projectPrelude
private def projectMathAssetsKey : Name := `Informal.Math.projectMathAssetsInstalled

/-- Save the capture's ordered prelude chunks in the checkpointed traversal state. -/
def installProjectPrelude (state : TraverseState) (chunks : Array String) : TraverseState :=
  state.set projectPreludeKey chunks (by decide)

def projectPreludeChunks? (state : TraverseState) : Option (Array String) :=
  (state.get? projectPreludeKey).bind Except.toOption

def projectPrelude? (state : TraverseState) : Option String :=
  (projectPreludeChunks? state).map Macros.joinChunks

private def installProjectMathAssets (state : TraverseState) : Except String TraverseState := do
  if (state.get? (α := Bool) projectMathAssetsKey).isSome then return state
  let prelude := (projectPrelude? state).getD ""
  let assets : HtmlAssets := {
    extraJs := [Macros.texPreludeTableJs prelude "project", Macros.blueprintMathJs] }
  let tex := Informal.TeX.withStandardMathFallbacks <| String.intercalate "\n" [
    projectPreambleMarker, prelude, projectPreambleEndMarker]
  -- Verso exposes the preamble items through its checkpoint codec. Update them
  -- once, at the first compiled math node, from the saved project prelude.
  let patched := (toJson state).setObjVal! "texPreambleItems"
    (toJson (state.texPreambleItems.insert tex).toArray)
  let state : TraverseState ← (fromJson? patched).mapError fun error =>
    s!"Could not install the compiled docstring TeX prelude: {error}"
  return (state.modifyHtmlAssets (·.combine assets)).set projectMathAssetsKey true (by decide)

inline_extension Inline.bpProjectMath (data : ProjectMathData) where
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse _ _ _ := do
    if let some state ← Informal.ExtensionDecode.report? (installProjectMathAssets (← get)) then
      set state
    pure none
  toTeX := some <| fun _go _id data _contents => do
    let some { mode, source, .. } ← Informal.ExtensionDecode.decode? (α := ProjectMathData) data
        (fun _ => s!"Malformed compiled docstring math payload: {data}")
      | pure .empty
    pure (mathToTeX mode source)
  toHtml := some <| fun _goI _id data _contents => do
    let some { mode, source, hasPrelude } ← Informal.ExtensionDecode.decode? (α := ProjectMathData) data
        (fun _ => s!"Malformed compiled docstring math payload: {data}")
      | pure .empty
    pure (mathToHtml mode source (if hasPrelude then some "project" else none))

/-- Manual extension node for authored math. -/
def bpMathInline (data : BpMathData) : Verso.Doc.Inline Verso.Genre.Manual :=
  .other (Inline.bpMath data) #[]

def projectMathInline (mode : MathMode) (source : String) (hasPrelude : Bool) :
    Verso.Doc.Inline Verso.Genre.Manual :=
  .other (Inline.bpProjectMath { mode, source, hasPrelude }) #[]

/-- Emit an immediate warning before packaging a Manual math node. -/
def mkBpMathInlineTermLinted [Monad m] [MonadEnv m] [MonadQuotation m]
    [MonadLiftT IO m] [MonadOptions m] [MonadRef m] [MonadLog m] [AddMessageContext m]
    (code : Lean.Doc.VersoCode) (mode : MathMode) (source : String) : m (TSyntax `term) := do
  let texPreludeChunks ← Macros.getTexPreludeChunks
  lintBpMathTerm code mode source (Macros.joinChunks texPreludeChunks)
  let data : BpMathData := { mode, source, texPreludeChunks }
  ``(bpMathInline $(quote data))

@[inline_expander Lean.Doc.Parser.Inline.inline_math]
public meta def _root_.Informal.Math.inlineMathExpand : InlineExpander
  | .math v =>
    mkBpMathInlineTermLinted v.code.content .inline v.getVersoCode
  | _ => Lean.Elab.throwUnsupportedSyntax

@[inline_expander Lean.Doc.Parser.Inline.display_math]
public meta def _root_.Informal.Math.displayMathExpand : InlineExpander
  | .math v =>
    mkBpMathInlineTermLinted v.code.content .display v.getVersoCode
  | _ => Lean.Elab.throwUnsupportedSyntax

end Informal.Math
