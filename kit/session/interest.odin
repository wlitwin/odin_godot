package kit_session

// Interest management (area of interest): every entity exists everywhere, but
// per-tick state is sent only to peers near it. Every peer still knows every
// entity (spawns, despawns, joins, saves and backups are all unfiltered, which
// keeps drop-in joining and host migration simple). What interest filters is
// the per-tick state traffic: a peer only receives deltas and owner-stream
// samples for entities near its focus. It is off by default; a session that
// never calls session_set_interest sends everything to everyone.
//
// The three parts:
//
//   * deltas   - collected once (one shadow commit, as without interest), then
//                composed into per-recipient batches: each peer gets the
//                segments for what it can see.
//   * re-entry - a filtered delta is lost for good, so when an entity enters a
//                peer's interest the host sends that peer a full spawn tuple
//                (the same reconcile path a same-session rejoin uses):
//                everything missed while far away, fields and blob, lands at
//                once. Hysteresis stops entities at the border from flickering
//                in and out.
//   * streams  - owners send their batches to the host instead of using the
//                transport's plain relay (the packets already pass through
//                that machine, so this adds no hop), and the host forwards
//                per recipient at entity granularity. A re-entering peer
//                needs no stream resync: samples are absolute, and the ring
//                flushes on the next warp or stamp.
//
// The session cannot know where an entity "is", because position lives in game
// fields it cannot interpret, so the game supplies a locator proc that maps
// an entity to (x, y, always). `always` marks entities with no meaningful place
// (the world or level entity, global timers): they are relevant to everyone,
// permanently.

import knet "godot:kit/net"
import "core:slice"

// `z` completes the position for 3D worlds; a 2D game returns 0 and the
// math collapses to the plane (the focus default matches, so 2D callers of
// session_set_focus never pass it).
Locator_Proc :: proc(user: rawptr, id: knet.Net_Id, entity: rawptr) -> (x, y, z: f32, always: bool)

// Host: turn interest management on (radius <= 0 turns it off). `hysteresis`
// widens the exit edge so an entity at the border does not flicker in and out
// (enter at `radius`, leave at `radius + hysteresis`). Call any time: joiners
// learn the host's filtering mode from their welcome, and a mid-run change
// is announced to everyone already connected (SES_AOI). Client streams route
// through the host authority gateway in either mode.
session_set_interest :: proc(s: ^Session, radius: f32, hysteresis: f32, user: rawptr, locator: Locator_Proc) {
    context.allocator = ses_allocator(s) // the SES_AOI re-declare's writer is the session's, not the caller's frame's
    was := interest_on(s)
    s.interest_r = radius
    s.interest_hys = hysteresis
    s.interest_user = user
    s.locator = locator

    if s.ran && s.is_host && s.send != nil && interest_on(s) != was {
        w := knet.writer_make()
        defer knet.writer_destroy(&w)
        knet.write_u8(&w, SES_AOI)
        knet.write_bool(&w, interest_on(s))
        broadcast(s, knet.writer_bytes(&w), .Reliable)
    }
}

// Host: where `player` is looking from, almost always their avatar, fed
// every host frame. A player with no focus yet receives everything (a safe
// default: filtering starts once the game says where they are).
// `z` defaults to zero for 2D games.
session_set_focus :: proc(s: ^Session, player: knet.Player_Id, x, y: f32, z: f32 = 0) {
    // A zero map captures context.allocator at its first insert and keeps it
    // from then on, so this one line decides where s.focus lives for the
    // whole run. This is called every host frame from game code, so the first
    // caller could be running under any ambient allocator: a frame arena would
    // give the session a map that is freed underneath it. The session
    // allocator is used explicitly instead.
    context.allocator = ses_allocator(s)
    s.focus[player] = {x, y, z}
}

@(private)
interest_on :: proc(s: ^Session) -> bool {
    return s.is_host && s.interest_r > 0 && s.locator != nil
}

// A struct key, not a packed u64: `u64(player) << 32 | u64(id)` would
// truncate Player_Id to 32 bits, which is safe only while ids stay small, and
// nobody re-checks an invariant like that when it stops holding.
@(private)
Interest_Key :: struct {
    player: knet.Player_Id,
    id:     knet.Net_Id,
}

@(private = "file")
ikey :: proc(player: knet.Player_Id, id: knet.Net_Id) -> Interest_Key {
    return Interest_Key{player, id}
}

@(private = "file")
d2 :: proc(a: [3]f32, bx, by, bz: f32) -> f32 {
    dx, dy, dz := bx - a.x, by - a.y, bz - a.z
    return dx * dx + dy * dy + dz * dz
}

// Host, once per network tick before the delta send: refresh every peer's
// interest set. Entering sends the full spawn tuple (the resync of missed
// state); leaving just forgets the entity, and the peer keeps a stale copy
// until it re-enters.
@(private)
interest_tick :: proc(s: ^Session) {
    for pid, p in s.players {
        if !p.connected || pid == s.me {
            continue
        }

        focus, watching := s.focus[pid]

        if !watching {
            continue // no focus yet: this peer receives everything (see below)
        }

        for id in s.types {
            e, live := s.reg.entries[id]

            if !live {
                continue
            }

            x, y, z, always := s.locator(s.interest_user, id, e.entity)
            key := ikey(pid, id)
            in_set := s.interest[key]
            lim := in_set ? s.interest_r + s.interest_hys : s.interest_r
            dd := d2(focus, x, y, z)
            near := always || dd <= lim * lim

            if near {
                // Squared distance, for the bandwidth budget's nearest-first tiebreak
                // (always-visible entities count as centered, 0).
                s.interest_d2[key] = always ? 0 : dd

                if !in_set {
                    s.interest[key] = true
                    // The re-entry resync: everything this peer missed while the
                    // entity was out of sight, in one reconciling spawn tuple.
                    w := knet.writer_make()
                    defer knet.writer_destroy(&w)
                    knet.write_u8(&w, SES_SPAWN)
                    write_spawn_tuple(s, &w, id)
                    session_send_packet(s, p.peer, knet.writer_bytes(&w), .Reliable)
                }
            } else if in_set {
                delete_key(&s.interest, key)
                delete_key(&s.interest_d2, key)
            }
        }
    }
}

// Is `id` currently in `player`'s interest? Peers with no focus see all.
@(private)
interest_has :: proc(s: ^Session, player: knet.Player_Id, id: knet.Net_Id) -> bool {
    if _, watching := s.focus[player]; !watching {
        return true
    }

    return s.interest[ikey(player, id)]
}

// Shared freshness query for higher-level lanes (notably kit/sim snapshots).
// With no focus or interest configured it returns true, which is the plain
// broadcast behavior. Existence remains global; this only decides whether a
// per-tick state row is useful to this recipient now.
session_interest_contains :: proc(s: ^Session, player: knet.Player_Id, id: knet.Net_Id) -> bool {
    return interest_has(s, player, id)
}

session_interest_distance_sq :: proc(
    s: ^Session,
    player: knet.Player_Id,
    id: knet.Net_Id,
) -> (
    distance_sq: f32,
    known: bool,
) {
    if _, focused := s.focus[player]; !focused {
        return 0, false
    }

    distance_sq, known = s.interest_d2[ikey(player, id)]
    return
}

// Host: the interest-aware SES_STATE send: one collection (one shadow
// commit), then one composition per recipient. Returns the dirty count for the
// host's own state events.
@(private)
interest_send_state :: proc(s: ^Session, changed: ^[dynamic]knet.Net_Id) -> int {
    scratch := knet.writer_make(4096, context.temp_allocator)
    segs := make([dynamic]knet.Delta_Seg, context.temp_allocator)
    dirty := knet.registry_collect_deltas(&scratch, &s.reg, &segs, changed)

    if dirty == 0 {
        return 0
    }

    for pid, p in s.players {
        if !p.connected || pid == s.me {
            continue
        }

        w := knet.writer_make(256, context.temp_allocator)
        knet.write_u8(&w, SES_STATE)
        count_at := len(w.buf)
        knet.write_u16(&w, 0)
        count := 0

        for seg in segs {
            if !interest_has(s, pid, seg.id) {
                continue
            }

            append(&w.buf, ..scratch.buf[seg.from:seg.to])
            count += 1
        }

        if count == 0 {
            continue
        }

        w.buf[count_at] = u8(count)
        w.buf[count_at + 1] = u8(count >> 8)
        session_send_packet(s, p.peer, knet.writer_bytes(&w), .Reliable)
    }

    return dirty
}

// Split a raw stream batch (everything after the SES_STREAM tag: the sender
// stamp, then self-describing [id][warp][len][bytes] segments) into
// per-recipient batches and send them. Used by the host both for its OWN
// outgoing batch and to forward a client owner's batch (exclude the origin).
@(private)
interest_route_streams :: proc(s: ^Session, raw: []u8, exclude: Peer_Id, tick: u64 = 0) {
    // The registry owns the batch layout end to end; this routing only ever
    // sees opaque per-entity ranges to copy, so a wire change there cannot
    // silently split batches wrongly here.
    segs := make([dynamic]knet.Delta_Seg, 0, 16, context.temp_allocator)
    sender_now, ok := knet.registry_collect_stream_segs(raw, &segs)

    if !ok {
        return // torn batch: forward nothing (the next tick supersedes)
    }

    budget := s.cfg.stream_budget

    for pid, p in s.players {
        if !p.connected || pid == s.me || p.peer == exclude {
            continue
        }

        // The peer's interested segments, in the order they will be sent. With a
        // budget on, that order is priority: stalest first (so nothing starves),
        // nearest breaking ties, and only the prefix that fits is sent, with the
        // rest deferred to a later tick when their staleness has grown. With no
        // budget the registry's own order stands and everyone gets everything.
        picks := make([dynamic]knet.Delta_Seg, 0, len(segs), context.temp_allocator)

        for seg in segs {
            if interest_has(s, pid, seg.id) {
                append(&picks, seg)
            }
        }

        if budget > 0 && len(picks) > 0 {
            interest_prioritize(s, pid, tick, picks[:])
        }

        w := knet.writer_make(128, context.temp_allocator)
        knet.write_u8(&w, SES_STREAM)
        knet.write_f64(&w, sender_now)
        count_at := len(w.buf)
        knet.write_u16(&w, 0)
        n := 0
        used := 0

        for seg in picks {
            size := seg.to - seg.from

            if budget > 0 && n > 0 && used + size > budget {
                break // the peer's share is full; the rest go on a later tick
            }

            append(&w.buf, ..raw[seg.from:seg.to])
            used += size
            n += 1

            if budget > 0 {
                s.stream_sent[ikey(pid, seg.id)] = tick // reset this pair's staleness
            }
        }

        if n == 0 {
            continue
        }

        assert(n <= int(max(u16)))
        knet.writer_patch_u16(&w, count_at, u16(n))
        session_send_packet(s, p.peer, knet.writer_bytes(&w), .Stream)
    }
}

// Sort a peer's interested segments into send order for the budget: stalest
// first (tick minus the tick this pair last shipped), so an entity skipped for
// the budget moves up the queue until it is sent; then nearest first (smaller
// squared distance). A never-sent pair reads as maximally stale and leads.
// The sort is stable, so equal keys keep the registry's order.
@(private = "file")
interest_prioritize :: proc(s: ^Session, pid: knet.Player_Id, tick: u64, picks: []knet.Delta_Seg) {
    // Odin's sort predicate takes no context, so compute each segment's score
    // into a parallel array (its staleness and distance are fixed for this tick) and sort that.
    Score :: struct {
        seg:   knet.Delta_Seg,
        stale: u64,
        d2:    f32,
    }

    scored := make([]Score, len(picks), context.temp_allocator)

    for seg, i in picks {
        last, sent := s.stream_sent[ikey(pid, seg.id)]
        stale := sent ? tick - last : max(u64) // never shipped: maximally stale
        scored[i] = Score {
            seg   = seg,
            stale = stale,
            d2    = s.interest_d2[ikey(pid, seg.id)],
        }
    }

    slice.stable_sort_by(
        scored,
        proc(a, b: Score) -> bool {
            if a.stale != b.stale {
                return a.stale > b.stale
            } // stalest first

            return a.d2 < b.d2 // then nearest
        },
    )

    for sc, i in scored {
        picks[i] = sc.seg
    }
}

// Forget an entity everywhere (despawn) or a player entirely (teardown).
@(private)
interest_forget_entity :: proc(s: ^Session, id: knet.Net_Id) {
    for pid in s.players {
        delete_key(&s.interest, ikey(pid, id))
    }
}

@(private)
interest_forget_player :: proc(s: ^Session, player: knet.Player_Id) {
    delete_key(&s.focus, player)

    for id in s.types {
        delete_key(&s.interest, ikey(player, id))
    }
}
