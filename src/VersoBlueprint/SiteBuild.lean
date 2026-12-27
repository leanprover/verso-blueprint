/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.RenderModel
public import VersoBlueprint.Site
public meta import VersoBlueprint.RenderModel
public meta import VersoBlueprint.Site
public meta import Verso.Doc.DocName

public meta section

open Lean Elab Command Term
open Verso.Genre.Manual

namespace Informal

private initialize processStdout : IO.FS.Stream ← IO.getStdout
private initialize processStderr : IO.FS.Stream ← IO.getStderr

private unsafe def evalSiteUnsafe (name : Name) : TermElabM SiteBuild :=
  evalConst SiteBuild name

@[implemented_by evalSiteUnsafe]
private opaque evalSite (name : Name) : TermElabM SiteBuild

private unsafe def evalManualDocUnsafe (name : Name) :
    TermElabM (Verso.Doc.VersoDoc Verso.Genre.Manual) :=
  evalConst (Verso.Doc.VersoDoc Verso.Genre.Manual) name

@[implemented_by evalManualDocUnsafe]
private opaque evalManualDoc (name : Name) :
    TermElabM (Verso.Doc.VersoDoc Verso.Genre.Manual)

private unsafe def evalExtensionImplsUnsafe (expr : Expr) :
    TermElabM Verso.Genre.Manual.ExtensionImpls :=
  Meta.evalExpr Verso.Genre.Manual.ExtensionImpls
    (mkConst ``Verso.Genre.Manual.ExtensionImpls) expr

@[implemented_by evalExtensionImplsUnsafe]
private opaque evalExtensionImpls (expr : Expr) :
    TermElabM Verso.Genre.Manual.ExtensionImpls

private def resolveSiteLocation (ref : Syntax) (name? : Option Name := none) :
    CoreM (String × Position) := do
  let fileMap ← getFileMap
  let refPos := ref.getPos?.map fileMap.toPosition |>.getD { line := 1, column := 0 }
  match ← IO.getEnv "VBP_SITE_SOURCE_FILE" with
  | some siteFile =>
      -- A declaration in the generated wrapper has no position in the project.
      let env ← getEnv
      let pos ← match name?.filter (env.getModuleIdxFor? · |>.isSome) with
        | some name =>
            pure <| (← findDeclarationRanges? name).map (·.selectionRange.pos)
              |>.getD { line := 1, column := 0 }
        | none => pure { line := 1, column := 0 }
      return (siteFile, pos)
  | none =>
      return (← getFileName, refPos)

private def isSyntheticWrapperFile (wrapperFile fileName : String) : Bool :=
  fileName == wrapperFile || fileName.isEmpty || fileName == "<input>"

private def relocateWrapperMessage (wrapperFile : String)
    (siteLoc : String × Position) (msg : Message) : Message :=
  if isSyntheticWrapperFile wrapperFile msg.fileName then
    { msg with fileName := siteLoc.1, pos := siteLoc.2, endPos := none }
  else
    msg

private def isCaptureResourceLimit (ex : Exception) : Bool :=
  ex.isMaxHeartbeat || ex.isMaxRecDepth

private def runBlueprintBuild (ref : Syntax) (args : Array (TSyntax `str))
    (resolveBuild : IO.Ref (String × Position) → TermElabM SiteBuild) : CommandElabM Unit := do
  if Elab.inServer.get (← getOptions) then
    throwError "`#blueprint_build` cannot run inside the Lean language server because site output writes to process stdout/stderr; run `lake exe vbp build` from the command line instead."
  let wrapperFile ← getFileName
  let ready ← liftTermElabM do
    let siteLocRef ← IO.mkRef (← resolveSiteLocation ref)
    let priorMessages ← Core.getMessageLog
    Core.setMessageLog {}
    tryCatchRuntimeEx
      (do
        let build ← resolveBuild siteLocRef
        let capture ← withRef ref captureBlueprint
        let captureMessages ← Core.getMessageLog
        Core.setMessageLog priorMessages
        let siteLoc ← siteLocRef.get
        if captureMessages.hasErrors then
          for m in captureMessages.toList do
            Lean.logMessage (relocateWrapperMessage wrapperFile siteLoc m)
          return none
        -- Emit non-error capture diagnostics immediately before rendering,
        -- preserving their original severity and project-relative spans.
        let msgs := captureMessages.toList
        for m in msgs do
          let relocated := relocateWrapperMessage wrapperFile siteLoc m
          processStdout.putStr (← relocated.toString (includeEndPos := false))
        if !msgs.isEmpty then
          processStdout.flush
        return some (build, capture, siteLoc))
      (fun ex => do
        let captureMessages ← Core.getMessageLog
        Core.setMessageLog priorMessages
        let siteLoc ← siteLocRef.get
        for m in captureMessages.toList do
          Lean.logMessage (relocateWrapperMessage wrapperFile siteLoc m)
        let msgData ← addMessageContext <|
          if isCaptureResourceLimit ex then
            m!"{ex.toMessageData}\nHint: raise the limit in the site library's `leanOptions` in your Lakefile (for example `maxHeartbeats := 4000000`)."
          else
            ex.toMessageData
        Lean.logMessage {
          fileName := siteLoc.1
          pos := siteLoc.2
          severity := .error
          data := msgData
        }
        return none)
  let some (build, capture, siteLoc) := ready | return
  let prevStdout ← IO.setStdout processStdout
  let prevStderr ← IO.setStderr processStderr
  let result : Except IO.Error UInt32 ←
    try
      let cliArgs := args.toList.map (·.getString)
      liftIO <| (try Except.ok <$> build capture cliArgs catch err => pure (Except.error err))
    finally
      processStdout.flush
      processStderr.flush
      discard <| IO.setStdout prevStdout
      discard <| IO.setStderr prevStderr
  match result with
  | .ok 0 => pure ()
  | .ok code =>
      liftCoreM <| Lean.logMessage {
        fileName := siteLoc.1
        pos := siteLoc.2
        severity := .error
        data := m!"site build failed with exit code {code}"
      }
  | .error err =>
      liftCoreM <| Lean.logMessage {
        fileName := siteLoc.1
        pos := siteLoc.2
        severity := .error
        data := m!"site build threw an exception: {err}"
      }

/--
Capture the project's typed `BlueprintCapture` inside elaboration, flush any
capture warnings with project-relative locations, and then execute either a
custom `SiteBuild` declaration or the default `Informal.buildSite` renderer for
a `#doc (Manual)` module outside term elaboration with live stdout/stderr
streaming.

Usage (generated by `lake exe vbp build`):
```lean
import VersoBlueprint.SiteBuild
import MyProject.Site
#blueprint_build MyProject.site "--output" "_out/site"
```
or for a default `<Lib>.Blueprint` document without a `Site.lean`:
```lean
import VersoBlueprint.SiteBuild
import MyProject.Blueprint
#blueprint_build default MyProject.Blueprint "--output" "_out/site"
```
-/
elab "#blueprint_build " &"default " docMod:ident args:str* : command => do
  runBlueprintBuild docMod args fun _ => do
    let modName := docMod.getId
    let docConst := Verso.Doc.docName modName
    let siteHint := s!"{modName.getPrefix}/Site.lean"
    let some info := (← getEnv).find? docConst
      | throwErrorAt docMod
          m!"`{modName}` has no `#doc (Manual)` document. Add one, or add `{siteHint}`."
    let expectedType := mkApp (mkConst ``Verso.Doc.VersoDoc) (mkConst ``Verso.Genre.Manual)
    unless ← Meta.isDefEq info.type expectedType do
      throwErrorAt docMod
        m!"`{modName}` is not a `#doc (Manual)` document (got `{info.type}`). Use `#doc (Manual)`, or add `{siteHint}`."
    let doc ← evalManualDoc docConst
    let implsExpr ← Term.elabTerm (← `(extension_impls%))
      (some (mkConst ``Verso.Genre.Manual.ExtensionImpls))
    Term.synthesizeSyntheticMVarsNoPostponing
    let impls ← evalExtensionImpls implsExpr
    return fun capture cliArgs =>
      Informal.buildSite capture doc.toPart cliArgs (extensionImpls := impls)

elab "#blueprint_build " site:ident args:str* : command => do
  runBlueprintBuild site args fun siteLocRef => do
    let name ← try
        realizeGlobalConstNoOverloadWithInfo site
      catch ex =>
        throwErrorAt site m!"{ex.toMessageData}\nExpected site declaration `def {site} : Informal.SiteBuild` (define `{site}`, or rename this file if it is not a Blueprint site entry point)."
    siteLocRef.set (← resolveSiteLocation site (some name))
    let info ← getConstInfo name
    unless ← Meta.isDefEq info.type (mkConst ``SiteBuild) do
      throwErrorAt site m!"expected `{name}` to have type `Informal.SiteBuild` (`BlueprintCapture → List String → IO UInt32`), got `{info.type}`"
    evalSite name

end Informal

end
