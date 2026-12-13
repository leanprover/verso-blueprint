/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import VersoBlueprint.Data
import VersoBlueprint.ProvedStatus
import VersoBlueprint.ExternalDeclRender
import VersoBlueprint.DeclSnippet
import VersoBlueprint.ExternalModuleSource
import VersoBlueprint.Git
import VersoBlueprint.RuntimeCache

namespace Informal

open Lean

/--
Template used to build source links for external declarations.
Supported placeholders are: path, relpath, repoRelpath, module, line, column, endLine, endColumn.

Empty template uses automatic GitHub source link generation when the source file
belongs to a Git checkout with a GitHub `origin` remote.
-/
register_option verso.blueprint.externalCode.sourceLinkTemplate : String := {
  defValue := ""
  descr := "Template for external declaration source links ({path},{relpath},{repoRelpath},{module},{line},{column},{endLine},{endColumn}); empty uses automatic GitHub links when available"
}

private def externalSourceLinkTemplate (opts : Lean.Options) : String :=
  opts.get
    verso.blueprint.externalCode.sourceLinkTemplate.name
    verso.blueprint.externalCode.sourceLinkTemplate.defValue

private def workspaceRelativeSourcePath? (workspaceRoot sourcePath : System.FilePath) : Option String :=
  let root := workspaceRoot.toString
  let sep := System.FilePath.pathSeparator.toString
  let rootPrefix := if root.endsWith sep then root else root ++ sep
  let sourcePathText := sourcePath.toString
  if sourcePathText.startsWith rootPrefix then
    some (sourcePathText.drop rootPrefix.length).toString
  else
    none

private def instantiateSourceLinkTemplate (template : String) (vars : Array (String × String)) : String :=
  vars.foldl (init := template) fun acc kv =>
    acc.replace ("{" ++ kv.1 ++ "}") kv.2

private def sourceLineFragment? (range? : Option Lean.DeclarationRange) : Option String := do
  let range ← range?
  let startLine := range.pos.line
  let endLine := range.endPos.line
  if startLine == 0 then
    none
  else if endLine > startLine then
    some s!"#L{startLine}-L{endLine}"
  else
    some s!"#L{startLine}"

private def absoluteSourcePath (workspaceRoot sourcePath : System.FilePath) : System.FilePath :=
  if sourcePath.isAbsolute then
    sourcePath
  else
    workspaceRoot / sourcePath.toString

private def normalizeSourcePath? (workspaceRoot sourcePath : System.FilePath) :
    IO (Option System.FilePath) := do
  let sourcePath := absoluteSourcePath workspaceRoot sourcePath
  try
    some <$> IO.FS.realPath sourcePath
  catch _ =>
    pure (some sourcePath)

private def gitRootForSource? (sourcePath : System.FilePath) : IO (Option System.FilePath) := do
  let sourceDir := sourcePath.parent.getD sourcePath
  RuntimeCache.cachedGitRoot? sourceDir (Git.toplevelAt? sourceDir)

private def gitHubSourceHref? (workspaceRoot sourcePath : System.FilePath)
    (range? : Option Lean.DeclarationRange) : IO (Option String) := do
  let fragment := sourceLineFragment? range? |>.getD ""
  return (← RuntimeCache.pinnedUrl? (absoluteSourcePath workspaceRoot sourcePath)).map (· ++ fragment)

private def sourceLinkHref? (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (moduleName? : Option Lean.Name) (sourcePath? : Option System.FilePath)
    (range? : Option Lean.DeclarationRange) : IO (Option String) := do
  let some sourcePath := sourcePath? | return none
  let template := (externalSourceLinkTemplate opts).trimAscii.toString
  if template.isEmpty then
    gitHubSourceHref? workspaceRoot sourcePath range?
  else
    let needsRelPath := template.contains "{path}" || template.contains "{relpath}"
    let needsRepoRelPath := template.contains "{repoRelpath}"
    let needsModule := template.contains "{module}"
    if needsModule && moduleName?.isNone then
      return none
    let resolved? ← normalizeSourcePath? workspaceRoot sourcePath
    let wsCanon ← try IO.FS.realPath workspaceRoot catch _ => pure workspaceRoot
    let relPath? ← match resolved? with
      | some absPath => RuntimeCache.relativizeWorkspacePath? wsCanon absPath
      | none => pure none
    if needsRelPath && relPath?.isNone then
      return none
    let repoRelPath? ← if needsRepoRelPath then
      match resolved? with
      | some absPath => do
          let gitRoot? ← gitRootForSource? absPath
          let gitRootCanon? ← match gitRoot? with
            | some r => some <$> (try IO.FS.realPath r catch _ => pure r)
            | none => pure none
          pure <| (gitRootCanon?.bind (workspaceRelativeSourcePath? · absPath)) <|> relPath?
      | none => pure none
    else pure relPath?
    if needsRepoRelPath && repoRelPath?.isNone then
      return none
    let relPath := relPath?.getD ""
    let repoRelPath := repoRelPath?.getD ""
    let line := (range?.map (fun r => toString r.pos.line)).getD ""
    let column := (range?.map (fun r => toString r.pos.column)).getD ""
    let endLine := (range?.map (fun r => toString r.endPos.line)).getD ""
    let endColumn := (range?.map (fun r => toString r.endPos.column)).getD ""
    let href :=
      instantiateSourceLinkTemplate template #[
        ("path", relPath),
        ("relpath", relPath),
        ("repoRelpath", repoRelPath),
        ("module", (moduleName?.map toString).getD ""),
        ("line", line),
        ("column", column),
        ("endLine", endLine),
        ("endColumn", endColumn)
      ]
    let href := href.trimAscii.toString
    if href.isEmpty then pure none else pure (some href)

private def moduleSourcePathText (moduleName : Lean.Name) : String :=
  (toString moduleName).replace "." "/" ++ ".lean"

private def dropFirstPathComponent? (pathText : String) : Option String :=
  match pathText.splitOn "/" with
  | _pkg :: next :: rest => some (String.intercalate "/" (next :: rest))
  | _ => none

private def dropLakePackagesPrefix? (pathText : String) : Option String :=
  match pathText.splitOn ".lake/packages/" with
  | _ :: rest :: _ => dropFirstPathComponent? rest
  | _ => none

private def currentSourcePath? (workspaceRoot : System.FilePath) : Lean.CoreM (Option System.FilePath) := do
  let fileName ← Lean.getFileName
  if fileName.isEmpty || fileName.startsWith "<" then
    pure none
  else
    liftM <| normalizeSourcePath? workspaceRoot (System.FilePath.mk fileName)

private def existingSourcePath? (workspaceRoot path : System.FilePath) :
    IO (Option System.FilePath) := do
  let path := absoluteSourcePath workspaceRoot path
  if (← path.pathExists) && !(← path.isDir) then
    normalizeSourcePath? workspaceRoot path
  else
    pure none

private def isDirectPackageSource (pkgRoot candidate : System.FilePath) : Bool :=
  let rootComps := pkgRoot.components.filter (!·.isEmpty)
  let candComps := candidate.components.filter (!·.isEmpty)
  if candComps.length < rootComps.length || candComps.take rootComps.length != rootComps then
    false
  else
    let relComps := candComps.drop rootComps.length
    !relComps.any (fun c => c == ".lake" || c == ".git")

private def stripTrailingComponents (path : System.FilePath) (suffix : List String) :
    Option System.FilePath :=
  let comps := path.components
  if comps.length < suffix.length then
    none
  else
    let prefixLen := comps.length - suffix.length
    if comps.drop prefixLen == suffix then
      let kept := comps.take prefixLen
      if kept.isEmpty then none else some (System.mkFilePath kept)
    else
      none

/-- Derive the owning package or toolchain root from a materialized `.olean`
path (`<pkgRoot>/.lake/build/lib/lean/<mod>.olean` or `<toolchain>/lib/lean/<mod>.olean`).
Content-addressed cache paths return `none`. -/
def packageRootFromOLean? (oleanPath : System.FilePath) (moduleName : Lean.Name) :
    Option System.FilePath := do
  let oleanSuffix :=
    (Lean.modToFilePath (System.FilePath.mk "") moduleName "olean").components.filter (!·.isEmpty)
  if oleanSuffix.isEmpty then
    none
  else
    let libDir ← stripTrailingComponents oleanPath oleanSuffix
    stripTrailingComponents libDir [".lake", "build", "lib", "lean"] <|>
      stripTrailingComponents libDir ["lib", "lean"]

private inductive SelectionRangeMatch where
  | exactName
  | ownerName
  | syntaxKeyword
  | mismatch
deriving DecidableEq

private def selectionRangeBounds? (contents : String) (selectionRange : Lean.DeclarationRange) :
    Option (String.Pos.Raw × String.Pos.Raw) :=
  if selectionRange.pos.line == 0 || selectionRange.endPos.line == 0 then
    none
  else
    let fileMap := Lean.FileMap.ofString contents
    if selectionRange.pos.line >= fileMap.positions.size ||
        selectionRange.endPos.line >= fileMap.positions.size then
      none
    else
      let startPos := fileMap.ofPosition selectionRange.pos
      let endPos := fileMap.ofPosition selectionRange.endPos
      if startPos.byteIdx >= endPos.byteIdx || endPos.byteIdx > contents.utf8ByteSize then
        none
      else if fileMap.toPosition startPos != selectionRange.pos ||
          fileMap.toPosition endPos != selectionRange.endPos then
        none
      else
        some (startPos, endPos)

private def isCompleteTokenSpan (contents : String) (startPos endPos : String.Pos.Raw) : Bool :=
  let prevOk :=
    if startPos.byteIdx == 0 then
      true
    else
      let prevPos := String.Pos.Raw.prev contents startPos
      let prevChar := String.Pos.Raw.get contents prevPos
      if Lean.isIdRest prevChar || prevChar == '«' then
        false
      else if prevChar == '.' && prevPos.byteIdx > 0 then
        let beforeDot := String.Pos.Raw.get contents (String.Pos.Raw.prev contents prevPos)
        !(Lean.isIdRest beforeDot || beforeDot == '»')
      else
        true
  let nextOk :=
    if endPos.byteIdx >= contents.utf8ByteSize then
      true
    else
      let nextChar := String.Pos.Raw.get contents endPos
      if Lean.isIdRest nextChar || nextChar == '»' then
        false
      else if nextChar == '.' then
        let afterDotPos := String.Pos.Raw.next contents endPos
        if afterDotPos.byteIdx < contents.utf8ByteSize then
          let afterDot := String.Pos.Raw.get contents afterDotPos
          !(Lean.isIdFirst afterDot || afterDot == '«')
        else
          true
      else
        true
  prevOk && nextOk

/-- Split a written Lean dotted identifier (preserving guillemet-quoted segments
such as `N.«dotted.name»`) into `(isRootQualified, components)`.
An unquoted leading `_root_.` marks an absolute root-qualified identifier,
whereas a quoted `«_root_»` segment is treated as an ordinary name component.
Returns `none` on empty segments or unbalanced guillemets. -/
private def splitWrittenNameComponents? (slice : String) : Option (Bool × List String) := Id.run do
  if slice.isEmpty then
    return none
  let mut parts : Array (String × Bool) := #[]
  let mut cur : Array Char := #[]
  let mut inGuillemet := false
  let mut segmentHadGuillemet := false
  let mut afterCloseGuillemet := false
  for c in slice.toList do
    if inGuillemet then
      if c == '»' then
        inGuillemet := false
        afterCloseGuillemet := true
      else
        cur := cur.push c
    else if c == '.' then
      if cur.isEmpty && !segmentHadGuillemet then
        return none
      parts := parts.push (String.ofList cur.toList, segmentHadGuillemet)
      cur := #[]
      segmentHadGuillemet := false
      afterCloseGuillemet := false
    else if c == '«' then
      if !cur.isEmpty || segmentHadGuillemet then
        return none
      inGuillemet := true
      segmentHadGuillemet := true
    else if c == '»' || afterCloseGuillemet then
      return none
    else
      cur := cur.push c
  if inGuillemet || (cur.isEmpty && !segmentHadGuillemet) then
    return none
  parts := parts.push (String.ofList cur.toList, segmentHadGuillemet)
  match parts.toList with
  | ("_root_", false) :: rest@(_ :: _) =>
      return some (true, rest.map Prod.fst)
  | all =>
      return some (false, all.map Prod.fst)

private def canonicalNameComponents : Lean.Name → List String
  | .anonymous => []
  | .str parent s => canonicalNameComponents parent ++ [s]
  | .num parent n => canonicalNameComponents parent ++ [toString n]

private def isNonEmptyListSuffix [BEq α] (suffix full : List α) : Bool :=
  !suffix.isEmpty && suffix.length ≤ full.length &&
    full.drop (full.length - suffix.length) == suffix

private def selectionMatchesName (slice : String) (name : Lean.Name) : Bool :=
  match splitWrittenNameComponents? slice with
  | none => false
  | some (true, written) => written == canonicalNameComponents name
  | some (false, written) => isNonEmptyListSuffix written (canonicalNameComponents name)

private def selectionMatchesOwnerPrefix (slice : String) : Lean.Name → Bool
  | .anonymous => false
  | .str parent _ =>
      if parent.isAnonymous then
        false
      else
        selectionMatchesName slice parent || selectionMatchesOwnerPrefix slice parent
  | .num parent _ =>
      if parent.isAnonymous then
        false
      else
        selectionMatchesName slice parent || selectionMatchesOwnerPrefix slice parent

private def declarationSyntaxKeywords : Array String := #[
  "instance", "example", "inductive", "structure", "class", "theorem", "lemma",
  "def", "abbrev", "opaque", "axiom", "noncomputable", "deriving", "macro",
  "syntax", "elab"
]

private def classifySelectionRange (contents : String) (canonical : Lean.Name)
    (selectionRange : Lean.DeclarationRange) : SelectionRangeMatch :=
  match selectionRangeBounds? contents selectionRange with
  | none => .mismatch
  | some (startPos, endPos) =>
      if !isCompleteTokenSpan contents startPos endPos then
        .mismatch
      else
        let slice := (String.Pos.Raw.extract contents startPos endPos).trimAscii.toString
        if selectionMatchesName slice canonical then
          .exactName
        else if selectionMatchesOwnerPrefix slice canonical then
          .ownerName
        else if declarationSyntaxKeywords.contains slice then
          .syntaxKeyword
        else
          .mismatch

private structure CandidateEvidenceScore where
  primary : SelectionRangeMatch
  exactCount : Nat := 0
  extraMismatches : Nat := 0

private def readCandidateMatch (path : System.FilePath) (canonical : Lean.Name)
    (selectionRange : Lean.DeclarationRange)
    (extraEvidence : Array (Lean.Name × Lean.DeclarationRange) := #[]) :
    IO CandidateEvidenceScore := do
  try
    let contents ← IO.FS.readFile path
    let primary := classifySelectionRange contents canonical selectionRange
    if primary == .mismatch then
      return { primary := .mismatch }
    let mut exactCount : Nat := if primary == .exactName then 1 else 0
    let mut extraMismatches : Nat := 0
    for (extraName, extraRange) in extraEvidence do
      match classifySelectionRange contents extraName extraRange with
      | .exactName => exactCount := exactCount + 1
      | .mismatch => extraMismatches := extraMismatches + 1
      | .ownerName | .syntaxKeyword => pure ()
    return { primary, exactCount, extraMismatches }
  catch _ =>
    return { primary := .mismatch }

private def appendUniquePath (candidates : Array System.FilePath) (seen : Std.HashSet String)
    (path : System.FilePath) : Array System.FilePath × Std.HashSet String :=
  let key := path.toString
  if seen.contains key then
    (candidates, seen)
  else
    (candidates.push path, seen.insert key)

private def workspaceModuleSourceCandidates (workspaceRoot : System.FilePath)
    (moduleName : Lean.Name) : IO (Array System.FilePath) := do
  let mut candidates : Array System.FilePath := #[]
  let mut seen : Std.HashSet String := {}
  let rootCandidate := Lean.modToFilePath workspaceRoot moduleName "lean"
  if let some path ← existingSourcePath? workspaceRoot rootCandidate then
    (candidates, seen) := appendUniquePath candidates seen path
  try
    for entry in ← workspaceRoot.readDir do
      let name := entry.fileName
      if name == ".lake" || name == ".git" then
        continue
      if ← entry.path.isDir then
        let subCandidate := Lean.modToFilePath entry.path moduleName "lean"
        if let some path ← existingSourcePath? workspaceRoot subCandidate then
          (candidates, seen) := appendUniquePath candidates seen path
  catch _ =>
    pure ()
  return candidates

private def moduleSourceCandidates (workspaceRoot : System.FilePath)
    (srcSearchPath : Lean.SearchPath) (moduleName : Lean.Name) : IO (Array System.FilePath) := do
  let mut candidates : Array System.FilePath := #[]
  let mut seen : Std.HashSet String := {}
  for dir in srcSearchPath do
    let candidate := Lean.modToFilePath dir moduleName "lean"
    if let some normalized ← existingSourcePath? workspaceRoot candidate then
      (candidates, seen) := appendUniquePath candidates seen normalized
  return candidates

/-- With cache-in-place imports there may be no package-local `.olean`.
Use the recorded package name as an owner hint in the consumer, never the
producer's filename as a resolved path. -/
private def capturedPackageRoot? (workspaceRoot : System.FilePath)
    (prior : Data.ExternalDeclProvenance) : IO (Option System.FilePath) := do
  let .outWorkspace _ (some path) := prior | return none
  let ".lake" :: "packages" :: pkg :: _ := path.splitOn "/" | return none
  if pkg.isEmpty || pkg == "." || pkg == ".." || pkg.contains '\\' then return none
  normalizeSourcePath? workspaceRoot (".lake" / "packages" / pkg : System.FilePath)

/-- Collect the same admissible files for cached and uncached lookups. A stale
artifact can be contradicted by declaration evidence in its owning source.
If the owner source is missing, a matching name in another package alone
cannot establish that the artifact is stale. -/
private def moduleSourceSearch? (workspaceRoot : System.FilePath)
    (srcSearchPath : Lean.SearchPath) (oleanPath? : Option System.FilePath)
    (moduleName : Lean.Name) (prior : Data.ExternalDeclProvenance := .unknown) :
    IO (Option (Option System.FilePath × Array System.FilePath)) := do
  let owner ← match oleanPath? with
    | some oleanPath =>
        RuntimeCache.resolveOwnerFromOLean? srcSearchPath oleanPath moduleName
          (includeRawDir := false)
    | none => pure none
  let pkgRoot? ← match owner with
    | some none => return none
    | some (some root) => normalizeSourcePath? workspaceRoot root
    | none => capturedPackageRoot? workspaceRoot prior
  let mut candidates ← moduleSourceCandidates workspaceRoot srcSearchPath moduleName
  if let some pkgRoot := pkgRoot? then
    unless candidates.any (isDirectPackageSource pkgRoot) do
      let owned := (← workspaceModuleSourceCandidates pkgRoot moduleName).filter
        (isDirectPackageSource pkgRoot)
      if owned.isEmpty then return none
      candidates := candidates ++ owned
  else
    if candidates.isEmpty then
      candidates ← workspaceModuleSourceCandidates workspaceRoot moduleName
    -- A second refresh of an unresolved dependency must not promote a local shadow.
    if let .outWorkspace .. := prior then
      candidates := candidates.filter (!isDirectPackageSource workspaceRoot ·)
  return some (pkgRoot?, candidates)

private def resolveModuleSourcePathWithCandidates? (candidates : Array System.FilePath)
    (pkgRoot? : Option System.FilePath) (canonical? : Option Lean.Name := none)
    (selectionRange? : Option Lean.DeclarationRange := none)
    (extraEvidence : Array (Lean.Name × Lean.DeclarationRange) := #[]) :
    IO (Option System.FilePath × Bool) := do
  let anchored : Array System.FilePath := match pkgRoot? with
    | some pkgRoot => candidates.filter (isDirectPackageSource pkgRoot)
    | none => #[]
  if let (some canonical, some selRange) := (canonical?, selectionRange?) then
    let mut strong : Array (System.FilePath × CandidateEvidenceScore) := #[]
    let mut weakOwner : Array System.FilePath := #[]
    let mut weakSyntax : Array System.FilePath := #[]
    for path in candidates do
      let score ← readCandidateMatch path canonical selRange extraEvidence
      if score.primary != .mismatch then
        if score.exactCount > 0 then
          strong := strong.push (path, score)
        else if score.extraMismatches == 0 then
          match score.primary with
          | .ownerName => weakOwner := weakOwner.push path
          | .syntaxKeyword => weakSyntax := weakSyntax.push path
          | _ => pure ()
    let selectUnique (pool : Array System.FilePath) (requireAnchor : Bool)
        (requireAnchorIfPresent : Bool) : Option System.FilePath × Bool :=
      if pool.size == 1 then
        match pkgRoot? with
        | some pkgRoot =>
            if (!requireAnchor && !requireAnchorIfPresent) ||
                isDirectPackageSource pkgRoot pool[0]! then
              (some pool[0]!, true)
            else
              (none, false)
        | none =>
            if requireAnchor then (none, false) else (some pool[0]!, true)
      else if pool.size > 1 then
        match pkgRoot? with
        | some pkgRoot =>
            let poolAnchored := pool.filter (isDirectPackageSource pkgRoot)
            if poolAnchored.size == 1 then
              -- A tie-break among multiple matching candidates is provisional:
              -- another declaration in the same module may distinguish them.
              (some poolAnchored[0]!, false)
            else
              (none, false)
        | none => (none, false)
      else
        (none, false)
    if let some first := strong[0]? then
      -- Prefer candidates with the fewest extra-evidence mismatches and, among
      -- those, the most exact declaration matches before any `.olean` tie-break.
      let minMismatches := strong.foldl (init := first.2.extraMismatches) fun acc (_, s) =>
        min acc s.extraMismatches
      let fewestMismatches := strong.filter fun (_, s) => s.extraMismatches == minMismatches
      let maxExact := fewestMismatches.foldl (init := 0) fun acc (_, s) =>
        max acc s.exactCount
      let bestStrong := fewestMismatches.filterMap fun (p, s) =>
        if s.exactCount == maxExact then some p else none
      return selectUnique bestStrong false false
    if !weakOwner.isEmpty then
      return selectUnique weakOwner false true
    if !weakSyntax.isEmpty then
      -- An introducing keyword alone (e.g. `instance`) does not identify a
      -- module without independent corroboration from `extraEvidence` or an
      -- `.olean` package anchor.
      return selectUnique weakSyntax true true
    return (none, false)
  if anchored.size == 1 then
    return (some anchored[0]!, candidates.size == 1)
  if pkgRoot?.isNone && candidates.size == 1 then
    return (some candidates[0]!, true)
  return (none, false)

/-- Resolve the `.lean` source file for an imported `moduleName`, preventing
shadowing when multiple packages on `LEAN_SRC_PATH` or workspace subdirectories
define a file with the same module name (such as `.lake/packages/MD4Lean/Main.lean`
shadowing a project's `src/Main.lean`).

Returns `(sourcePath?, cacheable)`. Whenever declaration range evidence
(`canonical?`, `selectionRange?`) is available, every candidate must span a
complete Lean token on the declared line(s) matching either the declaration
name (with every explicitly written qualifier matching the canonical suffix), an
owner prefix (e.g., `Nat` for `Nat.recOn`), or introducing syntax (e.g.,
`instance` for an anonymous instance). Syntax-keyword-only matches require
independent corroboration (either an exact-name match from `extraEvidence` or
an unconflicted `.olean` package anchor). -/
def resolveModuleSourcePath? (workspaceRoot : System.FilePath)
    (srcSearchPath : Lean.SearchPath) (oleanPath? : Option System.FilePath)
    (moduleName : Lean.Name) (canonical? : Option Lean.Name := none)
    (selectionRange? : Option Lean.DeclarationRange := none)
    (extraEvidence : Array (Lean.Name × Lean.DeclarationRange) := #[]) :
    IO (Option System.FilePath × Bool) := do
  let some (pkgRoot?, candidates) ← moduleSourceSearch? workspaceRoot srcSearchPath oleanPath? moduleName
    | return (none, false)
  resolveModuleSourcePathWithCandidates? candidates pkgRoot? canonical? selectionRange? extraEvidence

private def findOLeanOpt (moduleName : Lean.Name) : IO (Option System.FilePath) := do
  try
    some <$> Lean.findOLean moduleName
  catch _ =>
    pure none

private def moduleExtraEvidence (env : Environment) (moduleIdx? : Option Lean.ModuleIdx)
    (skip : Lean.Name) : Lean.CoreM (Array (Lean.Name × Lean.DeclarationRange)) := do
  let some idx := moduleIdx? | return #[]
  let some modData := env.header.moduleData[idx.toNat]? | return #[]
  let mut out : Array (Lean.Name × Lean.DeclarationRange) := #[]
  for name in modData.constNames do
    if out.size >= 4 then
      break
    if name == skip || name.isInternal then
      continue
    let some info := env.find? name | continue
    let eligible := match info with
      | .thmInfo _ | .defnInfo _ | .inductInfo _ | .axiomInfo _ | .opaqueInfo _ => true
      | _ => false
    if !eligible then
      continue
    if let some ranges ← findDeclarationRanges? name then
      out := out.push (name, ranges.selectionRange)
  return out

private def validatedCachedModuleSourcePath? (workspaceRoot : System.FilePath)
    (searchCandidates : Array System.FilePath) (pkgRoot? : Option System.FilePath)
    (moduleName : Lean.Name) (canonical : Lean.Name)
    (selectionRange? : Option Lean.DeclarationRange) :
    Lean.CoreM (Option (Option System.FilePath)) := do
  let some cached ← RuntimeCache.lookupModuleSourcePath? workspaceRoot moduleName
    | return none
  match cached with
  | some cachedPath =>
      -- Only fast-path when `cachedPath` is the sole candidate under the
      -- current search inputs; any multi-candidate case falls through to full
      -- cold ranking, anchor, and ambiguity rules.
      if searchCandidates == #[cachedPath] then
        match selectionRange? with
        | some selRange =>
            let score ← liftM <| readCandidateMatch cachedPath canonical selRange
            if score.primary == .exactName then
              return some (some cachedPath)
            else
              return none
        | none =>
            if pkgRoot?.all (isDirectPackageSource · cachedPath) then
              return some (some cachedPath)
            else
              return none
      else
        return none
  | none =>
      return none

private def resolveCachedModuleSourcePathWith? (workspaceRoot : System.FilePath)
    (srcSearchPath : Lean.SearchPath) (oleanPath? : Option System.FilePath)
    (moduleName canonical : Lean.Name) (selectionRange? : Option Lean.DeclarationRange)
    (extraEvidence : Lean.CoreM (Array (Lean.Name × Lean.DeclarationRange)))
    (prior : Data.ExternalDeclProvenance := .unknown) :
    Lean.CoreM (Option System.FilePath) := do
  let some (pkgRoot?, candidates) ← liftM <|
      moduleSourceSearch? workspaceRoot srcSearchPath oleanPath? moduleName prior
    | return none
  if let some cached ← validatedCachedModuleSourcePath? workspaceRoot candidates pkgRoot?
      moduleName canonical selectionRange? then
    return cached
  let (resolved, cacheable) ← liftM <|
    resolveModuleSourcePathWithCandidates? candidates pkgRoot? (some canonical) selectionRange?
      (← extraEvidence)
  if cacheable then
    RuntimeCache.storeModuleSourcePath workspaceRoot moduleName resolved
  return resolved

/-- Resolve and cache a module source path using explicit search-path inputs.
Cached paths are reused only when they remain the sole candidate under the
current search inputs and match the current declaration's selection range. -/
def resolveCachedModuleSourcePath? (workspaceRoot : System.FilePath)
    (srcSearchPath : Lean.SearchPath) (oleanPath? : Option System.FilePath)
    (moduleName : Lean.Name) (canonical : Lean.Name)
    (selectionRange? : Option Lean.DeclarationRange)
    (extraEvidence : Array (Lean.Name × Lean.DeclarationRange) := #[]) :
    Lean.CoreM (Option System.FilePath) := do
  resolveCachedModuleSourcePathWith? workspaceRoot srcSearchPath oleanPath? moduleName canonical
    selectionRange? (pure extraEvidence)

private def sourcePathForModule? (workspaceRoot : System.FilePath)
    (moduleName : Lean.Name) (moduleIdx? : Option Lean.ModuleIdx)
    (canonical : Lean.Name) (selectionRange? : Option Lean.DeclarationRange)
    (prior : Data.ExternalDeclProvenance := .unknown) :
    Lean.CoreM (Option System.FilePath) := do
  let env ← getEnv
  if moduleIdx?.isNone && moduleName == env.mainModule then
    return ← currentSourcePath? workspaceRoot
  let srcSearchPath ← Lean.getSrcSearchPath
  let oleanPath? ← liftM <| findOLeanOpt moduleName
  resolveCachedModuleSourcePathWith? workspaceRoot srcSearchPath oleanPath? moduleName canonical
    selectionRange? (moduleExtraEvidence env moduleIdx? canonical) prior

/-- The package a declaration comes from: its `.lake/packages` directory, "Lean core" for the
toolchain's own modules, and "source" for this project. -/
private def externalDeclOriginFromParts (inWorkspace : Bool) (moduleName? : Option Lean.Name)
    (sourcePath? : Option String) : String :=
  let package? := sourcePath?.bind fun path =>
    match path.splitOn ".lake/packages/" with
    | _ :: rest :: _ => (rest.splitOn "/").head?
    | _ => none
  match package? with
  | some package => package
  | none =>
    let root := (moduleName?.map (·.getRoot)).getD .anonymous
    if [`Init, `Std, `Lean, `Lake].contains root then "Lean core"
    else if inWorkspace then "source"
    else if root.isAnonymous then "source" else root.toString

/-- Derive header origin display metadata purely from an `ExternalRef`'s captured
provenance and project-resolved `sourceHref?`. -/
def externalDeclHeaderSourceOfRef? (ref : Data.ExternalRef) : Option ExternalDeclHeaderSource :=
  if !ref.present then
    none
  else
    match ref.provenance with
    | .unknown => none
    | .inWorkspace moduleName sourcePath =>
      let text :=
        match dropLakePackagesPrefix? sourcePath with
        | some path => path
        | none => moduleSourcePathText moduleName
      some {
        origin := externalDeclOriginFromParts true (some moduleName) (some sourcePath)
        text
        href? := ref.sourceHref?
      }
    | .outWorkspace moduleName sourcePath? =>
      let text :=
        match sourcePath?.bind dropLakePackagesPrefix? with
        | some path => path
        | none => moduleSourcePathText moduleName
      some {
        origin := externalDeclOriginFromParts false (some moduleName) sourcePath?
        text
        href? := ref.sourceHref?
      }

private def mkProvenance (workspaceRoot : System.FilePath)
    (moduleName? : Option Lean.Name) (sourcePath? : Option System.FilePath) :
    IO Data.ExternalDeclProvenance := do
  match moduleName? with
  | none => return .unknown
  | some moduleName =>
    let some sourcePath := sourcePath? | return .outWorkspace moduleName none
    let some relPath ← RuntimeCache.relativizeWorkspacePath? workspaceRoot sourcePath
      | return .outWorkspace moduleName (← RuntimeCache.toolchainSourcePath? moduleName sourcePath)
    if !relPath.startsWith "../" && relPath != ".." && !relPath.startsWith ".lake/packages/" then
      return .inWorkspace moduleName relPath
    else
      return .outWorkspace moduleName (some relPath)

/-- Recompute `sourceHref?` and consumer-relative `provenance` for an existing
`ExternalRef` using the given project-level options (`verso.blueprint.externalCode.sourceLinkTemplate`)
and workspace root, resolving the live source file from the owning module so imported
references never bind to a same-named file in the consuming workspace. -/
private def resolveExternalRefSource? (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (ref : Data.ExternalRef) : Lean.CoreM (Data.ExternalDeclProvenance × Option String) := do
  if !ref.present then
    return (ref.provenance, none)
  let env ← getEnv
  let moduleName? := ref.provenance.moduleName?
  let liveSourcePath? ←
    match moduleName? with
    | some moduleName =>
        sourcePathForModule? workspaceRoot moduleName (env.getModuleIdxFor? ref.canonical)
          ref.canonical ref.selectionRange? ref.provenance
    | none => pure none
  let sourcePath? :=
    liveSourcePath? <|>
      (if moduleName?.isNone then ref.provenance.sourcePath?.map System.FilePath.mk else none)
  let provenance ←
    if moduleName?.isSome then
      liftM <| mkProvenance workspaceRoot moduleName? liveSourcePath?
    else
      pure ref.provenance
  let sourceHref? ← liftM <| sourceLinkHref? opts workspaceRoot moduleName? sourcePath? ref.range?
  return (provenance, sourceHref?)

def resolveExternalRefSourceHref? (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (ref : Data.ExternalRef) : Lean.CoreM (Option String) := do
  return (← resolveExternalRefSource? opts workspaceRoot ref).2

/-- Re-resolve `sourceHref?` and `provenance` on an `ExternalRef` using the project's
options and live module resolution as the single authority for source links. -/
def refreshExternalRefSourceHref (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (ref : Data.ExternalRef) : Lean.CoreM Data.ExternalRef := do
  if !ref.present then
    return { ref with sourceHref? := none }
  let (provenance, sourceHref?) ← resolveExternalRefSource? opts workspaceRoot ref
  return { ref with provenance, sourceHref? }

structure ExternalDeclHtmlEntry where
  decl : Name
  moduleName : Name
  rendered : ExternalDeclRenderedHtml
deriving Repr, Inhabited, DecidableEq

structure ExternalDeclHtmlConflict where
  decl : Name
  firstModule : Name
  secondModule : Name
deriving Repr, Inhabited, DecidableEq

structure ExternalDeclHtmlState where
  /-- Distinct rendered payloads for each declaration paired with every
  contributing module name, so conflict diagnostics are independent of import order
  even with three or more contributors. -/
  groups : NameMap (Array (ExternalDeclRenderedHtml × Array Name)) := {}
deriving Inhabited

private def insertCanonicalDeclBucket [BEq α]
    (groups : NameMap (Array (α × Array Name))) (decl moduleName : Name) (payload : α) :
    NameMap (Array (α × Array Name)) := Id.run do
  let decl := decl.eraseMacroScopes
  let buckets := groups.getD decl #[]
  for h : idx in [:buckets.size] do
    let (existing, mods) := buckets[idx]
    if existing == payload then
      let mods := if mods.contains moduleName then mods else mods.push moduleName
      return groups.insert decl (buckets.set idx (existing, mods))
  return groups.insert decl (buckets.push (payload, #[moduleName]))

private def collectCanonicalDeclConflicts
    (groups : NameMap (Array (α × Array Name))) : Array ExternalDeclHtmlConflict := Id.run do
  let mut conflicts : Array ExternalDeclHtmlConflict := #[]
  for (decl, buckets) in groups.toArray do
    if buckets.size > 1 then
      let reps := buckets.filterMap (fun (_, mods) =>
        (mods.qsort (fun a b => a.toString < b.toString))[0]?)
        |>.qsort (fun a b => a.toString < b.toString)
      if h : reps.size > 1 then
        let anchor := reps[0]
        for idx in [1:reps.size] do
          conflicts := conflicts.push { decl, firstModule := anchor, secondModule := reps[idx]! }
  return conflicts.qsort fun a b =>
    if a.decl.toString != b.decl.toString then a.decl.toString < b.decl.toString
    else if a.firstModule.toString != b.firstModule.toString then a.firstModule.toString < b.firstModule.toString
    else a.secondModule.toString < b.secondModule.toString

def ExternalDeclHtmlState.insert (state : ExternalDeclHtmlState)
    (entry : ExternalDeclHtmlEntry) : ExternalDeclHtmlState :=
  { state with groups := insertCanonicalDeclBucket state.groups entry.decl entry.moduleName entry.rendered }

initialize externalDeclHtmlExt :
    SimplePersistentEnvExtension ExternalDeclHtmlEntry ExternalDeclHtmlState ←
  registerSimplePersistentEnvExtension {
    name := `Informal.externalDeclHtmlExt
    addEntryFn := ExternalDeclHtmlState.insert
    addImportedFn := fun imported =>
      imported.foldl (init := {}) fun acc modEntries =>
        modEntries.foldl ExternalDeclHtmlState.insert acc
  }

def recordExternalDeclHtml (decl : Name) (rendered : ExternalDeclRenderedHtml) : CoreM Unit := do
  let env ← getEnv
  let entry : ExternalDeclHtmlEntry := {
    decl := decl.eraseMacroScopes
    moduleName := env.mainModule
    rendered
  }
  modifyEnv fun env => externalDeclHtmlExt.addEntry env entry

def externalDeclHtmlLookup? (env : Environment) (decl : Name) : Option ExternalDeclRenderedHtml :=
  match (externalDeclHtmlExt.getState env).groups.get? decl.eraseMacroScopes with
  | some buckets =>
    if buckets.size == 1 then some buckets[0]!.1 else none
  | none => none

def externalDeclHtmlStore (env : Environment) : RenderExternalDeclHtml :=
  let raw := (externalDeclHtmlExt.getState env).groups.toArray.filterMap fun (decl, buckets) =>
    if buckets.size == 1 then some (decl, buckets[0]!.1) else none
  RenderExternalDeclHtml.ofEntries raw

def ExternalDeclHtmlState.conflicts (state : ExternalDeclHtmlState) :
    Array ExternalDeclHtmlConflict :=
  collectCanonicalDeclConflicts state.groups

def externalDeclHtmlConflicts (env : Environment) : Array ExternalDeclHtmlConflict :=
  (externalDeclHtmlExt.getState env).conflicts

def reportExternalDeclHtmlConflicts : CoreM Unit := do
  let conflicts := externalDeclHtmlConflicts (← getEnv)
  unless conflicts.isEmpty do
    let lines := conflicts.map fun conflict =>
      s!"  - {conflict.decl}: differing rendered HTML between modules '{conflict.firstModule}' and '{conflict.secondModule}'"
    throwError m!"Conflicting canonical external declaration HTML across imported modules:\n{String.intercalate "\n" lines.toList}"

/-- Checked extraction of the canonical external-declaration HTML store shared by
`RenderModel` and widget previews. Rejects any conflicting imported fragments. -/
def checkedExternalDeclHtmlStore : CoreM RenderExternalDeclHtml := do
  reportExternalDeclHtmlConflicts
  return externalDeclHtmlStore (← getEnv)

structure ExternalDeclSnippetEntry where
  decl : Name
  moduleName : Name
  payload : VersoBlueprint.DeclSnippet.ManualDeclPayload
deriving Inhabited

structure ExternalDeclSnippetState where
  groups : NameMap (Array (VersoBlueprint.DeclSnippet.ManualDeclPayload × Array Name)) := {}
deriving Inhabited

def ExternalDeclSnippetState.insert (state : ExternalDeclSnippetState)
    (entry : ExternalDeclSnippetEntry) : ExternalDeclSnippetState :=
  { state with groups := insertCanonicalDeclBucket state.groups entry.decl entry.moduleName entry.payload }

initialize externalDeclSnippetExt :
    SimplePersistentEnvExtension ExternalDeclSnippetEntry ExternalDeclSnippetState ←
  registerSimplePersistentEnvExtension {
    name := `Informal.externalDeclSnippetExt
    addEntryFn := ExternalDeclSnippetState.insert
    addImportedFn := fun imported =>
      imported.foldl (init := {}) fun acc modEntries =>
        modEntries.foldl ExternalDeclSnippetState.insert acc
  }

def recordExternalDeclSnippet (decl : Name) (payload : VersoBlueprint.DeclSnippet.ManualDeclPayload) :
    CoreM Unit := do
  let env ← getEnv
  let entry : ExternalDeclSnippetEntry := {
    decl := decl.eraseMacroScopes
    moduleName := env.mainModule
    payload
  }
  modifyEnv fun env => externalDeclSnippetExt.addEntry env entry

def externalDeclSnippetLookup? (env : Environment) (decl : Name) :
    Option VersoBlueprint.DeclSnippet.ManualDeclPayload :=
  match (externalDeclSnippetExt.getState env).groups.get? decl.eraseMacroScopes with
  | some buckets =>
    if buckets.size == 1 then some buckets[0]!.1 else none
  | none => none

def externalDeclSnippetPayloads (env : Environment) :
    Array (Name × VersoBlueprint.DeclSnippet.ManualDeclPayload) :=
  (externalDeclSnippetExt.getState env).groups.toArray.filterMap fun (decl, buckets) =>
    if buckets.size == 1 then some (decl, buckets[0]!.1) else none

def externalDeclSnippetConflicts (env : Environment) : Array ExternalDeclHtmlConflict :=
  collectCanonicalDeclConflicts (externalDeclSnippetExt.getState env).groups

def reportExternalDeclSnippetConflicts : CoreM Unit := do
  let conflicts := externalDeclSnippetConflicts (← getEnv)
  unless conflicts.isEmpty do
    let lines := conflicts.map fun conflict =>
      s!"  - {conflict.decl}: differing declaration snippet payload between modules '{conflict.firstModule}' and '{conflict.secondModule}'"
    throwError m!"Conflicting canonical external declaration snippet payloads across imported modules:\n{String.intercalate "\n" lines.toList}"

/-- Checked extraction and deterministic packing of canonical external declaration
snippet chunks for `RenderModel` and `PreviewManifest`. -/
def checkedExternalDeclSnippetStore : CoreM Informal.DeclSnippet.RenderExternalDeclSnippets := do
  reportExternalDeclSnippetConflicts
  let payloads := externalDeclSnippetPayloads (← getEnv)
  match Informal.DeclSnippet.RenderExternalDeclSnippets.ofPayloads payloads with
  | .ok store => return store
  | .error err => throwError m!"Failed to pack external declaration snippet chunks: {err}"

/-- Register source and presentation information for a native attachment.
Canonical rendered HTML is stored once per declaration in `externalDeclHtmlExt`;
current proof inspection belongs to capture. -/
def registerExternalRef (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (ref : Data.ExternalRef) : Lean.CoreM Data.ExternalRef := do
  let env ← getEnv
  let canonical := ref.canonical.eraseMacroScopes
  match env.find? canonical with
  | none =>
    pure {
      ref with
      canonical
      present := false
      provedStatus := some .missing
      renderError? := some (.moduleUnavailable canonical)
    }
  | some cinfo =>
    unless (Informal.Data.ConstantInfo.externalBlueprintNodeKind? env cinfo .definition).isSome do
      throwError m!"Unsupported external Lean reference '{ref.written}' (canonical '{canonical}') with kind '{Informal.Data.ConstantInfo.blueprintKindText cinfo}'. Only definition-like declarations, theorems, and axiom-like placeholders are currently supported."
    let ref : Data.ExternalRef := {
      ref with
      canonical
      present := true
      provedStatus := none
      kind := Data.DeclarationKind.ofConstantInfo env cinfo
    }
    let ranges? ← findDeclarationRanges? canonical
    let selectionRange? := ranges?.map (fun r => r.selectionRange)
    let moduleName? := ExternalModuleSource.moduleNameForDecl? env canonical
    let sourcePath? ←
      match moduleName? with
      | some moduleName =>
          sourcePathForModule? workspaceRoot moduleName (env.getModuleIdxFor? canonical)
            canonical selectionRange?
      | none => pure none
    let provenance ← liftM <| mkProvenance workspaceRoot moduleName? sourcePath?
    let sourceHref? ←
      liftM <| sourceLinkHref? opts workspaceRoot moduleName? sourcePath? (ranges?.map (fun r => r.range))
    let renderError? ←
      if (externalDeclHtmlLookup? env canonical).isSome then
        pure none
      else do
        match ← (renderDeclHtmlDirectFromInfoE canonical cinfo
            (hasHeaderBadge := true) (hasHeaderOriginSlot := true)).run' with
        | .ok rendered =>
          recordExternalDeclHtml canonical rendered
          pure none
        | .error err =>
          pure (some err)
    let snippetError? ←
      if (externalDeclSnippetLookup? (← getEnv) canonical).isSome then
        pure none
      else do
        match ← (Informal.DeclSnippet.captureDeclPayload canonical cinfo).run' with
        | .ok payload =>
          recordExternalDeclSnippet canonical payload
          pure none
        | .error err =>
          pure (some err)
    let renderError? := renderError? <|> snippetError?
    pure {
      ref with
      provenance
      range? := ranges?.map (fun r => r.range)
      selectionRange?
      sourceHref?
      renderError?
    }

def workspaceRoot : Lean.CoreM System.FilePath := do
  let cwd ← liftM <| IO.currentDir
  liftM <| IO.FS.realPath cwd

def registerExternalRefAtCurrentDir (opts : Lean.Options)
    (ref : Data.ExternalRef) : Lean.CoreM Data.ExternalRef := do
  registerExternalRef opts (← workspaceRoot) ref

/-- Record chapter references in their authoring environment, deferring proof
inspection to the project capture that can see the selected import view. -/
def registerExternalRefsAtCurrentDir (opts : Lean.Options)
    (refs : Array Data.ExternalRef) : Lean.CoreM (Array Data.ExternalRef) := do
  let root ← workspaceRoot
  refs.mapM fun ref => registerExternalRef opts root ref

end Informal
