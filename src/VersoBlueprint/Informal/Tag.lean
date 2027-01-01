/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public meta import VersoManual

public meta import VersoBlueprint.Data
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.Informal.DirectiveText
public meta import VersoBlueprint.Profiling

public meta section

open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse
open Lean Elab

namespace Informal

structure TagConfig where
  rawId : String
  idSyntax : Syntax := Syntax.missing

section
variable [Monad m] [MonadError m]

def TagConfig.parse : ArgParse m TagConfig :=
  (fun (idArg : Verso.ArgParse.WithSyntax String) =>
    {
      rawId := idArg.val
      idSyntax := idArg.syntax
    }) <$> .positional `id (.withSyntax .string)

instance : FromArgs TagConfig m where
  fromArgs := TagConfig.parse

end

private def tagExpanderImpl : DirectiveExpanderOf TagConfig
  | cfg, contents => do
    let rawDescription := (← blocksPlainText contents).trimAscii.toString
    let description := if rawDescription.isEmpty then none else some rawDescription
    Environment.registerTag cfg.rawId { description } cfg.idSyntax
    ``(Block.concat #[])

@[directive] def «tag» : DirectiveExpanderOf TagConfig
  | cfg, contents => do
    Profile.withDocElab "directive" "tag" <|
      tagExpanderImpl cfg contents

end Informal
