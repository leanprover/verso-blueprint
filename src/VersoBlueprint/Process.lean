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
    IO (Option IO.Process.BinOutput) := do
  let run := fun name => IO.Process.binOutput { cmd := name, args }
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

/-- Best-effort stdout, preserving whitespace and empty output. A missing command
or a nonzero exit status yields `none`. -/
def runBytes? (cmd : String) (args : Array String) : IO (Option ByteArray) := do
  try
    let some out ← metadataOutput? cmd args | return none
    return if out.exitCode == 0 then some out.stdout else none
  catch _ =>
    return none

/-- Best-effort metadata probes require nonempty, trimmed stdout. -/
def runTrimmedCommand? (cmd : String) (args : Array String) : IO (Option String) := do
  let some bytes ← runBytes? cmd args | return none
  let some out := String.fromUTF8? bytes | return none
  let text := out.trimAscii.toString
  return if text.isEmpty then none else some text

end Informal.Process
