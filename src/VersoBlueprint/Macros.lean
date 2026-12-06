/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean

namespace Informal.Macros

open Lean Elab Command

private def normalizeChunk (chunk : String) : String :=
  chunk.trimAscii.toString

def joinChunks (chunks : Array String) : String :=
  chunks.foldl (init := "") fun acc chunk =>
    if acc.isEmpty then
      chunk
    else
      acc ++ "\n" ++ chunk

structure State where
  chunks : Array String := #[]
  localChunks : Array String := #[]
deriving Inhabited, Repr

private def State.insert (state : State) (chunk : String) (exportLocal : Bool) : State :=
  if state.chunks.contains chunk then
    state
  else
    {
      chunks := state.chunks.push chunk
      localChunks := if exportLocal then state.localChunks.push chunk else state.localChunks
    }

initialize texPreludeExt : PersistentEnvExtension String String State ←
  registerPersistentEnvExtension {
    mkInitial := pure {}
    addImportedFn := fun imported => do
      pure <| imported.foldl (init := ({} : State)) fun state chunks =>
        chunks.foldl (init := state) fun state chunk =>
          state.insert chunk false
    addEntryFn := fun state chunk =>
      state.insert chunk true
    exportEntriesFn := fun state =>
      state.localChunks
  }

def texPreludeChunksOfEnv (env : Environment) : Array String :=
  (texPreludeExt.getState env).chunks

def getTexPreludeChunks [Monad m] [MonadEnv m] : m (Array String) := do
  pure <| texPreludeChunksOfEnv (← getEnv)

def texPreludeOfEnv (env : Environment) : String :=
  joinChunks (texPreludeChunksOfEnv env)

def getTexPrelude [Monad m] [MonadEnv m] : m String := do
  pure <| texPreludeOfEnv (← getEnv)

private def skipWhitespace (input : List Char) : List Char :=
  input.dropWhile Char.isWhitespace

private partial def withoutComments : List Char → List Char
  | '\\' :: c :: rest => '\\' :: c :: withoutComments rest
  | '%' :: rest => withoutComments (rest.dropWhile (· != '\n'))
  | c :: rest => c :: withoutComments rest
  | [] => []

private def controlSequence? : List Char → Option (String × List Char)
  | '\\' :: c :: rest =>
    let isLetter := fun c : Char => c.isAlpha || c == '@'
    if isLetter c then
      some (String.ofList (c :: rest.takeWhile isLetter), rest.dropWhile isLetter)
    else some (String.singleton c, rest)
  | _ => none

private def groupContents (input : List Char) (closing : Char) : Option (List Char × List Char) :=
  go input [closing] []
where
  go : List Char → List Char → List Char → Option (List Char × List Char)
  | '\\' :: c :: rest, closings, reversed => go rest closings (c :: '\\' :: reversed)
  | c :: rest, expected :: parents, reversed =>
    if c == expected then
      if parents.isEmpty then some (reversed.reverse, rest)
      else go rest parents (c :: reversed)
    else if c == '{' then go rest ('}' :: expected :: parents) (c :: reversed)
    else go rest (expected :: parents) (c :: reversed)
  | _, _, _ => none

private def macroName? (input : List Char) : Option (String × List Char) :=
  match skipWhitespace input with
  | '{' :: rest => do
    let (name, remaining) ← groupContents rest '}'
    let (name, extra) ← controlSequence? (skipWhitespace name)
    guard ((skipWhitespace extra).isEmpty)
    return (name, remaining)
  | input => controlSequence? input

private partial def commandOptions (input : List Char) : Option (List String × List Char) := do
  match skipWhitespace input with
  | '[' :: rest =>
    let (value, rest) ← groupContents rest ']'
    let (options, rest) ← commandOptions rest
    return (String.ofList value :: options, rest)
  | rest => return ([], rest)

private def defParameters : List Char → List Char × List Char
  | '\\' :: c :: rest =>
    let (parameters, body) := defParameters rest
    ('\\' :: c :: parameters, body)
  | '{' :: rest => ([], '{' :: rest)
  | c :: rest =>
    let (parameters, body) := defParameters rest
    (c :: parameters, body)
  | [] => ([], [])

private structure MacroDefinition where
  name : String
  command : String
  signature : List String
  deriving BEq

private def macroDefinition? (command : String) (input : List Char) :
    Option (MacroDefinition × List Char) := do
  guard (["newcommand", "renewcommand", "providecommand", "def", "DeclareMathOperator"].contains command)
  let (star, input) := match skipWhitespace input with
    | '*' :: rest => ("*", rest)
    | rest => ("", rest)
  let (name, input) ← macroName? input
  let (parameters, input) ← if command == "def" then
    let (parameters, input) := defParameters (skipWhitespace input)
    some ([String.ofList parameters], input)
  else commandOptions input
  let '{' :: rest := skipWhitespace input | none
  let (replacement, rest) ← groupContents rest '}'
  return ({ name := "\\" ++ name, command, signature := [star, String.ofList replacement] ++ parameters }, rest)

private partial def macroDefinitions (input : List Char) : List MacroDefinition :=
  match input with
  | [] => []
  | _ :: tail =>
    match controlSequence? input with
    | none => macroDefinitions tail
    | some (command, rest) =>
      match macroDefinition? command rest with
      | none => macroDefinitions rest
      | some (definition, rest) => definition :: macroDefinitions rest

/-- Find conflicting definitions of the same control sequence in different prelude chunks. -/
def duplicateMacroDefinitions (chunks : Array String) : Array String := Id.run do
  let mut seen : Std.HashMap String (Array (Nat × MacroDefinition)) := {}
  let mut duplicates := #[]
  for (chunk, index) in chunks.zipIdx do
    for definition in macroDefinitions (withoutComments chunk.toList) do
      let name := definition.name
      let previous := seen[name]?.getD #[]
      let requiresFreshName := definition.command == "newcommand" || definition.command == "DeclareMathOperator"
      if previous.any (fun (i, other) => i != index && (requiresFreshName || other != definition)) &&
          !duplicates.contains name then
        duplicates := duplicates.push name
      seen := seen.insert name (previous.push (index, definition))
  return duplicates

def texPreludeTableJs (prelude : String) : String :=
  let payload : Json := Json.mkObj [("default", Json.str prelude)]
  "window.bpTexPreludeTable = Object.assign({}, window.bpTexPreludeTable || {}, " ++
    Json.compress payload ++
    ");"

def blueprintMathJs : String := include_str "../../static-web/math.js"

syntax (name := texPreludeCmd) "tex_prelude" str : command

@[command_elab texPreludeCmd]
def elabTexPrelude : CommandElab
  | `(tex_prelude $chunk:str) => do
    let chunk := normalizeChunk chunk.getString
    if !chunk.isEmpty then
      modifyEnv fun env =>
        texPreludeExt.addEntry env chunk
  | _ => throwUnsupportedSyntax

end Informal.Macros
