/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean

public section

namespace Informal.Process

/- On Unix, libuv can start a child for every missing PATH entry. Lake's
   package bin directories make that costly for repeated metadata probes.
   See https://github.com/libuv/libuv/pull/5390. Only skip definite misses.
   Let the normal launcher handle uncertain lookups and unusable files. -/
private def metadataOutput? (cmd : String) (args : Array String) :
    IO (Option IO.Process.Output) := do
  let run := fun name => IO.Process.output { cmd := name, args }
  if System.Platform.isWindows || cmd.contains '/' then
    return some (← run cmd)
  let some path ← IO.getEnv "PATH" | return some (← run cmd)
  for dir in System.SearchPath.parse path do
    let dir := if dir.toString.isEmpty then System.FilePath.mk "." else dir
    let candidate := dir / cmd
    match ← candidate.metadata.toBaseIO with
    | .error (.noFileOrDirectory ..) | .error (.inappropriateType ..) => continue
    | .error _ => return some (← run cmd)
    | .ok _ =>
      try
        return some (← run candidate.toString)
      catch
        | .noFileOrDirectory .. | .permissionDenied .. | .inappropriateType .. =>
          return some (← run cmd)
        | err => throw err
  return none

/--
Run a command and return trimmed stdout when the command succeeds and produces
non-empty output.

Callers use this for best-effort metadata probes, so failures and missing
commands are represented as `none`.
-/
def runTrimmedCommand? (cmd : String) (args : Array String) : IO (Option String) := do
  try
    let some out ← metadataOutput? cmd args | return none
    if out.exitCode == 0 then
      let text := out.stdout.trimAscii.toString
      if text.isEmpty then
        pure none
      else
        pure (some text)
    else
      pure none
  catch _ =>
    pure none

end Informal.Process
