/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintVir.PageUi.Dom
public import VersoBlueprintRuntime.Chunk

public section
namespace VersoBlueprint.Vir.PageUi

open Lean.Vir Lean.Vir.Browser

/-- Only the completion signal crosses the native promise boundary. Keep the
decoded value in Lean, including when a sibling request evicts its cache entry. -/
structure Request (α : Type) where
  ready? : Option (Js.Promise Js.Undefined) := none
  read : DomM (Option α)

def Request.done (value : Option α) : Request α :=
  { read := pure value }

def Request.filterMap (request : Request α) (f : α → Option β) : Request β :=
  { ready? := request.ready?, read := do return (← request.read).bind f }

/-- Register both continuations through the page lifetime guard. Settling a
failed request unblocks readers with no value, allowing a later demand to retry. -/
def Request.start (bridge : HostBridge) (promise : Js.Promise Js.Any)
    (decode : Js.Any → DomM (Option α))
    (finish : Option α → DomM Unit := fun _ => pure ()) : DomM (Request α) := do
  let result ← RuntimeRef.new (none : Option α)
  let complete (value : Option α) : DomM Unit := do
    result.set value
    finish value
  let ready ← bridge.onSettled promise
    (fun raw => do
      let value ← try decode raw catch e => do
        complete none
        throw e
      complete value)
    (fun _ => complete none)
  return { ready? := some ready, read := result.get }

/-- A page has one cache per record type. Each revisioned chunk holds many
records, so the record key is used only after the shared request completes. -/
structure ChunkCache (α : Type) where
  store : ChunkStore
  decode : Js.Any → RuntimeM (Except String α)
  pending : RuntimeRef (List (String × Request α))
  recent : RuntimeRef (List (String × α))

def ChunkCache.create (store : ChunkStore) (decode : Js.Any → RuntimeM (Except String α)) :
    DomM (ChunkCache α) := do
  return { store, decode, pending := ← RuntimeRef.new [], recent := ← RuntimeRef.new [] }

/-- Page disposal aborts the bridge before dropping these references. A new
mount has fresh caches, so an old completion cannot replace its entries. -/
def ChunkCache.clear (cache : ChunkCache α) : DomM Unit := do
  cache.pending.set []
  cache.recent.set []

private def ChunkCache.capacity := 8

def ChunkCache.load (cache : ChunkCache α) (bridge : HostBridge) (loc : ChunkLocator) :
    DomM (Request α) := do
  unless cache.store.isChunkName loc.chunkName && !loc.revision.isEmpty && !loc.recordKey.isEmpty do
    return .done none
  let key := loc.chunkName
  let recent ← cache.recent.get
  if let some value := recent.lookup key then
    cache.recent.set ((key, value) :: recent.filter (·.1 != key))
    return .done (some value)
  if let some request := (← cache.pending.get).lookup key then return request
  let path ← jsStr (cache.store.directory ++ "/" ++ key)
  let promise ← bridge.fetchChunk.call path (← bridge.lifetime.getSignal)
  let request ← Request.start bridge promise
    (fun raw => do
      match ← cache.decode raw with
      | .ok chunk => return some chunk
      | .error message =>
        bridge.reportChunkFailure.callVoid path (← jsStr message)
        return none)
    fun value => do
      cache.pending.modify (·.filter (·.1 != key))
      if let some chunk := value then
        cache.recent.modify fun entries => ((key, chunk) :: entries).take ChunkCache.capacity
  cache.pending.modify ((key, request) :: ·)
  return request

end VersoBlueprint.Vir.PageUi
