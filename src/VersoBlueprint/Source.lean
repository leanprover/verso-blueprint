/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoManual
import VersoBlueprint.Git
import VersoBlueprint.Lib.ExtensionDecode
import VersoBlueprint.Profiling
import VersoBlueprint.RuntimeCache
import VersoBlueprint.Source.Metadata
import VersoBlueprint.TraversalIndex

open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse
open Lean Elab

namespace Informal.Source

structure DocumentConfig where
  id : String
  idSyntax : Syntax := Syntax.missing
deriving Inhabited

section
variable [Monad m] [MonadError m]

def DocumentConfig.parse : ArgParse m DocumentConfig :=
  (fun (idArg : Verso.ArgParse.WithSyntax String) =>
    {
      id := idArg.val
      idSyntax := idArg.syntax
    }) <$> .positional `id (.withSyntax .string)

instance : FromArgs DocumentConfig m where
  fromArgs := DocumentConfig.parse

end

block_extension Block.sourceDocument (document : Document) where
  data := toJson document
  traverse _id data _contents := do
    let some document ← Informal.ExtensionDecode.decode? (α := Document) data
        (fun err => s!"Malformed source document data ({err}): {data}")
      | return none
    match Informal.TraversalIndex.SourceDocuments.data? (← get) document.id with
    | some existing =>
        unless existing == document do
          Verso.reportError s!"Source document '{document.id}' was declared more than once with conflicting metadata"
    | none =>
        modify fun st => Informal.TraversalIndex.SourceDocuments.saveData st document.id document
    return none
  toTeX := some <| fun _ _ _ _ _ => pure .empty
  toHtml :=
    open Verso.Doc.Html in
    some <| fun _ _ _ _ _ => pure .empty

private def reportUnexpectedSourceDocumentBlock
    (cfg : DocumentConfig) (block : Lean.Doc.VersoBlock) : DocElabM Unit := do
  if ← Metadata.isMetadataBlock block then
    logErrorAt block m!"Source document '{cfg.id}' has an extra metadata block; source_document directives accept exactly one leading metadata block"
  else
    logErrorAt block m!"Source document '{cfg.id}' has unexpected body content; source_document directives accept exactly one metadata block and no visible body"

private def sourceDocumentMetadataTerm
    (cfg : DocumentConfig) (contents : Array (Lean.Doc.VersoBlock)) :
    DocElabM (Option (TSyntax `term)) := do
  let leading ← Metadata.splitLeadingMetadata contents
  match leading.term? with
  | none =>
      logErrorAt cfg.idSyntax m!"Source document '{cfg.id}' requires one leading metadata block"
      pure none
  | some term =>
      for block in leading.body do
        reportUnexpectedSourceDocumentBlock cfg block
      pure (some term)

/-- The pinned GitHub URL of `dir`, ending in `/`, or `none` when `dir` is not inside a
GitHub checkout. -/
def pinnedDirectoryUrl? (dir : System.FilePath) : IO (Option String) := do
  let dir ← IO.FS.realPath dir
  let some gitRoot ← RuntimeCache.cachedGitRoot? dir (Git.toplevelAt? dir) | return none
  let some repo ← RuntimeCache.cachedGitRepoInfo? gitRoot (Git.repositoryInfoAtRoot? gitRoot)
    | return none
  let gitRoot := (← IO.FS.realPath gitRoot).toString
  let dirText := dir.toString
  let relative ←
    if dirText == gitRoot then pure ""
    else if dirText.startsWith (gitRoot ++ "/") then pure ((dirText.drop (gitRoot.length + 1)).toString ++ "/")
    else return none
  return some s!"{repo.githubUrl}/blob/{repo.commit}/{relative}"

private def sourceDocumentExpanderImpl : DirectiveExpanderOf DocumentConfig
  | cfg, contents => do
    let some metadataTerm ← sourceDocumentMetadataTerm cfg contents
      | ``(Block.concat #[])
    let metadata ← Metadata.evalDocumentMetadata metadataTerm
    let mut document := metadata.toDocument cfg.id
    let validationErrors := Document.validationErrors document
    for error in validationErrors do
      logErrorAt cfg.idSyntax m!"Source document '{cfg.id}' is invalid: {toString error}"
    if let some root := document.textRoot then
      if validationErrors.isEmpty then
        let dir := (← IO.currentDir) / root
        if ← dir.isDir then
          document := { document with textUrl := ← pinnedDirectoryUrl? dir }
        else
          logErrorAt cfg.idSyntax
            m!"Source document '{cfg.id}' textRoot '{root}' is not a directory under the project root"
    ``(Block.other (Block.sourceDocument $(quote document)) #[])

def sourceDocumentDirective : DirectiveExpanderOf DocumentConfig
  | cfg, contents => do
    Profile.withDocElab "directive" "source_document" <|
      sourceDocumentExpanderImpl cfg contents

end Informal.Source

namespace Informal

@[directive]
def source_document : DirectiveExpanderOf Source.DocumentConfig :=
  Source.sourceDocumentDirective

end Informal
