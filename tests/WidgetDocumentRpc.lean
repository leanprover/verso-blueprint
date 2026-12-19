/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import Lean
import Lean.Data.Lsp.Ipc

/-! Exercise the same checked Manual and RPC session as the Lean Infoview. -/

open Lean Lsp Ipc

private def checkDocument (uri : DocumentUri) (text : String) : IpcM Unit := do
  writeRequest ⟨1, "initialize", ({ capabilities := { lean? := some { rpcWireFormat? := some .v1 } } }
    : InitializeParams)⟩
  discard <| readResponseAs 1 Json
  writeNotification ⟨"initialized", Json.mkObj []⟩
  writeNotification ⟨"textDocument/didOpen", DidOpenTextDocumentParams.mk ⟨uri, "lean", 1, text⟩⟩
  if let some diagnostics ← collectDiagnostics 2 uri 1 then
    for d in diagnostics.param.diagnostics do
      if d.severity? == some .error then throw <| IO.userError d.message
  writeRequest ⟨3, "$/lean/rpc/connect", RpcConnectParams.mk uri⟩
  let sessionId := (← readResponseAs 3 RpcConnected).result.sessionId
  let lines := (text.splitOn "\n").toArray
  let atLine (start : String) : IpcM Lsp.Position := do
    let some line := lines.findIdx? (·.startsWith start)
      | throw <| IO.userError s!"Missing fixture line {start}"
    return ⟨line, 0⟩
  let call (id : Nat) (method : Name) (pos : Lsp.Position) : IpcM Json := do
    let params : RpcCallParams := {
      textDocument := ⟨uri⟩, position := pos, sessionId, method
      params := Json.mkObj [("pos", toJson pos)] }
    writeRequest ⟨id, "$/lean/rpc/call", params⟩
    return (← readResponseAs id Json).result
  let cursor := `Informal.Widget.BlueprintGraph.cursorInfo
  let declPos ← atLine "theorem widgetZeroAdd"
  let decl ← call 4 cursor declPos
  let availability ← call 11 `Informal.Widget.BlueprintGraph.availability declPos
  unless (availability.getObjValAs? Bool "hasGraph").toOption == some true &&
      (availability.getObjValAs? Nat "docVersion").toOption == some 1 &&
      (availability.getObjVal? "dot").isOk == false do
    throw <| IO.userError s!"Expected only graph availability at the declaration, got {availability}"
  unless (decl.getObjValAs? Bool "manual").toOption == some false &&
      (decl.getObjValAs? String "declaration").toOption == some "widgetZeroAdd" do
    throw <| IO.userError s!"Expected the local declaration before #doc, got {decl}"
  let pos ← atLine ":::definition"
  let inside ← call 5 cursor pos
  unless (inside.getObjValAs? Bool "manual").toOption == some true do
    throw <| IO.userError s!"Expected a Manual cursor, got {inside}"
  let document := `Informal.Widget.BlueprintWidget.documentView
  let view ← call 6 document pos
  let panel := (← IO.ofExcept (view.getObjVal? "panel")).compress
  unless (view.getObjValAs? Nat "docVersion").toOption == some 1 &&
      (view.getObjValAs? Bool "hasGraph").toOption == some true &&
      (← IO.ofExcept (view.getObjVal? "warning")).isNull &&
      panel.contains "greatest common divisor" && panel.contains "A statement declared in this module." do
    throw <| IO.userError "Expected the checked docstring and included statement on version 1"
  let sources ← IO.ofExcept (view.getObjValAs? (Array Json) "sources")
  let mapsTo (path : String) (line : Nat) := sources.any fun s =>
    (s.getObjValAs? String "path").toOption == some path &&
      ((s.getObjValAs? Range "range").toOption.any (·.start.line == line))
  unless (view.getObjValAs? (Array String) "includedParts").toOption == some #["part-root-part-0"] &&
      mapsTo "part-root-part-0-heading" (← atLine "{include").line &&
      mapsTo "part-root-block-1" pos.line do
    throw <| IO.userError s!"Unexpected chapter source map {sources}"

  let statement ← call 7 `Informal.Widget.BlueprintWidget.statementView declPos
  unless statement.compress.contains "Adding zero on the left" do
    throw <| IO.userError "Expected the authored statement back at the Lean declaration"

  -- A pre-chapter error must produce a warning on the recovered page.
  let edited := text.replace "#doc (Manual)" "#check unknownWidgetName\n\n#doc (Manual)"
  writeNotification ⟨"textDocument/didChange",
    DidChangeTextDocumentParams.mk ⟨uri, some 2⟩ #[.fullChange edited]⟩
  discard <| collectDiagnostics 8 uri 2
  let recovered ← call 9 document { pos with line := pos.line + 2 }
  unless (recovered.getObjValAs? Nat "docVersion").toOption == some 2 &&
      (recovered.getObjValAs? String "warning").toOption.any (·.contains "Lean reported errors") &&
      !(← IO.ofExcept (recovered.getObjVal? "panel")).isNull do
    throw <| IO.userError "Expected a new partial preview with a diagnostic warning"

  -- Keep the marked declaration and edit only its informal statement.
  let checkTarget := fun (id version : Nat) (source : String) (expected : Option Lsp.Position) => do
    writeNotification ⟨"textDocument/didChange",
      DidChangeTextDocumentParams.mk ⟨uri, some version⟩ #[.fullChange source]⟩
    if let some diagnostics ← collectDiagnostics id uri version then
      for d in diagnostics.param.diagnostics do
        if d.severity? == some .error then throw <| IO.userError d.message
    let response ← call (id + 1) `Informal.Widget.BlueprintWidget.statementView declPos
    let target ← IO.ofExcept (response.getObjValAs? (Option (DocumentUri × Range)) "source")
    unless (response.getObjValAs? Nat "docVersion").toOption == some version &&
        target.map (fun (u, r) => (u, r.start)) == expected.map (uri, ·) do
      throw <| IO.userError s!"Wrong statement destination at version {version}: {response}"
  let directive := r#":::theorem "zero_add""#
  let empty := text.replace "Adding zero on the left preserves a natural number." ""
  let start ← atLine directive
  let moved := empty.replace directive ("\n\n" ++ directive)
  checkTarget 12 3 moved (some ⟨start.line + 2, ":::theorem ".length⟩)
  checkTarget 14 4 (empty.replace (directive ++ "\n\n:::") "") none

def main : IO Unit := do
  let path ← IO.FS.realPath "tests/VersoBlueprintTests/BlueprintWidgetDocument.lean"
  let text ← IO.FS.readFile path
  Ipc.runWith "lake" #["serve", "--", "-DstderrAsMessages=false"] do
    try
      checkDocument (System.Uri.pathToUri path) text
    finally
      shutdown 10
      discard waitForExit
