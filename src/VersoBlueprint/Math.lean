/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Math.Data
public meta import Lean
public meta import VersoManual
public meta import VersoBlueprint.Math.Data
public meta import VersoBlueprint.MathLint
public meta import VersoBlueprint.Macros

public meta section

open Verso Doc Elab
open Verso.Genre Manual

namespace Informal.Math

open Lean Elab Syntax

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

/-- Emit an immediate warning before packaging a Manual math node. -/
def mkBpMathInlineTermLinted [Monad m] [MonadEnv m] [MonadQuotation m]
    [MonadLiftT IO m] [MonadOptions m] [MonadRef m] [MonadLog m] [AddMessageContext m]
    (code : Lean.Doc.VersoCode) (mode : MathMode) (source : String) : m (TSyntax `term) := do
  lintBpMathTerm code mode source (← Macros.getTexPrelude)
  ``(bpMathInline $(quote ({ mode, source } : BpMathData)))

@[inline_expander Lean.Doc.Parser.Inline.inline_math]
def _root_.Informal.Math.inlineMathExpand : InlineExpander
  | .math v =>
    mkBpMathInlineTermLinted v.code.content .inline v.getVersoCode
  | _ => Lean.Elab.throwUnsupportedSyntax

@[inline_expander Lean.Doc.Parser.Inline.display_math]
def _root_.Informal.Math.displayMathExpand : InlineExpander
  | .math v =>
    mkBpMathInlineTermLinted v.code.content .display v.getVersoCode
  | _ => Lean.Elab.throwUnsupportedSyntax

end Informal.Math
