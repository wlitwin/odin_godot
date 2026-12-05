package kit_net

// edge is change presentation for the delta lane: the machinery behind the
// generated `<class>_<field>_edge` hooks. Deltas carry state, but one-shot
// reactions (a hurt flash, a goal horn, a floor fanfare) need the transition.
// Declare a plain proc named for the field, and this machinery keeps the
// previous-value copy, does the comparison, and applies the resynchronization
// rule, so the game needs no hand-written `seen_*` copy.
//
// Semantics:
//
//   * Net change per frame, never per apply. A predicting client may write a
//     delta-lane field several times inside one frame (optimistic apply,
//     rejection, the replay during reconciliation). The hook fires once, for
//     what actually changed since the last frame, or not at all when the
//     changes cancel out.
//   * The unit of comparison is the field. A tagged plain-data struct or fixed
//     array is one field (one dirty bit, one wire unit), so fields that must
//     edge together (a scoreboard's l/r/won) are placed in one struct and
//     receive one hook with the whole old and new value. Grouping is a choice
//     in the data model, not a framework mode.
//   * First sight and resynchronization record the value silently. Values at
//     spawn are a baseline, not an edge, and a wholesale catch-up (interest
//     re-entry, a snapshot over live state) is not gameplay. Both update the
//     previous-value copy without firing a hook.
//   * An edge says "it changed"; a presentation event says "it happened N
//     times". Two hits coalescing into one network tick were always one delta,
//     so they are one edge. When the count or the arguments matter, use a
//     presentation event: the simulation lane's mine-form `_fx`, or a verb.
//
// Delta lane only: predicted fields are resimulated (their presentation events
// use the mine-form `_fx`), and owner-streamed fields interpolate every frame
// (drive visuals from the fields). scriptgen enforces this at build time.

import "core:mem"

// One generated edge hook: cast, dereference the old value, and call the
// author's proc with the game pointer (the entity factory's user data, the same
// `game` every `_then` receives).
Edge_Thunk :: proc(entity: rawptr, game: rawptr, old: rawptr)

Edge_Desc :: struct {
    field: int, // index into Entity_Desc.fields; the unit of comparison is the field
    fire:  Edge_Thunk,
}

// Byte size of one entity's previous-value copy (its edge-declared fields, packed).
@(private)
edge_shadow_size :: proc(set: ^Command_Set) -> int {
    n := 0

    for e in set.edges {
        n += set.entity_desc.fields[e.field].size
    }

    return n
}

// Pack the entity's current edge-field bytes into its previous-value copy.
@(private = "file")
edge_capture :: proc(e: ^Registry_Entry) {
    off := 0

    for ed in e.set.edges {
        f := e.set.entity_desc.fields[ed.field]
        mem.copy(&e.edge_shadow[off], rawptr(uintptr(e.entity) + f.offset), f.size)
        off += f.size
    }
}

// A deferred fire: game code runs after the walk, because a hook may spawn or
// despawn entities and firing mid-iteration would modify the map being walked.
@(private = "file")
Edge_Fire :: struct {
    id:   Net_Id,
    edge: int, // index into set.edges
    old:  []u8, // temp copy of the pre-change bytes
}

// The per-frame pass: diff every edge-declaring entity against its previous
// values, commit, then fire the hooks for what changed, in descriptor order
// per entity. Call once per frame with the game pointer (the session does this
// at the end of session_tick, on host and client alike, so the authority's own
// changes produce edges the same way with no role branches). Returns the
// number of hooks fired.
registry_edges_tick :: proc(reg: ^Registry, game: rawptr) -> int {
    fires := make([dynamic]Edge_Fire, context.temp_allocator)

    for _, &e in reg.entries {
        if len(e.set.edges) == 0 {
            continue
        }

        if !e.edge_seeded {
            // First sight: the spawn values are the baseline, not an edge.
            edge_capture(&e)
            e.edge_seeded = true
            continue
        }

        off := 0

        for ed, i in e.set.edges {
            f := e.set.entity_desc.fields[ed.field]
            cur := ([^]u8)(rawptr(uintptr(e.entity) + f.offset))

            if mem.compare(cur[:f.size], e.edge_shadow[off:off + f.size]) != 0 {
                old := make([]u8, f.size, context.temp_allocator)
                copy(old, e.edge_shadow[off:off + f.size])
                append(&fires, Edge_Fire{id = e.id, edge = i, old = old})
                // Commit before firing: a hook that changes its own field
                // simply produces an edge next frame and never re-enters this one.
                copy(e.edge_shadow[off:off + f.size], cur[:f.size])
            }

            off += f.size
        }
    }

    for fr in fires {
        e, ok := &reg.entries[fr.id]

        if !ok || fr.edge >= len(e.set.edges) {
            continue // an earlier hook despawned it: nothing left to present on
        }

        e.set.edges[fr.edge].fire(e.entity, game, raw_data(fr.old))
    }

    return len(fires)
}

// Silent re-seed for one entity: a wholesale catch-up (interest re-entry, a
// redundant spawn tuple, a snapshot over live state) is not gameplay, so the
// previous-value copy adopts the caught-up values without firing. The session
// calls this on its Ev_Resynced path.
registry_edges_commit :: proc(reg: ^Registry, id: Net_Id) {
    if e, ok := &reg.entries[id]; ok && len(e.set.edges) > 0 {
        edge_capture(e)
        e.edge_seeded = true
    }
}
