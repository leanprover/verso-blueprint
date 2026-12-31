/-
Copyright (c) 2025 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias, David Thrane Christiansen
-/

module

-- Default Blueprint library import for user chapters and formalization modules:
-- re-exports authoring directives/attributes plus the Infoview widget without
-- pulling in site HTML/TeX renderers or page browser assets.
--
-- Batch chapters that want zero widget rebuilds may `import VersoBlueprint.Authoring`.
-- Site entry points (`<Lib>/Site.lean`) `import VersoBlueprint.Site`.

public import VersoBlueprint.Authoring
public import VersoBlueprint.Widget

set_option doc.verso true
