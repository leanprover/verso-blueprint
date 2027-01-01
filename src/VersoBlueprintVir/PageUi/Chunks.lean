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
def Request.start {raw : Type} [JsHandleView raw] (bridge : HostBridge) (promise : Js.Promise raw)
    (decode : raw → DomM (Option α))
    (finish : Option α → DomM Unit := fun _ => pure ()) : DomM (Request α) := do
  let result ← RuntimeRef.new (none : Option α)
  let complete (value : Option α) : DomM Unit := do
    result.set value
    finish value
  let ready ← bridge.scope.onSettled promise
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
  private mk ::
  private bridge : HostBridge
  private store : ChunkStore
  private decode : Js.Any → RuntimeM (Except String α)
  private pending : RuntimeRef (List (String × Request α))
  private recent : RuntimeRef (RecentChunks α)

def ChunkCache.create (bridge : HostBridge) (store : ChunkStore)
    (decode : Js.Any → RuntimeM (Except String α)) : DomM (ChunkCache α) := do
  let pending ← RuntimeRef.new []
  let recent ← RuntimeRef.new RecentChunks.empty
  -- The scope aborts first. No late completion can replace a new mount's entries.
  bridge.scope.addDisposer do
    pending.set []
    recent.set .empty
  return { bridge, store, decode, pending, recent }

def ChunkCache.load (cache : ChunkCache α) (loc : ChunkLocator) :
    DomM (Request α) := do
  unless cache.store.isChunkName loc.chunkName && !loc.revision.isEmpty && !loc.recordKey.isEmpty do
    return .done none
  let key := loc.chunkName
  if let some value ← cache.recent.modifyGet (·.getAndPromote key) then
    return .done (some value)
  if let some request := (← cache.pending.get).lookup key then return request
  let bridge := cache.bridge
  let path ← jsStr (cache.store.directory ++ "/" ++ key)
  let promise ← bridge.fetchChunk.call path bridge.scope.signal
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
        cache.recent.modify (·.insert key chunk)
  cache.pending.modify ((key, request) :: ·)
  return request

end VersoBlueprint.Vir.PageUi
