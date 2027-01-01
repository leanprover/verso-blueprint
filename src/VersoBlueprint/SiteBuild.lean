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

-- Elaborate the same term as a handwritten site. Verso supplies the document
-- projection and the default extension implementations in the importing module.
private unsafe def evalDefaultSiteUnsafe (doc : Ident) : TermElabM SiteBuild := do
  Term.evalTerm SiteBuild (mkConst ``SiteBuild)
    (← `(fun capture args => Informal.buildSite capture (%doc $doc) args))

@[implemented_by evalDefaultSiteUnsafe]
private opaque evalDefaultSite (doc : Ident) : TermElabM SiteBuild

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

private def runBlueprintBuild (ref : Syntax) (sources? : Option (TSyntax `str))
    (args : Array (TSyntax `str))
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
        let dirs? ← sources?.mapM fun file => SourceResolution.readLakeSources file.getString
        let capture ← withRef ref (captureBlueprint dirs?)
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
  let result : Except IO.Error UInt32 ← liftIO <|
    IO.withStdout processStdout <| IO.withStderr processStderr do
      try
        return .ok (← build capture (args.toList.map (·.getString)))
      catch err =>
        return .error err
      finally
        processStdout.flush
        processStderr.flush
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

The generated wrapper also passes a temporary `(sources := "...")` input
from Lake. For direct debugging the input can be omitted.

Usage:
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
syntax "#blueprint_build " &"default " ident ("(" &"sources" " := " str ")")? str* : command
syntax "#blueprint_build " ident ("(" &"sources" " := " str ")")? str* : command

elab_rules : command
  | `(#blueprint_build default $docMod:ident $[(sources := $sources:str)]? $args:str*) =>
    runBlueprintBuild docMod sources args fun _ => do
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
      evalDefaultSite docMod

  | `(#blueprint_build $site:ident $[(sources := $sources:str)]? $args:str*) =>
    runBlueprintBuild site sources args fun siteLocRef => do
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
