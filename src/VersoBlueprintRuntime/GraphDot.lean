/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Std.Data.HashMap
public import Std.Data.HashSet
public import VersoBlueprint.Lib.HtmlId

public section

namespace VersoBlueprint.Runtime.GraphDot

structure Visual where
  shape : String := "box"
  style : String := "filled"
  fillcolor : String := "#ffffff"
  color : String := "#6b7280"
  penwidth : String := "1.8"
  fontcolor : String := "#111827"
  peripheries : Nat := 1
  gradientangle? : Option String := none
  tooltip? : Option String := none
  deriving Inhabited, Repr, BEq, DecidableEq

structure Node where
  label : String
  displayLabel : String
  parent? : Option String := none
  href? : Option String := none
  /-- Optional transient CSS classes (e.g. editor widget status classes); not persisted in page data. -/
  cssClass? : Option String := none
  visual : Visual := {}
  deriving Inhabited, Repr, BEq

structure Edge where
  source : String
  target : String
  hasStatement : Bool := false
  hasProof : Bool := false
  deriving Inhabited, Repr, BEq

structure Group where
  label : String
  title : String
  deriving Inhabited, Repr, BEq

structure Options where
  direction : String := "TB"
  pack : Bool := false
  cluster : Bool := true
  transitiveReduction : Bool := false
  /-- Per-axis transitive reduction flags; when `transitiveReduction` is `true`, both axes reduce. -/
  reduceStatement : Bool := false
  reduceProof : Bool := false
  bgcolor : String := "white"
  includeLinks : Bool := true
  deriving Inhabited, Repr, BEq

structure Input where
  nodes : Array Node := #[]
  edges : Array Edge := #[]
  groups : Array Group := #[]
  deriving Inhabited, Repr, BEq

private def needsDotEscape (s : String) : Bool :=
  s.any fun c => c == '\\' || c == '"' || c == '\n' || c == '\r'

def escapeDotString (s : String) : String :=
  if !needsDotEscape s then s
  else
    s.foldl (init := "") fun acc c =>
      if c == '\\' then acc ++ "\\\\"
      else if c == '"' then acc ++ "\\\""
      else if c == '\n' then acc ++ "\\n"
      else if c == '\r' then acc
      else acc.push c

/-- Quote a Graphviz DOT node identifier.
In DOT quoted strings, Graphviz unescapes `\"` to `"` while leaving ordinary backslashes
(such as `a\b`) literal; an even count of backslashes immediately before `"` or the closing
quote is a lexer syntax error. Emit `2*bs + 1` backslashes before `"` and `2*bs` before
end-of-string so every label yields valid DOT with a single node. -/
def quoteDotId (label : String) : String :=
  if !(label.any fun c => c == '\\' || c == '"' || c == '\r') then
    "\"" ++ label ++ "\""
  else
    let pushBackslashes (acc : String) (n : Nat) : String :=
      acc ++ String.ofList (List.replicate n '\\')
    let (body, trailingBs) :=
      label.toList.foldl (init := ("", 0)) fun (acc, bs) ch =>
        if ch == '\\' then
          (acc, bs + 1)
        else if ch == '"' then
          (pushBackslashes acc (2 * bs + 1) ++ "\"", 0)
        else if ch == '\r' then
          (acc, bs)
        else
          ((pushBackslashes acc bs).push ch, 0)
    let body := if trailingBs == 0 then body else pushBackslashes body (2 * trailingBs)
    s!"\"{body}\""

private partial def joinRange (arr : Array String) (sep : String) (lo hi : Nat) : String :=
  if hi <= lo then ""
  else if hi - lo == 1 then arr[lo]!
  else
    let mid := (lo + hi) / 2
    joinRange arr sep lo mid ++ sep ++ joinRange arr sep mid hi

private def joinArray (sep : String) (arr : Array String) : String :=
  joinRange arr sep 0 arr.size

def dotIndent (n : Nat) : String :=
  String.ofList (List.replicate n ' ')

def nodeSvgId (label : String) : String :=
  Informal.HtmlId.prefixed "bp-node" label

def normalizeDirection (raw : String) : String :=
  match raw.trimAscii.toString.toUpper with
  | "LR" => "LR"
  | "RL" => "RL"
  | "BT" => "BT"
  | _ => "TB"

def graphDotHeader (options : Options := {}) : String :=
  let packAttr := if options.pack then "true" else "false"
  "strict digraph \"\" {\n" ++
  s!"    rankdir={normalizeDirection options.direction};\n" ++
  s!"    bgcolor=\"{escapeDotString options.bgcolor}\";\n" ++
  s!"    pack={packAttr};\n" ++
  "    splines=true;\n" ++
  "    nodesep=0.35;\n" ++
  "    ranksep=0.45;\n" ++
  "    node [shape=box, style=\"rounded,filled\", fontname=\"Helvetica\", fontsize=10, margin=\"0.08,0.04\", color=\"#6b7280\", penwidth=1.8];\n" ++
  "    edge [color=\"#6b7280\", arrowhead=vee, arrowsize=0.6, penwidth=1];\n" ++
  "    graph [fontname=\"Helvetica\"];\n" ++
  "  "

/-- Flat `Nat`-indexed BFS reachability matrix for one edge axis, returning
redundant `(sourceIdx, targetIdx)` pairs under the strict intermediate-SCC rule. -/
private def redundantAxisPairs (nodeCount : Nat) (axisEdges : Array (Nat × Nat)) :
    Std.HashSet (Nat × Nat) := Id.run do
  if axisEdges.isEmpty then return {}
  let mut adj : Array (Array Nat) := Array.replicate nodeCount #[]
  for (u, v) in axisEdges do
    if u < nodeCount && v < nodeCount && u != v then
      let row := adj[u]!
      if !row.contains v then
        adj := adj.set! u (row.push v)
  let mut reach : Array (Array Bool) := Array.replicate nodeCount #[]
  for start in [:nodeCount] do
    if adj[start]!.isEmpty then continue
    let mut visited : Array Bool := Array.replicate nodeCount false
    visited := visited.set! start true
    let mut queue : Array Nat := #[start]
    let mut head : Nat := 0
    while head < queue.size do
      let cur := queue[head]!
      head := head + 1
      for nxt in adj[cur]! do
        if !visited[nxt]! then
          visited := visited.set! nxt true
          queue := queue.push nxt
    reach := reach.set! start visited
  let reaches (u v : Nat) : Bool :=
    let row := reach[u]!
    if row.isEmpty then u == v else row[v]!
  let mut out : Std.HashSet (Nat × Nat) := {}
  for (u, v) in axisEdges do
    if u < nodeCount && v < nodeCount && u != v then
      let redundant := adj[u]!.any fun mid =>
        mid != v && reaches mid v && !reaches v mid && !reaches mid u
      if redundant then
        out := out.insert (u, v)
  return out

/--
Partition `edges` into `(kept, redundant)` under per-axis, SCC-safe transitive
reduction.

Reduction runs independently on statement edges and proof edges so a proof-only
path never hides a statement dependency (or vice versa). On an enabled axis, an
edge `u -> v` (`u != v`) is redundant iff there is another outgoing neighbor `w`
of `u` (`w != v`) in a strictly intermediate strongly connected component
(`reaches w v`, `¬ reaches v w`, and `¬ reaches w u`). A multi-axis edge is
redundant only when every axis it carries is enabled and redundant in its own
run; mixed edges are otherwise kept whole. Self-loops are never redundant.
-/
def partitionTransitiveEdges (nodes : Array Node) (edges : Array Edge)
    (reduceStatement : Bool := true) (reduceProof : Bool := true) :
    Array Edge × Array Edge := Id.run do
  if edges.isEmpty || (!reduceStatement && !reduceProof) then
    return (edges, #[])
  let mut indexByLabel : Std.HashMap String Nat := {}
  for i in [:nodes.size] do
    let label := nodes[i]!.label
    if !indexByLabel.contains label then
      indexByLabel := indexByLabel.insert label i
  let mut stmtEdges : Array (Nat × Nat) := #[]
  let mut proofEdges : Array (Nat × Nat) := #[]
  for edge in edges do
    let some u := indexByLabel[edge.source]? | continue
    let some v := indexByLabel[edge.target]? | continue
    if u == v then continue
    if reduceStatement && edge.hasStatement then stmtEdges := stmtEdges.push (u, v)
    if reduceProof && edge.hasProof then proofEdges := proofEdges.push (u, v)
  let stmtRed := if reduceStatement then redundantAxisPairs nodes.size stmtEdges else {}
  let proofRed := if reduceProof then redundantAxisPairs nodes.size proofEdges else {}
  let mut kept : Array Edge := #[]
  let mut redundant : Array Edge := #[]
  for edge in edges do
    let isRed :=
      match indexByLabel[edge.source]?, indexByLabel[edge.target]? with
      | some u, some v =>
        if u == v || (!edge.hasStatement && !edge.hasProof) then
          false
        else
          (!edge.hasStatement || (reduceStatement && stmtRed.contains (u, v))) &&
          (!edge.hasProof || (reduceProof && proofRed.contains (u, v)))
      | _, _ => false
    if isRed then
      redundant := redundant.push edge
    else
      kept := kept.push edge
  return (kept, redundant)

private def formatDotEdgeLine (defLike : Std.HashSet String) (edge : Edge) : Option String :=
  let depId := quoteDotId edge.source
  let nodeId := quoteDotId edge.target
  let attrs? : Option (Array String) :=
    if edge.hasStatement then
      if defLike.contains edge.source then
        if edge.hasProof then some #["style=dashed", "penwidth=1.7"]
        else some #["style=dashed", "penwidth=1.2"]
      else if edge.hasProof then some #["penwidth=1.7"]
      else some #[]
    else if edge.hasProof then
      some #["style=dotted", "penwidth=1.2"]
    else
      none
  attrs?.map fun attrs =>
    if attrs.isEmpty then
      s!"  {depId} -> {nodeId};"
    else
      s!"  {depId} -> {nodeId} [{joinArray ", " attrs}];"

private partial def emitGroupClusterLines
    (nodeDefs : Std.HashMap String String)
    (groupMembers : Std.HashMap String (Array String))
    (groupChildren : Std.HashMap String (Array String))
    (groupIds : Std.HashMap String Nat)
    (groupTitles : Std.HashMap String String)
    (group : String) (level fuel : Nat)
    (visited : Std.HashSet String) : Array String × Std.HashSet String :=
  if fuel == 0 || visited.contains group then
    (#[], visited)
  else
    let visited := visited.insert group
    let pad := dotIndent level
    let pad2 := dotIndent (level + 2)
    let clusterName := s!"cluster_{groupIds[group]?.getD 0}"
    let groupLabel :=
      match groupTitles[group]? with
      | some label =>
        let trimmed := label.trimAscii.toString
        if trimmed.isEmpty then group else trimmed
      | none => group
    let openLine := pad ++ s!"subgraph \"{escapeDotString clusterName}\" " ++ "{"
    let clusterMeta : Array String := #[
      s!"{pad2}label=\"{escapeDotString groupLabel}\";",
      s!"{pad2}style=\"rounded,dashed\";",
      s!"{pad2}color=\"#cbd5e1\";",
      s!"{pad2}penwidth=1.2;"
    ]
    let memberLines := (groupMembers[group]?.getD #[]).filterMap fun label =>
      nodeDefs[label]?.map fun line => s!"{pad2}{line}"
    let (childLines, visited) :=
      (groupChildren[group]?.getD #[]).foldl (init := (#[], visited)) fun (acc, visited) child =>
        let (lines, visited) :=
          emitGroupClusterLines nodeDefs groupMembers groupChildren groupIds groupTitles
            child (level + 2) (fuel - 1) visited
        (acc ++ lines, visited)
    let closeLine := pad ++ "}"
    ((#[openLine] ++ clusterMeta ++ memberLines ++ childLines).push closeLine, visited)

def renderNodesDotLines (nodes : Array Node) (edges : Array Edge)
    (groupTitles : Std.HashMap String String) (options : Options := {}) : Array String := Id.run do
  let mut uniqueNodes : Array Node := #[]
  let mut known : Std.HashSet String := {}
  let mut defLike : Std.HashSet String := {}
  let mut nodeByLabel : Std.HashMap String Node := {}
  let mut nodeDefs : Std.HashMap String String := {}
  let mut groupMembers : Std.HashMap String (Array String) := {}
  for node in nodes do
    if known.contains node.label then continue
    known := known.insert node.label
    uniqueNodes := uniqueNodes.push node
    if node.visual.shape == "box" then
      defLike := defLike.insert node.label
    nodeByLabel := nodeByLabel.insert node.label node
    let v := node.visual
    let mut base : Array String := #[
      s!"id=\"{escapeDotString (nodeSvgId node.label)}\"",
      s!"label=\"{escapeDotString node.displayLabel}\"",
      s!"shape=\"{escapeDotString v.shape}\"",
      s!"style=\"{escapeDotString v.style}\"",
      s!"fillcolor=\"{escapeDotString v.fillcolor}\"",
      s!"color=\"{escapeDotString v.color}\"",
      s!"penwidth=\"{escapeDotString v.penwidth}\"",
      s!"fontcolor=\"{escapeDotString v.fontcolor}\"",
      s!"peripheries={v.peripheries}"
    ]
    if let some gradientangle := v.gradientangle? then
      base := base.push s!"gradientangle={gradientangle}"
    if let some tooltip := v.tooltip? then
      base := base.push s!"tooltip=\"{escapeDotString tooltip}\""
    if options.includeLinks then
      if let some href := node.href? then
        base := base.push s!"URL=\"{href}\", target=\"_self\""
    if let some cssClass := node.cssClass? then
      base := base.push s!"class=\"{escapeDotString cssClass}\""
    let attrs := joinArray ", " base
    let nodeId := quoteDotId node.label
    nodeDefs := nodeDefs.insert node.label s!"{nodeId} [{attrs}];"
    if let some parent := node.parent? then
      groupMembers := groupMembers.insert parent ((groupMembers[parent]?.getD #[]).push node.label)
  let rawEdges := edges.filter fun edge => known.contains edge.source && known.contains edge.target
  let doStmt := options.transitiveReduction || options.reduceStatement
  let doProof := options.transitiveReduction || options.reduceProof
  let activeEdges :=
    if doStmt || doProof then
      (partitionTransitiveEdges uniqueNodes rawEdges doStmt doProof).1
    else
      rawEdges
  let edgeLines := activeEdges.filterMap (formatDotEdgeLine defLike ·)
  let (ungroupedNodeLines, clusterLines) :=
    if !options.cluster then
      (uniqueNodes.filterMap (fun node => nodeDefs[node.label]?.map (s!"  {·}")), #[])
    else Id.run do
      let mut multiGroups : Std.HashMap String (Array String) := {}
      let mut groups : Array String := #[]
      let mut groupedLabels : Std.HashSet String := {}
      for (parent, members) in groupMembers.toArray do
        if members.size > 1 then
          multiGroups := multiGroups.insert parent members
          groups := groups.push parent
          for label in members do
            groupedLabels := groupedLabels.insert label
      let groupSet : Std.HashSet String := groups.foldl (init := {}) (·.insert ·)
      let mut groupParent : Std.HashMap String String := {}
      let mut groupChildren : Std.HashMap String (Array String) := {}
      let mut groupIds : Std.HashMap String Nat := {}
      let sortedGroups := groups.qsort (· < ·)
      for i in [:sortedGroups.size] do
        let g := sortedGroups[i]!
        groupIds := groupIds.insert g i
        if let some node := nodeByLabel[g]? then
          if let some p := node.parent? then
            if groupSet.contains p then
              groupParent := groupParent.insert g p
              let existing := groupChildren[p]?.getD #[]
              if !existing.contains g then
                groupChildren := groupChildren.insert p (existing.push g)
      let roots := sortedGroups.filter fun g => !groupParent.contains g
      let roots := if roots.isEmpty then sortedGroups else roots
      let mut clusterLines : Array String := #[]
      let mut visited : Std.HashSet String := {}
      for g in roots do
        let (lines, nextVisited) :=
          emitGroupClusterLines nodeDefs multiGroups groupChildren groupIds groupTitles
            g 2 (sortedGroups.size + 1) visited
        clusterLines := clusterLines ++ lines
        visited := nextVisited
      for g in sortedGroups do
        if !visited.contains g then
          let (lines, nextVisited) :=
            emitGroupClusterLines nodeDefs multiGroups groupChildren groupIds groupTitles
              g 2 (sortedGroups.size + 1) visited
          clusterLines := clusterLines ++ lines
          visited := nextVisited
      let ungrouped := uniqueNodes.filterMap fun node =>
        if groupedLabels.contains node.label then none
        else nodeDefs[node.label]?.map (s!"  {·}")
      return (ungrouped, clusterLines)
  let lines := (#[graphDotHeader options] ++ ungroupedNodeLines ++ clusterLines ++ edgeLines).push "}"
  return lines

def renderNodesDot (nodes : Array Node) (edges : Array Edge)
    (groupTitles : Std.HashMap String String) (options : Options := {}) : String :=
  joinArray "\n" (renderNodesDotLines nodes edges groupTitles options)

private def hexDigitVal? (c : Char) : Option Nat :=
  if '0' <= c && c <= '9' then some (c.toNat - '0'.toNat)
  else if 'a' <= c && c <= 'f' then some (10 + c.toNat - 'a'.toNat)
  else if 'A' <= c && c <= 'F' then some (10 + c.toNat - 'A'.toNat)
  else none

private def firstBeforeColon (s : String) : String := Id.run do
  let mut out := ""
  for c in s.toList do
    if c == ':' then break
    out := out.push c
  return out

def parseHexColor? (s : String) : Option (Nat × Nat × Nat) := do
  let token := (firstBeforeColon s).trimAscii.toString
  let cs := token.toList
  let rest := match cs with | '#' :: r => r | r => r
  match rest with
  | [r1, r2, g1, g2, b1, b2] =>
    let r := (← hexDigitVal? r1) * 16 + (← hexDigitVal? r2)
    let g := (← hexDigitVal? g1) * 16 + (← hexDigitVal? g2)
    let b := (← hexDigitVal? b1) * 16 + (← hexDigitVal? b2)
    return (r, g, b)
  | _ => none

private def hexChar (n : Nat) : Char :=
  if n < 10 then Char.ofNat ('0'.toNat + n) else Char.ofNat ('a'.toNat + (n - 10))

private def byteToHex (n : Nat) : String :=
  let n := n % 256
  String.ofList [hexChar (n / 16), hexChar (n % 16)]

def averageHexColors (colors : Array String) (fallback : String) : String := Id.run do
  let mut sumR := 0
  let mut sumG := 0
  let mut sumB := 0
  let mut count := 0
  for color in colors do
    if let some (r, g, b) := parseHexColor? color then
      sumR := sumR + r
      sumG := sumG + g
      sumB := sumB + b
      count := count + 1
  if count == 0 then fallback
  else "#" ++ byteToHex (sumR / count) ++ byteToHex (sumG / count) ++ byteToHex (sumB / count)

def averageColor (nodes : Array Node) (pick : Node → String) (fallback : String) : String :=
  averageHexColors (nodes.map pick) fallback

def fontColorForFill (fillColor : String) : String :=
  match parseHexColor? fillColor with
  | some (r, g, b) => if (299 * r + 587 * g + 114 * b) < 140000 then "#f8fafc" else "#0f172a"
  | none => "#0f172a"

private def splitWords (s : String) : Array String := Id.run do
  let mut words : Array String := #[]
  let mut cur := ""
  for c in s.toList do
    if c.isWhitespace then
      if !cur.isEmpty then
        words := words.push cur
        cur := ""
    else
      cur := cur.push c
  if !cur.isEmpty then words := words.push cur
  return words

def wrapTitle (title : String) (lineWidth : Nat := 26) (maxLines : Nat := 3) : String := Id.run do
  let words := splitWords title
  let mut lines : Array String := #[]
  let mut current := ""
  for word in words do
    if lines.size + 1 == maxLines then
      current := if current.isEmpty then word else current ++ " " ++ word
    else if !current.isEmpty && current.length + 1 + word.length > lineWidth then
      lines := lines.push current
      current := word
    else
      current := if current.isEmpty then word else current ++ " " ++ word
  if !current.isEmpty then lines := lines.push current
  if lines.isEmpty then title.trimAscii.toString else joinArray "\n" lines

private def groupTitleMap (groups : Array Group) : Std.HashMap String String :=
  groups.foldl (init := {}) fun acc g => acc.insert g.label g.title

private def renderGroupOverviewDotLines (input : Input) (options : Options) : Array String := Id.run do
  let titles := groupTitleMap input.groups
  let mut seenLabels : Std.HashSet String := {}
  let mut parentChildren : Std.HashMap String (Array Node) := {}
  let mut parentOf : Std.HashMap String String := {}
  for node in input.nodes do
    if seenLabels.contains node.label then continue
    seenLabels := seenLabels.insert node.label
    if let some p := node.parent? then
      parentOf := parentOf.insert node.label p
      parentChildren := parentChildren.insert p ((parentChildren[p]?.getD #[]).push node)
  let mut parents : Array String := #[]
  let mut parentSet : Std.HashSet String := {}
  for (p, children) in parentChildren.toArray do
    if children.size > 1 then
      parents := parents.push p
      parentSet := parentSet.insert p
  let resolveTitle (p : String) : String :=
    match titles[p]? with
    | some t =>
      let trimmed := t.trimAscii.toString
      if trimmed.isEmpty then p else trimmed
    | none => p
  let sortedParents := parents.qsort fun a b =>
    let ta := resolveTitle a
    let tb := resolveTitle b
    ta < tb || (ta == tb && a < b)
  let overviewNodes : Array Node := sortedParents.map fun p =>
    let children := parentChildren[p]?.getD #[]
    let fill := averageColor children (·.visual.fillcolor) "#e2e8f0"
    let border := averageColor children (·.visual.color) "#475569"
    let title := resolveTitle p
    {
      label := p
      displayLabel := wrapTitle title
      visual := {
        shape := "tab"
        style := "filled"
        fillcolor := fill
        color := border
        penwidth := "2.4"
        fontcolor := fontColorForFill fill
        tooltip? := some s!"Group View: {title} ({children.size} nodes)"
      }
    }
  let mut edgeMap : Std.HashMap (String × String) (Bool × Bool) := {}
  let mut edgeOrder : Array (String × String) := #[]
  for edge in input.edges do
    let some srcP := parentOf[edge.source]? | continue
    let some dstP := parentOf[edge.target]? | continue
    if srcP != dstP && parentSet.contains srcP && parentSet.contains dstP then
      let key := (srcP, dstP)
      match edgeMap[key]? with
      | some (s, p) => edgeMap := edgeMap.insert key (s || edge.hasStatement, p || edge.hasProof)
      | none =>
        edgeOrder := edgeOrder.push key
        edgeMap := edgeMap.insert key (edge.hasStatement, edge.hasProof)
  let overviewEdges : Array Edge := edgeOrder.filterMap fun key =>
    edgeMap[key]?.map fun (hasStatement, hasProof) =>
      { source := key.1, target := key.2, hasStatement, hasProof }
  renderNodesDotLines overviewNodes overviewEdges {} { options with cluster := false }

private def hasAncestorParent (parentOf : Std.HashMap String String) (label ancestor : String) : Bool := Id.run do
  let mut cur := label
  let mut seen : Std.HashSet String := {}
  let mut fuel := parentOf.size + 1
  while fuel > 0 do
    fuel := fuel - 1
    match parentOf[cur]? with
    | none => return false
    | some p =>
      if p == ancestor then return true
      if seen.contains p then return false
      seen := seen.insert p
      cur := p
  return false

/-- Render DOT lines for any variant (`"full"`, `"group"`, or `"parent:<label>"`). -/
def renderVariantDotLines (input : Input) (variantKey : String) (options : Options := {}) : Array String :=
  let titles := groupTitleMap input.groups
  if variantKey == "group" then
    renderGroupOverviewDotLines input options
  else if (variantKey.take 7).toString == "parent:" then
    let parent := (variantKey.drop 7).toString
    let parentOf := input.nodes.foldl (init := ({} : Std.HashMap String String)) fun acc n =>
      match n.parent? with
      | some p => acc.insert n.label p
      | none => acc
    let subNodes := input.nodes.filter fun n =>
      n.label == parent || hasAncestorParent parentOf n.label parent
    renderNodesDotLines subNodes input.edges titles options
  else
    renderNodesDotLines input.nodes input.edges titles options

/-- Render DOT for any variant (`"full"`, `"group"`, or `"parent:<label>"`) directly from structured graph data. -/
def renderVariantDot (input : Input) (variantKey : String) (options : Options := {}) : String :=
  joinArray "\n" (renderVariantDotLines input variantKey options)

end VersoBlueprint.Runtime.GraphDot
