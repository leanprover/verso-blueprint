/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Lake.Load.Manifest
import Lake.Load.Toml
import VersoBlueprint.Git

namespace Informal.RuntimeCache

open Lean

/--
Process-local runtime facts that are expensive enough to avoid recomputing but
should not be serialized into the Lean environment.

This is intentionally a small in-process backend. The public helpers below take
fallback resolver actions, which keeps callers independent of the storage
strategy and leaves room for a later Lake/build-local file cache.
-/
structure State where
  moduleSourcePaths : Std.HashMap String (Option System.FilePath) := {}
  gitRootsBySourceDir : Std.HashMap String (Option System.FilePath) := {}
  gitRepoInfoByRoot : Std.HashMap String (Option Git.RepositoryInfo) := {}
  lakePackageBuildDirs : Std.HashMap String (Array (System.FilePath × System.FilePath)) := {}
  activeToolchain? : Option (Option (System.FilePath × System.FilePath)) := none
deriving Inhabited

initialize stateRef : IO.Ref State ← IO.mkRef {}

/--
Clear the in-process runtime cache.

This is mainly useful for tests and for future long-lived tooling that wants to
start a new logical build without restarting the Lean process.
-/
def clear : IO Unit :=
  stateRef.set {}

private def pathKey (path : System.FilePath) : String :=
  path.toString

private def moduleSourcePathKey (workspaceRoot : System.FilePath) (moduleName : Name) : String :=
  workspaceRoot.toString ++ "\n" ++ toString moduleName

/--
Look up a cached module source path for a workspace root without populating
the cache on a miss.
-/
def lookupModuleSourcePath?
    (workspaceRoot : System.FilePath) (moduleName : Name) :
    CoreM (Option (Option System.FilePath)) := do
  let key := moduleSourcePathKey workspaceRoot moduleName
  let state ← liftM (m := CoreM) (stateRef.get : IO State)
  pure state.moduleSourcePaths[key]?

/--
Store a resolved module source path in the process-local runtime cache.
-/
def storeModuleSourcePath
    (workspaceRoot : System.FilePath) (moduleName : Name)
    (resolved : Option System.FilePath) : CoreM Unit := do
  let key := moduleSourcePathKey workspaceRoot moduleName
  liftM (m := CoreM) <| (stateRef.modify (fun state =>
    { state with moduleSourcePaths := state.moduleSourcePaths.insert key resolved }) : IO Unit)

/--
Cache a source-path lookup for a module in one workspace root.

Negative results are cached too, so fallback probing does not repeat for every
external declaration that mentions the same missing module source.
-/
def cachedModuleSourcePath?
    (workspaceRoot : System.FilePath) (moduleName : Name)
    (resolve : CoreM (Option System.FilePath)) : CoreM (Option System.FilePath) := do
  if let some cached ← lookupModuleSourcePath? workspaceRoot moduleName then
    return cached
  let resolved ← resolve
  storeModuleSourcePath workspaceRoot moduleName resolved
  pure resolved

/--
Cache the nearest Git root for a source directory.

This cache is directory-scoped rather than file-scoped because `git -C dir
rev-parse --show-toplevel` answers a directory question.
-/
def cachedGitRoot?
    (sourceDir : System.FilePath)
    (resolve : IO (Option System.FilePath)) : IO (Option System.FilePath) := do
  let key := pathKey sourceDir
  if let some cached := (← stateRef.get).gitRootsBySourceDir[key]? then
    return cached
  let resolved ← resolve
  stateRef.modify fun state =>
    { state with gitRootsBySourceDir := state.gitRootsBySourceDir.insert key resolved }
  pure resolved

/--
Cache repository metadata for one Git root.

The commit is part of the cached value. This is process-local, so it assumes the
checkout does not move during a single Lean elaboration process.
-/
def cachedGitRepoInfo?
    (gitRoot : System.FilePath)
    (resolve : IO (Option Git.RepositoryInfo)) : IO (Option Git.RepositoryInfo) := do
  let key := pathKey gitRoot
  if let some cached := (← stateRef.get).gitRepoInfoByRoot[key]? then
    return cached
  let resolved ← resolve
  stateRef.modify fun state =>
    { state with gitRepoInfoByRoot := state.gitRepoInfoByRoot.insert key resolved }
  pure resolved

/-- The pinned GitHub URL of a file or directory: `{repository}/blob/{commit}/{path}`, or `none`
when `path` is not inside a GitHub checkout. Callers add a line fragment or a trailing `/`. -/
def pinnedUrl? (path : System.FilePath) : IO (Option String) := do
  let path ← try IO.FS.realPath path catch _ => pure path
  let dir := if ← path.isDir then path else path.parent.getD path
  let some gitRoot ← cachedGitRoot? dir (Git.toplevelAt? dir) | return none
  let some repo ← cachedGitRepoInfo? gitRoot (Git.repositoryInfoAtRoot? gitRoot)
    | return none
  let gitRoot := (← try IO.FS.realPath gitRoot catch _ => pure gitRoot).toString
  let pathText := path.toString
  let relative ←
    if pathText == gitRoot then pure ""
    else if pathText.startsWith (gitRoot ++ "/") then pure (pathText.drop (gitRoot.length + 1)).toString
    else return none
  return some s!"{repo.githubUrl}/blob/{repo.commit}/{relative}"

private def hasWindowsDrivePrefix (s : String) : Bool :=
  match s.toList with
  | drive :: ':' :: _ => drive.isAlpha
  | _ => false

/-- True when `path` is an absolute filesystem path (POSIX or Windows) or a `file:` URI. -/
def isHostAbsoluteOrFileUri (path : String) : Bool :=
  let trimmed := path.trimAscii.toString
  trimmed.startsWith "/" ||
  trimmed.startsWith "\\" ||
  hasWindowsDrivePrefix trimmed ||
  trimmed.toLower.startsWith "file:"

private def normalizePathComponents (path : System.FilePath) : Option String × List String :=
  let cleaned := path.toString.replace "\\" "/"
  let (root?, body) :=
    if cleaned.startsWith "/" then
      (some "/", (cleaned.drop 1).toString)
    else if hasWindowsDrivePrefix cleaned then
      let drive := (cleaned.take 2).toString.toUpper
      let rest := (cleaned.drop 2).toString
      if rest.startsWith "/" then
        (some (drive ++ "/"), (rest.drop 1).toString)
      else
        (some drive, rest)
    else
      (none, cleaned)
  let stack := (body.splitOn "/").foldl (init := ([] : List String)) fun acc comp =>
    if comp.isEmpty || comp == "." then
      acc
    else if comp == ".." then
      match acc with
      | top :: rest =>
          if top != ".." then rest
          else if root?.isNone then ".." :: acc
          else acc
      | [] =>
          if root?.isNone then [".."] else []
    else
      comp :: acc
  (root?, stack.reverse)

private def isPrefixOf (pfx xs : List String) : Bool :=
  pfx.length <= xs.length && xs.take pfx.length == pfx

private def commonPrefixLen : List String → List String → Nat
  | x :: xs, y :: ys => if x == y then 1 + commonPrefixLen xs ys else 0
  | _, _ => 0

private def relativeWithinRoot? (commonRoot base target : System.FilePath) : Option String :=
  let (rRoot?, rComps) := normalizePathComponents commonRoot
  let (bRoot?, bComps) := normalizePathComponents base
  let (tRoot?, tComps) := normalizePathComponents target
  if rRoot? == bRoot? && bRoot? == tRoot? && isPrefixOf rComps bComps && isPrefixOf rComps tComps then
    let k := commonPrefixLen bComps tComps
    let relComps := List.replicate (bComps.length - k) ".." ++ tComps.drop k
    if relComps.isEmpty then none else some (String.intercalate "/" relComps)
  else
    none

private def lakePackagesSuffix? (target : System.FilePath) : Option String :=
  let (_, comps) := normalizePathComponents target
  let rec go : List String → Option String
    | ".lake" :: "packages" :: pkg :: rest =>
        if !pkg.isEmpty && !rest.isEmpty then
          some (String.intercalate "/" (".lake" :: "packages" :: pkg :: rest))
        else
          none
    | _ :: tail => go tail
    | [] => none
  go comps

private def verifiedLakePackagesSuffix? (wsCanon targetRaw targetCanon : System.FilePath) :
    IO (Option String) := do
  if let some rel := lakePackagesSuffix? targetRaw <|> lakePackagesSuffix? targetCanon then
    let localCandidate := wsCanon / rel
    if ← localCandidate.pathExists then
      let localCanon ← try IO.FS.realPath localCandidate catch _ => pure localCandidate
      if localCanon == targetCanon then
        return some rel
  let pkgsDir := wsCanon / ".lake" / "packages"
  if ← pkgsDir.isDir then
    try
      let entries := (← pkgsDir.readDir).qsort (fun a b => a.fileName < b.fileName)
      for entry in entries do
        let pkgCanon ← try IO.FS.realPath entry.path catch _ => pure entry.path
        if let some sub := relativeWithinRoot? pkgCanon pkgCanon targetCanon then
          return some s!".lake/packages/{entry.fileName}/{sub}"
    catch _ =>
      pure ()
  return none

private def stripTrailingPathComponents (path : System.FilePath) (suffix : List String) :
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

private def isDirectDescendant (rootCanon targetCanon : System.FilePath) : Bool :=
  match relativeWithinRoot? rootCanon rootCanon targetCanon with
  | none => false
  | some rel =>
      let comps := rel.splitOn "/"
      !comps.any (fun c => c == ".." || c == ".lake" || c == ".git")

/-- Resolve Lake relative to the Lean installation selected for the project. -/
def findLakeInstallForLean
    (leanInstall : Lake.LeanInstall) : BaseIO (Option Lake.LakeInstall) := do
  if let some home ← IO.getEnv "LAKE_HOME" then
    let home := System.FilePath.mk home
    if home == leanInstall.sysroot then
      return some <| Lake.LakeInstall.ofLean leanInstall
    else
      return some { home }
  let colocatedLake := leanInstall.binDir / Lake.lakeExe
  if ← colocatedLake.pathExists then
    return some <| Lake.LakeInstall.ofLean leanInstall
  Lake.findLakeInstall?

private def loadTomlLeanLibDir? (pkgDir tomlFile : System.FilePath)
    (rebaseFrom? : Option System.FilePath := none) :
    IO (Option (System.FilePath × System.FilePath)) := do
  let root ← try IO.FS.realPath pkgDir catch _ => pure pkgDir.normalize
  let elanInstall? ← Lake.findElanInstall?
  let some leanInstall ← Lake.findLeanInstall? | return none
  let some lakeInstall ← findLakeInstallForLean leanInstall | return none
  match ← (Lake.Env.compute lakeInstall leanInstall elanInstall?).toBaseIO with
  | .error _ => return none
  | .ok lakeEnv =>
      let config : Lake.LoadConfig := {
        lakeEnv
        wsDir := root
        pkgDir := root
        configFile := tomlFile
        updateToolchain := false
      }
      match ← (Lake.loadTomlConfig config).toBaseIO with
      | none => return none
      | some cfg =>
          let rawBuildDir := cfg.pkgDecl.config.buildDir
          let buildPath ← match rebaseFrom? with
            | some scratchDir =>
                let scratchCanon ← try IO.FS.realPath scratchDir catch _ => pure scratchDir.normalize
                let rawCanon ← try IO.FS.realPath rawBuildDir catch _ => pure rawBuildDir.normalize
                match relativeWithinRoot? scratchCanon scratchCanon rawCanon with
                | some rel => pure (root / rel)
                | none => pure (root / rawBuildDir)
            | none => pure (root / rawBuildDir)
          let leanLibPath := buildPath / cfg.pkgDecl.config.leanLibDir.normalize
          let leanLibCanon ← try IO.FS.realPath leanLibPath catch _ => pure leanLibPath.normalize
          return some (root, leanLibCanon)

private def loadUnbuiltLeanLakefileLeanLibDir? (pkgDir leanFile : System.FilePath) :
    IO (Option (System.FilePath × System.FilePath)) := do
  let some leanInstall ← Lake.findLeanInstall? | return none
  let some lakeInstall ← findLakeInstallForLean leanInstall | return none
  try
    IO.FS.withTempDir fun scratch => do
      let outToml := scratch / "lakefile.toml"
      let out ← IO.Process.output {
        cmd := lakeInstall.lake.toString
        args := #["-d", scratch.toString, "-f", leanFile.toString,
          "translate-config", "toml", outToml.toString]
      }
      if out.exitCode != 0 || !(← outToml.pathExists) then
        return none
      loadTomlLeanLibDir? pkgDir outToml (rebaseFrom? := some scratch)
  catch _ =>
    return none

private def readCompiledLakeConfigsScript : String :=
  "import Lake.Load.Lean.Eval\n" ++
  "import Lean\n" ++
  "private def readCompiled : IO Unit := do\n" ++
  "  let some cfgRoot ← IO.getEnv \"VBP_LAKE_CONFIG_DIR\" | return ()\n" ++
  "  let root := System.FilePath.mk cfgRoot\n" ++
  "  unless ← root.isDir do return ()\n" ++
  "  let sysroot ← Lean.findSysroot\n" ++
  "  let entries := (← root.readDir).qsort (fun a b => a.fileName < b.fileName)\n" ++
  "  for entry in entries do\n" ++
  "    unless ← entry.path.isDir do continue\n" ++
  "    let files := (← entry.path.readDir).qsort (fun a b => a.fileName < b.fileName)\n" ++
  "    for file in files do\n" ++
  "      if file.fileName.endsWith \".olean\" then\n" ++
  "        let stem := (file.fileName.dropEnd 6).toString\n" ++
  "        if stem.isEmpty then continue\n" ++
  "        try\n" ++
  "          Lean.initSearchPath sysroot [entry.path]\n" ++
  "          let env ← Lean.importModules #[{ module := Lean.Name.mkSimple stem }] {}\n" ++
  "          if let some cfg ← (Lake.LakefileConfig.loadFromEnv env {}).toBaseIO then\n" ++
  "            let row : Lean.Json := Lean.Json.arr #[\n" ++
  "              Lean.Json.str entry.fileName,\n" ++
  "              Lean.Json.str stem,\n" ++
  "              Lean.Json.str (cfg.pkgDecl.baseName.toString (escape := false)),\n" ++
  "              Lean.Json.str cfg.pkgDecl.config.buildDir.toString,\n" ++
  "              Lean.Json.str cfg.pkgDecl.config.leanLibDir.toString\n" ++
  "            ]\n" ++
  "            IO.println row.compress\n" ++
  "        catch _ =>\n" ++
  "          pure ()\n" ++
  "#eval readCompiled\n"

private def manifestPackageDirs (wsRoot : System.FilePath) :
    IO (Std.HashMap String System.FilePath) := do
  let mut dirs : Std.HashMap String System.FilePath := {}
  try
    let some manifest ← Lake.Manifest.load? (wsRoot / "lake-manifest.json")
      | return dirs
    let relPkgsDir := manifest.packagesDir?.getD (System.FilePath.mk ".lake" / "packages")
    dirs := dirs.insert (manifest.name.toString (escape := false)) wsRoot
    for entry in manifest.packages do
      let pkgDir :=
        match entry.src with
        | .path dir copy =>
            if copy then wsRoot / relPkgsDir / entry.dirName else wsRoot / dir
        | .git _ _ _ subDir? =>
            let gitDir := wsRoot / relPkgsDir / entry.dirName
            match subDir? with
            | some subDir => gitDir / subDir
            | none => gitDir
      dirs := dirs.insert (entry.name.toString (escape := false)) pkgDir
    return dirs
  catch _ =>
    return dirs

private def compiledConfigIsActive (pkgDir : System.FilePath) (stem : String) : IO Bool := do
  if ← (pkgDir / s!"{stem}.lean").pathExists then
    return true
  if stem == "lakefile" then
    return false
  return !(← (pkgDir / "lakefile.toml").pathExists)

/-- Read compiled `.lake/config/<idx>/*.olean` files in an isolated read-only child
process so parent `Lean.searchPathRef` is never mutated and stale Lean config files
never cause writes or lock files inside the workspace. -/
private def loadCompiledLakeConfigLeanLibDirs (wsDir : System.FilePath) :
    IO (Array (System.FilePath × System.FilePath) × Bool) := do
  let cfgRoot := wsDir / ".lake" / "config"
  unless ← cfgRoot.isDir do
    return (#[], false)
  let some leanInstall ← Lake.findLeanInstall? | return (#[], false)
  let some lakeInstall ← findLakeInstallForLean leanInstall | return (#[], false)
  let lakeSharedLib := lakeInstall.sharedLib
  unless ← lakeSharedLib.pathExists do
    return (#[], false)
  let wsCanon ← try IO.FS.realPath wsDir catch _ => pure wsDir.normalize
  let pkgDirMap ← manifestPackageDirs wsCanon
  try
    let child ← IO.Process.spawn {
      cmd := leanInstall.lean.toString
      args := #[s!"--load-dynlib={lakeSharedLib}", "--stdin"]
      env := #[("VBP_LAKE_CONFIG_DIR", cfgRoot.toString)]
      stdin := .piped
      stdout := .piped
      stderr := .piped
    }
    let (stdin, child) ← child.takeStdin
    stdin.putStr readCompiledLakeConfigsScript
    stdin.flush
    let stdoutTask ← IO.asTask child.stdout.readToEnd Task.Priority.dedicated
    let stderrTask ← IO.asTask child.stderr.readToEnd Task.Priority.dedicated
    let exitCode ← child.wait
    let stdout := (← IO.ofExcept stdoutTask.get)
    let _ := stderrTask.get
    if exitCode != 0 then
      return (#[], false)
    let mut pairs : Array (System.FilePath × System.FilePath) := #[]
    let mut hasRoot := false
    for line in stdout.splitOn "\n" do
      let trimmed := line.trimAscii.toString
      if trimmed.isEmpty then continue
      match Lean.Json.parse trimmed with
      | .ok (.arr #[.str idx, .str stem, .str pkgName, .str rawBuildDir, .str rawLeanLibDir]) =>
          if idx == "0" then
            if ← compiledConfigIsActive wsCanon stem then
              if stem == "lakefile" then
                hasRoot := true
              let leanLibPath := (wsCanon / rawBuildDir) / (System.FilePath.mk rawLeanLibDir).normalize
              let leanLibCanon ← try IO.FS.realPath leanLibPath catch _ => pure leanLibPath.normalize
              pairs := pairs.push (wsCanon, leanLibCanon)
          else if let some pkgDir := pkgDirMap.get? pkgName then
            let dirCanon ← try IO.FS.realPath pkgDir catch _ => pure pkgDir.normalize
            if ← compiledConfigIsActive dirCanon stem then
              let leanLibPath := (dirCanon / rawBuildDir) / (System.FilePath.mk rawLeanLibDir).normalize
              let leanLibCanon ← try IO.FS.realPath leanLibPath catch _ => pure leanLibPath.normalize
              pairs := pairs.push (dirCanon, leanLibCanon)
      | _ => pure ()
    return (pairs, hasRoot)
  catch _ =>
    return (#[], false)

private def loadLakeWorkspaceLeanLibDirs (wsDir : System.FilePath) :
    IO (Array (System.FilePath × System.FilePath)) := do
  let (compiledPairs, hasRoot) ← loadCompiledLakeConfigLeanLibDirs wsDir
  if hasRoot then
    return compiledPairs
  let mut pairs := compiledPairs
  -- Match Lake's configuration-file precedence: `lakefile.lean` takes priority over `lakefile.toml`.
  let leanFile := wsDir / "lakefile.lean"
  if ← leanFile.pathExists then
    if let some pair ← loadUnbuiltLeanLakefileLeanLibDir? wsDir leanFile then
      pairs := pairs.push pair
    return pairs
  let tomlFile := wsDir / "lakefile.toml"
  if ← tomlFile.pathExists then
    if let some pair ← loadTomlLeanLibDir? wsDir tomlFile then
      pairs := pairs.push pair
  return pairs

private def cachedLakeWorkspaceLeanLibDirs (wsDir : System.FilePath) :
    IO (Array (System.FilePath × System.FilePath)) := do
  let key := pathKey wsDir
  if let some cached := (← stateRef.get).lakePackageBuildDirs[key]? then
    return cached
  let resolved ← loadLakeWorkspaceLeanLibDirs wsDir
  stateRef.modify fun state =>
    { state with lakePackageBuildDirs := state.lakePackageBuildDirs.insert key resolved }
  return resolved

private def isLakeWorkspaceDir (dir : System.FilePath) : IO Bool := do
  pure ((← (dir / "lakefile.toml").pathExists) ||
    (← (dir / "lakefile.lean").pathExists) ||
    (← (dir / ".lake" / "config").isDir))

private def nearestLakeWorkspaceDir? (start : System.FilePath)
    (stopAbove? : Option System.FilePath := none) : IO (Option System.FilePath) := do
  let mut cur ← try IO.FS.realPath start catch _ => pure start.normalize
  let stopCanon? ← match stopAbove? with
    | some stop => pure (some (← try IO.FS.realPath stop catch _ => pure stop.normalize))
    | none => pure none
  while true do
    if let some stopCanon := stopCanon? then
      if cur != stopCanon && (relativeWithinRoot? stopCanon stopCanon cur).isNone then
        return none
    if ← isLakeWorkspaceDir cur then
      return some cur
    if let some stopCanon := stopCanon? then
      if cur == stopCanon then
        return none
    match cur.parent with
    | some parent =>
        if parent == cur then return none
        cur := parent
    | none => return none
  return none

private def findLakePkgForLibDir? (srcPath : Lean.SearchPath)
    (libDir : System.FilePath) : IO (Option (Option System.FilePath)) := do
  let libDirCanon ← try IO.FS.realPath libDir catch _ => pure libDir.normalize
  let mut pkgDirs : Array System.FilePath := #[]
  let mut seenPkgDirs : Std.HashSet String := {}
  let addPkgDir (pkgDirs : Array System.FilePath) (seen : Std.HashSet String)
      (pkgDir : System.FilePath) : Array System.FilePath × Std.HashSet String :=
    let key := pkgDir.toString
    if seen.contains key then (pkgDirs, seen)
    else (pkgDirs.push pkgDir, seen.insert key)
  for start in srcPath do
    if let some pkgDir ← nearestLakeWorkspaceDir? start then
      (pkgDirs, seenPkgDirs) := addPkgDir pkgDirs seenPkgDirs pkgDir
  let cwd ← IO.currentDir
  let cwdCanon ← try IO.FS.realPath cwd catch _ => pure cwd.normalize
  if let some cwdPkg ← nearestLakeWorkspaceDir? cwdCanon then
    (pkgDirs, seenPkgDirs) := addPkgDir pkgDirs seenPkgDirs cwdPkg
  if pkgDirs.isEmpty then
    if libDirCanon == cwdCanon || (relativeWithinRoot? cwdCanon cwdCanon libDirCanon).isSome then
      if let some pkgDir ← nearestLakeWorkspaceDir? libDirCanon (some cwdCanon) then
        (pkgDirs, seenPkgDirs) := addPkgDir pkgDirs seenPkgDirs pkgDir
  let mut matched : Array System.FilePath := #[]
  let mut matchedKeys : Std.HashSet String := {}
  for pkgDir in pkgDirs do
    for (pkgDirCanon, pkgLeanLibCanon) in ← cachedLakeWorkspaceLeanLibDirs pkgDir do
      if pkgLeanLibCanon == libDirCanon then
        let pkgKey := pkgDirCanon.toString
        if !matchedKeys.contains pkgKey then
          matched := matched.push pkgDirCanon
          matchedKeys := matchedKeys.insert pkgKey
  if matched.size == 1 then
    return some (some matched[0]!)
  if matched.size > 1 then
    return some none
  return none

private def cachedActiveToolchain? : IO (Option (System.FilePath × System.FilePath)) := do
  if let some cached := (← stateRef.get).activeToolchain? then
    return cached
  let resolved ← match ← Lake.findLeanInstall? with
    | none => pure none
    | some leanInstall =>
        let sysrootCanon ←
          try IO.FS.realPath leanInstall.sysroot catch _ => pure leanInstall.sysroot.normalize
        let leanLibCanon ←
          try IO.FS.realPath leanInstall.leanLibDir catch _ => pure leanInstall.leanLibDir.normalize
        pure (some (sysrootCanon, leanLibCanon))
  stateRef.modify fun state => { state with activeToolchain? := some resolved }
  return resolved

private def activeToolchainRootForLibDir? (libDir : System.FilePath) : IO (Option System.FilePath) := do
  let some (sysrootCanon, leanLibCanon) ← cachedActiveToolchain? | return none
  let libDirCanon ← try IO.FS.realPath libDir catch _ => pure libDir.normalize
  if libDirCanon == leanLibCanon || (relativeWithinRoot? sysrootCanon sysrootCanon libDirCanon).isSome then
    return some sysrootCanon
  return none

/-- Derive the owning package or toolchain root from an existing `.olean` path, preserving
the three-state distinction: `some (some root)` for a unique verified owner root,
`some none` when ownership is ambiguous across multiple packages sharing a custom Lean
library directory, and `none` when no `.olean` ownership evidence applies. -/
def resolveOwnerFromOLean? (srcPath : Lean.SearchPath) (oleanPath : System.FilePath)
    (moduleName : Name) (includeRawDir : Bool := true) :
    IO (Option (Option System.FilePath)) := do
  let oleanSuffix :=
    (Lean.modToFilePath (System.FilePath.mk "") moduleName "olean").components.filter (!·.isEmpty)
  if oleanSuffix.isEmpty then
    return none
  let some libDir := stripTrailingPathComponents oleanPath oleanSuffix
    | return none
  if let some pkgRoot := stripTrailingPathComponents libDir [".lake", "build", "lib", "lean"] then
    return some (some pkgRoot)
  if let some toolchainRoot ← activeToolchainRootForLibDir? libDir then
    return some (some toolchainRoot)
  match ← findLakePkgForLibDir? srcPath libDir with
  | some pkgRoot? => return some pkgRoot?
  | none =>
      if let some buildRoot := stripTrailingPathComponents libDir ["lib", "lean"] then
        return some (some buildRoot)
      if includeRawDir then
        return some (some libDir)
      return none

/-- Derive the owning package or toolchain root from an existing `.olean` path:
`<pkgRoot>/.lake/build/lib/lean/<mod>.olean`, a Lake package whose evaluated `buildDir`
matches `<buildRoot>/lib/lean/<mod>.olean`, `<toolchain>/lib/lean/<mod>.olean`, or
(when `includeRawDir := true`) a direct `<dir>/<mod>.olean` entry on `LEAN_PATH`.
Content-addressed cache paths or ambiguous custom build directories return `none`. -/
def resolveOwnerRootFromOLean? (srcPath : Lean.SearchPath) (oleanPath : System.FilePath)
    (moduleName : Name) (includeRawDir : Bool := true) : IO (Option System.FilePath) := do
  return (← resolveOwnerFromOLean? srcPath oleanPath moduleName includeRawDir).join

private def hasTrailingPathSuffix (path : System.FilePath) (suffix : List String) : Bool :=
  let (_, comps) := normalizePathComponents path
  if comps.length < suffix.length then
    false
  else
    comps.drop (comps.length - suffix.length) == suffix

private def isExistingFile (path : System.FilePath) : IO Bool := do
  pure ((← path.pathExists) && !(← path.isDir))

private def appendUniqueCanonFile (acc : Array System.FilePath) (seen : Std.HashSet String)
    (path : System.FilePath) : IO (Array System.FilePath × Std.HashSet String) := do
  let canon ← try IO.FS.realPath path catch _ => pure path.normalize
  let key := canon.toString
  if seen.contains key then
    return (acc, seen)
  else
    return (acc.push canon, seen.insert key)

private def existingSrcPathCandidates (srcPath : Lean.SearchPath) (moduleName : Name) :
    IO (Array System.FilePath) := do
  let mut candidates : Array System.FilePath := #[]
  let mut seen : Std.HashSet String := {}
  for dir in srcPath do
    let cand := Lean.modToFilePath dir moduleName "lean"
    if ← isExistingFile cand then
      (candidates, seen) ← appendUniqueCanonFile candidates seen cand
  return candidates

private def existingOLean? (moduleName : Name) : IO (Option System.FilePath) := do
  for dir in (← Lean.searchPathRef.get) do
    let cand := Lean.modToFilePath dir moduleName "olean"
    if ← isExistingFile cand then
      return some cand
  return none

/-- Resolve a module's recorded relative source path to its verified canonical source file
using an explicit source search path. When an existing `.olean` file identifies the owning
package/root for `moduleName`, configured source roots inside that owner root take
precedence and only verified existing files inside that owner root are accepted. Without
an existing `.olean`, returns `some` only when an existing candidate is unambiguous across
`srcPath` and `cwd`. -/
def resolveOwnedModuleSourceFileWith? (srcPath : Lean.SearchPath) (moduleName : Name)
    (relPath : System.FilePath) : IO (Option System.FilePath) := do
  if moduleName.isAnonymous then
    return none
  let olean? ← existingOLean? moduleName
  let ownerState ← match olean? with
    | some oleanPath => resolveOwnerFromOLean? srcPath oleanPath moduleName
    | none => pure none
  match ownerState with
  | some none => return none
  | some (some ownerRoot) =>
    let ownerCanon ← try IO.FS.realPath ownerRoot catch _ => pure ownerRoot.normalize
    let srcCandidates :=
      (← existingSrcPathCandidates srcPath moduleName).filter (isDirectDescendant ownerCanon)
    if srcCandidates.size == 1 then
      return some srcCandidates[0]!
    if srcCandidates.size > 1 then
      return none
    let mut fallback : Array System.FilePath := #[]
    let mut seen : Std.HashSet String := {}
    let cand := ownerRoot / relPath
    if ← isExistingFile cand then
      let candCanon ← try IO.FS.realPath cand catch _ => pure cand.normalize
      if isDirectDescendant ownerCanon candCanon then
        (fallback, seen) ← appendUniqueCanonFile fallback seen candCanon
    let modCand := Lean.modToFilePath ownerRoot moduleName "lean"
    if ← isExistingFile modCand then
      let modCanon ← try IO.FS.realPath modCand catch _ => pure modCand.normalize
      if isDirectDescendant ownerCanon modCanon then
        (fallback, seen) ← appendUniqueCanonFile fallback seen modCanon
    if fallback.size == 1 then
      return some fallback[0]!
    return none
  | none =>
  let mut candidates ← existingSrcPathCandidates srcPath moduleName
  let mut seen : Std.HashSet String :=
    candidates.foldl (fun acc p => acc.insert p.toString) {}
  let modSuffix :=
    (Lean.modToFilePath (System.FilePath.mk "") moduleName "lean").components.filter (!·.isEmpty)
  let cwd ← IO.currentDir
  let cwdCanon ← try IO.FS.realPath cwd catch _ => pure cwd.normalize
  let cand := cwd / relPath
  if (← isExistingFile cand) && !modSuffix.isEmpty && hasTrailingPathSuffix relPath modSuffix then
    let candCanon ← try IO.FS.realPath cand catch _ => pure cand.normalize
    if isDirectDescendant cwdCanon candCanon then
      (candidates, seen) ← appendUniqueCanonFile candidates seen candCanon
  let localMod := Lean.modToFilePath cwd moduleName "lean"
  if ← isExistingFile localMod then
    let localCanon ← try IO.FS.realPath localMod catch _ => pure localMod.normalize
    if isDirectDescendant cwdCanon localCanon then
      (candidates, seen) ← appendUniqueCanonFile candidates seen localCanon
  if candidates.size == 1 then
    return some candidates[0]!
  return none

/-- Resolve a module's recorded relative source path to its verified canonical source file.
When a materialized `.olean` identifies the owning package/root for `moduleName`, only
existing files verified inside that owner root are accepted (never falling back to an
unrelated same-named file in `LEAN_SRC_PATH` or the current workspace). -/
def resolveOwnedModuleSourceFile? (moduleName : Name) (relPath : System.FilePath) :
    IO (Option System.FilePath) := do
  resolveOwnedModuleSourceFileWith? (← Lean.getSrcSearchPath) moduleName relPath

/-- Portable module-relative `.lean` path (e.g. `Init/Prelude.lean`) for a non-anonymous
module name, using forward slashes with no leading separator. -/
def moduleRelativeLeanPath? (moduleName : Name) : Option String :=
  if moduleName.isAnonymous then
    none
  else
    let (_, comps) :=
      normalizePathComponents (Lean.modToFilePath (System.FilePath.mk "") moduleName "lean")
    if comps.isEmpty || comps.any (· == "..") then
      none
    else
      some (String.intercalate "/" comps)

/-- Portable module-relative `.lean` path when `filePath` ends with `moduleName`'s module
path components (for example when compiling a file outside `cwd` via `lean --root=...`). -/
def moduleRelativeSourcePath? (moduleName : Name) (filePath : System.FilePath) : Option String := do
  let rel ← moduleRelativeLeanPath? moduleName
  guard (hasTrailingPathSuffix filePath (rel.splitOn "/"))
  return rel

/-- A verified toolchain source can be displayed relative to its module root
without exposing the local installation path. -/
def toolchainSourcePath? (moduleName : Name) (sourcePath : System.FilePath) : IO (Option String) := do
  let some (sysroot, _) ← cachedActiveToolchain? | return none
  unless isDirectDescendant sysroot sourcePath do return none
  return moduleRelativeSourcePath? moduleName sourcePath

/-- Convert `target` into a portable relative path with forward slashes for capture and
manifest metadata, returning `none` when an absolute path lies outside `workspaceRoot`,
outside `workspaceRoot`'s Git repository, and outside this workspace's `.lake/packages/`. -/
def relativizeWorkspacePath? (workspaceRoot target : System.FilePath) : IO (Option String) := do
  let raw := target.toString.trimAscii.toString
  if raw.isEmpty then
    return none
  if raw.toLower.startsWith "file:" then
    return none
  let wsCanon ← try IO.FS.realPath workspaceRoot catch _ => pure workspaceRoot
  let targetPath ←
    if isHostAbsoluteOrFileUri raw then
      pure target
    else
      let joined := wsCanon / raw
      if ← joined.pathExists then
        pure joined
      else
        let (_, comps) := normalizePathComponents target
        match comps with
        | [] => return none
        | ".." :: _ => pure (wsCanon / String.intercalate "/" comps)
        | _ => return some (String.intercalate "/" comps)
  let targetCanon ← try IO.FS.realPath targetPath catch _ => pure targetPath
  if let some rel := relativeWithinRoot? wsCanon wsCanon targetCanon then
    return some rel
  if let some wsGit ← cachedGitRoot? wsCanon (Git.toplevelAt? wsCanon) then
    let wsGitCanon ← try IO.FS.realPath wsGit catch _ => pure wsGit
    if let some rel := relativeWithinRoot? wsGitCanon wsCanon targetCanon then
      return some rel
  verifiedLakePackagesSuffix? wsCanon targetPath targetCanon

/-- Re-resolve a module's recorded relative path into a consumer-workspace-relative path,
returning `none` if the module's owning source file cannot be verified or lies outside
the consumer workspace, Git repository, and `.lake/packages/`. -/
def reconcileModuleRelativePath? (workspaceRoot : System.FilePath) (moduleName : Name)
    (relPath : String) : IO (Option String) := do
  let some absPath ← resolveOwnedModuleSourceFile? moduleName (System.FilePath.mk relPath)
    | return none
  relativizeWorkspacePath? workspaceRoot absPath

end Informal.RuntimeCache
