/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoBlueprint.Data
public import VersoBlueprint.ProvedStatus
public import VersoBlueprint.ExternalDeclRender
public import VersoBlueprint.DeclSnippet
public import VersoBlueprint.ExternalModuleSource
public import VersoBlueprint.Git
public import VersoBlueprint.Source.Resolution

public section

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

private def instantiateSourceLinkTemplate (template : String) (vars : Array (String × String)) : String :=
  vars.foldl (init := template) fun acc kv =>
    acc.replace ("{" ++ kv.1 ++ "}") kv.2

private def sourceLineFragment? (range? : Option Lean.Lsp.Range) : Option String := do
  let range ← range?
  let startLine := range.start.line + 1
  let endLine := range.end.line + 1
  if endLine > startLine then
    some s!"#L{startLine}-L{endLine}"
  else
    some s!"#L{startLine}"

private def gitRootForSource? (sourcePath : System.FilePath) : IO (Option System.FilePath) := do
  let sourceDir := sourcePath.parent.getD sourcePath
  RuntimeCache.cachedGitRoot? sourceDir (Git.toplevelAt? sourceDir)

private def gitHubSourceHref? (workspaceRoot sourcePath : System.FilePath)
    (range? : Option Lean.Lsp.Range) : IO (Option String) := do
  let fragment := sourceLineFragment? range? |>.getD ""
  return (← RuntimeCache.pinnedUrl? (workspaceRoot / sourcePath)).map (· ++ fragment)

def sourceLinkHref? (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (moduleName? : Option Lean.Name) (sourcePath? : Option System.FilePath)
    (range? : Option Lean.Lsp.Range) : IO (Option String) := do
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
    let resolved ← SourcePath.canonical (workspaceRoot / sourcePath)
    let relPath? ← SourcePath.relativizeWorkspacePath? workspaceRoot resolved
    if needsRelPath && relPath?.isNone then return none
    let mut repoRelPath? := relPath?
    if needsRepoRelPath then
      if let some gitRoot ← gitRootForSource? resolved then
        let root ← SourcePath.canonical gitRoot
        repoRelPath? := SourcePath.relativeWithinRoot? root root resolved <|> relPath?
    if needsRepoRelPath && repoRelPath?.isNone then
      return none
    let relPath := relPath?.getD ""
    let repoRelPath := repoRelPath?.getD ""
    let line := (range?.map (fun r => toString (r.start.line + 1))).getD ""
    let column := (range?.map (fun r => toString r.start.character)).getD ""
    let endLine := (range?.map (fun r => toString (r.end.line + 1))).getD ""
    let endColumn := (range?.map (fun r => toString r.end.character)).getD ""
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

private def canonicalCurrentSourcePath? (workspaceRoot : System.FilePath)
    (fileName : String) : IO (Option System.FilePath) := do
  if fileName.isEmpty || fileName.startsWith "<" then
    pure none
  else
    return some (← SourcePath.canonical (workspaceRoot / fileName))

private def currentSourcePath? (workspaceRoot : System.FilePath) : Lean.CoreM (Option System.FilePath) := do
  canonicalCurrentSourcePath? workspaceRoot (← Lean.getFileName)

private inductive SelectionRangeMatch where
  | exactName
  | ownerName
  | syntaxKeyword
  | mismatch
deriving DecidableEq

private def selectionRangeBounds? (contents : String) (selectionRange : Lean.Lsp.Range) :
    Option (String.Pos.Raw × String.Pos.Raw) :=
  let fileMap := Lean.FileMap.ofString contents
  let span := fileMap.lspRangeToUtf8Range selectionRange
  -- FileMap can clip or advance past an invalid column. Accept only exact spans.
  if span.start.byteIdx < span.stop.byteIdx && span.stop.byteIdx <= contents.utf8ByteSize &&
      fileMap.utf8RangeToLspRange span == selectionRange then
    some (span.start, span.stop)
  else none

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
    (selectionRange : Lean.Lsp.Range) : SelectionRangeMatch :=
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
    (selectionRange : Lean.Lsp.Range)
    (extraEvidence : Array (Lean.Name × Lean.Lsp.Range) := #[]) :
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

private def resolveModuleSourcePathWithCandidates? (candidates : Array System.FilePath)
    (pkgRoot? : Option System.FilePath) (canonical? : Option Lean.Name := none)
    (selectionRange? : Option Lean.Lsp.Range := none)
    (extraEvidence : Array (Lean.Name × Lean.Lsp.Range) := #[]) :
    IO (Option System.FilePath × Bool) := do
  let anchored : Array System.FilePath := match pkgRoot? with
    | some pkgRoot => candidates.filter (SourcePath.isDirectDescendant pkgRoot)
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
                SourcePath.isDirectDescendant pkgRoot pool[0]! then
              (some pool[0]!, true)
            else
              (none, false)
        | none =>
            if requireAnchor then (none, false) else (some pool[0]!, true)
      else if pool.size > 1 then
        match pkgRoot? with
        | some pkgRoot =>
            let poolAnchored := pool.filter (SourcePath.isDirectDescendant pkgRoot)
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
    (selectionRange? : Option Lean.Lsp.Range := none)
    (extraEvidence : Array (Lean.Name × Lean.Lsp.Range) := #[]) :
    IO (Option System.FilePath × Bool) := do
  let some ⟨pkgRoot?, candidates⟩ ←
      SourceResolution.search? workspaceRoot srcSearchPath oleanPath? moduleName (declaration := true)
    | return (none, false)
  resolveModuleSourcePathWithCandidates? candidates pkgRoot? canonical? selectionRange? extraEvidence

private def maxModuleExtraEvidence : Nat := 4

private def isEligibleModuleEvidenceInfo : ConstantInfo → Bool
  | .thmInfo _ | .defnInfo _ | .inductInfo _ | .axiomInfo _ | .opaqueInfo _ => true
  | _ => false

/-- Collect up to `limit` eligible declarations with selection ranges from `moduleIdx?`,
optionally skipping `skip?`. Both single-ref lookup (`limit := 4`, `skip? := some skip`)
and lazy `ExternalRefRefreshSession` evidence loading (`limit := 5`, `skip? := none`)
share this single evidence selector. -/
private def collectModuleExtraEvidence {m : Type → Type} [Monad m] [MonadEnv m] [MonadLiftT BaseIO m]
    (moduleIdx? : Option Lean.ModuleIdx) (limit : Nat) (skip? : Option Lean.Name := none) :
    m (Array (Lean.Name × Lean.Lsp.Range)) := do
  let env ← getEnv
  let some idx := moduleIdx? | return #[]
  let some modData := env.header.moduleData[idx.toNat]? | return #[]
  let mut out : Array (Lean.Name × Lean.Lsp.Range) := #[]
  for name in modData.constNames do
    if out.size >= limit then
      break
    if skip?.any (· == name) || name.isInternal then
      continue
    let some info := env.find? name | continue
    if !isEligibleModuleEvidenceInfo info then
      continue
    if let some ranges ← findDeclarationRanges? name then
      out := out.push (name, ranges.selectionRange.toLspRange)
  return out

private abbrev EnvLookup := StateT Environment IO

private instance : MonadEnv EnvLookup where
  getEnv := get
  modifyEnv := modify

private def validatedCachedModuleSourcePath? (workspaceRoot : System.FilePath)
    (searchCandidates : Array System.FilePath) (pkgRoot? : Option System.FilePath)
    (moduleName : Lean.Name) (canonical : Lean.Name)
    (selectionRange? : Option Lean.Lsp.Range) :
    IO (Option System.FilePath) := do
  let some path ← RuntimeCache.lookupModuleSourcePath? workspaceRoot moduleName
    | return none
  -- Always re-rank when more than one candidate is present.
  unless searchCandidates == #[path] && pkgRoot?.all (SourcePath.isDirectDescendant · path) do
    return none
  if let some range := selectionRange? then
    let score ← readCandidateMatch path canonical range
    unless score.primary == .exactName do return none
  return some path

private def resolveCachedModuleSourcePathWith? {m : Type → Type} [Monad m] [MonadLiftT IO m]
    (workspaceRoot : System.FilePath)
    (srcSearchPath : Lean.SearchPath) (oleanPath? : Option System.FilePath)
    (moduleName canonical : Lean.Name) (selectionRange? : Option Lean.Lsp.Range)
    (extraEvidence : m (Array (Lean.Name × Lean.Lsp.Range)))
    (prior : Data.ExternalDeclProvenance := .unknown) :
    m (Option System.FilePath) := do
  let external := prior matches .outWorkspace ..
  let some ⟨pkgRoot?, candidates⟩ ← liftM <|
      SourceResolution.search? workspaceRoot srcSearchPath oleanPath? moduleName
        (prior.sourcePath?.getD "") (declaration := true) (external := external)
    | return none
  if let some cached ← liftM <| validatedCachedModuleSourcePath? workspaceRoot candidates pkgRoot?
      moduleName canonical selectionRange? then
    return cached
  let (resolved, cacheable) ← liftM <|
    resolveModuleSourcePathWithCandidates? candidates pkgRoot? (some canonical) selectionRange?
      (← extraEvidence)
  if cacheable then
    if let some path := resolved then
      liftM <| RuntimeCache.storeModuleSourcePath workspaceRoot moduleName path
  return resolved

/-- Resolve and cache a module source path using explicit search-path inputs.
Cached paths are reused only when they remain the sole candidate under the
current search inputs and match the current declaration's selection range. -/
def resolveCachedModuleSourcePath? (workspaceRoot : System.FilePath)
    (srcSearchPath : Lean.SearchPath) (oleanPath? : Option System.FilePath)
    (moduleName : Lean.Name) (canonical : Lean.Name)
    (selectionRange? : Option Lean.Lsp.Range)
    (extraEvidence : Array (Lean.Name × Lean.Lsp.Range) := #[]) :
    Lean.CoreM (Option System.FilePath) := do
  resolveCachedModuleSourcePathWith? workspaceRoot srcSearchPath oleanPath? moduleName canonical
    selectionRange? (pure extraEvidence)

/-- Shared module source resolution rule used by both single-ref `sourcePathForModule?`
and batched `ExternalRefRefreshSession.refresh`. -/
private def resolveModuleSourceWith? {m : Type → Type} [Monad m] [MonadLiftT IO m]
    (workspaceRoot : System.FilePath)
    (mainModule : Lean.Name)
    (currentSourcePath? : m (Option System.FilePath))
    (currentDir : m System.FilePath)
    (srcSearchPath : m Lean.SearchPath)
    (existingOLean? : Lean.Name → m (Option System.FilePath))
    (extraEvidence : m (Array (Lean.Name × Lean.Lsp.Range)))
    (moduleName : Lean.Name) (moduleIdx? : Option Lean.ModuleIdx)
    (canonical : Lean.Name) (selectionRange? : Option Lean.Lsp.Range)
    (prior : Data.ExternalDeclProvenance := .unknown) :
    m (Option System.FilePath) := do
  if moduleIdx?.isNone && moduleName == mainModule then
    return ← currentSourcePath?
  let searchPath ← srcSearchPath
  let oleanPath? ← existingOLean? moduleName
  -- Cache-in-place imports may have no materialized artifact or source-path entry.
  -- Look for live imports in Lean's working directory, even when rendering for
  -- another checkout. Resolve recorded dependencies in the receiving checkout.
  let searchRoot ← match prior with
    | .outWorkspace .. => pure workspaceRoot
    | _ => currentDir
  resolveCachedModuleSourcePathWith? searchRoot searchPath oleanPath? moduleName canonical
    selectionRange? extraEvidence prior

def sourcePathForModule? (workspaceRoot : System.FilePath)
    (moduleName : Lean.Name) (moduleIdx? : Option Lean.ModuleIdx)
    (canonical : Lean.Name) (selectionRange? : Option Lean.Lsp.Range)
    (prior : Data.ExternalDeclProvenance := .unknown) :
    Lean.CoreM (Option System.FilePath) := do
  let env ← getEnv
  resolveModuleSourceWith? workspaceRoot env.mainModule
    (currentSourcePath? workspaceRoot)
    (liftM IO.currentDir)
    Lean.getSrcSearchPath
    (fun mod => liftM <| SourceResolution.existingOLean? mod)
    (collectModuleExtraEvidence moduleIdx? maxModuleExtraEvidence (some canonical))
    moduleName moduleIdx? canonical selectionRange? prior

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

def mkProvenance (workspaceRoot : System.FilePath)
    (moduleName? : Option Lean.Name) (sourcePath? : Option System.FilePath) :
    IO Data.ExternalDeclProvenance := do
  match moduleName? with
  | none => return .unknown
  | some moduleName =>
    let some sourcePath := sourcePath? | return .outWorkspace moduleName none
    let some relPath ← SourcePath.relativizeWorkspacePath? workspaceRoot sourcePath
      | return .outWorkspace moduleName (← SourceResolution.toolchainSourcePath? moduleName sourcePath)
    if !relPath.startsWith "../" && relPath != ".." && !relPath.startsWith ".lake/packages/" then
      return .inWorkspace moduleName relPath
    else
      return .outWorkspace moduleName (some relPath)

/-- Shared external-reference provenance and source-link finalization rule used by both
`resolveExternalRefSourceHref?` and `ExternalRefRefreshSession.refresh`. Resolves the live
source file from the owning module so imported references never bind to a same-named file
in the consuming workspace. -/
private def finalizeExternalRefSource? {m : Type → Type} [Monad m] [MonadLiftT IO m]
    (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (resolveModuleSource : Lean.Name → Lean.Name → Option Lean.Lsp.Range →
      Data.ExternalDeclProvenance → m (Option System.FilePath))
    (ref : Data.ExternalRef) : m (Data.ExternalDeclProvenance × Option String) := do
  if !ref.present then
    return (ref.provenance, none)
  let moduleName? := ref.provenance.moduleName?
  let canonical := ref.canonical.eraseMacroScopes
  let liveSourcePath? ←
    match moduleName? with
    | some moduleName =>
        resolveModuleSource moduleName canonical ref.selectionRange? ref.provenance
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

/-- Pre-extracted environment evidence for refreshing `ExternalRef` ranges, provenance,
and source links in `IO` (outside `CoreM`/`TermElabM`). Per-module extra evidence is
loaded lazily on demand only when a module source lookup misses `RuntimeCache`. -/
structure ExternalRefEnvFacts where
  mainModule : Lean.Name := .anonymous
  currentFileName : String := ""
  declRanges : Std.HashMap Lean.Name Lean.DeclarationRanges := {}
  moduleIdxs : Std.HashMap Lean.Name Lean.ModuleIdx := {}
  /-- Lazy per-module evidence provider (up to `maxModuleExtraEvidence + 1` eligible
  declarations), called only on a module-source cache miss. -/
  private loadModuleEvidence : Lean.ModuleIdx → IO (Array (Lean.Name × Lean.Lsp.Range)) :=
    fun _ => pure #[]
deriving Inhabited

/-- Collect `declRanges` and `moduleIdxs` once per unique external canonical declaration
while in `CoreM`, deferring per-module extra evidence until a module lookup misses cache. -/
def ExternalRefEnvFacts.collect (canonicals : Array Lean.Name) :
    Lean.CoreM ExternalRefEnvFacts := do
  let env ← getEnv
  let currentFileName ← Lean.getFileName
  let mut declRanges : Std.HashMap Lean.Name Lean.DeclarationRanges := {}
  let mut moduleIdxs : Std.HashMap Lean.Name Lean.ModuleIdx := {}
  let mut seen : Std.HashSet Lean.Name := {}
  for raw in canonicals do
    let canonical := raw.eraseMacroScopes
    if seen.contains canonical then continue
    seen := seen.insert canonical
    if let some ranges ← findDeclarationRanges? canonical then
      declRanges := declRanges.insert canonical ranges
    if let some idx := env.getModuleIdxFor? canonical then
      moduleIdxs := moduleIdxs.insert canonical idx
  let loadModuleEvidence (idx : Lean.ModuleIdx) : IO (Array (Lean.Name × Lean.Lsp.Range)) :=
    (collectModuleExtraEvidence (m := EnvLookup) (some idx) (maxModuleExtraEvidence + 1)).run' env
  return {
    mainModule := env.mainModule
    currentFileName
    declRanges
    moduleIdxs
    loadModuleEvidence
  }

private def filterModuleExtraEvidence (all : Array (Lean.Name × Lean.Lsp.Range))
    (skip : Lean.Name) : Array (Lean.Name × Lean.Lsp.Range) :=
  let filtered := all.filter (·.1 != skip)
  if filtered.size > maxModuleExtraEvidence then
    filtered.extract 0 maxModuleExtraEvidence
  else
    filtered

private structure ExternalRefCacheKey where
  canonical : Lean.Name
  provenance : Data.ExternalDeclProvenance
  range? : Option Lean.Lsp.Range
  selectionRange? : Option Lean.Lsp.Range
deriving BEq

private instance : Hashable ExternalRefCacheKey where
  hash k :=
    let hashRange (r? : Option Lean.Lsp.Range) : UInt64 :=
      match r? with
      | none => 0
      | some r =>
        mixHash 1 <| mixHash (mixHash (hash r.start.line) (hash r.start.character))
          (mixHash (hash r.end.line) (hash r.end.character))
    let hashProv : UInt64 :=
      match k.provenance with
      | .inWorkspace m p => mixHash 1 (mixHash (hash m) (hash p))
      | .outWorkspace m p => mixHash 2 (mixHash (hash m) (hash p))
      | .unknown => 3
    mixHash (mixHash (hash k.canonical) hashProv)
      (mixHash (hashRange k.range?) (hashRange k.selectionRange?))

/-- Internal IO-only session for batch-refreshing `ExternalRef` ranges, provenance,
and source links during `RenderModel` finalization. Fetches `srcSearchPath` once and
deduplicates `existingOLean?` and per-reference source-link resolution across nodes. -/
private structure ExternalRefRefreshSession where
  opts : Lean.Options
  workspaceRoot : System.FilePath
  currentDir : System.FilePath
  srcSearchPath : Lean.SearchPath
  currentSourcePath? : Option System.FilePath
  facts : ExternalRefEnvFacts
  oleanCache : IO.Ref (Std.HashMap Lean.Name (Option System.FilePath))
  moduleEvidenceCache : IO.Ref (Std.HashMap Nat (Array (Lean.Name × Lean.Lsp.Range)))
  refCache : IO.Ref (Std.HashMap ExternalRefCacheKey (Data.ExternalDeclProvenance × Option String))

private def ExternalRefRefreshSession.create (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (facts : ExternalRefEnvFacts) : IO ExternalRefRefreshSession := do
  let currentDir ← IO.currentDir
  let srcSearchPath ← Lean.getSrcSearchPath
  let currentSourcePath? ← canonicalCurrentSourcePath? workspaceRoot facts.currentFileName
  let oleanCache ← IO.mkRef ({} : Std.HashMap Lean.Name (Option System.FilePath))
  let moduleEvidenceCache ← IO.mkRef ({} : Std.HashMap Nat (Array (Lean.Name × Lean.Lsp.Range)))
  let refCache ← IO.mkRef ({} : Std.HashMap ExternalRefCacheKey (Data.ExternalDeclProvenance × Option String))
  return {
    opts, workspaceRoot, currentDir, srcSearchPath, currentSourcePath?, facts
    oleanCache, moduleEvidenceCache, refCache
  }

private def ExternalRefRefreshSession.existingOLean? (session : ExternalRefRefreshSession)
    (moduleName : Lean.Name) : IO (Option System.FilePath) := do
  if let some cached := (← session.oleanCache.get)[moduleName]? then
    return cached
  let resolved ← SourceResolution.existingOLean? moduleName
  session.oleanCache.modify (·.insert moduleName resolved)
  return resolved

private def ExternalRefRefreshSession.extraEvidenceFor (session : ExternalRefRefreshSession)
    (moduleIdx? : Option Lean.ModuleIdx) (skip : Lean.Name) :
    IO (Array (Lean.Name × Lean.Lsp.Range)) := do
  let some idx := moduleIdx? | return #[]
  let all ← match (← session.moduleEvidenceCache.get)[idx.toNat]? with
    | some cached => pure cached
    | none =>
      let loaded ← session.facts.loadModuleEvidence idx
      session.moduleEvidenceCache.modify (·.insert idx.toNat loaded)
      pure loaded
  return filterModuleExtraEvidence all skip

private def ExternalRefRefreshSession.refresh (session : ExternalRefRefreshSession)
    (ref : Data.ExternalRef) : IO Data.ExternalRef := do
  if !ref.present then
    return { ref with sourceHref? := none }
  let canonical := ref.canonical.eraseMacroScopes
  let ranges? := session.facts.declRanges[canonical]?
  let range? := ranges?.map (·.range.toLspRange) <|> ref.range?
  let selectionRange? := ranges?.map (·.selectionRange.toLspRange) <|> ref.selectionRange?
  let ref := { ref with range?, selectionRange? }
  let key : ExternalRefCacheKey := {
    canonical
    provenance := ref.provenance
    range?
    selectionRange?
  }
  if let some (provenance, sourceHref?) := (← session.refCache.get)[key]? then
    return { ref with provenance, sourceHref? }
  let result@(provenance, sourceHref?) ←
    finalizeExternalRefSource? session.opts session.workspaceRoot
      (fun moduleName canonical selectionRange? prior =>
        let moduleIdx? := session.facts.moduleIdxs[canonical]?
        resolveModuleSourceWith? session.workspaceRoot session.facts.mainModule
          (pure session.currentSourcePath?)
          (pure session.currentDir)
          (pure session.srcSearchPath)
          session.existingOLean?
          (session.extraEvidenceFor moduleIdx? canonical)
          moduleName moduleIdx? canonical selectionRange? prior)
      ref
  session.refCache.modify (·.insert key result)
  return { ref with provenance, sourceHref? }

abbrev ExternalRefRefresher := Data.ExternalRef → IO Data.ExternalRef

/-- Bind project options, workspace context, environment evidence, and session caches
for one capture finalization. No lookup results persist beyond the returned closure. -/
def makeExternalRefRefresher (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (facts : ExternalRefEnvFacts) : IO ExternalRefRefresher := do
  let session ← ExternalRefRefreshSession.create opts workspaceRoot facts
  return session.refresh

def resolveExternalRefSourceHref? (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (ref : Data.ExternalRef) : Lean.CoreM (Option String) := do
  if !ref.present then
    return none
  let env ← getEnv
  return (← finalizeExternalRefSource? opts workspaceRoot
    (fun moduleName canonical selectionRange? prior =>
      sourcePathForModule? workspaceRoot moduleName (env.getModuleIdxFor? canonical)
        canonical selectionRange? prior)
    ref).2

/-- Re-resolve `sourceHref?`, `provenance`, and declaration ranges on a single
`ExternalRef` using the project's options and live capture environment as the single
authority for source links (falling back to recorded ranges only if lookup returns
`none`). Delegates directly to `makeExternalRefRefresher`. -/
def refreshExternalRefSourceHref (opts : Lean.Options) (workspaceRoot : System.FilePath)
    (ref : Data.ExternalRef) : Lean.CoreM Data.ExternalRef := do
  if !ref.present then
    return { ref with sourceHref? := none }
  let facts ← ExternalRefEnvFacts.collect #[ref.canonical]
  let refresh ← liftM <| makeExternalRefRefresher opts workspaceRoot facts
  liftM <| refresh ref

structure ExternalDeclSnippetConflict where
  decl : Name
  firstModule : Name
  secondModule : Name
deriving Repr, Inhabited, DecidableEq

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
    (groups : NameMap (Array (α × Array Name))) : Array ExternalDeclSnippetConflict := Id.run do
  let mut conflicts : Array ExternalDeclSnippetConflict := #[]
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

structure ExternalDeclSnippetEntry where
  decl : Name
  moduleName : Name
  payload : VersoBlueprint.DeclSnippet.ManualDeclPayload
deriving Inhabited

structure ExternalDeclSnippetState where
  /-- Distinct declaration snippet payloads for each declaration paired with every
  contributing module name, so conflict diagnostics are independent of import order
  even with three or more contributors. -/
  groups : NameMap (Array (VersoBlueprint.DeclSnippet.ManualDeclPayload × Array Name)) := {}
deriving Inhabited

def ExternalDeclSnippetState.insert (state : ExternalDeclSnippetState)
    (entry : ExternalDeclSnippetEntry) : ExternalDeclSnippetState :=
  { state with groups := insertCanonicalDeclBucket state.groups entry.decl entry.moduleName entry.payload }

def ExternalDeclSnippetState.conflicts (state : ExternalDeclSnippetState) :
    Array ExternalDeclSnippetConflict :=
  collectCanonicalDeclConflicts state.groups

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

def externalDeclSnippetPairLookup? (env : Environment) (decl : Name) :
    Option (VersoBlueprint.DeclSnippet.DenseSubVersoExport × VersoBlueprint.DeclSnippet.ManualDeclSnippet) :=
  (externalDeclSnippetLookup? env decl).map fun p => (p.exports, p.snippet)

def workspaceRoot : Lean.CoreM System.FilePath := do
  let cwd ← liftM <| IO.currentDir
  liftM <| IO.FS.realPath cwd


end Informal
