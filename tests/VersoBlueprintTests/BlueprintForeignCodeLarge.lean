/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprint.Site

namespace Verso.VersoBlueprintTests.BlueprintForeignCodeLarge

open Verso Verso.Genre.Manual Informal

set_option doc.verso true
set_option verso.blueprint.project "ForeignCodeLarge"

#docs (Genre.Manual) largeTaggedForeignDoc "Multi-Line Tagged Foreign Code" :=
:::::::
:::definition "large.rust.block"
A multi-line Rosetta-tagged Rust foreign code block verifying line-start
origin projection and compiled module attribution.
:::

```rust "large.rust.block" (context := "large-rust") (key := "large-rust-block")
pub fn f000(x: u64) -> u64 { x + 0 }
pub fn f001(x: u64) -> u64 { x + 1 }
pub fn f002(x: u64) -> u64 { x + 2 }
pub fn f003(x: u64) -> u64 { x + 3 }
pub fn f004(x: u64) -> u64 { x + 4 }
pub fn f005(x: u64) -> u64 { x + 5 }
pub fn f006(x: u64) -> u64 { x + 6 }
pub fn f007(x: u64) -> u64 { x + 7 }
pub fn f008(x: u64) -> u64 { x + 8 }
pub fn f009(x: u64) -> u64 { x + 9 }
pub fn f010(x: u64) -> u64 { x + 10 }
pub fn f011(x: u64) -> u64 { x + 11 }
pub fn f012(x: u64) -> u64 { x + 12 }
pub fn f013(x: u64) -> u64 { x + 13 }
pub fn f014(x: u64) -> u64 { x + 14 }
pub fn f015(x: u64) -> u64 { x + 15 }
pub fn f016(x: u64) -> u64 { x + 16 }
pub fn f017(x: u64) -> u64 { x + 17 }
pub fn f018(x: u64) -> u64 { x + 18 }
pub fn f019(x: u64) -> u64 { x + 19 }
pub fn f020(x: u64) -> u64 { x + 20 }
pub fn f021(x: u64) -> u64 { x + 21 }
pub fn f022(x: u64) -> u64 { x + 22 }
pub fn f023(x: u64) -> u64 { x + 23 }
pub fn f024(x: u64) -> u64 { x + 24 }
pub fn f025(x: u64) -> u64 { x + 25 }
pub fn f026(x: u64) -> u64 { x + 26 }
pub fn f027(x: u64) -> u64 { x + 27 }
pub fn f028(x: u64) -> u64 { x + 28 }
pub fn f029(x: u64) -> u64 { x + 29 }
pub fn f030(x: u64) -> u64 { x + 30 }
pub fn f031(x: u64) -> u64 { x + 31 }
```
:::::::

private partial def findForeignCode (blk : Verso.Doc.Block Verso.Genre.Manual) :
    Option ForeignCode.InlineCodeData :=
  match blk with
  | .other container children =>
    if container.name == ``Informal.Block.informalForeignCode then
      (Lean.fromJson? (α := ForeignCode.InlineCodeData) container.data).toOption
    else
      children.findSome? findForeignCode
  | .concat children => children.findSome? findForeignCode
  | _ => none

/-- info: true -/
#guard_msgs in
#eval! do
  let part : Verso.Doc.Part Verso.Genre.Manual := largeTaggedForeignDoc.toPart
  let some cdata := part.content.findSome? findForeignCode | return false
  let some target := cdata.rosetta? | return false
  let resolver : VersoRosetta.SourceResolver := fun _ => .ok "file:///large.lean"
  let .ok reqs := Informal.RosettaReplay.collectRosettaRequests resolver part | return false
  let #[req] := reqs | return false
  let origins := req.origins
  -- 32 code lines + trailing empty line after final newline = 33 origins
  let ascending := (List.range (origins.size - 1)).all fun i =>
    origins[i]!.line + 1 == origins[i + 1]!.line && origins[i]!.character == 0
  pure <| target.context == "large-rust" &&
    target.key == VersoRosetta.requestKey "large-rust" "large-rust-block" &&
    target.source?.map VersoRosetta.AuthoredSource.module == some `VersoBlueprintTests.BlueprintForeignCodeLarge &&
    origins.size == 33 &&
    origins[0]!.line == 24 &&
    origins.back!.line == 56 &&
    ascending

end Verso.VersoBlueprintTests.BlueprintForeignCodeLarge
