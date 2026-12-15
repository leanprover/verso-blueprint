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
deriving FromJson, ToJson, Quote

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

private def mathHtmlAssets (prelude : String) : HtmlAssets :=
  { extraJs :=
      (if prelude.trimAscii.isEmpty then [] else [Macros.texPreludeTableJs prelude]) ++
        [Macros.blueprintMathJs] }

private def projectPreludeKey : Name := `Informal.Math.projectPrelude
private def hasProjectPreludeKey : Name := `Informal.Math.hasProjectPrelude

/-- Initialize the project's math assets and retain the ordered prelude in checkpoints. -/
def installProjectPrelude (state : TraverseState) (chunks : Array String) : TraverseState :=
  let prelude := Macros.joinChunks chunks
  let state := state.set projectPreludeKey chunks (by decide)
  let state := state.set hasProjectPreludeKey (!prelude.trimAscii.isEmpty) (by decide)
  state.modifyHtmlAssets (·.combine (mathHtmlAssets prelude))

/-- Record whether the project has a TeX prelude without installing it, for rendering
math outside the site that owns the prelude. -/
def withProjectPreludeFlag (state : TraverseState) (hasPrelude : Bool) : TraverseState :=
  state.set hasProjectPreludeKey hasPrelude (by decide)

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

/-- Emit an immediate warning before packaging a Manual math node. -/
def mkBpMathInlineTermLinted [Monad m] [MonadEnv m] [MonadQuotation m]
    [MonadLiftT IO m] [MonadOptions m] [MonadRef m] [MonadLog m] [AddMessageContext m]
    (code : Lean.Doc.VersoCode) (mode : MathMode) (source : String) : m (TSyntax `term) := do
  lintBpMathTerm code mode source (← Macros.getTexPrelude)
  ``(bpMathInline $(quote ({ mode, source } : BpMathData)))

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
