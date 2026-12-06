/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.TeX.Cleanup

namespace Verso.VersoBlueprintTests.BlueprintTeXCleanup

open Informal.TeX.Cleanup

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    stripLineStartDisplayFences "$$as required.\ntext\n$$ x\n  $$kept" ==
      "as required.\ntext\n x\n  $$kept"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let source := String.intercalate "\n" [
      "$$outside",
      "\\begin{LeanVerbatim}",
      "$$inside",
      "\\end{LeanVerbatim}",
      "\\begin{verbatim}",
      "$$alsoInside",
      "\\end{verbatim}"
    ]
    stripLineStartDisplayFences source ==
      String.intercalate "\n" [
        "outside",
        "\\begin{LeanVerbatim}",
        "$$inside",
        "\\end{LeanVerbatim}",
        "\\begin{verbatim}",
        "$$alsoInside",
        "\\end{verbatim}"
      ]

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    compactVerbatimBlocks
        "before\n\\begin{LeanVerbatim}\n\n  \n#check Nat\n\n\\end{LeanVerbatim}\nafter" ==
      "before\n\\begin{LeanVerbatim}\n#check Nat\n\\end{LeanVerbatim}\nafter"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    compactVerbatimBlocks
        "\\begin{FileVerbatim}\n\nfirst\n\nsecond\n\n\\end{FileVerbatim}" ==
      "\\begin{FileVerbatim}\nfirst\n\nsecond\n\\end{FileVerbatim}"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let source := String.intercalate "\n" [
      "\\newcommand{\\errorDecorate}[1]{\\coloredwave{errorColor}{#1}}",
      "\\newcommand{\\infoDecorate}[1]{\\coloredwave{infoColor}{#1}}",
      "\\newcommand{\\warningDecorate}[1]{\\coloredwave{warningColor}{#1}}"
    ]
    let updated := simplifyDiagnosticDecorations source
    updated.contains "\\newcommand{\\errorDecorate}[1]{#1}" &&
      updated.contains "\\newcommand{\\infoDecorate}[1]{#1}" &&
      updated.contains "\\newcommand{\\warningDecorate}[1]{#1}" &&
      !updated.contains "\\coloredwave{errorColor}{#1}" &&
      !updated.contains "\\coloredwave{infoColor}{#1}" &&
      !updated.contains "\\coloredwave{warningColor}{#1}"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let source := "\\documentclass{book}\n\\title{Demo}\n\\begin{document}"
    let (updated, error?) := patchSource source #[r#"  \newcommand{\first}{A}  "#,
      r#"\newcommand{\second}{B}"#, r#"\newcommand{\first}{A}"#, "   "]
    let expected := String.intercalate "\n" <| [
      "\\documentclass{book}", "% Blueprint TeX prelude",
      r#"\IfPackageLoadedTF{amsmath}{}{\usepackage{amsmath}}"#,
      r#"\IfPackageLoadedTF{amssymb}{}{\usepackage{amssymb}}"#,
      r#"\IfPackageLoadedTF{mathtools}{}{\usepackage{mathtools}}"#,
      r#"\newcommand{\first}{A}"#, r#"\newcommand{\second}{B}"#,
      Informal.TeX.standardMathFallbackPreamble, "% End Blueprint TeX prelude",
      "\\title{Demo}", "\\begin{document}"]
    error?.isNone && updated == expected

/-- info: true -/
#guard_msgs in
#eval show Bool from
  let (updated, error?) := patchSource "\\documentclass{article}\n\\begin{document}\nText.\n\\end{document}"
  error?.isNone &&
    updated == "\\documentclass{article}\n% Blueprint TeX prelude\n" ++
      Informal.TeX.standardMathFallbackPreamble ++
      "\n% End Blueprint TeX prelude\n\\begin{document}\nText.\n\\end{document}"

/-- info: true -/
#guard_msgs in
#eval show Bool from
  let chunk := r#"\newcommand{\lateTitleMacro}{A}"#
  let body := "\n\\begin{document}\n\\title{Late title}\n\\maketitle\n\\end{document}"
  let (updated, error?) := patchSource ("\\documentclass{article}" ++ body) #[chunk]
  error?.isNone && updated.contains ("\n" ++ chunk ++ "\n") &&
    updated.endsWith ("\n% End Blueprint TeX prelude" ++ body)

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let (updated, error?) := patchSource "no title marker"
    updated == "no title marker" && error? == some "marker not found"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let source := String.intercalate "\n" [
      "\\documentclass{book}",
      "\\newcommand{\\warningDecorate}[1]{\\coloredwave{warningColor}{#1}}",
      "\\title{Demo}",
      "$$as required.",
      "\\begin{LeanVerbatim}",
      "",
      "#check Nat",
      "",
      "\\end{LeanVerbatim}"
    ]
    let (updated, error?) := patchSource source
    error?.isNone &&
      updated.contains "\\newcommand{\\warningDecorate}[1]{#1}" &&
      updated.contains ("\n% Blueprint TeX prelude\n" ++ Informal.TeX.standardMathFallbackPreamble ++
        "\n% End Blueprint TeX prelude\n\\title{Demo}") &&
      updated.contains "\nas required.\n" &&
      updated.contains "\\begin{LeanVerbatim}\n#check Nat\n\\end{LeanVerbatim}"

/-- info: true -/
#guard_msgs in
#eval show Bool from
  let source := "\\documentclass{book}\n\\title{Demo}\n$\\R$"
  let (updated, error?) := patchSource source
  error?.isNone &&
    updated == "\\documentclass{book}\n% Blueprint TeX prelude\n" ++
      Informal.TeX.standardMathFallbackPreamble ++ "\n% End Blueprint TeX prelude\n\\title{Demo}\n$\\R$"

/-- info: true -/
#guard_msgs in
#eval show Bool from
  let mathFree := "\\documentclass{book}\n\\title{Text only}\n\\begin{document}\nPlain text.\n\\end{document}"
  let (updated, error?) := patchSource mathFree
  error?.isNone &&
    updated == "\\documentclass{book}\n% Blueprint TeX prelude\n" ++
      Informal.TeX.standardMathFallbackPreamble ++
      "\n% End Blueprint TeX prelude\n\\title{Text only}\n\\begin{document}\nPlain text.\n\\end{document}"

/-- info: true -/
#guard_msgs in
#eval show Bool from
  let source := String.intercalate "\n" [
    r#"\documentclass{book}"#,
    r#"\usepackage[fleqn]{amsmath, amssymb}"#,
    r#"\ifPDFTeX \usepackage{mathtools} \fi"#,
    r#"\title{Text only}"#]
  let chunk := r#"\renewcommand{\mathclap}{:=}"#
  let (updated, error?) := patchSource source #[chunk]
  let catcodeChunk := r#"\makeatletter \usepackage{mathtools} \@ifpackageloaded{mathtools}{}{} \makeatother"#
  let (catcodeOut, catcodeErr?) := patchSource source #[catcodeChunk]
  error?.isNone && catcodeErr?.isNone &&
    updated.contains r#"\usepackage[fleqn]{amsmath, amssymb}"# &&
    updated.contains r#"\IfPackageLoadedTF{amsmath}{}{\usepackage{amsmath}}"# &&
    updated.contains r#"\IfPackageLoadedTF{amssymb}{}{\usepackage{amssymb}}"# &&
    updated.contains r#"\IfPackageLoadedTF{mathtools}{}{\usepackage{mathtools}}"# &&
    !updated.contains r#"\makeatletter"# &&
    catcodeOut.contains ("\n" ++ catcodeChunk ++ "\n")

end Verso.VersoBlueprintTests.BlueprintTeXCleanup
