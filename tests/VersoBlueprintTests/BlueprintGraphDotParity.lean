/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprintRuntime.GraphDot

open Lean
open Informal
open Informal.Graph
open VersoBlueprint.Runtime

namespace Verso.VersoBlueprintTests.BlueprintGraphDotParity

private def ensure (ok : Bool) (msg : String) : IO Unit :=
  if ok then pure () else throw (IO.userError msg)

private def hasSubstr (s needle : String) : Bool :=
  (s.splitOn needle).length > 1

private def mkNode (label : Name) (title : String)
    (displayLabel : String := title)
    (shape : String := "box")
    (parent? : Option Name := none)
    (href? : Option String := none)
    (statementUses : Array Data.UseRef := #[])
    (proofUses : Array Data.UseRef := #[])
    (fillcolor : String := "#ffffff")
    (color : String := "#6b7280")
    (tooltip? : Option String := none)
    (gradientangle? : Option String := none)
    (peripheries : Nat := 1) : Graph.NodeData := {
  label
  title
  displayLabel
  parent := parent?
  href := href?
  statementUses
  proofUses
  visual := {
    shape
    fillcolor
    color
    peripheries
    gradientangle?
    tooltip?
  }
}

private def mkDotNode (label : String) (shape : String := "ellipse")
    (parent? : Option String := none) (href? : Option String := none)
    (cssClass? : Option String := none) : GraphDot.Node := {
  label
  displayLabel := label
  parent?
  href?
  cssClass?
  visual := { shape }
}

private def mkDotEdge (source target : String) (hasStatement : Bool := false)
    (hasProof : Bool := false) : GraphDot.Edge := {
  source
  target
  hasStatement
  hasProof
}

-- 1. Escaping, quoting, SVG IDs, and header/direction/pack/bgcolor parity.
#eval show IO Unit from do
  let escapeCases : Array (String × String) := #[
    ("plain text", "plain text"),
    ("quote \"here\"", "quote \\\"here\\\""),
    ("back\\slash", "back\\\\slash"),
    ("mixed \\\"both\\\"", "mixed \\\\\\\"both\\\\\\\""),
    ("line1\nline2\r\nline3", "line1\\nline2\\nline3"),
    ("only\rcr", "onlycr")
  ]
  for (raw, expected) in escapeCases do
    ensure (GraphDot.escapeDotString raw == expected)
      s!"GraphDot.escapeDotString mismatch for {repr raw}: got {repr (GraphDot.escapeDotString raw)}"
    ensure (Informal.Graph.escapeDotString raw == expected)
      s!"Informal.Graph.escapeDotString mismatch for {repr raw}"

  let quoteCases : Array (String × String) := #[
    ("plain", "\"plain\""),
    ("thm:a\\b", "\"thm:a\\b\""),
    ("thm:\"A\"", "\"thm:\\\"A\\\"\""),
    ("thm:a\\\"b", "\"thm:a\\\\\\\"b\""),
    ("thm:a\\\\\"b", "\"thm:a\\\\\\\\\\\"b\""),
    ("trailing\\", "\"trailing\\\\\""),
    ("trailing\\\\", "\"trailing\\\\\\\\\""),
    ("strip\rcr", "\"stripcr\"")
  ]
  for (raw, expected) in quoteCases do
    ensure (GraphDot.quoteDotId raw == expected)
      s!"GraphDot.quoteDotId mismatch for {repr raw}: got {repr (GraphDot.quoteDotId raw)}, expected {repr expected}"

  for label in #[`group_alpha, Name.mkSimple "thm:Cohn-Elkies", Name.mkSimple "a-b.c"] do
    ensure (Informal.Graph.graphNodeSvgId label == GraphDot.nodeSvgId (toString label))
      s!"SVG ID mismatch for {label}"

  ensure (GraphDot.normalizeDirection " lr " == "LR") "Expected normalized LR"
  ensure (GraphDot.normalizeDirection "rl" == "RL") "Expected normalized RL"
  ensure (GraphDot.normalizeDirection "BT" == "BT") "Expected normalized BT"
  ensure (GraphDot.normalizeDirection "tb" == "TB") "Expected normalized TB"
  ensure (GraphDot.normalizeDirection "bogus" == "TB") "Expected fallback TB"

  for dir in Informal.Graph.allGraphDirections do
    for pack in #[false, true] do
      for bg in #["white", "transparent", "#0f172a", "bg\"quoted"] do
        let nativeHdr := Informal.Graph.graphDotHeader { direction := dir, pack } bg
        let sharedHdr := GraphDot.graphDotHeader { direction := dir.rankdir, pack, bgcolor := bg }
        ensure (nativeHdr == sharedHdr)
          s!"Header mismatch for dir={repr dir}, pack={pack}, bg={repr bg}"
        ensure (hasSubstr sharedHdr s!"rankdir={dir.rankdir};")
          s!"Missing rankdir={dir.rankdir}"
        ensure (hasSubstr sharedHdr (if pack then "pack=true;" else "pack=false;"))
          s!"Missing pack attribute for pack={pack}"
        ensure (hasSubstr sharedHdr s!"bgcolor=\"{GraphDot.escapeDotString bg}\";")
          s!"Missing escaped bgcolor for {repr bg}"

-- 2. Links on/off, visual attrs, escaped labels/tooltips, and defLike edge styling parity.
#eval show IO Unit from do
  let boxSrc := Name.mkSimple "def:\"box\"\\src"
  let thmSrc := Name.mkSimple "thm:ellipse"
  let targetStmt := Name.mkSimple "thm:target_stmt"
  let targetMixed := Name.mkSimple "thm:target_mixed"
  let targetProof := Name.mkSimple "thm:target_proof"
  let model : Graph.GraphModel := {
    nodes := #[
      mkNode boxSrc "Box\n\"Def\"\\1" (shape := "box")
        (href? := some "defs.html#box")
        (tooltip? := some "Def \"tip\"\nline2\r")
        (gradientangle? := some "90")
        (peripheries := 2),
      mkNode thmSrc "Thm Source" (shape := "ellipse")
        (href? := some "thms.html#src"),
      mkNode targetStmt "Target Stmt" (shape := "ellipse")
        (statementUses := #[{ label := boxSrc }, { label := thmSrc }]),
      mkNode targetMixed "Target Mixed" (shape := "ellipse")
        (statementUses := #[{ label := boxSrc }, { label := thmSrc }])
        (proofUses := #[{ label := boxSrc }, { label := thmSrc }]),
      mkNode targetProof "Target Proof" (shape := "ellipse")
        (proofUses := #[{ label := boxSrc }, { label := thmSrc }])
    ]
  }
  let withLinks := model.toDotWith { direction := .LR, pack := true } (bgcolor := "#f8fafc") (includeLinks := true)
  let sharedWithLinks := GraphDot.renderVariantDot (model.toDotInput none) "full"
    { direction := "LR", pack := true, bgcolor := "#f8fafc", includeLinks := true }
  ensure (withLinks == sharedWithLinks)
    "Native GraphModel.toDotWith must match GraphDot.renderVariantDot byte-for-byte (with links)"
  ensure (hasSubstr withLinks "URL=\"defs.html#box\", target=\"_self\"")
    "Expected URL/target when includeLinks=true"
  ensure (hasSubstr withLinks "label=\"Box\\n\\\"Def\\\"\\\\1\"")
    "Expected escaped display label"
  ensure (hasSubstr withLinks "tooltip=\"Def \\\"tip\\\"\\nline2\"")
    "Expected escaped tooltip with CR stripped"
  ensure (hasSubstr withLinks "gradientangle=90")
    "Expected gradientangle attribute"
  ensure (hasSubstr withLinks "peripheries=2")
    "Expected peripheries=2 attribute"
  -- Edge styles: box source dashed (1.2 / 1.7), ellipse source solid (bare / 1.7), proof-only dotted (1.2).
  let boxId := GraphDot.quoteDotId (toString boxSrc)
  let thmId := GraphDot.quoteDotId (toString thmSrc)
  let stmtId := GraphDot.quoteDotId (toString targetStmt)
  let mixedId := GraphDot.quoteDotId (toString targetMixed)
  let proofId := GraphDot.quoteDotId (toString targetProof)
  ensure (hasSubstr withLinks s!"  {boxId} -> {stmtId} [style=dashed, penwidth=1.2];")
    "Expected dashed penwidth=1.2 for box statement-only edge"
  ensure (hasSubstr withLinks s!"  {boxId} -> {mixedId} [style=dashed, penwidth=1.7];")
    "Expected dashed penwidth=1.7 for box statement+proof edge"
  ensure (hasSubstr withLinks s!"  {boxId} -> {proofId} [style=dotted, penwidth=1.2];")
    "Expected dotted penwidth=1.2 for box proof-only edge"
  ensure (hasSubstr withLinks s!"  {thmId} -> {stmtId};")
    "Expected bare edge for ellipse statement-only edge"
  ensure (hasSubstr withLinks s!"  {thmId} -> {mixedId} [penwidth=1.7];")
    "Expected penwidth=1.7 for ellipse statement+proof edge"
  ensure (hasSubstr withLinks s!"  {thmId} -> {proofId} [style=dotted, penwidth=1.2];")
    "Expected dotted penwidth=1.2 for ellipse proof-only edge"

  let noLinks := model.toDotWith { direction := .LR, pack := true } (bgcolor := "#f8fafc") (includeLinks := false)
  let sharedNoLinks := GraphDot.renderVariantDot (model.toDotInput none) "full"
    { direction := "LR", pack := true, bgcolor := "#f8fafc", includeLinks := false }
  ensure (noLinks == sharedNoLinks)
    "Native GraphModel.toDotWith must match GraphDot.renderVariantDot byte-for-byte (without links)"
  ensure (!hasSubstr noLinks "URL=")
    "Expected no URL= attribute when includeLinks=false"

-- 3. Nested clusters on/off, undeclared groups, and full/group/parent:<label> variant parity.
#eval show IO Unit from do
  let outerGrp := `outer_group
  let innerGrp := `inner_group
  let undeclaredGrp := Name.mkSimple "grp:undeclared"
  let singleGrp := `single_child_group
  let model : Graph.GraphModel := {
    nodes := #[
      mkNode innerGrp "Inner Group Node" (shape := "ellipse") (parent? := some outerGrp)
        (fillcolor := "#dcfce7") (color := "#16a34a"),
      mkNode `outer_peer "Outer Peer" (shape := "box") (parent? := some outerGrp)
        (fillcolor := "#166534") (color := "#16a34a"),
      mkNode `inner_a "Inner A" (shape := "ellipse") (parent? := some innerGrp)
        (statementUses := #[{ label := `outer_peer }])
        (fillcolor := "#fef3c7") (color := "#2563eb"),
      mkNode `inner_b "Inner B" (shape := "ellipse") (parent? := some innerGrp)
        (proofUses := #[{ label := `inner_a }])
        (fillcolor := "#dcfce7") (color := "#16a34a"),
      mkNode `undec_a "Undec A" (shape := "ellipse") (parent? := some undeclaredGrp)
        (statementUses := #[{ label := `inner_b }])
        (proofUses := #[{ label := `inner_a }]),
      mkNode `undec_b "Undec B" (shape := "ellipse") (parent? := some undeclaredGrp),
      mkNode `solo_child "Solo Child" (shape := "ellipse") (parent? := some singleGrp),
      mkNode `free_node "Free Node" (shape := "box")
    ]
    groupMetadata := #[
      { label := outerGrp, title := "Outer Group Title That Wraps Cleanly Across Multiple Lines", declared := true },
      { label := innerGrp, title := "Inner Group", declared := true },
      { label := singleGrp, title := "Single Child Group", declared := true }
    ]
  }
  let opts : GraphOptions := { direction := .RL, pack := true }
  let finished := model.finish "nested-variants" opts
  let dotInput : GraphDot.Input := finished.toDotInput none
  let dotOpts : GraphDot.Options := { direction := "RL", pack := true }

  -- Every finished variant (`full`, `group`, `parent:<label>`) must match GraphDot byte-for-byte.
  ensure (finished.variants.any (·.key == "full")) "Missing full variant"
  ensure (finished.variants.any (·.key == "group")) "Missing group variant"
  ensure (finished.variants.any (·.key == s!"parent:{outerGrp}")) "Missing parent:outer_group variant"
  ensure (finished.variants.any (·.key == s!"parent:{innerGrp}")) "Missing parent:inner_group variant"
  ensure (finished.variants.any (·.key == s!"parent:{undeclaredGrp}")) "Missing parent:undeclared variant"
  for variant in finished.variants do
    let expected := GraphDot.renderVariantDot dotInput variant.key dotOpts
    ensure (variant.dot == expected)
      s!"Variant {variant.key} DOT diverged from shared GraphDot emitter"

  -- Nested cluster assertions (cluster=true vs cluster=false).
  let fullClustered := GraphDot.renderVariantDot dotInput "full" { dotOpts with cluster := true }
  let fullFlat := GraphDot.renderVariantDot dotInput "full" { dotOpts with cluster := false }
  ensure (hasSubstr fullClustered "subgraph \"cluster_")
    "Expected cluster subgraphs when cluster=true"
  ensure (hasSubstr fullClustered "label=\"Outer Group Title That Wraps Cleanly Across Multiple Lines\";")
    "Expected outer cluster label"
  ensure (hasSubstr fullClustered "    subgraph \"cluster_")
    "Expected nested 4-space-indented inner cluster subgraph"
  ensure (hasSubstr fullClustered "label=\"grp:undeclared\";" && !hasSubstr fullClustered "label=\"«grp:undeclared»\";")
    "Expected undeclared group cluster to use readable public label without guillemets"
  ensure (!hasSubstr fullClustered "Single Child Group")
    "Single-child group must not produce a cluster subgraph"
  ensure (!hasSubstr fullFlat "subgraph ")
    "Expected no cluster subgraphs when cluster=false"
  for lbl in #["inner_a", "inner_b", "outer_peer", "undec_a", "undec_b", "solo_child", "free_node"] do
    ensure (hasSubstr fullFlat s!"\"{lbl}\"")
      s!"Flat layout (cluster=false) must retain node {lbl}"

  -- Group overview assertions.
  let groupDot := GraphDot.renderVariantDot dotInput "group" dotOpts
  ensure (!hasSubstr groupDot "subgraph ")
    "Group overview must never emit cluster subgraphs"
  ensure (hasSubstr groupDot "shape=\"tab\"")
    "Group overview must use tab-shaped aggregate nodes"
  ensure (hasSubstr groupDot "Group View: Inner Group (2 nodes)")
    "Group overview must emit aggregate node count tooltip"
  ensure (hasSubstr groupDot "\\n")
    "Long group title must wrap onto multiple lines in Group View"
  -- Cross-group aggregate edge from inner_group to undeclaredGrp carries both statement and proof -> penwidth=1.7.
  ensure (hasSubstr groupDot s!"  \"inner_group\" -> {GraphDot.quoteDotId (toString undeclaredGrp)} [penwidth=1.7];")
    s!"Expected aggregated mixed edge in Group View; got:\n{groupDot}"

  -- Parent variant assertions: outer includes grandchildren; inner excludes outer_peer & free_node.
  let outerSubDot := GraphDot.renderVariantDot dotInput s!"parent:{outerGrp}" dotOpts
  let innerSubDot := GraphDot.renderVariantDot dotInput s!"parent:{innerGrp}" dotOpts
  ensure (hasSubstr outerSubDot "\"inner_a\"" && hasSubstr outerSubDot "\"outer_peer\"" &&
      !hasSubstr outerSubDot "\"free_node\"")
    "parent:outer_group must include nested descendants and omit unrelated nodes"
  ensure (hasSubstr innerSubDot "\"inner_a\"" && hasSubstr innerSubDot "\"inner_b\"" &&
      !hasSubstr innerSubDot "\"outer_peer\"" && !hasSubstr innerSubDot "\"undec_a\"")
    "parent:inner_group must restrict to inner_group and its children"

-- 4. Per-axis SCC-safe transitive reduction (chains, cross-axis, mixed edges, cycles, self-loops).
#eval show IO Unit from do
  -- 4a. Statement chain + proof chain + cross-axis edges + mixed edges.
  let nodes : Array GraphDot.Node := #[
    mkDotNode "A", mkDotNode "B", mkDotNode "C", mkDotNode "D"
  ]
  let eAB_s := mkDotEdge "A" "B" (hasStatement := true)
  let eBC_s := mkDotEdge "B" "C" (hasStatement := true)
  let eAC_s := mkDotEdge "A" "C" (hasStatement := true)
  let eAB_p := mkDotEdge "A" "B" (hasProof := true)
  let eBC_p := mkDotEdge "B" "C" (hasProof := true)
  let eAC_p := mkDotEdge "A" "C" (hasProof := true)
  let eAD_mixed := mkDotEdge "A" "D" (hasStatement := true) (hasProof := true)
  let eCD_s := mkDotEdge "C" "D" (hasStatement := true)
  let eCD_p := mkDotEdge "C" "D" (hasProof := true)

  -- Pure statement shortcut: reduced iff statement reduction enabled.
  let (keptS, redS) := GraphDot.partitionTransitiveEdges nodes #[eAB_s, eBC_s, eAC_s] true false
  ensure (keptS == #[eAB_s, eBC_s] && redS == #[eAC_s])
    "Expected statement shortcut A->C to be reduced when reduceStatement=true"
  let (keptSOff, redSOff) := GraphDot.partitionTransitiveEdges nodes #[eAB_s, eBC_s, eAC_s] false true
  ensure (keptSOff.size == 3 && redSOff.isEmpty)
    "Statement shortcut must not reduce when only reduceProof=true"

  -- Cross-axis non-interference: statement chain A->B->C must NOT hide proof-only edge A->C.
  let (keptCross, redCross) := GraphDot.partitionTransitiveEdges nodes #[eAB_s, eBC_s, eAC_p] true true
  ensure (keptCross.size == 3 && redCross.isEmpty)
    "Statement path must never hide a proof-only shortcut"

  -- Mixed edge A->D where statement has path A->B->C->D, but proof has NO path A->...->D: kept!
  let (keptMixedPartial, redMixedPartial) :=
    GraphDot.partitionTransitiveEdges nodes #[eAB_s, eBC_s, eCD_s, eAD_mixed] true true
  ensure (keptMixedPartial.contains eAD_mixed && !redMixedPartial.contains eAD_mixed)
    "Mixed edge with non-redundant proof axis must be kept whole"

  -- Mixed edge A->D where BOTH statement and proof have paths A->B->C->D:
  -- reduced when both axes enabled, kept if only one axis is enabled!
  let bothPaths := #[eAB_s, eBC_s, eCD_s, eAB_p, eBC_p, eCD_p, eAD_mixed]
  let (keptBoth, redBoth) := GraphDot.partitionTransitiveEdges nodes bothPaths true true
  ensure (!keptBoth.contains eAD_mixed && redBoth == #[eAD_mixed])
    "Mixed edge redundant on both axes must be reduced when both axes are enabled"
  let (keptStmtOnly, redStmtOnly) := GraphDot.partitionTransitiveEdges nodes bothPaths true false
  ensure (keptStmtOnly.contains eAD_mixed && redStmtOnly.isEmpty)
    "Mixed edge must stay when only reduceStatement=true"
  let (keptProofOnly, redProofOnly) := GraphDot.partitionTransitiveEdges nodes bothPaths false true
  ensure (keptProofOnly.contains eAD_mixed && redProofOnly.isEmpty)
    "Mixed edge must stay when only reduceProof=true"

  -- Verify renderVariantDot honors `transitiveReduction`, `reduceStatement`, `reduceProof`.
  let chainInput : GraphDot.Input := {
    nodes
    edges := #[eAB_s, eBC_s, eAC_s, eAB_p, eBC_p, eAC_p]
  }
  let dotFull := GraphDot.renderVariantDot chainInput "full" {}
  let dotTR := GraphDot.renderVariantDot chainInput "full" { transitiveReduction := true }
  let dotStmtR := GraphDot.renderVariantDot chainInput "full" { reduceStatement := true }
  let dotProofR := GraphDot.renderVariantDot chainInput "full" { reduceProof := true }
  ensure (hasSubstr dotFull "\"A\" -> \"C\";" && hasSubstr dotFull "\"A\" -> \"C\" [style=dotted, penwidth=1.2];")
    "Default options must keep both A->C edges"
  ensure (!hasSubstr dotTR "\"A\" -> \"C\"")
    "transitiveReduction=true must drop both redundant A->C edges"
  ensure (!hasSubstr dotStmtR "\"A\" -> \"C\";" && hasSubstr dotStmtR "\"A\" -> \"C\" [style=dotted, penwidth=1.2];")
    "reduceStatement=true must drop only statement A->C"
  ensure (hasSubstr dotProofR "\"A\" -> \"C\";" && !hasSubstr dotProofR "\"A\" -> \"C\" [style=dotted, penwidth=1.2];")
    "reduceProof=true must drop only proof A->C"

  -- 4b. Cycles, SCC safety, and self-loops.
  let sccNodes : Array GraphDot.Node := #[
    mkDotNode "S", mkDotNode "X", mkDotNode "Y", mkDotNode "Z", mkDotNode "T"
  ]
  let cycEdges : Array GraphDot.Edge := #[
    mkDotEdge "S" "X" (hasStatement := true),
    mkDotEdge "X" "Y" (hasStatement := true),
    mkDotEdge "Y" "Z" (hasStatement := true),
    mkDotEdge "Z" "X" (hasStatement := true),
    mkDotEdge "X" "T" (hasStatement := true),
    mkDotEdge "Y" "T" (hasStatement := true),
    mkDotEdge "S" "T" (hasStatement := true),
    mkDotEdge "X" "X" (hasStatement := true)
  ]
  let (keptScc, redScc) := GraphDot.partitionTransitiveEdges sccNodes cycEdges true true
  -- Only S->T has a strict intermediate SCC (X/Y/Z). Cycle edges, X->T, Y->T, and self-loop X->X stay!
  ensure (redScc == #[mkDotEdge "S" "T" (hasStatement := true)])
    s!"Expected only S->T to be redundant across SCC; got redundant={repr redScc}"
  ensure (keptScc.contains (mkDotEdge "X" "Y" (hasStatement := true)) &&
      keptScc.contains (mkDotEdge "Y" "Z" (hasStatement := true)) &&
      keptScc.contains (mkDotEdge "Z" "X" (hasStatement := true)) &&
      keptScc.contains (mkDotEdge "X" "T" (hasStatement := true)) &&
      keptScc.contains (mkDotEdge "Y" "T" (hasStatement := true)) &&
      keptScc.contains (mkDotEdge "X" "X" (hasStatement := true)))
    "Cycle edges, SCC exit edges, and self-loops must never be dropped"

-- 5. Widget acceptance case: CSS class projection via shared GraphDot, theme-independent DOT,
--    transparent background, links disabled, and zero class strings persisted in page data.
#eval show IO Unit from do
  let grp := `widget_parity_group
  let nodes : Array Graph.NodeData := #[
    { mkNode `w_unassessed "Unassessed" (parent? := some grp) (href? := some "p.html#u") with
        statementStatus := .unassessed, proofStatus := .unassessed },
    { mkNode `w_blocked "Blocked" (parent? := some grp) (href? := some "p.html#b") with
        statementStatus := .blocked, proofStatus := .none },
    { mkNode `w_ready "Ready" (href? := some "p.html#r")
        (statementUses := #[{ label := `w_unassessed }]) with
        statementStatus := .ready, proofStatus := .incomplete },
    { mkNode `w_checked "Checked" (href? := some "p.html#c") with
        statementStatus := .formalized, proofStatus := .formalized },
    { mkNode `w_done "Done" (href? := some "p.html#d") with
        statementStatus := .formalized, proofStatus := .formalizedWithAncestors },
    { mkNode `w_unknown "Unknown" (href? := some "p.html#x") with
        warnings := { unknownRef := true } }
  ]
  let model : Graph.GraphModel := {
    nodes
    groupMetadata := #[{ label := grp, title := "Widget Group", declared := true }]
  }
  let nodeSet : NameSet := nodes.foldl (init := {}) fun acc n => acc.insert n.label
  let cached : Widget.CachedGraphModel := { model, nodeSet }
  let params : Widget.GraphViewParams := { pos := { line := 0, character := 0 }, fullGraph := true }
  let view1 := Widget.projectGraphView cached params
  let view2 := Widget.projectGraphView cached params
  -- Theme toggles restyle existing SVG via CSS classes; model and DOT stay identical.
  ensure (view1.dot == view2.dot) "Widget DOT projection must be deterministic and theme-independent"
  ensure (hasSubstr view1.dot "bgcolor=\"transparent\";")
    "Widget DOT must use transparent background"
  ensure (!hasSubstr view1.dot "URL=")
    "Widget DOT must omit web URL= links"
  let expectedClasses : Array (Name × String) := #[
    (`w_unassessed, "vbp-unassessed vbp-neutral"),
    (`w_blocked, "vbp-blocked vbp-neutral"),
    (`w_ready, "vbp-ready vbp-incomplete"),
    (`w_checked, "vbp-checked vbp-complete"),
    (`w_done, "vbp-checked vbp-dependencies"),
    (`w_unknown, "vbp-unknown")
  ]
  for (_, cls) in expectedClasses do
    ensure (hasSubstr view1.dot s!"class=\"{cls}\"")
      s!"Widget DOT missing expected CSS class {cls}"
  -- Direct shared GraphDot call with the same class projection must match Widget.projectGraphView byte-for-byte.
  let classFor (n : Graph.NodeData) : String :=
    (expectedClasses.find? (·.1 == n.label)).map (·.2) |>.getD ""
  let directWidgetDot := GraphDot.renderVariantDot
    (model.toDotInput (some classFor))
    "full"
    { direction := "TB", bgcolor := "transparent", includeLinks := false }
  ensure (view1.dot == directWidgetDot)
    "Widget.projectGraphView DOT must match direct GraphDot.renderVariantDot byte-for-byte"
  -- Page data and standalone DOT must never carry widget CSS classes.
  let standaloneDot := model.toDotWith {}
  ensure (!hasSubstr standaloneDot "class=")
    "Standalone DOT must not emit widget class= attributes"
  let pageJson := (toJson (model.finish "widget-no-persist" {})).compress
  ensure (!hasSubstr pageJson "cssClass" && !hasSubstr pageJson "vbp-unassessed" &&
      !hasSubstr pageJson "vbp-checked" && !hasSubstr pageJson "vbp-unknown")
    "Widget CSS class strings must never be persisted in page GraphData JSON"

end Verso.VersoBlueprintTests.BlueprintGraphDotParity
