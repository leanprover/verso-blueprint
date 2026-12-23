/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.OutputTransaction.Lock

public section

namespace VersoBlueprint.OutputTransaction

open Lean System

private def handoffEnvVar := "VBP_ROUTE_HANDOFF_FILE"

/-- A child generator inherits a parent-held lock even when it starts a
separate output build, such as a deck, without reading the site handoff. -/
def advertisedHandoff? : IO (Option String) := IO.getEnv handoffEnvVar

/-- The parent owns the output lock until the entire generator process exits. -/
structure Handoff where
  lockedDestination : String
  stagingDirectory : String
  workspaceRoot : String
  renderModelFile? : Option String := none
  deriving ToJson, FromJson

/-- The private stage owns this file. Its lifetime covers the child process,
and the file stays outside the tree that will be published. -/
def handoffEnv (destination stage workspace : FilePath)
    (renderModelFile? : Option FilePath := none) : IO (String × Option String) := do
  let some parent := stage.parent | throw <| IO.userError s!"Invalid stage {stage}"
  let path := parent / "handoff.json"
  let handoff : Handoff :=
    ⟨destination.toString, stage.toString, workspace.toString, renderModelFile?.map (·.toString)⟩
  IO.FS.withFile path .writeNew fun handle => do
    handle.putStr (toJson handoff).compress
    handle.flush
  return (handoffEnvVar, some path.toString)

/-- Only an absent handoff permits standalone locking. A malformed or mismatched
handoff must fail before emission, since relocking could deadlock the parent. -/
def readHandoff? (stage : FilePath) (advertised : Option String) : IO (Option Handoff) := do
  let some raw := advertised | return none
  if raw.trimAscii.isEmpty then throw <| IO.userError s!"{handoffEnvVar} is set but empty"
  let path := FilePath.mk raw
  let some metadata ← symlinkMetadataIfExists path
    | throw <| IO.userError s!"missing route handoff file: {path}"
  unless metadata.type == .file do
    throw <| IO.userError s!"refusing to read non-regular route handoff file: {path}"
  let handoff : Handoff ← match Json.parse (← IO.FS.readFile path) >>= fromJson? with
    | .ok h => pure h
    | .error err => throw <| IO.userError s!"cannot read route handoff from {path}: {err}"
  unless handoff.stagingDirectory == stage.toString do
    throw <| IO.userError s!"{handoffEnvVar} locks '{handoff.lockedDestination}' and expects staging at '{handoff.stagingDirectory}', got '{stage}'"
  return some handoff

def generatorHandoff? (stage : FilePath) : IO (Option Handoff) := do
  readHandoff? stage (← advertisedHandoff?)

end VersoBlueprint.OutputTransaction
