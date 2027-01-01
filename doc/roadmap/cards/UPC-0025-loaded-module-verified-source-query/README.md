# UPC-0025 Go to Definition opens the wrong source file

Status: open
Kind: bug
Priority: high
Origin: upstream-lean
Last reviewed: 2027-01-01
Owner: none
Issue: none linked
PR: none linked
Upstream timing: ready for maintainer triage on Lean 4.37.1
Removal target: standalone source discovery in `Source/Resolution.lean`, `LakeLayout.lean`, `LakeWorkspace/ReadConfig.lean` and the layout cache in `RuntimeCache.lean`
Related cards: UPC-0020, UPC-0023, UPC-0024

## Summary

Lean evaluates `witness` as `7`, yet Go to Definition opens a file where
`witness` is `99`. The same mismatch affects navigation from the import.
Lake selects the correct source in both library orders.

## Impact

A reader can inspect or edit an unrelated declaration at a plausible line,
even within one package. The compiler still loads the intended module.

## Roadmap Decision

Report the navigation bug against Lean with the reproduction below.
A fix should reuse Lake's source selection. A lookup available to the
elaborator would also let Blueprint retire its workarounds. An editor-only
fix would leave the standalone and build cases open.

## Reproduction Status

Reproduced on Lean 4.37.1 with stock Lake and the Lean language server,
both with materialized artifacts and with cache-in-place imports.
No Blueprint or third-party dependency is needed. In an empty directory run

```sh
echo leanprover/lean4:v4.37.1 > lean-toolchain
cat > lakefile.toml <<'EOF'
name = "SourceLookup"
[[lean_lib]]
name = "Peer"
srcDir = "other"
[[lean_lib]]
name = "Main"
srcDir = "src"
EOF
mkdir src other
printf 'module\npublic def witness : Nat := 7\n' > src/Main.lean
printf 'module\npublic def second : Nat := 11\n' > other/Peer.lean
printf 'module\npublic def witness : Nat := 99\n' > other/Main.lean
printf 'module\npublic def second : Nat := 98\n' > src/Peer.lean
printf 'import Main\nimport Peer\n#eval witness\n#eval second\n' > Trial.lean
lake lean Trial.lean
lake query +Main:lean +Peer:lean
```

Open `Trial.lean` in a fresh server and use Go to Definition on both names
and both imports. Repeat with the two library stanzas reversed. In all runs
the compiler and server evaluate the names to **7** and **11**. After
diagnostics and index loading, `textDocument/definition` returned the same
file for each declaration and its import.

| Files and library order | Target for `witness` | Target for `second` |
| --- | --- | --- |
| Without the two extra files (control) | `src/Main.lean` (7) | `other/Peer.lean` (11) |
| Both copies, Peer first | `other/Main.lean` (99) | `other/Peer.lean` (11) |
| Both copies, Main first | `src/Main.lean` (7) | `src/Peer.lean` (98) |

Lake's query returns `src/Main.lean` and `other/Peer.lean` in both orders.
No single order of the two directories gives both correct answers. The
missing step is to make the build's selection available inside Lean.
Starting a fresh Lake process for each navigation request would reread
the current workspace, which can differ from the loaded environment.

## Preliminary Analysis

Lake resolves each import against its owning library. `Lake.Module.leanFile`
uses that library's source directory. By contrast,
`Lean.Server.documentUriFromModule?` searches the flat path produced by
`Lake.Workspace.leanSrcPath`. The two libraries above own different modules
even though both directories contain both filenames.

In Lean 4.37.1, `ModuleArtifacts.lean?` exists, but
`ModuleSetup.importArts` carries `ImportArtifacts`, which only describes
compiled artifacts. A cached artifact path need not identify a source tree.
A possible upstream change is to pass the source selection with import setup
and make it available to the server and elaborator for the lifetime of that
environment. Keep absolute checkout paths out of portable compiled files.

## Scope Boundary

- Owns the association from a loaded module to the selected source in the
  active workspace. Checking whether local bytes match a Git commit belongs
  to the publisher of a pinned link.
- Does not own general external-consumer compatibility for cache-in-place
  artifact paths (`UPC-0020`), declaration docstring ranges (`UPC-0023`), or
  Verso Lean fence source mapping (`UPC-0024`).

## Expected Behavior

- Given the active environment and a loaded module, return its selected
  source. Go to Definition should follow the control row in both orders.
  If that file disappears, withhold the target instead of substituting a
  same-named file.
- Colliding module names across packages (for example, a project's `Main` vs. a
  dependency's `Main`) resolve unambiguously to the exact module that was loaded
  into the `Environment`, regardless of `LEAN_SRC_PATH` order, custom `srcDir`,
  or cache-in-place `.olean` storage.

## Evidence

- PR #779 (`5ae76f967`) uses the build workspace's selection for both custom
  and default sites. `tests/integration/check_default_site.py` covers a
  competing chapter, a path dependency and declaration movement on rebuild.
  `tests/VersoBlueprintTests/BlueprintWidget.lean` covers standalone lookup.
- PR #544 (`e7e11c8b`, *fix: anchor external module source lookup to olean
  package and selection range*): +482 / -29 lines in
  `src/VersoBlueprint/ExternalRefSnapshot.lean`, +23 / -5 lines in
  `src/VersoBlueprint/RuntimeCache.lean`, and +460 / -0 lines in
  `tests/VersoBlueprintTests/ExternalDeclRender.lean`.

## Current Workaround

- **Project builds.** The `vbp build` parent has the Lake workspace. It
  groups imported module names by the selected library source directory
  in a temporary `sources.json`. The Lean child reads it once. Capture
  resolves declarations and keeps the map for prose encountered during
  traversal. Inline panels reuse captured locations. `IO.FS.withTempDir`
  removes the file when the build ends. Neither the table nor its absolute
  directories are part of the site format.
- **Standalone callers.** Without that input, Blueprint uses materialized
  artifacts to narrow the search and withholds ambiguous locations.

Retire the standalone search once Lean exposes the loaded module's source
to those callers. Remove the wrapper file and its codec when capture can
obtain the same selection for cache-in-place imports and pass it through
rendering. Recheck both library orders, the missing-file case and the
default and custom site fixtures before deleting either workaround.
