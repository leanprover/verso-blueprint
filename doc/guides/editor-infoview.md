# Editor Infoview Graph and Previews

Back to [Blueprint Manual](../MANUAL.md) · [Documentation Index](../README.md).

## Editor Infoview Graph

Importing `VersoBlueprint` registers a single collapsible Blueprint panel
in the Lean Infoview. A `#doc (Manual)` chapter opens in **Preview**. When
there are graph nodes, notes or warnings, you can also choose **Graph** to
explore dependencies or **Split** to keep both views visible. Split puts the
graph below the chapter in a narrow Infoview and beside it in a wide one.

The Infoview remembers the selected view and whether you collapsed the panel
across file switches. With the selector focused, use ← or → to change views,
Home to select Preview, or End to select Graph. In ordinary Lean files a
statement and its graph appear together.

Moving the cursor inside an informal Blueprint
block or a declaration marked with `@[blueprint]` highlights the corresponding
node. Small graphs fit the whole neighborhood in the panel. Larger graphs
center on the focused node. Click a node with a live or generated source
location to reveal its source in the editor. If the node belongs to this file
and its block is in the current chapter, the panel also focuses the block.
Graph switches to Preview for this jump. Split keeps both views visible.
You can maximize the graph or collapse the panel to release the graph
display. A collapsed panel hides the node
count and skips graph rendering. In ordinary Lean files it checks for graph
content after edits so the panel can appear or disappear without reopening
the file. A chapter without graph content shows just the preview.

The graph follows the VS Code color theme, including both high-contrast
themes. Switching themes recolors the current view without requesting a new
graph or resetting the zoom. The Infoview colors nodes by their Blueprint
status even when the generated site uses custom node colors. Expand **Legend**
below the graph to read the shapes, statement borders, proof fills and dependency arrows. Dotted arrows
indicate proof-only dependencies. Dashed arrows indicate a statement dependency
from a definition, and heavier lines indicate both statement and proof uses.

The Lean/VIR panel ships with the package. The Infoview loads it on demand
from the Lean server, without a separate frontend build. Set
`set_option verso.blueprint.widget false` (or configure it in `leanOptions`) to
disable the panel and skip graph capture and widget resource loading.

By default the panel shows the directed 2-hop neighborhood of the focused node.
Moving into whitespace keeps the last focus. If that node disappears, the panel
falls back to the current file's nodes, just as it does before the first focus.
Choose a radius (`1`, `2`, or `3`) and a direction (`Both`, `Uses ↑` for
prerequisites, or `Used by ↓` for dependents). Following a prerequisite does
not bring in its unrelated dependents. Choose `All` to see the entire graph,
including disconnected components.

Moving the cursor calls a lightweight local lookup (`BlueprintGraph.cursorInfo`).
The panel reuses a completed or pending graph request while the document version,
neighborhood and controls stay the same. During verification the previous graph
can remain visible, with source navigation paused. After a fatal Lean error,
fix the file or choose `Retry` to check the cursor again.

The document-level request (`BlueprintGraph.graphView`) checks the generated
manifest and caches the merged graph model. After running `lake exe vbp build`,
choose `↻` to check for new site data immediately. Reload is also available
when the panel shows a warning without a graph.

The panel uses live elaboration capture for the current module and its imports,
preferring live source locations for navigation, then supplements the graph
with generated data from `_out/site/html-multi/-verso-data/blueprint-manifest.json`
(falling back to `html-single` when present) for nodes outside the current
import closure. Run `lake exe vbp build` to refresh the generated site data
after changing the Blueprint. When the generated site contains zero or multiple
`blueprint_graph` blocks, the panel reconstructs the project-wide graph directly
from the manifest's `nodes`, `groups`, and `frontier.uses` catalog. If the
manifest is missing, a note explains how to supplement the live nodes.
Unreadable data produces a warning and leaves the live graph available.
In ordinary Lean files the panel stays hidden when there are no nodes,
notes, warnings or statement to show.

## Statement Preview

Place the cursor on a declaration marked with `@[blueprint]` or inside its
proof. The Infoview shows the statement above the dependency graph. For
example, move the cursor onto `evenZero` in this file.

```lean
import VersoBlueprint

open Informal

set_option verso.blueprint.project "Example"
set_option verso.blueprint.standardPolicy false
set_option doc.verso true

/-- Zero is twice a natural number. -/
@[blueprint "even_zero"]
theorem evenZero : ∃ n : Nat, 0 = n + n := ⟨0, rfl⟩
```

The preview uses the selected authored statement from the current file or
its imports. A verified adopted or own docstring can supply the statement
when no authored body takes precedence. An ambiguous choice stays unresolved.
A proof alone never supplies a statement. If only a generated statement
location is available, choose **Open statement** to visit it.

The heading shows the Blueprint label and the declarations attached to the
statement. Select a declaration with a known location to jump to its source.
While Lean checks an edit, the previous preview can stay visible with its
navigation disabled. Moving off the declaration clears the preview and leaves
the graph focused.

## Document Preview

Move into a `#doc (Manual)` chapter to read the whole page in the Lean
Infoview. The preview follows the cursor through headings and blocks.
Switching between Preview, Split and Graph keeps expanded proofs open.
Double-click a paragraph or heading to jump back to its source. With keyboard
focus in the preview, use the up and down arrow keys to select a block and
press Enter to jump. For nested content the jump selects the enclosing
top-level block. Double-clicking an included chapter's heading or body
jumps to the local `{include}` directive. Select a declaration name to
visit its Lean definition when available.

The preview shows live labels, proof headings, formulas, and Lean code.
It respects `verso.blueprint.foldProofBlocks`. An adjacent proof is headed
**Proof**. A detached proof names its target. The site build supplies final
numbering and expands build-time content such as summaries and bibliographies.

The previous page stays in place while Lean checks edits. Longer checks show
a status in the panel heading. Source navigation
resumes once the page and cursor refer to the same version of the file.
If Lean recovers a partial page,
the Infoview warns that content may be incomplete. Moving back to a marked
declaration before the chapter switches to Statement Preview. A local
`#docs` value does not take over the Infoview. Use
`set_option verso.blueprint.widget false` to disable the graph and both previews.
