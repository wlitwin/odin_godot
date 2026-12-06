package kit_net

// kit/net is Kit's replication core. It is pure Odin with no Godot imports,
// so it is unit-testable headless; the engine-facing transport lives in
// kit/netgd.
//
// The model combines commands with owned streams. It is not tick-rollback
// netcode.
//
//   * Owner streams: state with a personal owner (your movement, your aim) is
//     authoritative on its owner and interpolated by everyone else. Nothing
//     is mispredicted and nothing is resimulated. Streams are sent as
//     unreliable-sequenced snapshots with last-value semantics: a dropped
//     packet is superseded by the next one.
//   * Host-authoritative commands: shared discrete state (chests, inventory,
//     AI, damage) changes only through the intent -> command -> result
//     pipeline. The same command proc runs authoritatively on the host and,
//     when declared predictable, optimistically on the initiating client.
//     Prediction needs no hand-written undo: the snapshot of the declared
//     fields taken before the optimistic run is the revert.
//   * Transitions and effects travel on the reliable channel and are delivered
//     exactly once per peer. A predicted transition and its authoritative echo
//     share an intent id, so confirmation matches the effect that already
//     played instead of playing it again.
//
// The package holds two layers:
//
//   1. A replication substrate shared by both lanes: the wire, the field
//      descriptors, the codecs and blend math, the tick and the clock. Both the
//      session-replication lane described above and kit/sim (the simulation
//      lane, which is its own package) use it.
//   2. The session-replication lane itself: the command and owner-stream model
//      above. The substrate serves it but does not depend on it.
//
// The substrate stays in this package until a third consumer justifies a
// separate package. This is why Field_Desc carries simulation-only tuning
// fields (slack, glide, cut; their comments begin "kit/sim") and why a few
// substrate symbols sit in files that belong to the session-replication lane.
// docs/kit/sim.md calls this package the substrate layer and docs/kit/net.md
// calls it the replication core; both describe this package.
//
// Substrate, used by both lanes:
//   wire.odin    - bounds-checked little-endian Writer and Reader (the byte format).
//   delta.odin   - descriptor-driven dirty tracking: per-entity comparison
//                  copies, memcmp field masks, delta write and apply, full
//                  snapshot and restore. It also holds the field codecs
//                  (Wire_Kind) and the interpolation blend math (Lerp_Kind,
//                  angle_arc, angle_lerp) that both lanes use.
//                  Replicated fields are plain data only (ints, floats, bools,
//                  enums, fixed arrays). Strings and dynamic data travel as
//                  explicit reliable messages, never as replicated fields.
//   tick.odin    - the fixed network tick (independent of frame rate) and clock
//                  synchronization (Clock_Sync feeds both lanes' interpolation).
//   net.odin     - the shared identity types (Net_Id, Player_Id) and the id-space
//                  contract (PROVISIONAL_BIT), kept beside the values they split.
//
// Session-replication lane (kit/sim does not use these):
//   registry.odin - Net_Id to entity bookkeeping and the per-tick delta walk.
//   stream.odin   - owner-authoritative field streaming with delayed interpolation.
//   intent.odin   - intent ids, per-peer dedup windows, and the pending-prediction
//                   table whose timeout reverts the prediction.
//   command.odin  - the intent -> command -> result runtime loop.
//   edge.odin     - change presentation for the delta lane (the
//                   <class>_<field>_edge hooks).
//   later.odin    - the render-timeline delay queue (present on the viewer's clock).
//
// A few substrate pieces live in lane files: kit/sim uses quat_nlerp and the
// INTERP_CAP ring depth from stream.odin (so the nlerp and interpolation math
// exists once) and registry_accept_writes from registry.odin.
//
// The generated side (scriptgen's gd:"replicate" and @(gd_command)) produces
// Entity_Desc tables and calls into this core. Nothing here depends on code
// generation, so everything can be tested with hand-built descriptors.

// This package's wire revision, covering the substrate and session-replication
// formats only (field codecs, delta masks, stream batches, the command loop).
// It is folded into the session's fingerprint salt beside every other
// package's revision, so a wire change here bumps a constant in this package.
WIRE_REV :: u64(3) // 1: first versioned wire · 2: delta masks use subset-ordinal bits · 3: limits on packet, field and container sizes

// Stable identity of a replicated entity across the session. Allocated by the host
// (authority) — never reused within a session. 0 is the invalid id.
Net_Id :: distinct u32

NET_ID_INVALID :: Net_Id(0)

// A typed, pointer-free reference to a replicated entity. T is part of the
// TYPE, so a Net_Ref(Player) cannot be passed where Net_Ref(Chest) is wanted;
// the value on the wire/storage side stays the entity's stable id. Resolving
// Entity_Type is known. A stale or despawned reference resolves to
// (nil, false), so never keep a raw entity pointer when the lifetime can
// cross a despawn.
Net_Ref :: struct($T: typeid) {
    id: Net_Id,
}

net_ref_id :: proc(ref: Net_Ref($T)) -> Net_Id {
    return ref.id
}

net_ref_valid :: proc(ref: Net_Ref($T)) -> bool {
    return ref.id != NET_ID_INVALID
}

// One frame-local row from a generated `<entity>_all` query. `using ref`
// promotes `.id`, so the common loop reads like ordinary game objects:
//
//     for mob in mob_all(&game.boot) {
//         mob.entity.think(mob.owner)
//         remember(mob.ref) // the pointer-free part may outlive this pass
//     }
//
// The row's pointer is valid only while that entity remains live; retain ref,
// not the row or entity pointer, across a despawn boundary.
Net_Entity :: struct($T: typeid) {
    using ref: Net_Ref(T),
    entity:    ^T,
    owner:     Player_Id,
}

// The high bit of the id space is reserved for kit/sim's client-local
// provisional spawns. Authority ids count up from 1 and never reach it.
// registry_insert refuses ids that carry the bit, so a leaked provisional id
// can neither enter replication nor push next_id past 2^31. The constant lives
// here, beside the type whose value space it splits, so the contract has one
// owner; kit/sim aliases it.
PROVISIONAL_BIT :: u32(0x8000_0000)

// Transport-independent player identity: it survives reconnects and host
// migration. It is assigned at first join, reclaimed on reconnect, and never
// derived from a connection or peer handle.
Player_Id :: distinct u64

PLAYER_ID_INVALID :: Player_Id(0)

// Kit-wide rule: a composite map key is a struct, never a packed integer. A
// packed `u64(player) << 32 | id` truncates a u64 Player_Id; a struct key
// makes that mistake impossible.
