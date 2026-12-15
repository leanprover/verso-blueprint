/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.Blueprint.Support
import VersoManual.Bibliography

namespace Verso.VersoBlueprintTests.BlueprintPreviewBody

open Lean Verso Verso.Genre.Manual Informal
open Verso.VersoBlueprintTests.Blueprint.Support

set_option doc.verso true

@[bib "typed.cite"]
def typed.cite : Verso.Genre.Manual.Bibliography.Citable := .arXiv
  { title := inlines!"Typed body citation"
  , authors := #[inlines!"A. Author"]
  , year := 2026
  , id := "typed.cite" }

#docs (Genre.Manual) typedBodyDoc "Typed Body Doc" :=
:::::::
:::lemma_ "lem:typed.target"
Target prose with $`x`.
:::

:::lemma_ "lem:typed.empty"
:::

:::lemma_ "lem:typed.source"
See {bpref "lem:typed.target"}[], the {bpref "lem:typed.target"}[target lemma] and
{bpref "lem:typed.empty"}[]; compare {Informal.citet typed.cite (kind := lemma) (index := 2)}[].
:::

{blueprint_bibliography}
:::::::

/-- Every resolved reference payload in a json-safe body, in document order. -/
private partial def resolvedReferences : Json → Array Json
  | .arr items => items.flatMap resolvedReferences
  | .obj fields =>
    let here := match fields.get? "data" with
      | some data@(.obj inner) => if inner.contains "trigger" then #[data] else #[]
      | _ => #[]
    here ++ fields.toArray.flatMap (resolvedReferences ·.2)
  | _ => #[]

private def statementKey (label : String) : String :=
  PreviewCache.statementKey (Name.mkSimple label)

/-- The opening tag native HTML would write for these trigger attributes. -/
private def openingTag (attrs : Array (String × String)) : String :=
  let html := Lean.Html.render (.element "span" attrs .empty : Verso.Output.Html)
  (html.splitOn ">")[0]! ++ ">"

/-- info: ok -/
#guard_msgs in
#eval show IO Unit from do
  let files ← buildManualPreviewDataFiles extension_impls% typedBodyDoc
  let source := statementKey "lem:typed.source"
  let target := statementKey "lem:typed.target"
  let typed := files.manifest.previews.filter (·.typedBody.isSome) |>.map (·.key)
  unless typed == #[source, target] do
    throw <| IO.userError s!"Only prose entries carry a typed body: {typed}"
  let #[chunk] := files.bodyChunks | throw <| IO.userError "Expected one body chunk"
  let json ← IO.ofExcept (Json.parse chunk.json)
  let some sourceLocator := (files.manifest.findEntry? source).bind (·.typedBody)
    | throw <| IO.userError "Missing source locator"
  unless sourceLocator.chunkName == chunk.chunkName && sourceLocator.revision == chunk.revision do
    throw <| IO.userError "The locator names another chunk"
  -- Authored references and citations never reach the browser unresolved.
  if hasSubstr chunk.json "\"str\":\"informal\"" || hasSubstr chunk.json "bpCite" then
    throw <| IO.userError "An authored reference or citation was left unresolved"
  let references := resolvedReferences json
  let triggers ← references.mapM fun data =>
    IO.ofExcept (data.getObjValAs? (Array (String × String)) "trigger")
  unless triggers.map (·.isEmpty) == #[false, false, true] do
    throw <| IO.userError "Only references with a selected preview carry a trigger"
  let some native := files.htmlCache.findHtml? source | throw <| IO.userError "Missing native body"
  for trigger in triggers.filter (!·.isEmpty) do
    unless hasSubstr native (openingTag trigger) do
      throw <| IO.userError s!"Typed and native triggers differ: {openingTag trigger}"
  unless hasSubstr native "<a href=\"#bp-bib-typed-cite\">Author (2026)</a>" &&
      hasSubstr chunk.json "\"url\":\"#bp-bib-typed-cite\"" &&
      hasSubstr chunk.json "\"value\":\"Author (2026)\"" do
    throw <| IO.userError "Typed and native citations differ"
  IO.println "ok"
