/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Authoring

open Lean Informal

namespace Verso.VersoBlueprintTests.BlueprintLakeLayout

private def ensure (ok : Bool) (msg : String) : IO Unit :=
  if ok then pure () else throw (IO.userError msg)

private def awaitAll (tasks : Array (Task (Except IO.Error Unit))) : IO Unit := do
  let mut firstError : Option IO.Error := none
  for task in tasks do
    match task.get with
    | .ok () => pure ()
    | .error err =>
      if firstError.isNone then
        firstError := some err
  if let some err := firstError then
    throw err

/-
Lake layout, `-K` config options, consumer-supplied dependency `buildDir`s,
explicit `-f` configs, custom `leanLibDir`, fast toolchain lookup, and
read-only / concurrency isolation checks for `SourceResolution`.

Independent temp-project `lake build` fixtures run concurrently via `IO.asTask`
while all `Lean.searchPathRef` / `RuntimeCache` assertions execute sequentially.
-/
#eval show IO Unit from do
  let producerTmp : System.FilePath := "/tmp" / s!"vbp-lake-layout-test-{← IO.monoNanosNow}"
  let savedSearchPath ← Lean.searchPathRef.get
  try
    -- Prepare fixture paths for the 6 independent Phase-1 `lake build` projects.
    let r9KPkg := producerTmp / "r9-kopt-pkg"
    let r9KSrc := r9KPkg / "src"
    let r9KFile := r9KSrc / "R9KMod.lean"

    let r10Prod := producerTmp / "r10-prod"
    let r10Cons := producerTmp / "r10-cons"
    let r10ProdSrc := r10Prod / "src"
    let r10ConsSrc := r10Cons / "src"
    let r10ProdFile := r10ProdSrc / "R10Mod.lean"

    let r11SwitchPkg := producerTmp / "r11-switch-pkg"
    let r11SwitchSrc := r11SwitchPkg / "src"
    let r11SwitchFile := r11SwitchSrc / "R11Switch.lean"

    let r11GitSrcRepo := producerTmp / "r11-git-repo"
    let r11CopySrcPkg := producerTmp / "r11-copy-src"
    let r11Cons := producerTmp / "r11-cons"

    let r12RelPkg := producerTmp / "r12-release-pkg"
    let r12RelSrc := r12RelPkg / "src"
    let r12RelFile := r12RelSrc / "R12RelMod.lean"

    let r12LibPkg := producerTmp / "r12-libdir-pkg"
    let r12LibSrc := r12LibPkg / "src"
    let r12LibFile := r12LibSrc / "R12LibMod.lean"

    -- Phase 1: run all 6 independent temp-project `lake build` subprocesses concurrently.
    let tR9K ← IO.asTask (prio := .dedicated) do
      IO.FS.createDirAll r9KSrc
      IO.FS.writeFile r9KFile "def r9KVal : Nat := 1\n"
      IO.FS.writeFile (r9KPkg / "lakefile.lean") <|
        "import Lake\nopen Lake DSL\n" ++
        "package r9k where\n" ++
        "  buildDir := match get_config? output with\n" ++
        "    | some d => __dir__ / d\n" ++
        "    | none => __dir__ / \".default\"\n" ++
        "@[default_target]\nlean_lib R9KMod where\n  srcDir := \"src\"\n"
      let out ← IO.Process.output {
        cmd := "lake"
        args := #["-d", r9KPkg.toString, "-Koutput=.kcustom", "build"]
      }
      ensure (out.exitCode == 0) s!"Expected lake -Koutput=.kcustom build to succeed: {out.stderr}"

    let tR10 ← IO.asTask (prio := .dedicated) do
      IO.FS.createDirAll r10ProdSrc
      IO.FS.createDirAll r10ConsSrc
      IO.FS.writeFile r10ProdFile "def r10Val : Nat := 1\n"
      IO.FS.writeFile (r10Prod / "lakefile.lean") <|
        "import Lake\nopen Lake DSL\n" ++
        "package r10prod where\n" ++
        "  buildDir := match get_config? output with\n" ++
        "    | some d => __dir__ / d\n" ++
        "    | none => __dir__ / \".default\"\n" ++
        "@[default_target]\nlean_lib R10Mod where\n  srcDir := \"src\"\n"
      IO.FS.writeFile (r10ConsSrc / "R10Cons.lean") "import R10Mod\ndef r10ConsVal := r10Val\n"
      IO.FS.writeFile (r10Cons / "lakefile.lean") <|
        "import Lake\nopen Lake DSL\n" ++
        "package r10cons where\n" ++
        s!"require r10prod from \"{r10Prod}\" with NameMap.empty.insert `output \".fromconsumer\"\n" ++
        "@[default_target]\nlean_lib R10Cons where\n  srcDir := \"src\"\n"
      let out ← IO.Process.output {
        cmd := "lake"
        args := #["-d", r10Cons.toString, "build"]
      }
      ensure (out.exitCode == 0) s!"Expected two-package lake build to succeed: {out.stderr}"

    let tR11Old ← IO.asTask (prio := .dedicated) do
      IO.FS.createDirAll r11SwitchSrc
      IO.FS.writeFile r11SwitchFile "def r11SwitchVal : Nat := 1\n"
      IO.FS.writeFile (r11SwitchPkg / "lakefile.lean") <|
        "import Lake\nopen Lake DSL\npackage r11switch where\n  buildDir := \".old-lean-build\"\n" ++
        "@[default_target]\nlean_lib R11Switch where\n  srcDir := \"src\"\n"
      let out ← IO.Process.output { cmd := "lake", args := #["-d", r11SwitchPkg.toString, "build"] }
      ensure (out.exitCode == 0) s!"Expected initial lean build to succeed: {out.stderr}"

    let tR11Cons ← IO.asTask (prio := .dedicated) do
      IO.FS.createDirAll (r11GitSrcRepo / "src")
      IO.FS.createDirAll (r11CopySrcPkg / "src")
      IO.FS.createDirAll (r11Cons / "src")
      IO.FS.writeFile (r11GitSrcRepo / "src" / "R11GitMod.lean") "def r11GitVal : Nat := 1\n"
      IO.FS.writeFile (r11GitSrcRepo / "lakefile.lean") <|
        "import Lake\nopen Lake DSL\npackage «dep-hyphen» where\n" ++
        "  buildDir := match get_config? output with\n" ++
        "    | some d => __dir__ / d\n" ++
        "    | none => __dir__ / \".default\"\n" ++
        "@[default_target]\nlean_lib R11GitMod where\n  srcDir := \"src\"\n"
      let _ ← IO.Process.output { cmd := "git", args := #["-C", r11GitSrcRepo.toString, "init", "-q", "-b", "main"] }
      let _ ← IO.Process.output { cmd := "git", args := #["-C", r11GitSrcRepo.toString, "config", "user.email", "test@example.invalid"] }
      let _ ← IO.Process.output { cmd := "git", args := #["-C", r11GitSrcRepo.toString, "config", "user.name", "Test"] }
      let _ ← IO.Process.output { cmd := "git", args := #["-C", r11GitSrcRepo.toString, "add", "."] }
      let r11Commit ← IO.Process.output {
        cmd := "git", args := #["-C", r11GitSrcRepo.toString, "commit", "--no-gpg-sign", "-qm", "init"]
      }
      ensure (r11Commit.exitCode == 0) s!"Expected git commit for r11 fixture to succeed: {r11Commit.stderr}"
      IO.FS.writeFile (r11CopySrcPkg / "src" / "R11CopyMod.lean") "def r11CopyVal : Nat := 2\n"
      IO.FS.writeFile (r11CopySrcPkg / "lakefile.lean") <|
        "import Lake\nopen Lake DSL\npackage r11copy where\n" ++
        "  buildDir := match get_config? output with\n" ++
        "    | some d => __dir__ / d\n" ++
        "    | none => __dir__ / \".default\"\n" ++
        "@[default_target]\nlean_lib R11CopyMod where\n  srcDir := \"src\"\n"
      IO.FS.writeFile (r11Cons / "src" / "R11Cons.lean") "import R11GitMod\nimport R11CopyMod\ndef r11All := r11GitVal + r11CopyVal\n"
      IO.FS.writeFile (r11Cons / "lakefile.toml") <|
        "name = \"r11cons\"\ndefaultTargets = [\"R11Cons\"]\n\n" ++
        "[[lean_lib]]\nname = \"R11Cons\"\nsrcDir = \"src\"\n\n" ++
        s!"[[require]]\nname = \"dep-hyphen\"\ngit = \"{r11GitSrcRepo}\"\nrev = \"main\"\noptions = \{ output = \".gitcustom\" }\n\n" ++
        s!"[[require]]\nname = \"r11copy\"\npath = \"{r11CopySrcPkg}\"\ncopy = true\noptions = \{ output = \".copycustom\" }\n"
      let out ← IO.Process.output { cmd := "lake", args := #["-d", r11Cons.toString, "build"] }
      ensure (out.exitCode == 0) s!"Expected r11 git+copy consumer build to succeed: {out.stderr}"

    let tR12Rel ← IO.asTask (prio := .dedicated) do
      IO.FS.createDirAll r12RelSrc
      IO.FS.writeFile r12RelFile "def r12RelVal : Nat := 1\n"
      IO.FS.writeFile (r12RelPkg / "release.lean") <|
        "import Lake\nopen Lake DSL\npackage r12rel where\n  buildDir := \".rel-build\"\n" ++
        "@[default_target]\nlean_lib R12RelMod where\n  srcDir := \"src\"\n"
      let out ← IO.Process.output {
        cmd := "lake", args := #["-d", r12RelPkg.toString, "-f", "release.lean", "build", "R12RelMod"]
      }
      ensure (out.exitCode == 0) s!"Expected lake -f release.lean build to succeed: {out.stderr}"

    let tR12Lib ← IO.asTask (prio := .dedicated) do
      IO.FS.createDirAll r12LibSrc
      IO.FS.writeFile r12LibFile "def r12LibVal : Nat := 1\n"
      IO.FS.writeFile (r12LibPkg / "lakefile.lean") <|
        "import Lake\nopen Lake DSL\npackage r12lib where\n  leanLibDir := \"lean-objects\"\n" ++
        "@[default_target]\nlean_lib R12LibMod where\n  srcDir := \"src\"\n"
      let out ← IO.Process.output {
        cmd := "lake", args := #["-d", r12LibPkg.toString, "build", "R12LibMod"]
      }
      ensure (out.exitCode == 0) s!"Expected custom leanLibDir build to succeed: {out.stderr}"

    -- Wait for every Phase-1 build task before inspecting artifacts or mutating `searchPathRef`.
    awaitAll #[tR9K, tR10, tR11Old, tR11Cons, tR12Rel, tR12Lib]

    -- Precedence: when both `lakefile.lean` and `lakefile.toml` exist with different `buildDir`s,
    -- match Lake by selecting `lakefile.lean`.
    let r9DualPkg := producerTmp / "r9-dual-pkg"
    let r9LeanBuildOleanDir := r9DualPkg / ".from-lean" / "lib" / "lean"
    let r9DualSrc := r9DualPkg / "src"
    let r9DualFile := r9DualSrc / "R9DualMod.lean"
    IO.FS.createDirAll r9LeanBuildOleanDir
    IO.FS.createDirAll r9DualSrc
    IO.FS.writeFile (r9DualPkg / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\npackage r9dual where\n  buildDir := __dir__ / \".from-lean\"\n"
    IO.FS.writeFile (r9DualPkg / "lakefile.toml") "name = \"r9dual\"\nbuildDir = \".from-toml\"\n"
    IO.FS.writeFile (r9LeanBuildOleanDir / "R9DualMod.olean") ""
    IO.FS.writeFile r9DualFile "-- dual lakefile test\n"
    Lean.searchPathRef.set (r9LeanBuildOleanDir :: savedSearchPath)
    let r9DualResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r9DualSrc] `R9DualMod "src/R9DualMod.lean"
    let expectedR9Dual ← IO.FS.realPath r9DualFile
    ensure (r9DualResolved? == some expectedR9Dual)
      s!"Expected lakefile.lean (__dir__) to take precedence over lakefile.toml: expected {expectedR9Dual}, got {repr r9DualResolved?}"

    -- Built package with `-Koutput=.kcustom` and `__dir__ / dir`: reusing compiled
    -- `.lake/config` preserves both `__dir__` and `-K` options.
    let r9KOleanDir := r9KPkg / ".kcustom" / "lib" / "lean"
    Lean.searchPathRef.set (r9KOleanDir :: savedSearchPath)
    let r9KResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r9KSrc] `R9KMod "src/R9KMod.lean"
    let expectedR9K ← IO.FS.realPath r9KFile
    ensure (r9KResolved? == some expectedR9K)
      s!"Expected lake -Koutput=.kcustom built package to resolve src/R9KMod.lean: expected {expectedR9K}, got {repr r9KResolved?}"
    -- Stale `lakefile.lean` after a standalone build must NOT rewrite `.lake/config/0/`
    -- or create a `.lock` file during a cold source lookup.
    let r9KCfg0 := r9KPkg / ".lake" / "config" / "0"
    let r9KOleanMetaBefore ← (r9KCfg0 / "lakefile.olean").metadata
    let r9KEntriesBefore := ((← r9KCfg0.readDir).map (·.fileName)).qsort (· < ·)
    IO.FS.writeFile (r9KPkg / "lakefile.lean") <|
      (← IO.FS.readFile (r9KPkg / "lakefile.lean")) ++ "\n-- stale comment\n"
    Informal.RuntimeCache.clear
    let r9KStaleResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r9KSrc] `R9KMod "src/R9KMod.lean"
    let r9KOleanMetaAfter ← (r9KCfg0 / "lakefile.olean").metadata
    let r9KEntriesAfter := ((← r9KCfg0.readDir).map (·.fileName)).qsort (· < ·)
    ensure (r9KStaleResolved? == some expectedR9K &&
        r9KOleanMetaBefore.modified == r9KOleanMetaAfter.modified &&
        r9KEntriesBefore == r9KEntriesAfter)
      s!"Expected cold lookup on stale lakefile.lean to stay read-only and preserve -K buildDir: resolved={repr r9KStaleResolved?}, entriesBefore={r9KEntriesBefore}, entriesAfter={r9KEntriesAfter}"

    -- Two-package consumer+dependency regression: consumer passes `output = ".fromconsumer"`
    -- to a local dependency, whose compiled config lives under `consumer/.lake/config/1/`.
    let r10ProdOleanDir := r10Prod / ".fromconsumer" / "lib" / "lean"
    Lean.searchPathRef.set (r10ProdOleanDir :: savedSearchPath)
    let r10Resolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r10ProdSrc, r10ConsSrc] `R10Mod "src/R10Mod.lean"
    let expectedR10 ← IO.FS.realPath r10ProdFile
    ensure (r10Resolved? == some expectedR10)
      s!"Expected consumer-supplied dependency option buildDir to resolve producer source: expected {expectedR10}, got {repr r10Resolved?}"

    -- Warm caches for `r11SwitchPkg` and `r12RelPkg` before their Phase-2 TOML builds.
    Lean.searchPathRef.set ((r11SwitchPkg / ".old-lean-build" / "lib" / "lean") :: savedSearchPath)
    let oldLocation ← SourceResolution.resolveOwnedModuleSourceFileWith?
      [r11SwitchSrc] `R11Switch "src/R11Switch.lean"
    ensure (oldLocation == some (← IO.FS.realPath r11SwitchFile))
      "Expected the original Lean config to resolve before the switch"

    Lean.searchPathRef.set ((r12RelPkg / ".rel-build" / "lib" / "lean") :: savedSearchPath)
    let r12RelResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r12RelSrc] `R12RelMod "src/R12RelMod.lean"
    let expectedR12Rel ← IO.FS.realPath r12RelFile
    ensure (r12RelResolved? == some expectedR12Rel)
      s!"Expected explicit -f release.lean config to resolve src/R12RelMod.lean: expected {expectedR12Rel}, got {repr r12RelResolved?}"

    -- Phase 2: run the two post-warmup TOML builds concurrently (`r11SwitchPkg` switch + `r12RelPkg` coexisting TOML).
    let tR11New ← IO.asTask (prio := .dedicated) do
      IO.FS.removeFile (r11SwitchPkg / "lakefile.lean")
      IO.FS.writeFile (r11SwitchPkg / "lakefile.toml") <|
        "name = \"r11switch\"\nbuildDir = \".new-toml-build\"\ndefaultTargets = [\"R11Switch\"]\n\n[[lean_lib]]\nname = \"R11Switch\"\nsrcDir = \"src\"\n"
      let out ← IO.Process.output { cmd := "lake", args := #["-d", r11SwitchPkg.toString, "build"] }
      ensure (out.exitCode == 0) s!"Expected switched toml build to succeed: {out.stderr}"

    let tR12Dev ← IO.asTask (prio := .dedicated) do
      IO.FS.writeFile (r12RelPkg / "lakefile.toml") <|
        "name = \"r12rel\"\nbuildDir = \".dev-build\"\ndefaultTargets = [\"R12RelMod\"]\n\n[[lean_lib]]\nname = \"R12RelMod\"\nsrcDir = \"src\"\n"
      let out ← IO.Process.output {
        cmd := "lake", args := #["-d", r12RelPkg.toString, "build", "R12RelMod"]
      }
      ensure (out.exitCode == 0) s!"Expected coexisting default lakefile.toml build to succeed: {out.stderr}"

    awaitAll #[tR11New, tR12Dev]

    -- Obsolete `.lake/config/0/lakefile.olean` after switching a package from `lakefile.lean`
    -- to `lakefile.toml` with a different `buildDir` must not override the active TOML config.
    ensure (← (r11SwitchPkg / ".lake" / "config" / "0" / "lakefile.olean").pathExists)
      "Expected obsolete .lake/config/0/lakefile.olean to remain after switching to lakefile.toml"
    Lean.searchPathRef.set ((r11SwitchPkg / ".new-toml-build" / "lib" / "lean") :: savedSearchPath)
    let r11SwitchResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r11SwitchSrc] `R11Switch "src/R11Switch.lean"
    let expectedR11Switch ← IO.FS.realPath r11SwitchFile
    ensure (r11SwitchResolved? == some expectedR11Switch)
      s!"Expected active lakefile.toml to override obsolete compiled lakefile.olean: expected {expectedR11Switch}, got {repr r11SwitchResolved?}"

    -- Hyphenated Git dependency (`dep-hyphen`) and copied path dependency (`copy = true`)
    -- with consumer-supplied buildDirs must resolve via Lake's PackageEntry `dirName` / `copy` rules.
    let r11GitMatDir := r11Cons / ".lake" / "packages" / "dep-hyphen"
    let r11CopyMatDir := r11Cons / ".lake" / "packages" / "r11copy"
    Lean.searchPathRef.set ((r11GitMatDir / ".gitcustom" / "lib" / "lean") ::
      (r11CopyMatDir / ".copycustom" / "lib" / "lean") :: savedSearchPath)
    let r11GitResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r11GitMatDir / "src", r11Cons / "src"] `R11GitMod "src/R11GitMod.lean"
    let expectedR11Git ← IO.FS.realPath (r11GitMatDir / "src" / "R11GitMod.lean")
    ensure (r11GitResolved? == some expectedR11Git)
      s!"Expected hyphenated git dep with consumer buildDir to resolve: expected {expectedR11Git}, got {repr r11GitResolved?}"
    let r11CopyResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r11CopyMatDir / "src", r11Cons / "src"] `R11CopyMod "src/R11CopyMod.lean"
    let expectedR11Copy ← IO.FS.realPath (r11CopyMatDir / "src" / "R11CopyMod.lean")
    ensure (r11CopyResolved? == some expectedR11Copy)
      s!"Expected copied path dep with consumer buildDir to resolve: expected {expectedR11Copy}, got {repr r11CopyResolved?}"

    -- Coexisting default `lakefile.toml` (`.dev-build`) alongside compiled `release.olean`
    -- must remain resolvable without clearing the cache.
    Lean.searchPathRef.set ((r12RelPkg / ".dev-build" / "lib" / "lean") :: savedSearchPath)
    let r12DevResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r12RelSrc] `R12RelMod "src/R12RelMod.lean"
    ensure (r12DevResolved? == some expectedR12Rel)
      s!"Expected default lakefile.toml (.dev-build) to resolve alongside release.olean: expected {expectedR12Rel}, got {repr r12DevResolved?}"

    -- Custom `leanLibDir := "lean-objects"`.
    Lean.searchPathRef.set ((r12LibPkg / ".lake" / "build" / "lean-objects") :: savedSearchPath)
    let r12LibResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r12LibSrc] `R12LibMod "src/R12LibMod.lean"
    let expectedR12Lib ← IO.FS.realPath r12LibFile
    ensure (r12LibResolved? == some expectedR12Lib)
      s!"Expected custom leanLibDir package to resolve src/R12LibMod.lean: expected {expectedR12Lib}, got {repr r12LibResolved?}"

    -- Cold active-toolchain lookup (`Init.Prelude`) must resolve via fast toolchain check
    -- without scanning workspace packages.
    Informal.RuntimeCache.clear
    Lean.searchPathRef.set savedSearchPath
    let t0 ← IO.monoMsNow
    let preludeResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFile? `Init.Prelude "Init/Prelude.lean"
    let elapsedMs := (← IO.monoMsNow) - t0
    ensure (preludeResolved?.isSome && elapsedMs < 2000)
      s!"Expected cold Init.Prelude toolchain lookup to resolve fast without workspace scan: resolved={repr preludeResolved?}, elapsedMs={elapsedMs}"
    let tWarm ← IO.monoMsNow
    for _ in [:100] do
      let _ ← Informal.SourceResolution.resolveOwnedModuleSourceFile? `Init.Prelude "Init/Prelude.lean"
    let warmElapsedMs := (← IO.monoMsNow) - tWarm
    ensure (warmElapsedMs < 500)
      s!"Expected 100 warm Init.Prelude lookups to reuse cached toolchain (<500ms), took {warmElapsedMs}ms"

    -- Unrelated ancestor `lakefile.lean` above child package must never be evaluated or
    -- have `.lake/` artifacts written into it, and cold `lakefile.lean` lookup must not
    -- mutate `Lean.searchPathRef` for concurrent tasks.
    let r8Parent := producerTmp / "r8-parent"
    let r8Child := r8Parent / "r8-child"
    let r8ChildBuildOleanDir := r8Parent / "r8-child-build" / "lib" / "lean"
    let r8ChildSrc := r8Child / "src"
    let r8ChildFile := r8ChildSrc / "R8ChildMod.lean"
    IO.FS.createDirAll r8ChildBuildOleanDir
    IO.FS.createDirAll r8ChildSrc
    IO.FS.writeFile (r8Parent / "lakefile.lean") "import Lake\n#error \"parent lakefile must not be evaluated\"\n"
    IO.FS.writeFile (r8Child / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\n" ++
      "def childOut : System.FilePath := \"../r8-child-build\"\n" ++
      "package r8child where\n  buildDir := childOut\n"
    IO.FS.writeFile (r8ChildBuildOleanDir / "R8ChildMod.olean") ""
    IO.FS.writeFile r8ChildFile "-- r8 child module\n"
    let pinnedSearchPath := r8ChildBuildOleanDir :: savedSearchPath
    Lean.searchPathRef.set pinnedSearchPath
    let stopFlag ← IO.mkRef false
    let observedMutation ← IO.mkRef false
    let watcher ← IO.asTask do
      while !(← stopFlag.get) do
        let cur ← Lean.searchPathRef.get
        if cur != pinnedSearchPath then
          observedMutation.set true
        IO.sleep 1
    let r8ChildResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r8ChildSrc] `R8ChildMod "src/R8ChildMod.lean"
    stopFlag.set true
    let _ := watcher.get
    let expectedR8Child ← IO.FS.realPath r8ChildFile
    ensure (r8ChildResolved? == some expectedR8Child)
      s!"Expected child package to resolve cleanly: expected {expectedR8Child}, got {repr r8ChildResolved?}"
    ensure (!(← observedMutation.get))
      "Cold lakefile.lean lookup mutated Lean.searchPathRef while concurrent task was running"
    ensure (!(← (r8Parent / ".lake").pathExists) && !(← (r8Child / ".lake").pathExists))
      "Cold lakefile.lean lookup wrote .lake artifacts into parent or child package directory"
  finally
    Lean.searchPathRef.set savedSearchPath
    try IO.FS.removeDirAll producerTmp catch _ => pure ()

end Verso.VersoBlueprintTests.BlueprintLakeLayout
