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
# Typed Basics
%%%
tag := "typed-basics"
%%%

:::lemma_ "lem:typed.section"
Read {ref "typed-basics"}[the basics].
:::

:::::lemma_ "lem:typed.block"
Before a Verso block.

::::paragraph
A paragraph block.{index}[table index key]

:::table +header (align := center) (tag := "typed-table")
*
  * Chapter
  * Cost
*
  * {ref "typed-basics"}[Basics]
  * $`n`
:::
::::
:::::

:::::lemma_ "lem:typed.inline"
::::paragraph
A marginal note{margin}[Extra context.] stays in native HTML.{index}[native index key]

:::table (tag := "native-table")
*
  * Native cell
:::
::::
:::::

:::lemma_ "lem:typed.index"
An _indexed term_{index}[hidden index key]{see "hidden index key"}[alias for the key] stays in the excerpt.
:::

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

#docs (Genre.Manual) codeAndProseDoc "Prose and inline code" :=
:::::::
:::definition "typed_code"
A definition with associated code.
:::

```lean "typed_code"
def typedCode : Nat := 0
```
:::::::

#docs (Genre.Manual) leanAndTermsDoc "Lean and terms in prose" :=
:::::::
:::definition "page_example"
An example.
:::

```lean "page_example"
def pageExample : Nat := 0
```

:::lemma_ "code"
Use {InlineLean.name}`Nat.succ` and {InlineLean.name}`Nat.add`.
:::

:::lemma_ "linked_code"
See {InlineLean.name}`pageExample`.
:::

:::lemma_ "term_definition"
A {deftech}[widget] is small.
:::

:::lemma_ "term_use"
Each {tech}[widget] counts.
:::

::::lemma_ "native_term"
A {deftech}[gadget] has a note.{margin}[Extra context.]
::::
:::::::

#docs (Genre.Manual) metadataOnlyDoc "Page metadata" :=
:::::::
:::lemma_ "index_only"
{index}[Only metadata]
:::

:::lemma_ "see_only"
{see "Only metadata"}[Second metadata]
:::

::::lemma_ "paragraph_only"
:::paragraph
{index}[Nested metadata] {seeAlso "Only metadata"}[Another name]
:::
::::

:::definition "indexed_code"
{index}[Indexed code]
:::

```lean "indexed_code"
def indexedCode : Nat := 0
```

:::lemma_ "forward"
Compare {bpref "back"}[], {bpref "forward"}[] and {bpref "back"}[].
:::

:::lemma_ "back"
See {bpref "forward"}[].
:::

:::lemma_ "refs"
See {bpref "index_only"}[], {bpref "see_only"}[], {bpref "paragraph_only"}[] and {bpref "indexed_code"}[].
:::
:::::::

#docs (Genre.Manual) statementLeanDoc "Lean in statements" :=
:::::::
Outside a statement, {InlineLean.lean}`Nat.add 1 1` uses the page's code table.

:::lemma_ "lean_inside"
The term {InlineLean.lean}`Nat.pred 3` is small.

```InlineLean.lean
example : Nat.pred 3 = 2 := rfl
```
:::

:::proof "lean_inside"
Compute {InlineLean.lean}`Nat.pred 2`.

```InlineLean.lean
example : Nat.pred 2 = 1 := rfl
```
:::

:::lemma_ "definition_inside"
Try a definition.

```InlineLean.lean
def testNamedStatement : Nat := 42
```
:::

:::proof "definition_inside"
Use {InlineLean.name}`testNamedStatement`.
:::
:::::::

-- A statement is compiled apart from its page, so it cannot use the page's named links or footnotes.
/--
error: The link label [site] can't be used here, because this text is elaborated outside of a document
---
error: The footnote label [^note] can't be used here, because this text is elaborated outside of a document
---
warning: Unused link [site]
---
warning: Unused footnote [^note]
-/
#guard_msgs in
#docs (Genre.Manual) statementLabelsDoc "Labels in statements" :=
:::::::
:::lemma_ "labels_inside"
A named [link][site] and a footnote[^note].
:::

[site]: https://example.org

[^note]: Note text.
:::::::

/-- Generate the preview data of a whole site, with sections and their tags, as
`vbp build` does. Any traversal or generation error fails the test. -/
private def buildSiteFiles (model : RenderModel) (doc : Doc.VersoDoc Genre.Manual) :
    IO PreviewManifest.Files := do
  let impls := model.withExtensions extension_impls%
  let logger : Verso.Logger IO := { (default : Verso.Logger IO) with
    log := fun severity text _ => if severity == .error then throw (IO.userError text) else pure () }
  let some document ← (HtmlDocument.traverse .multi { htmlDepth := 1 } doc.toPart).run impls |>.run logger
    | throw <| IO.userError "Site traversal failed"
  PreviewManifest.buildPreviewDataFiles none impls (fun error => throw (IO.userError error))
    (PreviewManifest.PreparedPreviewState.prepare document.state)

/-- The `url` of every link in a json-safe body, in document order. -/
private partial def linkUrls : Json → Array String
  | .arr items => items.flatMap linkUrls
  | .obj fields =>
    let here := match fields.get? "kind", fields.get? "fields" with
      | some (.str "link"), some linkFields => (linkFields.getObjValAs? String "url").toOption.toArray
      | _, _ => #[]
    here ++ fields.toArray.flatMap (linkUrls ·.2)
  | _ => #[]

/-- The records of an encoded body chunk, by key. -/
private def chunkRecords (json : Json) : Except String (Array (String × Json)) := do
  let records ← json.getObjValAs? (Array Json) "records"
  records.mapM fun record => return (← record.getObjValAs? String "fst", ← record.getObjVal? "snd")

/-- Every resolved reference payload in a json-safe body, in document order. -/
private partial def resolvedReferences : Json → Array Json
  | .arr items => items.flatMap resolvedReferences
  | .obj fields =>
    let here := match fields.get? "data" with
      | some data@(.obj inner) => if inner.contains "preview" && inner.contains "label" then #[data] else #[]
      | _ => #[]
    here ++ fields.toArray.flatMap (resolvedReferences ·.2)
  | _ => #[]

private def statementKey (label : String) : String :=
  PreviewCache.statementKey (Name.mkSimple label)

-- A proof preview can retain the statement destination and the public
-- spelling of a compound name, even without the original traversal state.
#eval show IO Unit from do
  for (label, display, header) in #[
      (Name.mkSimple "inner-name", "inner-name", "inner-name"),
      (`Outer.inner, "Outer.inner", "Outer.inner"),
      (Name.str `Outer "inner-name", "Outer.inner-name", "Outer.«inner-name»")] do
    let some key := PreviewKey.ofString? (PreviewCache.proofKey label)
      | throw <| IO.userError "Invalid proof key"
    let ref : RenderingResolution.ReferencePresentation := {
      label, href := some "#statement", title := "Statement", status := .proved }
    let json := toJson (ref.resolve (some key))
    let decoded ← IO.ofExcept <| VersoBlueprint.PreviewBody.ResolvedReference.decode json
    let attrs := decoded.triggerAttrs
    unless decoded.label == display &&
        attrs.contains ("data-bp-preview-header-label", header) &&
        attrs.contains ("data-bp-preview-header-href", "#statement") &&
        attrs.contains ("data-bp-preview-key", key.value) &&
        attrs.contains ("data-bp-preview-title", "Statement") &&
        attrs.contains ("data-bp-preview-status-symbol", StatusKeyEntry.proved.symbol) &&
        hasSubstr json.compress "labelOverride" == (display != header) do
      throw <| IO.userError s!"Incorrect reference heading: {json}"

-- When the host collects errors and continues, report a bad selection
-- without erasing its text or manufacturing a link.
#eval show IO Unit from do
  let name := VersoBlueprint.PreviewBody.resolvedReferenceExtension
  let impls := ExtensionImpls.fromLists [(name, PreviewBody.resolvedReferenceDescr)] []
  let (blocks, state) ← traverseManualBlocks
    #[.para #[.other { name, data := .null } #[.text "keep me"]]] impls
  let errors ← IO.mkRef #[]
  let html ← renderManualBlocksHtmlWithState blocks impls state
    (logError := fun msg => errors.modify (·.push msg))
  unless (← errors.get).any (hasSubstr · "Malformed resolved reference") &&
      hasSubstr html.render "keep me" && !hasSubstr html.render "<a " do
    throw <| IO.userError "Malformed reference lost its text or diagnostic"

/-- The opening tag native HTML would write for these trigger attributes. -/
private def openingTag (attrs : Array (String × String)) : String :=
  let html := Lean.Html.render (.element "span" attrs .empty : Verso.Output.Html)
  (html.splitOn ">")[0]! ++ ">"

/-- info: ok -/
#guard_msgs in
#eval show IO Unit from do
  let cells : Array PreviewSource.ManualBlock := #[.ul #[⟨#[.para #[.text "cell"]]⟩]]
  let table := Verso.Genre.Manual.Block.table 1 false (some "original") (some .left)
  let state := TraverseState.initialize {}
  let prepared ← IO.ofExcept <| PreviewBody.prepare state #[.other table cells]
  let blocks := prepared.finish (fun _ => false)
  let #[.other ext _] := blocks | throw <| IO.userError "Expected one table"
  unless ext.data == (Verso.Genre.Manual.Block.table 1 false none (some .left)).data do
    throw <| IO.userError "Table should retain alignment but no page tag"
  for block in (#[.other { Verso.Genre.Manual.Block.paragraph with data := .bool true } #[],
      .other { table with data := .null } cells, .other table #[], .other table #[.ul #[]],
      .other (Verso.Genre.Manual.Block.table 0 false none none) cells,
      .other (Verso.Genre.Manual.Block.table 2 false none none) cells] : Array PreviewSource.ManualBlock) do
    if (PreviewBody.prepare state #[block]).isOk then
      throw <| IO.userError "Admitted a malformed Manual container"
  IO.println "ok"

/-- info: ok -/
#guard_msgs in
#eval withCapturedModel fun model => do
  let files ← buildSiteFiles model typedBodyDoc
  let source := statementKey "lem:typed.source"
  let target := statementKey "lem:typed.target"
  let typed := files.manifest.previews.filter (·.typedBody.isSome) |>.map (·.key)
  unless typed == #[statementKey "lem:typed.block", statementKey "lem:typed.index",
      statementKey "lem:typed.section", source, target] do
    throw <| IO.userError s!"Only faithfully renderable prose has a typed body: {typed}"
  let some grouped ← previewBodyHtml? files (statementKey "lem:typed.block")
    | throw <| IO.userError "Missing the paragraph and table"
  for expected in ["class=\"paragraph\"", "<table", "tabular center-align", "<th>", "<td>",
      "#typed-basics\">Basics</a>", "bp_math inline"] do
    unless hasSubstr grouped expected do
      throw <| IO.userError s!"Missing {expected} in typed rendering: {grouped}"
  if hasSubstr grouped "id=\"typed-table\"" || hasSubstr grouped "--index-" || hasSubstr grouped "table index key" then
    throw <| IO.userError "A typed excerpt copied the source page's table or index target"
  -- A nested extension that needs page state keeps the entire group native.
  let some html := files.htmlCache.findHtml? (statementKey "lem:typed.inline")
    | throw <| IO.userError "A paragraph lost its native-only child"
  unless hasSubstr html "Native cell" && !hasSubstr html "id=\"native-table\"" do
    throw <| IO.userError s!"Unexpected native table: {html}"
  unless hasSubstr html "Extra context." && !hasSubstr html "--index-" && !hasSubstr html "native index key" do
    throw <| IO.userError s!"Unexpected native paragraph: {html}"
  let some indexed ← previewBodyHtml? files (statementKey "lem:typed.index")
    | throw <| IO.userError "Missing the typed excerpt"
  unless hasSubstr indexed "indexed term" && !hasSubstr indexed "--index-" &&
      !hasSubstr indexed "hidden index key" && !hasSubstr indexed "alias for the key" do
    throw <| IO.userError s!"Unexpected index content in the excerpt: {indexed}"
  if (← previewBodyHtml? files (statementKey "lem:typed.empty")).isSome then
    throw <| IO.userError "A bodyless entry gained a body"
  let #[chunk] := files.bodyChunks | throw <| IO.userError "Expected one body chunk"
  let json ← IO.ofExcept (Json.parse chunk.json)
  let some sourceLocator := (files.manifest.findEntry? source).bind (·.typedBody)
    | throw <| IO.userError "Missing source locator"
  unless sourceLocator.chunkName == chunk.chunkName && sourceLocator.revision == chunk.revision do
    throw <| IO.userError "The locator names another chunk"
  -- Authored references and citations never reach the browser unresolved.
  if hasSubstr chunk.json "\"str\":\"informal\"" || hasSubstr chunk.json "bpCite" then
    throw <| IO.userError "An authored reference or citation was left unresolved"
  let references ← IO.ofExcept <| (resolvedReferences json).mapM VersoBlueprint.PreviewBody.ResolvedReference.decode
  let #[automatic, authored, empty] := references
    | throw <| IO.userError "Expected three reference occurrences"
  unless automatic == authored && automatic.preview.any (fun p => p.lookupKey == target && p.heading.isSome) &&
      automatic.href.isSome && empty.href.isSome && empty.preview.isNone do
    throw <| IO.userError "Authored text must not change the target, and a bodyless link keeps its destination"
  if hasSubstr chunk.json "data-bp-preview-" || hasSubstr chunk.json "bp_inline_preview_ref" then
    throw <| IO.userError "A typed reference contains rendered attributes"
  let triggers := references.map (·.triggerAttrs)
  let some native := (← previewBodyHtml? files source) | throw <| IO.userError "Missing native body"
  for trigger in triggers.filter (!·.isEmpty) do
    unless hasSubstr native (openingTag trigger) do
      throw <| IO.userError s!"Typed and native triggers differ: {openingTag trigger}"
  let fragment := "#" ++ Informal.Cite.bibliographyEntryId "typed.cite"
  let citeUrls := (linkUrls json).filter (·.endsWith fragment)
  unless citeUrls.size == 1 && hasSubstr chunk.json "\"value\":\"Author (2026)\"" &&
      hasSubstr native s!"<a href=\"{citeUrls[0]!}\">Author (2026)</a>" do
    throw <| IO.userError s!"Typed and native citations differ: {citeUrls} {native}"
  IO.println "ok"

-- A resolved Verso section reference keeps the link Verso's own HTML renders.
/-- info: ok -/
#guard_msgs in
#eval withCapturedModel fun model => do
  let files ← buildSiteFiles model typedBodyDoc
  let key := statementKey "lem:typed.section"
  let #[chunk] := files.bodyChunks | throw <| IO.userError "Expected one body chunk"
  let json ← IO.ofExcept (Json.parse chunk.json)
  let records ← IO.ofExcept (chunkRecords json)
  let some (_, body) := records.find? (·.1 == key) | throw <| IO.userError "Missing section body"
  let #[url] := linkUrls body | throw <| IO.userError s!"Expected one link: {body.compress}"
  let some native := (← previewBodyHtml? files key) | throw <| IO.userError "Missing native body"
  unless !url.isEmpty && hasSubstr native s!"<a href=\"{url}\">the basics</a>" do
    throw <| IO.userError s!"Typed link {url} differs from native {native}"
  if hasSubstr chunk.json "\"str\":\"ref\"" then
    throw <| IO.userError "A Verso section reference reached the browser unlowered"
  IO.println "ok"

/-- info: ok -/
#guard_msgs in
#eval withCapturedModel fun model => do
  let files ← buildSiteFiles model leanAndTermsDoc
  let context ← Graft.RenderContext.ofFiles files
  let body (label : String) (isTyped : Bool) : IO String := do
    let key := statementKey label
    let some entry := files.manifest.findEntry? key | throw <| IO.userError s!"Missing {label}"
    unless entry.typedBody.isSome == isTyped && (files.htmlCache.findHtml? key).isNone == isTyped do
      throw <| IO.userError s!"{label} uses the wrong rendering path"
    let some html ← context.bodyHtml? entry | throw <| IO.userError s!"Missing body of {label}"
    return html
  let code ← body "code" true
  unless (code.splitOn "class=\"hl lean inline\"").length == 3 && !hasSubstr code "<a " do
    throw <| IO.userError s!"Unexpected inline Lean: {code}"
  -- A replayed token must find its hover in the table that the consumer publishes.
  let some hovers := context.hovers? | throw <| IO.userError "Missing the hover table"
  let docs := (← hovers.get).dedup.docJson
  let ids := (code.splitOn "data-verso-hover=\"").drop 1 |>.map fun part => (part.splitOn "\"")[0]!
  unless !ids.isEmpty && ids.all (fun id => (docs.getObjVal? id).isOk) do
    throw <| IO.userError s!"Inline Lean names unpublished hovers {ids}"
  -- The link to an example needs the site, so this excerpt keeps its native form.
  unless hasSubstr (← body "linked_code" false) "title=\"Definition of example\"" do
    throw <| IO.userError "Inline Lean lost the link to its example"
  let definition ← body "term_definition" true
  unless hasSubstr definition "A widget is small." && !hasSubstr definition "--tech-term-" do
    throw <| IO.userError s!"Unexpected term definition: {definition}"
  let use ← body "term_use" true
  unless hasSubstr use "#--tech-term-widget\">widget</a>" do
    throw <| IO.userError s!"A term lost its definition: {use}"
  let native ← body "native_term" false
  unless hasSubstr native "gadget" && !hasSubstr native "--tech-term-" do
    throw <| IO.userError s!"A native excerpt copied the term's anchor: {native}"
  IO.println "ok"

-- The page and the replayed body must agree on every admitted Lean extension.
/-- info: ok -/
#guard_msgs in
#eval show IO Unit from do
  let code : SubVerso.Highlighting.Highlighted := .seq #[
    .token ⟨.const `Nat.succ "Nat.succ (n : Nat) : Nat" (some "The successor.") false none, "Nat.succ"⟩,
    .text " ", .token ⟨.keyword none none (some "A keyword."), "by"⟩]
  let data := toJson code
  let inlines : Array Genre.Manual.Inline := #[
    InlineLean.Inline.lean code, { InlineLean.Inline.name with data },
    Inline.leanFromMarkdown code, { Inline.tactic with data }]
  -- Manual requires the ID that traversal would assign.
  let (id, state) := (freshId : StateM TraverseState Verso.Multi.InternalId).run (TraverseState.initialize {})
  let source : Array PreviewSource.ManualBlock :=
    inlines.map (fun ext => .para #[.other { ext with id := some id } #[.code "raw"]]) ++
    #[.other { InlineLean.Block.lean code with id := some id } #[.code "raw"]]
  for block in source do
    let fail (error : String) := throw <| IO.userError error
    let native ← Informal.renderManualBlocksHtmlWithStateAndHovers #[block] extension_impls% state
      (logError := fail)
    let prepared ← IO.ofExcept <| PreviewBody.prepare state #[block]
    let chunk := PreviewBody.encodeChunk { records := #[("code", prepared.finish fun _ => false)] }
    let decoded ← IO.ofExcept (Json.parse chunk >>= PreviewBody.readChunk)
    let some blocks := decoded.find? "code" | fail "Missing the record"
    let replayed ← PreviewBody.renderHtml blocks false {}
    unless replayed.html.render == native.html.render &&
        replayed.hoverState.dedup.docJson == native.hoverState.dedup.docJson do
      fail s!"Replayed Lean differs: {replayed.html.render} {native.html.render}"
    if hasSubstr chunk "raw" then fail "A typed body repeats the raw source"
  -- Invalid payloads and terms without a target stay native, where Verso reports them.
  for ext in (#[{ InlineLean.Inline.name with data := .null }, { InlineLean.Inline.lean code with data := data },
      { Inline.tech with data := .arr #[.str "missing", .null, .null] },
      { Inline.tech with data := .arr #[.str "widget", .null, .str "other-site"] }] : Array Genre.Manual.Inline) do
    if (PreviewBody.prepare state #[.para #[.other ext #[]]]).isOk then
      throw <| IO.userError s!"Admitted an unusable {ext.name}"
  IO.println "ok"

-- Relocating a source block cannot change a chunk revision. Panels and prose must
-- agree on the replay payload as well as which kinds of blocks Cast understands.
/-- info: ok -/
#guard_msgs in
#eval show IO Unit from do
  let code := SubVerso.Highlighting.Highlighted.text "example : True := trivial"
  let (id, state) := (freshId : StateM TraverseState Verso.Multi.InternalId).run (TraverseState.initialize {})
  let source (file : String) (line : Nat) : Genre.Manual.Block :=
    { InlineLean.Block.lean code (some ⟨file⟩) (some ⟨⟨line, 0⟩, ⟨line + 1, 0⟩⟩) with id := some id }
  let first := source "/workspace/first.lean" 5
  let pack := fun blocks => (PreviewBody.pack #[("code", blocks)]).1
  let expected := pack #[.other { InlineLean.Block.lean code with id := some id } #[]]
  for ext in #[first, source "/another/second.lean" 42] do
    for children in #[#[], #[Verso.Doc.Block.code "raw"]] do
      let blocks := #[Verso.Doc.Block.other ext children]
      let prose ← IO.ofExcept (PreviewBody.prepare state blocks)
      let some panel := PreviewBody.prepareCodePanel? blocks
        | throw <| IO.userError "Rejected a standalone Lean block"
      unless pack (prose.finish fun _ => false) == expected && pack panel == expected do
        throw <| IO.userError "Published traversal metadata or repeated source in a Lean preview"
  let unsupported : Array PreviewSource.ManualBlock := #[
    .other (Verso.Genre.Manual.Block.lean code {}) #[],
    .other { first with data := .null } #[],
    .other first #[.para #[.text "retain this"]]]
  for block in unsupported do
    if (PreviewBody.prepare state #[block]).isOk || (PreviewBody.prepareCodePanel? #[block]).isSome then
      throw <| IO.userError "Accepted an unsupported Lean block"
  if (PreviewBody.prepareCodePanel? #[]).isSome then throw <| IO.userError "Accepted an empty panel"
  IO.println "ok"

-- Check the actual records and locators without adding another reader to the generator.
private def checkBodyLocators (files : PreviewManifest.Files) : IO Unit := do
  let mut written : Std.HashMap String (Array (String × Json)) := {}
  for chunk in files.bodyChunks, i in [:files.bodyChunks.size] do
    let json ← IO.ofExcept (Json.parse chunk.json)
    let records ← IO.ofExcept (chunkRecords json)
    let keys := records.map (·.1)
    unless keys == (keys.qsort (· < ·)) && keys.toList.Nodup do
      throw <| IO.userError s!"{chunk.chunkName} records are not sorted and unique"
    unless chunk.chunkName == VersoBlueprint.previewBodyStore.chunkName i chunk.revision do
      throw <| IO.userError s!"{chunk.chunkName} has the wrong index or revision"
    written := written.insert chunk.chunkName records
  let mut referenced : Std.HashSet String := {}
  for entry in files.manifest.previews do
    unless (toJson entry).getObjVal? "typedBody" |>.isOk do
      throw <| IO.userError s!"{entry.key} omits typedBody"
    unless entry.typedBody.all (·.recordKey == entry.key) do
      throw <| IO.userError s!"{entry.key} names another prose record"
    let inlineLocators := entry.declPopupItems.filterMap fun
      | .inlineCode loc => some loc
      | _ => none
    for loc in inlineLocators do
      unless loc.recordKey == entry.key || entry.leanCodePreviewKeys.contains loc.recordKey do
        throw <| IO.userError s!"{entry.key} names another code record {loc.recordKey}"
    for loc in entry.typedBody.toArray ++ inlineLocators do
      let some records := written[loc.chunkName]?
        | throw <| IO.userError s!"{entry.key} names an unwritten chunk"
      let some (_, .arr blocks) := records.find? (·.1 == loc.recordKey)
        | throw <| IO.userError s!"{entry.key} has no record"
      if blocks.isEmpty || !loc.chunkName.endsWith s!"-{loc.revision}.json" then
        throw <| IO.userError s!"{entry.key} has an empty body or stale locator"
      referenced := referenced.insert loc.chunkName
  unless referenced.size == files.bodyChunks.size do
    throw <| IO.userError "An unreferenced body chunk was emitted"

/-- info: ok -/
#guard_msgs in
#eval withCapturedModel fun model => do
  checkBodyLocators (← buildSiteFiles model typedBodyDoc)
  IO.println "ok"

-- The native decoder reads back exactly what the generator wrote, so native readers
-- (grafts, slides) render the same typed bodies the browser does.
/-- info: ok -/
#guard_msgs in
#eval withCapturedModel fun model => do
  let files ← buildSiteFiles model typedBodyDoc
  for chunk in files.bodyChunks do
    let json ← IO.ofExcept (Json.parse chunk.json)
    let decoded ← IO.ofExcept (PreviewBody.readChunk json)
    unless PreviewBody.encodeChunk decoded == chunk.json do
      throw <| IO.userError s!"{chunk.chunkName} changed in a decode and encode round trip"
  let .error reason := PreviewBody.readChunk (Json.mkObj [("records", .arr #[.null])])
    | throw <| IO.userError "Expected an invalid body record to fail"
  unless reason.startsWith "$.records[0]:" do
    throw <| IO.userError s!"Missing body record path in {reason}"
  IO.println "ok"

-- Standard Manual math uses a string for MathMode. Authored Blueprint math
-- goes through bpMath instead, so the site fixture does not exercise this path.
/-- info: ok -/
#guard_msgs in
#eval show IO Unit from do
  let blocks : Array PreviewSource.ManualBlock := #[.para #[.math .inline "x", .math .display "y"]]
  let encoded := PreviewBody.encodeChunk { records := #[("math", blocks)] }
  let decoded ← IO.ofExcept (Json.parse encoded >>= PreviewBody.readChunk)
  unless PreviewBody.encodeChunk decoded == encoded do
    throw <| IO.userError "Manual math changed in a native body round trip"
  IO.println "ok"

-- Typed prose has one source: no HTML cache fragment, yet the artifact index still
-- resolves it and native readers render it, math with the project's TeX prelude.
/-- info: ok -/
#guard_msgs in
#eval withCapturedModel fun model => do
  let files ← buildSiteFiles model typedBodyDoc
  let resources := PreviewManifest.PreviewArtifactIndex.ofFiles files
  for entry in files.manifest.previews.filter (·.typedBody.isSome) do
    if (files.htmlCache.findHtml? entry.key).isSome then
      throw <| IO.userError s!"{entry.key} has both a typed body and a rendered fragment"
    unless resources.resolves entry.key do
      throw <| IO.userError s!"{entry.key} is typed but unresolvable"
  let target := statementKey "lem:typed.target"
  let some entry := files.manifest.findEntry? target | throw <| IO.userError "Missing target"
  let context ← Graft.RenderContext.ofFiles files
  let some plain ← context.bodyHtml? entry | throw <| IO.userError "Missing target body"
  let some withPrelude ← { context with hasTexPrelude := true }.bodyHtml? entry
    | throw <| IO.userError "Missing target body"
  unless hasSubstr plain "Target prose with" && hasSubstr plain "bp_math inline" &&
      !hasSubstr plain "data-bp-tex-prelude-id" &&
      hasSubstr withPrelude "data-bp-tex-prelude-id=\"default\"" do
    throw <| IO.userError s!"Native typed rendering lost its math or prelude: {plain}"
  IO.println "ok"

/-- info: ok -/
#guard_msgs in
#eval withCapturedModel fun model => do
  let files ← buildSiteFiles model codeAndProseDoc
  unless files.bodyChunks.size == 2 do
    throw <| IO.userError "Expected separate prose and inline code chunks"
  checkBodyLocators files
  IO.println "ok"

/-- info: ok -/
#guard_msgs in
#eval withCapturedModel fun model => do
  let files ← buildSiteFiles model metadataOnlyDoc
  let resources := PreviewManifest.PreviewArtifactIndex.ofFiles files
  for label in ["index_only", "see_only", "paragraph_only"] do
    let key := statementKey label
    if resources.resolves key || (← previewBodyHtml? files key).isSome then
      throw <| IO.userError s!"Page metadata advertised a blank preview for {label}"
  -- Choosing a trigger depends on the finished set of bodies. It must not
  -- recursively prepare its target, even under a self or mutual reference.
  for (label, targets) in [("forward", ["back", "forward", "back"]), ("back", ["forward"])] do
    let key := statementKey label
    unless (files.manifest.findEntry? key).any (·.typedBody.isSome) && (files.htmlCache.findHtml? key).isNone do
      throw <| IO.userError s!"Expected only a typed body for {label}"
    let some html ← previewBodyHtml? files key | throw <| IO.userError s!"Lost {label}"
    let keys := (html.splitOn "data-bp-preview-key=\"").drop 1 |>.map fun part => (part.splitOn "\"")[0]!
    unless keys == targets.map statementKey do
      throw <| IO.userError s!"Unexpected nested targets for {label}: {keys}"
  let codeKey := statementKey "indexed_code"
  let some code := files.manifest.findEntry? codeKey | throw <| IO.userError "Lost code-only preview"
  unless code.codeOnlyPreview && code.typedBody.isNone && resources.resolves codeKey do
    throw <| IO.userError "An index directive displaced a code-only preview"
  let some refs ← previewBodyHtml? files (statementKey "refs") | throw <| IO.userError "Lost references"
  unless (refs.splitOn "<a ").length == 5 && (refs.splitOn "data-bp-preview-key=").length == 2 &&
      hasSubstr refs s!"data-bp-preview-key=\"{codeKey}\"" do
    throw <| IO.userError s!"Keep all four links and only the code preview: {refs}"
  IO.println "ok"

-- Lean terms and blocks work in statements and proofs, and their previews are typed.
/-- info: ok -/
#guard_msgs in
#eval withCapturedModel fun model => do
  let files ← buildSiteFiles model statementLeanDoc
  let context ← Graft.RenderContext.ofFiles files
  let name := Name.mkSimple "lean_inside"
  for (key, term, goal) in [
      (PreviewCache.statementKey name, "Nat.pred 3", "Nat.pred 3 = 2"),
      (PreviewCache.proofKey name, "Nat.pred 2", "Nat.pred 2 = 1")] do
    let some entry := files.manifest.findEntry? key | throw <| IO.userError s!"Missing {key}"
    unless entry.typedBody.isSome && (files.htmlCache.findHtml? key).isNone do
      throw <| IO.userError s!"{key} is not typed"
    let some html ← context.bodyHtml? entry | throw <| IO.userError s!"{key} has no body"
    let text := (html.splitOn "<").map (fun part => (part.splitOn ">").getLast!) |> String.join
    for expected in [term, s!"example : {goal} := rfl"] do
      unless hasSubstr text expected do throw <| IO.userError s!"{key} lost {expected}: {text}"
  -- The definition belongs to the page. A reference to it must keep its link.
  let named := Name.mkSimple "definition_inside"
  let some stmt := files.manifest.findEntry? (PreviewCache.statementKey named)
    | throw <| IO.userError "Missing the named definition"
  let some proof := files.manifest.findEntry? (PreviewCache.proofKey named)
    | throw <| IO.userError "Missing the proof referencing the definition"
  let some definition ← context.bodyHtml? stmt | throw <| IO.userError "No definition body"
  let some reference ← context.bodyHtml? proof | throw <| IO.userError "No proof body"
  unless stmt.typedBody.isSome && hasSubstr definition "testNamedStatement" &&
      !hasSubstr definition " id=\"" && proof.typedBody.isNone &&
      hasSubstr reference "title=\"Definition of example\"" && hasSubstr reference "testNamedStatement" do
    throw <| IO.userError s!"Unexpected example definition or link: {definition} {reference}"
  if files.bodyChunks.any (fun chunk => hasSubstr chunk.json "BlueprintPreviewBody.lean") then
    throw <| IO.userError "Published the source filename in a preview"
  -- Code outside a statement still shares the page's table. Code inside carries itself.
  let table := statementLeanDoc.docReconstructionData
  unless hasSubstr table "Nat.add" && !hasSubstr table "Nat.pred" do
    throw <| IO.userError "Unexpected page code table"
  IO.println "ok"
