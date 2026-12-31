/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.GraphDot
public import VersoBlueprintVir.PageUi.Dom

public section

namespace VersoBlueprint.Vir.GraphDot

open Lean.Vir
open scoped Lean.Vir.Js
open VersoBlueprint.Vir.PageUi
open VersoBlueprint.Runtime.GraphDot

private def readVisual (obj : Js.Any) : RuntimeM Visual := do
  let defaults : Visual := {}
  if !(← jsIsPresent obj) then return defaults
  let peripheries := match ← jsFloatField? obj "peripheries" with
    | some f => if f >= (0 : Float) then f.toUInt64.toNat else defaults.peripheries
    | none => defaults.peripheries
  return {
    shape := (← jsStringField? obj "shape").getD defaults.shape
    style := (← jsStringField? obj "style").getD defaults.style
    fillcolor := (← jsStringField? obj "fillcolor").getD defaults.fillcolor
    color := (← jsStringField? obj "color").getD defaults.color
    penwidth := (← jsStringField? obj "penwidth").getD defaults.penwidth
    fontcolor := (← jsStringField? obj "fontcolor").getD defaults.fontcolor
    peripheries
    gradientangle? := ← jsStringField? obj "gradientangle"
    tooltip? := ← jsStringField? obj "tooltip"
  }

private def readNode (obj : Js.Any) : RuntimeM Node := do
  let label ← jsStringField obj "label"
  let displayLabel := (← jsStringField? obj "displayLabel").getD label
  let parent? ← jsStringField? obj "parent"
  let href? ← jsStringField? obj "href"
  let cssClass? ← jsStringField? obj "cssClass"
  let visualVal ← Js.Object.get obj (← jsStr "visual")
  let visual ← readVisual visualVal
  return { label, displayLabel, parent?, href?, cssClass?, visual }

private def readEdge (obj : Js.Any) : RuntimeM Edge := do
  let source ← jsStringField obj "source"
  let target ← jsStringField obj "target"
  let axesVal ← Js.Object.get obj (← jsStr "axes")
  let mut hasStatement := false
  let mut hasProof := false
  if let some axesArr ← jsAsArray? axesVal then
    for item in ← axesArr.toLeanArray do
      let axis ← jsAsString item
      if axis == "statement" then hasStatement := true
      else if axis == "proof" then hasProof := true
  return { source, target, hasStatement, hasProof }

private def readGroup (obj : Js.Any) : RuntimeM Group := do
  let label ← jsStringField obj "label"
  let title := (← jsStringField? obj "title").getD label
  return { label, title }

private def readOptions (obj : Js.Any) : RuntimeM Options := do
  let defaults : Options := {}
  if !(← jsIsPresent obj) then return defaults
  let direction := (← jsStringField? obj "direction").getD defaults.direction
  let pack ← jsBoolFieldD obj "pack" defaults.pack
  let cluster ← jsBoolFieldD obj "cluster" defaults.cluster
  let transitiveReduction ← jsBoolFieldD obj "transitiveReduction" defaults.transitiveReduction
  let reduceStatement ← jsBoolFieldD obj "reduceStatement" defaults.reduceStatement
  let reduceProof ← jsBoolFieldD obj "reduceProof" defaults.reduceProof
  let bgcolor := (← jsStringField? obj "bgcolor").getD defaults.bgcolor
  let includeLinks ← jsBoolFieldD obj "includeLinks" defaults.includeLinks
  return {
    direction
    pack
    cluster
    transitiveReduction
    reduceStatement
    reduceProof
    bgcolor
    includeLinks
  }

/-- Read structured `GraphData` directly from JS (zero JSON parsing). -/
def readInputM (graphData : Js.Object) : RuntimeM Input := do
  let nodesVal ← jsField graphData "nodes"
  let edgesVal ← jsField graphData "edges"
  let groupsVal ← jsField graphData "groups"
  let nodes ← match ← jsAsArray? nodesVal with
    | some arr => (← arr.toLeanArray).mapM readNode
    | none => pure #[]
  let edges ← match ← jsAsArray? edgesVal with
    | some arr => (← arr.toLeanArray).mapM readEdge
    | none => pure #[]
  let groups ← match ← jsAsArray? groupsVal with
    | some arr => (← arr.toLeanArray).mapM readGroup
    | none => pure #[]
  return { nodes, edges, groups }

/-- Render DOT for a variant directly from structured browser `GraphData` and options. -/
def renderDotM (graphData : Js.Object) (variantKey : String) (optionsObj : Js.Any) :
    RuntimeM String := do
  let input ← readInputM graphData
  let options ← readOptions optionsObj
  return renderVariantDot input variantKey options

end VersoBlueprint.Vir.GraphDot
