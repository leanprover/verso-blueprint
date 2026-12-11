/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.BlockHeader
public import VersoBlueprintVir.DeclSnippet
public import VersoCast.Manual
public import VersoCast.Manual.Codec
public import VersoCast.Manual.Preview.Changes
public import VersoCast.SourceMap
public import VersoCast.Renderer
public import Vir.React
public import Vir.ProofWidgets.Jsx

/-!
Blueprint-specific `VersoCast` document renderer and live preview bridge for the
Lean Infoview widget.

Reuses `VersoBlueprint.Vir.DeclSnippet.createBlueprintManualRenderers` for
shared inline extensions (`bpMath`, `bpExternalImage`, `Informal.Inline.informal`)
and `VersoCast.Manual` built-in renderers, extending them with Blueprint block
extensions (`Informal.Block.informal`, `Informal.Block.externalMarkup`,
`Informal.Block.informalCode`, `Informal.Block.informalForeignCode`,
`Informal.Block.groupMetadata`, `Informal.Block.graph`, `Informal.Block.summary`,
`Informal.Block.bibliography`, `Informal.Block.blueprintGraftNode`,
`Informal.Block.sourceDocument`) and `Informal.Cite.Inline.bpCite`.

Intentionally avoids importing `Vir.Infoview.*` so downstream Blueprint packages
never trigger `lean_vir`'s npm-backed `infoviewBundle` target during `lake build`.
-/

public section
namespace VersoBlueprint.Vir.Widget

open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js Lean.Vir.ProofWidgets.Jsx

deriving instance Lean.ToJson, Lean.FromJson for
  VersoBlueprint.DeclSnippet.DeclHeaderBadge,
  VersoBlueprint.BlockHeader.BlockKind,
  VersoBlueprint.BlockHeader.BlockHeaderLocation,
  VersoBlueprint.BlockHeader.BlockHeaderDecl,
  VersoBlueprint.BlockHeader.BlockHeader

/-- Decoded live Blueprint Manual document snapshot held across React renders via `JSL`. -/
structure PreviewSnapshot where
  document : Verso.Doc.Part Verso.Genre.Manual
  sourceMap : VersoCast.SourceMap
  headersByLabel : Std.HashMap String VersoBlueprint.BlockHeader.BlockHeader := {}
  uri : String
  version : Nat
  hasErrors : Bool

/-- Decoded cursor-local Blueprint statement card for plain `.lean` files. -/
structure CursorCardSnapshot where
  header : VersoBlueprint.BlockHeader.BlockHeader
  statement? : Option (Verso.Doc.Part Verso.Genre.Manual) := none
  uri : String
  version : Nat

/-- Native React bridge consumed by the thin Infoview preview host. -/
structure PreviewBridge where
  decode : Js.Function1 Js.Object Js.Object
  decodeCursorCard : Js.Function1 Js.Object Js.Object
  view : FunctionComponent (Props.WithData PreviewSnapshot)
  cursorCardView : FunctionComponent (Props.WithData CursorCardSnapshot)
  locate : Js.Function2 Js.Any Js.Any Js.Object

/-- Strip Lean's guillemet name quoting (`«foo:bar»` -> `foo:bar`) for display. -/
def formatPublicLabel (raw : String) : String :=
  if raw.startsWith "«" && raw.endsWith "»" && raw.length ≥ 2 then
    ((raw.drop 1).dropEnd 1).toString
  else
    raw

private def jsonLabelString? (json : Lean.Json) (field : String) : Option String :=
  match json.getObjValAs? Lean.Name field with
  | .ok n => some (formatPublicLabel (n.toString (escape := false)))
  | .error _ => (json.getObjValAs? String field).toOption.map formatPublicLabel

private def occurrenceRoleLabel (role? : Option String) : Bool × String :=
  match role? with
  | some "proof" => (true, "Proof")
  | some "adoptedStatement" => (false, "Adopted statement")
  | _ => (false, "Statement")

/-- Stable sibling-local React identities for Blueprint block extensions. -/
def blueprintBlockIdentity? (ext : Verso.Genre.Manual.Block) : Option String :=
  if ext.name == `Informal.Block.informal then
    match jsonLabelString? ext.data "label" with
    | some label =>
      let (isProof, _) := occurrenceRoleLabel (ext.data.getObjValAs? String "role").toOption
      some s!"informal:{label}:{if isProof then "proof" else "statement"}"
    | none => none
  else if ext.name == `Informal.Block.externalMarkup then
    match jsonLabelString? ext.data "label" with
    | some label =>
      let slot := (ext.data.getObjVal? "markup" >>= (·.getObjValAs? String "slot")).toOption.getD "statement"
      some s!"external-markup:{label}:{slot}"
    | none => none
  else if ext.name == `Informal.Block.informalCode then
    (jsonLabelString? ext.data "blockId").map (s!"informal-code:{·}")
  else if ext.name == `Informal.Block.informalForeignCode then
    match jsonLabelString? ext.data "label", jsonLabelString? ext.data "language" with
    | some label, some lang => some s!"informal-foreign-code:{label}:{lang}"
    | some label, none => some s!"informal-foreign-code:{label}"
    | _, _ => none
  else if ext.name == `Informal.Block.groupMetadata then
    (jsonLabelString? ext.data "label").map (s!"group:{·}")
  else if ext.name == `Informal.Commands.Block.graph then
    some "blueprint-graph"
  else if ext.name == `Informal.Commands.Block.summary then
    some "blueprint-summary"
  else if ext.name == `Informal.Commands.Block.bibliography then
    some "blueprint-bibliography"
  else if ext.name == `Informal.Graft.Block.blueprintGraftNode then
    let label? :=
      ((ext.data.getObjVal? "config").toOption.bind (jsonLabelString? · "label")).orElse fun _ =>
        ((ext.data.getObjVal? "statement").toOption.bind (jsonLabelString? · "label")).orElse fun _ =>
          jsonLabelString? ext.data "label"
    label?.map (s!"blueprint-graft:{·}")
  else if ext.name == `Informal.Source.Block.sourceDocument then
    some "blueprint-source-document"
  else
    none

/-- Strict destination allowlist for Infoview preview links.
VS Code's Lean Infoview enables `command:` URIs on webviews, so untrusted
document links must only emit clickable `href`s for explicit web/mailto URLs. -/
def isSafePreviewHref (raw : String) : Bool :=
  let trimmed := raw.trimAscii.toString
  if trimmed.isEmpty || trimmed.any (fun c => c.toNat < 0x20 || c.toNat == 0x7f) then
    false
  else
    let lower := trimmed.toLower
    lower.startsWith "https://" || lower.startsWith "http://" || lower.startsWith "mailto:"

private def externalMarkupLanguageName (langJson : Lean.Json) : String :=
  match langJson.getStr? with
  | .ok "tex" => "TeX"
  | .ok "latex" => "LaTeX"
  | .ok "html" => "HTML"
  | .ok "markdown" => "Markdown"
  | .ok s => s
  | .error _ => "external"

private def citeKeysFromJson (data : Lean.Json) : Array String :=
  let items? : Option (Array Lean.Json) :=
    match data with
    | .arr #[.arr items, _] => some items
    | .arr items => some items
    | _ => (data.getObjVal? "citations" >>= (·.getArr?)).toOption
  match items? with
  | none => #[]
  | some items =>
    items.filterMap fun item =>
      match item.getObjValAs? String "key" with
      | .ok k => some k
      | .error _ =>
        match item.getObjValAs? String "label" with
        | .ok k => some k
        | .error _ => item.getStr?.toOption

private def citeLocatorText? (data : Lean.Json) : Option String :=
  let kindText? : Option String :=
    match (data.getObjVal? "kind").toOption with
    | some (.str "theorem") => some "Theorem"
    | some (.str "lemma") => some "Lemma"
    | some (.str "proposition") => some "Proposition"
    | some (.str "corollary") => some "Corollary"
    | some (.str "definition") => some "Definition"
    | some (.str "section") => some "Section"
    | some (.str "chapter") => some "Chapter"
    | some (.str "page") => some "p."
    | some (.str "pages") => some "pp."
    | some (.str "equation") => some "Equation"
    | some (.str "figure") => some "Figure"
    | some (.str "remark") => some "Remark"
    | some (.str "example") => some "Example"
    | some (.str "appendix") => some "Appendix"
    | some (.str s) => if s.isEmpty then none else some s
    | _ => none
  let indexText? : Option String :=
    ((data.getObjValAs? String "index").toOption.map (·.trimAscii.toString)).filter (!·.isEmpty)
  match kindText?, indexText? with
  | none, none => none
  | some k, none => some k
  | none, some i => some i
  | some k, some i => some s!"{k} {i}"

private def addClassName (props : Props) (extra : String) : RuntimeM Unit := do
  let key ← js#"className"
  let prev ← match ← Js.cast? (target := Js.String) (← Js.Object.get props key) with
    | some s => JsValue.toString s
    | none => pure ""
  let next := if prev.isEmpty then extra else s!"{prev} {extra}"
  Js.Object.set props key (← JsValue.ofString next)

private def headerLocationToJs (loc : VersoBlueprint.BlockHeader.BlockHeaderLocation) :
    RuntimeM Js.Object := do
  let startPos ← js%{
    "line" := (← JsValue.ofFloat loc.line.toFloat),
    "character" := (← JsValue.ofFloat loc.character.toFloat)
  }
  let endPos ← js%{
    "line" := (← JsValue.ofFloat loc.endLine.toFloat),
    "character" := (← JsValue.ofFloat loc.endCharacter.toFloat)
  }
  js%{
    "uri" := (← JsValue.ofString loc.uri),
    "range" := (← js%{ "start" := startPos, "end" := endPos })
  }

/-- Short display name for a declaration pill (keeps the trailing component for readability
while preserving the full canonical name in the tooltip). -/
private def shortDeclName (canonical : String) : String :=
  match (canonical.splitOn ".").reverse with
  | last :: _ => if last.isEmpty then canonical else last
  | [] => canonical

/-- Render the shared Blueprint block header row (kind + number, label chip, and clickable
attached Lean declaration status pills) from `VersoBlueprint.BlockHeader.BlockHeader`. -/
def renderBlockHeaderNodes
    (header? : Option VersoBlueprint.BlockHeader.BlockHeader)
    (fallbackKindText : String)
    (label : String)
    (isProof : Bool)
    (onRevealLocation? : Option (Js.Function1 Js.Object Unit) := none)
    (proofOccIdx? : Option Nat := none) :
    ReactM (Array Node) := do
  let headingText :=
    match header? with
    | some h =>
      if isProof then
        match proofOccIdx? with
        | some occIdx => h.proofTitleForOccurrence occIdx
        | none => h.proofTitle
      else
        h.displayTitle
    | none => fallbackKindText
  let mut items : Array Node := #[
    ← jsx%{<span key="kind" className="vbp-card-kind">{ProofWidgets.Html.text headingText}</span>}
  ]
  if !isProof && !label.isEmpty then
    items := items.push (← jsx%{<code key="label" className="vbp-label-chip">{ProofWidgets.Html.text label}</code>})
  if let some h := header? then
    let activeDecls := if isProof then h.proofDecls else h.decls
    for (decl, idx) in activeDecls.zipIdx do
      let shortName := shortDeclName decl.name
      let (markSuffix, symbol, baseTitle) :=
        match decl.badge? with
        | some b => (b.markSuffix, b.symbol, s!"{decl.name} — {b.title}")
        | none => ("awaiting", "", decl.name)
      let pillClass := s!"vbp-decl-pill vbp-decl-status-{markSuffix}"
      let pillText := if symbol.isEmpty then shortName else s!"{symbol} {shortName}"
      match decl.location?, onRevealLocation? with
      | some loc, some revealFn =>
        let onClick ← Js.Function.ofLeanVoid fun (ev : SyntheticEvent) => do
          Browser.DomM.toRuntime (ReactM.run (SyntheticEvent.stopPropagation ev))
          let locJs ← headerLocationToJs loc
          Js.Function.callVoid revealFn locJs
        let btnProps ← js%{
          "key" := (← JsValue.ofString s!"decl:{idx}"),
          "type" := (← js#"button"),
          "className" := (← JsValue.ofString s!"{pillClass} vbp-decl-pill-link"),
          "title" := (← JsValue.ofString s!"{baseTitle} (click to open declaration)"),
          "onClick" := onClick
        }
        items := items.push (← jsx%{<button @props={btnProps}>{ProofWidgets.Html.text pillText}</button>})
      | _, _ =>
        let spanProps ← js%{
          "key" := (← JsValue.ofString s!"decl:{idx}"),
          "className" := (← JsValue.ofString pillClass),
          "title" := (← JsValue.ofString baseTitle)
        }
        items := items.push (← jsx%{<span @props={spanProps}>{ProofWidgets.Html.text pillText}</span>})
  pure items

/-- Extend `createBlueprintManualRenderers` with Blueprint block & citation renderers
tailored for live VS Code Infoview preview. -/
def createBlueprintPreviewRenderers
    (styles : VersoCast.Renderer.Styles)
    (mathComponent? : Option (FunctionComponent Props))
    (headersRef? : Option (RuntimeRef (Std.HashMap String VersoBlueprint.BlockHeader.BlockHeader)) := none)
    (revealRef? : Option (RuntimeRef (Option (Js.Function1 Js.Object Unit))) := none)
    (proofOccRef? : Option (RuntimeRef (Std.HashMap String Nat)) := none) :
    ReactM (VersoCast.Renderer.Renderers Verso.Genre.Manual) := do
  let base ← VersoBlueprint.Vir.DeclSnippet.createBlueprintManualRenderers styles mathComponent?
  let emptyStyle ← Js.Object.empty
  return { base with
    blockIdentity? := fun ext =>
      (blueprintBlockIdentity? ext).orElse fun _ => base.blockIdentity? ext
    renderLink? := fun key destination children => do
      let rendered ← children ()
      if isSafePreviewHref destination then
        let props ← js%{
          "key" := (← JsValue.ofString key),
          "href" := (← JsValue.ofString destination.trimAscii.toString),
          "target" := (← js#"_blank"),
          "rel" := (← js#"noopener noreferrer")
        }
        return some (← jsx%{<a @props={props}>{Js.Array.ofArray rendered}</a>})
      else
        let props ← js%{
          "key" := (← JsValue.ofString key),
          "className" := (← js#"vbp-preview-inert-link"),
          "title" := (← JsValue.ofString destination)
        }
        return some (← jsx%{<span @props={props}>{Js.Array.ofArray rendered}</span>})
    renderInline? := fun key ext children => do
      if ext.name == `Informal.Cite.Inline.bpCite then
        let keys := citeKeysFromJson ext.data
        let head := if keys.isEmpty then "citation" else String.intercalate "; " keys.toList
        let core := match citeLocatorText? ext.data with
          | some loc => s!"{head}, {loc}"
          | none => head
        let noteNodes ← children ()
        let mut parts : Array Node := #[
          ← Node.text (← JsValue.ofString ("[" ++ core))
        ]
        if !noteNodes.isEmpty then
          parts := parts.push (← Node.text (← js#", "))
          parts := parts ++ noteNodes
        parts := parts.push (← Node.text (← js#"]"))
        return some (← jsx%{
          <span key={← JsValue.ofString key} className="bp_cite vbp-preview-cite">
            {Js.Array.ofArray parts}
          </span>
        })
      else
        base.renderInline? key ext children
    renderBlock? := fun key attributes ext children => do
      if ext.name == `Informal.Block.informal then
        let label := (jsonLabelString? ext.data "label").getD ""
        let role? := (ext.data.getObjValAs? String "role").toOption
        let (isProof, kindText) := occurrenceRoleLabel role?
        let foldProof := (ext.data.getObjValAs? Bool "foldProofBlock").toOption.getD false
        let props ← attributes (if isProof then "blueprint-proof" else "blueprint-statement") emptyStyle
        addClassName props (if isProof then "vbp-card vbp-card-proof" else "vbp-card vbp-card-statement")
        if !label.isEmpty then
          Js.Object.set props (← js#"data-bp-label") (← JsValue.ofString label)
        let header? ← match headersRef? with
          | some ref => pure ((← ref.get).get? label)
          | none => pure none
        let reveal? ← match revealRef? with
          | some ref => ref.get
          | none => pure none
        let proofOccIdx? ←
          if isProof then
            match proofOccRef? with
            | some ref =>
              let cur ← ref.get
              let idx := cur.getD label 0
              ref.set (cur.insert label (idx + 1))
              pure (some idx)
            | none => pure none
          else
            pure none
        let headerNodes ← renderBlockHeaderNodes header? kindText label isProof reveal? proofOccIdx?
        let bodyNodes ← children.render ()
        let bodyContent ←
          if bodyNodes.isEmpty && role? == some "adoptedStatement" then
            pure #[← jsx%{<p key="adopted" className="vbp-card-note">
              {ProofWidgets.Html.text "Statement adopted from Lean docstring (resolved during site traversal)."}
            </p>}]
          else
            pure bodyNodes
        if isProof && foldProof then
          return some (← jsx%{
            <details @props={props}>
              <summary className="vbp-card-summary">
                <span className="vbp-card-header">{Js.Array.ofArray headerNodes}</span>
              </summary>
              <div style={styles.part}>{Js.Array.ofArray bodyContent}</div>
            </details>
          })
        else
          return some (← jsx%{
            <section @props={props}>
              <div className="vbp-card-header">{Js.Array.ofArray headerNodes}</div>
              <div style={styles.part}>{Js.Array.ofArray bodyContent}</div>
            </section>
          })
      else if ext.name == `Informal.Block.externalMarkup then
        let display := (ext.data.getObjValAs? String "display").toOption.getD "hidden"
        let markup? := (ext.data.getObjVal? "markup").toOption
        let lang := match markup?.bind (fun m => (m.getObjVal? "language").toOption) with
          | some l => externalMarkupLanguageName l
          | none => "external"
        let slot := (markup?.bind (fun m => (m.getObjValAs? String "slot").toOption)).getD "statement"
        let raw := (markup?.bind (fun m => (m.getObjValAs? String "raw").toOption)).getD ""
        let summaryText := s!"External {lang} markup ({slot})"
        if display == "hidden" then
          let props ← attributes "blueprint-external-markup-hidden" emptyStyle
          addClassName props "vbp-preview-hidden"
          return some (← jsx%{<div @props={props}/>})
        else if display == "summary" then
          let props ← attributes "blueprint-external-markup-summary" emptyStyle
          addClassName props "vbp-card-note"
          return some (← jsx%{<p @props={props}>{ProofWidgets.Html.text summaryText}</p>})
        else
          let props ← attributes "blueprint-external-markup-source" emptyStyle
          addClassName props "vbp-card vbp-card-aux"
          return some (← jsx%{
            <details @props={props}>
              <summary className="vbp-card-summary">{ProofWidgets.Html.text summaryText}</summary>
              <pre><code>{ProofWidgets.Html.text raw}</code></pre>
            </details>
          })
      else if ext.name == `Informal.Block.informalCode then
        let props ← attributes "blueprint-code" styles.part
        return some (← jsx%{<div @props={props}>{Js.Array.ofArray (← children.render ())}</div>})
      else if ext.name == `Informal.Block.informalForeignCode then
        let displayLang := (ext.data.getObjValAs? String "displayLanguage").toOption.getD "Foreign code"
        let raw := (ext.data.getObjValAs? String "raw").toOption.getD ""
        let fold := (ext.data.getObjValAs? Bool "foldCodeBlock").toOption.getD false
        let props ← attributes "blueprint-foreign-code" emptyStyle
        addClassName props "vbp-card vbp-card-aux"
        if !fold then
          Js.Object.set props (← js#"open") (← JsValue.ofBool true)
        return some (← jsx%{
          <details @props={props}>
            <summary className="vbp-card-summary">{ProofWidgets.Html.text displayLang}</summary>
            <pre><code>{ProofWidgets.Html.text raw}</code></pre>
          </details>
        })
      else if ext.name == `Informal.Block.groupMetadata then
        let label := (jsonLabelString? ext.data "label").getD ""
        let header := (ext.data.getObjValAs? String "header").toOption.getD ""
        let title := if header.isEmpty then label else header
        let props ← attributes "blueprint-group" emptyStyle
        addClassName props "vbp-card-placeholder"
        return some (← jsx%{<div @props={props}>{ProofWidgets.Html.text s!"Group: {title}"}</div>})
      else if ext.name == `Informal.Commands.Block.graph then
        let props ← attributes "blueprint-graph-placeholder" emptyStyle
        addClassName props "vbp-card-placeholder"
        return some (← jsx%{<div @props={props}>{ProofWidgets.Html.text "Blueprint dependency graph (live view in Blueprint Graph panel)"}</div>})
      else if ext.name == `Informal.Commands.Block.summary then
        let props ← attributes "blueprint-summary-placeholder" emptyStyle
        addClassName props "vbp-card-placeholder"
        return some (← jsx%{<div @props={props}>{ProofWidgets.Html.text "Blueprint status summary (computed during site build)"}</div>})
      else if ext.name == `Informal.Commands.Block.bibliography then
        let props ← attributes "blueprint-bibliography-placeholder" emptyStyle
        addClassName props "vbp-card-placeholder"
        return some (← jsx%{<div @props={props}>{ProofWidgets.Html.text "Bibliography (assembled during site build)"}</div>})
      else if ext.name == `Informal.Graft.Block.blueprintGraftNode then
        let label :=
          (((ext.data.getObjVal? "config").toOption.bind (jsonLabelString? · "label")).orElse fun _ =>
            ((ext.data.getObjVal? "statement").toOption.bind (jsonLabelString? · "label")).orElse fun _ =>
              jsonLabelString? ext.data "label").getD ""
        let props ← attributes "blueprint-graft-placeholder" emptyStyle
        addClassName props "vbp-card-placeholder"
        return some (← jsx%{<div @props={props}>{ProofWidgets.Html.text s!"Grafted blueprint node: {label}"}</div>})
      else if ext.name == `Informal.Source.Block.sourceDocument then
        let props ← attributes "blueprint-source-document" emptyStyle
        addClassName props "vbp-preview-hidden"
        return some (← jsx%{<div @props={props}/>})
      else
        base.renderBlock? key attributes ext children
  }

/-- Strip Blueprint positional metadata (`sourceLocation`, `count`) only on
`Informal.Block.informal` blocks, where earlier edits shift line numbers and
sequential occurrence counts without changing semantic content. -/
private def normalizeBlockData (name : Lean.Name) (data : Lean.Json) : Lean.Json :=
  if name == `Informal.Block.informal then
    match data with
    | .obj fields =>
      .obj <| fields.foldl (init := .empty) fun acc k v =>
        if k == "sourceLocation" || k == "count" then
          acc
        else
          acc.insert k v
    | other => other
  else
    data

private def sameBlock (left right : Verso.Genre.Manual.Block) : Bool :=
  left.name == right.name &&
    VersoCast.Manual.Preview.dataEqualIgnoringOccurrences
      (normalizeBlockData left.name left.data)
      (normalizeBlockData right.name right.data)

private def sameInline (left right : Verso.Genre.Manual.Inline) : Bool :=
  left.name == right.name && VersoCast.Manual.Preview.dataEqualIgnoringOccurrences left.data right.data

private def changedPaths
    (renderers : VersoCast.Renderer.Renderers Verso.Genre.Manual)
    (previous current : PreviewSnapshot) : Array String :=
  if previous.uri == current.uri && previous.version != current.version then
    @VersoCast.Renderer.changedBlockIds Verso.Genre.Manual ⟨sameInline⟩ ⟨sameBlock⟩
      previous.document current.document renderers
  else
    #[]

private def isMissingJs (value : Js.Any) : RuntimeM Bool := do
  if Js.Nullable.isNull (JsHandleView.unsafeCast value : Js.Nullable Js.Any) then
    return true
  Js.UndefinedOr.isUndefined (JsHandleView.unsafeCast value : Js.UndefinedOr Js.Any)

private def asSnapshotRef (value : Js.Any) : JSL PreviewSnapshot :=
  JsHandleView.unsafeCast value

private def natField? (raw : Js.Any) : RuntimeM (Option Nat) := do
  let some number ← Js.cast? (target := Js Float) raw | return none
  let value ← JsValue.toFloat number
  if !(← Js.Number.isInteger value) || value < 0 || value > 9007199254740991 then
    return none
  return some value.toUInt64.toNat

private def decodeError (error : String) : RuntimeM Js.Object :=
  js%{ "ok" := (← JsValue.ofBool false), "error" := (← JsValue.ofString error) }

private def decodeHeadersMap (rawJson : String) :
    Except String (Std.HashMap String VersoBlueprint.BlockHeader.BlockHeader) := do
  let headers : Array VersoBlueprint.BlockHeader.BlockHeader ←
    Lean.Json.parse rawJson >>= Lean.fromJson?
  return headers.foldl (init := {}) fun acc h => acc.insert h.label h

private def optionalRevealFn (props : @& Props) (key : Js.String) :
    RuntimeM (Option (Js.Function1 Js.Object Unit)) := do
  let raw ← Js.Object.get props key
  if ← isMissingJs raw then
    return none
  return some (JsHandleView.unsafeCast raw)

/-- Construct the Blueprint Cast preview decoder, renderer component, cursor statement
card view, and source-map locator once per VIR runtime. -/
def createPreviewBridge
    (mathComponent? : Option (FunctionComponent Props)) : RuntimeM PreviewBridge := do
  let styles ← VersoCast.Renderer.Styles.create
  let currentHeadersRef ← RuntimeRef.new ({} : Std.HashMap String VersoBlueprint.BlockHeader.BlockHeader)
  let currentRevealRef ← RuntimeRef.new (none : Option (Js.Function1 Js.Object Unit))
  let currentProofOccRef ← RuntimeRef.new ({} : Std.HashMap String Nat)
  let renderers ← createBlueprintPreviewRenderers styles mathComponent?
    (some currentHeadersRef) (some currentRevealRef) (some currentProofOccRef)
  let documentJsonKey ← js#"documentJson"
  let sourceMapJsonKey ← js#"sourceMapJson"
  let nodeHeadersJsonKey ← js#"nodeHeadersJson"
  let headerJsonKey ← js#"headerJson"
  let statementDocumentJsonKey ← js#"statementDocumentJson"
  let uriKey ← js#"uri"
  let versionKey ← js#"version"
  let hasErrorsKey ← js#"hasErrors"
  let debugKey ← js#"debug"
  let cursorLineKey ← js#"cursorLine"
  let cursorCharacterKey ← js#"cursorCharacter"
  let previousKey ← js#"previous"
  let onRevealLocationKey ← js#"onRevealLocation"

  let decode ← Js.Function.ofLean fun (reply : Js.Object) => do
    let get (key : Js.String) := Js.Object.get reply key
    let stringField? (key : Js.String) := do Js.cast? (target := Js.String) (← get key)
    let some encoded ← stringField? documentJsonKey |
      decodeError "Expected documentJson to be a string"
    let some encodedMap ← stringField? sourceMapJsonKey |
      decodeError "Expected sourceMapJson to be a string"
    let some uri ← stringField? uriKey |
      decodeError "Expected uri to be a string"
    let some version ← natField? (← get versionKey) |
      decodeError "Expected version to be a non-negative safe integer"
    let some hasErrors ← Js.cast? (target := Js Bool) (← get hasErrorsKey) |
      decodeError "Expected hasErrors to be a boolean"
    let encodedHeaders ← match ← stringField? nodeHeadersJsonKey with
      | some s => JsValue.toString s
      | none => pure "[]"
    let encoded ← JsValue.toString encoded
    let encodedMap ← JsValue.toString encodedMap
    let decoded := do
      let document ← Lean.Json.parse encoded >>= Lean.fromJson?
      let sourceMap ← Lean.Json.parse encodedMap >>= Lean.fromJson?
      let headersByLabel ← decodeHeadersMap encodedHeaders
      return (document, sourceMap, headersByLabel)
    match decoded with
    | .error err => decodeError err
    | .ok (document, sourceMap, headersByLabel) =>
      let snapshot : PreviewSnapshot := {
        document
        sourceMap
        headersByLabel
        uri := ← JsValue.toString uri
        version
        hasErrors := ← JsValue.toBool hasErrors
      }
      let value ← LeanRef.toJSL snapshot
      js%{ "ok" := (← JsValue.ofBool true), "value" := value }

  let decodeCursorCard ← Js.Function.ofLean fun (reply : Js.Object) => do
    let get (key : Js.String) := Js.Object.get reply key
    let stringField? (key : Js.String) := do Js.cast? (target := Js.String) (← get key)
    let some encodedHeader ← stringField? headerJsonKey |
      decodeError "Expected headerJson to be a string"
    let some uri ← stringField? uriKey |
      decodeError "Expected uri to be a string"
    let some version ← natField? (← get versionKey) |
      decodeError "Expected version to be a non-negative safe integer"
    let encodedStmt? ← match ← stringField? statementDocumentJsonKey with
      | some s =>
        let str ← JsValue.toString s
        pure (if str.isEmpty then none else some str)
      | none => pure none
    let encodedHeader ← JsValue.toString encodedHeader
    let decoded : Except String (VersoBlueprint.BlockHeader.BlockHeader × Option (Verso.Doc.Part Verso.Genre.Manual)) := do
      let header ← Lean.Json.parse encodedHeader >>= Lean.fromJson?
      let statement? ← match encodedStmt? with
        | some s => some <$> (Lean.Json.parse s >>= Lean.fromJson?)
        | none => pure none
      return (header, statement?)
    match decoded with
    | .error err => decodeError err
    | .ok (header, statement?) =>
      let card : CursorCardSnapshot := {
        header
        statement?
        uri := ← JsValue.toString uri
        version
      }
      let value ← LeanRef.toJSL card
      js%{ "ok" := (← JsValue.ofBool true), "value" := value }

  let view ← FunctionComponent.ofLean fun props => do
    let data ← Props.WithData.data props
    let snapshot : PreviewSnapshot ← LeanRef.fromJSL data
    let boolProp (key : Js.String) : RuntimeM Bool := do
      let raw ← Js.Object.get props key
      match ← Js.cast? (target := Js Bool) raw with
      | some value => JsValue.toBool value
      | none => pure false
    let debug ← boolProp debugKey
    let coord (key : Js.String) := do natField? (← Js.Object.get props key)
    let focus := match (← coord cursorLineKey), (← coord cursorCharacterKey) with
      | some line, some character => snapshot.sourceMap.find? ({ line, character } : Lean.Lsp.Position)
      | _, _ => none
    let prevRaw ← Js.Object.get props previousKey
    let previous := if ← isMissingJs prevRaw then data else asSnapshotRef prevRaw
    let compare ← Js.Function.ofLean0 do
      LeanRef.toJSL (changedPaths renderers (← LeanRef.fromJSL previous) snapshot)
    let changedIds : Array String ← LeanRef.fromJSL
      (← Hooks.useMemo compare (← js#[Js.erase data, Js.erase previous]))
    currentHeadersRef.set snapshot.headersByLabel
    currentRevealRef.set (← optionalRevealFn props onRevealLocationKey)
    currentProofOccRef.set {}
    try
      VersoCast.Renderer.render styles snapshot.document { debug, changedIds, focus }
        (renderers := renderers)
    finally
      currentHeadersRef.set {}
      currentRevealRef.set none
      currentProofOccRef.set {}

  let cursorCardView ← FunctionComponent.ofLean fun props => do
    let data ← Props.WithData.data props
    let card : CursorCardSnapshot ← LeanRef.fromJSL data
    let reveal? ← optionalRevealFn props onRevealLocationKey
    currentHeadersRef.set (({} : Std.HashMap String VersoBlueprint.BlockHeader.BlockHeader).insert card.header.label card.header)
    currentRevealRef.set reveal?
    try
      let headerNodes ← renderBlockHeaderNodes (some card.header) "Statement" card.header.label false reveal?
      let mut cardChildren : Array Node := #[
        ← jsx%{<div key="header" className="vbp-card-header">{Js.Array.ofArray headerNodes}</div>}
      ]
      match card.statement? with
      | some part =>
        let bodyEl ← VersoCast.Renderer.render styles part (renderers := renderers)
        cardChildren := cardChildren.push (← jsx%{<div key="body" className="vbp-cursor-card-body">{pure bodyEl}</div>})
      | none =>
        let mut footerItems : Array Node := #[
          ← jsx%{
            <p key="empty" className="vbp-card-note">
              {ProofWidgets.Html.text "No prose statement is loaded in this module's import closure."}
            </p>
          }
        ]
        match card.header.statementLocation?, reveal? with
        | some loc, some revealFn =>
          if loc.uri != card.uri then
            let onOpen ← Js.Function.ofLeanVoid fun (ev : SyntheticEvent) => do
              Browser.DomM.toRuntime (ReactM.run (SyntheticEvent.stopPropagation ev))
              let locJs ← headerLocationToJs loc
              Js.Function.callVoid revealFn locJs
            let openProps ← js%{
              "key" := (← js#"open-stmt"),
              "type" := (← js#"button"),
              "className" := (← js#"vbp-open-stmt-btn"),
              "onClick" := onOpen
            }
            footerItems := footerItems.push (← jsx%{
              <button @props={openProps}>{ProofWidgets.Html.text "Open Blueprint statement →"}</button>
            })
        | _, _ => pure ()
        cardChildren := cardChildren.push (← jsx%{<div key="empty-wrap" className="vbp-cursor-card-empty">{Js.Array.ofArray footerItems}</div>})
      let cardProps ← js%{
        "className" := (← js#"vbp-card vbp-card-statement"),
        "data-bp-label" := (← JsValue.ofString card.header.label)
      }
      jsx%{<section @props={cardProps}>{Js.Array.ofArray cardChildren}</section>}
    finally
      currentHeadersRef.set {}
      currentRevealRef.set none

  let locate ← Js.Function.ofLean2 fun (data path : Js.Any) => do
    if ← isMissingJs data then
      return ← js%{ "found" := (← JsValue.ofBool false) }
    let some path ← Js.cast? (target := Js.String) path |
      return ← js%{ "found" := (← JsValue.ofBool false) }
    let snapshot : PreviewSnapshot ← LeanRef.fromJSL (asSnapshotRef data)
    let path ← JsValue.toString path
    match snapshot.sourceMap.entries.find? (·.path == path) with
    | none => js%{ "found" := (← JsValue.ofBool false) }
    | some { range, .. } =>
      let position (point : Lean.Lsp.Position) : RuntimeM Js.Object := do
        js%{
          "line" := (← JsValue.ofFloat point.line.toFloat),
          "character" := (← JsValue.ofFloat point.character.toFloat)
        }
      js%{
        "found" := (← JsValue.ofBool true),
        "range" := (← js%{ "start" := (← position range.start), "end" := (← position range.end) })
      }

  return { decode, decodeCursorCard, view, cursorCardView, locate }

/-- Direct stateless renderer for tests and SSR checks. -/
def renderPreviewDirect
    (documentJson : String)
    (mathFn : @& Js.Any) : ReactM Node := do
  match Lean.Json.parse documentJson >>= Lean.fromJson? (α := Verso.Doc.Part Verso.Genre.Manual) with
  | .error err => jsx%{<p role="alert">{ProofWidgets.Html.text err}</p>}
  | .ok doc =>
    let styles ← VersoCast.Renderer.Styles.create
    let mathComponent? ← VersoBlueprint.Vir.DeclSnippet.optionalMathComponent mathFn
    let renderers ← createBlueprintPreviewRenderers styles mathComponent?
    VersoCast.Renderer.render styles doc (renderers := renderers)

end VersoBlueprint.Vir.Widget
