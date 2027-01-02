/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public section
namespace Informal

/-- Resolved statement heading. The display label can be a document number or a
local override. The authored node identity stays with the enclosing block. -/
structure BlockHeading where
  caption : String
  displayLabel : String
  /-- Optional author-supplied short title shown beside the numbered heading. -/
  authoredTitle? : Option String := none
deriving Inhabited, Repr

/-- Plain text for surfaces that name a statement, including proofs and code panels.
Deliberately omits `authoredTitle?` so `"Theorem 1.3"` stays stable. -/
def BlockHeading.title (heading : BlockHeading) : String :=
  if heading.displayLabel.isEmpty then heading.caption
  else if heading.caption.isEmpty then heading.displayLabel
  else s!"{heading.caption} {heading.displayLabel}"

end Informal
