package kit_session

// backup covers migration readiness and host succession. It is a session
// subsystem like interest, profile and stats: it has its own wire kinds
// (SES_BACKUP, SES_SUCCESSOR), its own network-tick slot (backup_slot: target
// election and refresh cadence), takes part in the welcome sequence (it
// re-sends the successor announcement) and in resume (session_host_resume is
// this subsystem's largest operation), and keeps its run state
// (backup_*, succ_*, successor*) in Session_Run. The "adding a subsystem"
// checklist in session.md names those touchpoints; this file is one of the
// worked examples.
//
// The shape: the host periodically sends a complete re-hostable snapshot to
// the eldest connected client (the designated backup host), and separately
// broadcasts who would become the successor and how to reach them (the
// transport rendezvous blob, opaque to the session). When the host goes away,
// every peer already holds the answer: the designated client resumes from its
// backup, and the rest reconnect to the rendezvous. Saving a run to disk and
// surviving a lost host use the same snapshot contract: kit/save wraps
// session_snapshot in a versioned envelope.

import "core:strings"
import knet "godot:kit/net"

BACKUP_GAME_BLOB_MAX_BYTES :: 256 * 1024
SUCCESSOR_INFO_MAX_BYTES :: 4096

// The eldest connected client (lowest Player_Id): deterministic, and stable
// across everything except that player leaving.
@(private = "file")
backup_target :: proc(s: ^Session) -> knet.Player_Id {
    best := knet.PLAYER_ID_INVALID

    for _, p in s.players {
        if !p.connected || p.id == s.me || p.spectator {
            continue // a watcher can never become the successor
        }

        if best == knet.PLAYER_ID_INVALID || p.id < best {
            best = p.id
        }
    }

    return best
}

// The host's network-tick slot (called at the stats cadence, about 2 Hz): keep
// the eldest connected client holding a fresh re-hostable snapshot, refreshed
// on the interval and immediately when the target changes (the first client
// seats, or the old target leaves). Never on a dedicated server: migration
// answers a host who is also a player leaving, while a server is restarted.
@(private)
backup_slot :: proc(s: ^Session, t: u64) {
    if !s.replicating || s.dedicated {
        return
    }

    target := backup_target(s)

    if target == knet.PLAYER_ID_INVALID {
        return
    }

    if target != s.backup_target || t - s.backup_tick >= s.backup_every {
        if target != s.backup_target {
            // The successor changed: tell the game (it computes the
            // rendezvous info); the successor broadcast follows from
            // session_set_successor_info.
            append(&s.events, Ev_Backup_Target{player = target})
        }

        s.backup_target = target
        s.backup_tick = t
        p, _ := s.players[target]
        send_backup(s, p.peer)
    }
}

// The re-hostable snapshot: everything needed to become the host of this
// run: the identity table (hashed tokens), roster names, allocation counters,
// the stat registry, and every committed entity as a spawn tuple.
// session_host_resume parses it. Two users: the backup-host wire (below) and
// kit/save, which wraps it in a versioned file envelope. Saving a run and
// surviving a lost host use the same contract.
//
// Layout: [next_player u64][host_id u64]
//         [cols u8] x [name string]
//         [players u16] x ([id u64][name string][token_hash u64][cols x i64])
//         [locked bool][denied u16] x ([token_hash u64][id u64])
//         [next_net_id u32]
//         [entities u16] x the SES_SPAWN tuple
session_snapshot :: proc(s: ^Session, w: ^knet.Writer) {
    assert(s.is_host, "the authority owns the truth being snapshotted")
    knet.write_u64(w, u64(s.next_player))
    // Who is hosting when this snapshot is taken. A successor reads it back as
    // the previous host's id and re-owns that player's entities to itself:
    // otherwise the world entities the lost host was streaming (owner = its
    // player id) would freeze on every screen. It is s.me, not a fixed HOST
    // id, because a successor that became host carries its own id, and the
    // hash-0 "never joined" host marker is ambiguous once a migration leaves
    // the previous host's row in the roster.
    knet.write_u64(w, u64(s.me))
    knet.write_u8(w, u8(len(s.stat_names)))

    for n in s.stat_names {
        knet.write_string(w, n)
    }

    assert(len(s.players) <= int(max(u16)))
    assert(len(s.players) <= knet.MAX_CONTAINER_ITEMS)
    knet.write_u16(w, u16(len(s.players)))

    for _, p in s.players {
        knet.write_player_id(w, p.id)
        knet.write_string(w, p.name)
        hash := u64(0)

        for h, id in s.tokens {
            if id == p.id {
                hash = h
            }
        }

        knet.write_u64(w, hash) // 0 for the host itself (hosts never JOINed)
        row, _ := s.stats[p.id]

        for i in 0 ..< len(s.stat_names) {
            knet.write_i64(w, row[i])
        }
    }

    // The ban list and lock travel with the roster: a ban outlives the host that
    // issued it and a locked room stays locked through a takeover. Otherwise a
    // banned player could wait for the migration and walk back in.
    knet.write_bool(w, s.locked)
    assert(len(s.denied) <= int(max(u16)))
    assert(len(s.denied) <= knet.MAX_CONTAINER_ITEMS)
    knet.write_u16(w, u16(len(s.denied)))

    for h, id in s.denied {
        knet.write_u64(w, h)
        knet.write_player_id(w, id)
    }

    knet.write_u32(w, u32(s.reg.next_id))
    write_committed_entities(s, w)
}

// Host-side state the session cannot know about (wave directors, AI clocks,
// quest flags), written into every backup so a new host resumes the campaign,
// not just the roster and entities (the same split kit/save's envelope makes;
// write the same bytes in both).
Backup_Blob_Proc :: proc(user: rawptr, w: ^knet.Writer)

// Install the game-blob writer for backups (pre-start wiring; survives
// *_start like the rest). Without one, backups carry an empty blob and a
// takeover restores the world but not the game state around it.
session_set_backup_blob :: proc(s: ^Session, user: rawptr, write: Backup_Blob_Proc) {
    s.backup_blob_user = user
    s.backup_blob = write
}

// Split a received backup payload into the game's blob and the re-hostable
// session snapshot (what session_host_resume consumes). ok=false when no backup
// has arrived (this peer was never the designated holder) or it is malformed.
// It returns copies (temp-allocated by default) on purpose: the resume you are
// about to run re-initializes the session, which frees the stored payload, so
// slices into it would dangle when you need them.
session_backup_parts :: proc(
    s: ^Session,
    allocator := context.temp_allocator,
) -> (
    game_blob: []u8,
    snapshot: []u8,
    ok: bool,
) {
    if len(s.backup) < 4 {
        return nil, nil, false
    }

    r := knet.reader_make(s.backup)
    n := int(knet.read_u32(&r))

    if r.err || n < 0 || n > BACKUP_GAME_BLOB_MAX_BYTES || r.off > len(s.backup) || n > len(s.backup) - r.off {     // <0: 32-bit wrap on hostile lengths
        return nil, nil, false
    }

    game_blob = make([]u8, n, allocator)
    copy(game_blob, s.backup[r.off:r.off + n])
    snapshot = make([]u8, len(s.backup) - r.off - n, allocator)
    copy(snapshot, s.backup[r.off + n:])
    return game_blob, snapshot, true
}

// Host: how peers find the successor if you are lost: an opaque transport blob
// (address:port for ENet, a lobby id for Steam, a room code for WebRTC).
// Call from Ev_Backup_Target (the session names who; the transport layer
// knows where); it is broadcast immediately and to every later joiner. With no
// info set, losing the host ends the run: Ev_Host_Left, with no automatic reconnect.
session_set_successor_info :: proc(s: ^Session, info: []u8) {
    assert(s.is_host)
    assert(len(info) <= SUCCESSOR_INFO_MAX_BYTES, "successor rendezvous exceeds SUCCESSOR_INFO_MAX_BYTES")
    context.allocator = ses_allocator(s) // succ_info is owned run state, freed in run_destroy — copy it under the stored allocator
    delete(s.succ_info)
    s.succ_info = make([]u8, len(info))
    copy(s.succ_info, info)
    send_successor(s, BROADCAST_PEER)
}

// The successor announcement's bytes, in a form you cannot print by accident.
//
// The rendezvous is a typed binary record (a kind byte, a length-prefixed
// address, a u16 port). If it were a plain []u8, a game logging its successor
// could write `string(info)` and it would compile ([]u8 converts to string, and
// so does a `distinct []u8`) but print raw bytes into the log.
//
// A struct is the smallest thing the compiler refuses to stringify. The bytes
// are still available for anyone who means to use them (`info.bytes`); what is
// prevented is the accident. To render one for a person, decode it with
// netgd.succession_decode, then netgd.succession_describe.
Successor_Info :: struct {
    bytes: []u8,
}

// Who the successor is, and the rendezvous blob. It answers on both roles: a
// client reads what the wire delivered; the host reads what it authored (it
// wrote the announcement, so an empty answer to its own question would be
// surprising to the `_backup_target` hooks).
session_successor :: proc(s: ^Session) -> (knet.Player_Id, Successor_Info) {
    if s.is_host {
        return s.backup_target, {bytes = s.succ_info}
    }

    return s.successor, {bytes = s.successor_info}
}

// Called here and by the welcome sequence (a late joiner hears the standing announcement).
@(private)
send_successor :: proc(s: ^Session, to: Peer_Id) {
    if len(s.succ_info) == 0 {
        return
    }

    w := knet.writer_make()
    defer knet.writer_destroy(&w)
    knet.write_u8(&w, SES_SUCCESSOR)
    knet.write_player_id(&w, s.backup_target)
    knet.write_bytes(&w, s.succ_info)

    if to == BROADCAST_PEER {
        broadcast(s, knet.writer_bytes(&w), .Reliable)
    } else {
        session_send_packet(s, to, knet.writer_bytes(&w), .Reliable)
    }
}

@(private = "file")
send_backup :: proc(s: ^Session, peer: Peer_Id) {
    w := knet.writer_make()
    defer knet.writer_destroy(&w)
    knet.write_u8(&w, SES_BACKUP)
    // [blob_len u32][game blob][session snapshot] — parts split it back out.
    blob := knet.writer_make()
    defer knet.writer_destroy(&blob)

    if s.backup_blob != nil {
        s.backup_blob(s.backup_blob_user, &blob)
    }

    assert(
        len(knet.writer_bytes(&blob)) <= BACKUP_GAME_BLOB_MAX_BYTES,
        "backup game blob exceeds BACKUP_GAME_BLOB_MAX_BYTES",
    )
    knet.write_u32(&w, u32(len(knet.writer_bytes(&blob))))
    append(&w.buf, ..knet.writer_bytes(&blob))
    session_snapshot(s, &w)
    session_send_packet(s, peer, knet.writer_bytes(&w), .Reliable)
}

// Client: the designated backup host keeps the blob, opaque, replacing any
// older one. Parsing happens only if this peer ever resumes. (The packet switch
// checks the role before calling.)
@(private)
backup_recv :: proc(s: ^Session, r: ^knet.Reader) {
    blob := knet.reader_remaining(r)
    delete(s.backup)
    s.backup = make([]u8, len(blob))
    copy(s.backup, blob)
    s.backup_at = s.now
    append(&s.events, Ev_Backup_Received{size = len(blob)})
}

// Client: who the successor is, and how to find them. (Role-checked by the
// packet switch; the sticky r.err is returned for the malformed counter.)
@(private)
successor_recv :: proc(s: ^Session, r: ^knet.Reader) {
    succ := knet.read_player_id(r)
    info := knet.read_bytes_limited(r, SUCCESSOR_INFO_MAX_BYTES)

    if r.err || len(knet.reader_remaining(r)) != 0 {
        r.err = true
        return
    }

    s.successor = succ
    delete(s.successor_info)
    s.successor_info = make([]u8, len(info))
    copy(s.successor_info, info)
}

// Become the host of a run someone else was hosting, from a backup blob this
// session (or a previous run's session) received as the designated backup.
// Call on a fresh session with the factory already installed; `me` is the
// caller's own Player_Id from the previous run. Every other player comes back
// disconnected: they rejoin with their tokens and reclaim ids, stats, and
// owned entities exactly like any reconnect. That includes the previous host,
// if it started with a token (session_host_start's `token` param); without
// one it returns as a new player.
//
// The previous host's avatar: the re-own sweep below hands the previous host's
// NPCs to the successor so they keep running, but its own player body is
// parked with its departed seat (owner unchanged, like any disconnected
// client's), so the former host reconnecting under its token reseats and
// re-embodies the body it left standing. The session tells the two apart by
// entity kind: `gd:"entity=Runner:2,avatar"` on the scene tag, through
// kboot.boot_entities and session_set_avatar_type. An avatar kind left
// undeclared is treated as an NPC by the sweep and gets adopted. (A census
// keyed on the owner at spawn time goes stale as soon as ownership transfers;
// a game that moves entity ownership must handle Ev_Owner_Changed.)
// Returns false on a corrupt blob (destroy the session and start clean).
session_host_resume :: proc(s: ^Session, me: knet.Player_Id, name: string, backup: []u8) -> bool {
    assert(s.factory_make != nil, "resume recreates entities through the factory — install it first")
    assert(len(name) <= PLAYER_NAME_MAX_BYTES, "player name exceeds PLAYER_NAME_MAX_BYTES")
    // Pure structural pass before session_init wipes the current run or any
    // factory/map allocation occurs. A malformed persistence blob is a no-op.
    probe := knet.reader_make(backup)

    if !knet.reader_admit_packet(&probe) {
        return false
    }

    _ = knet.read_u64(&probe)
    _ = knet.read_u64(&probe)
    pcols := int(knet.read_u8(&probe))

    if probe.err || pcols == 0 || pcols > MAX_STAT_COLS {
        return false
    }

    for _ in 0 ..< pcols {
        _ = knet.read_string_limited(&probe, STAT_NAME_MAX_BYTES)
    }

    pplayers := int(knet.read_u16(&probe))

    if !knet.reader_admit_count(&probe, pplayers, 18 + pcols * 8) {
        return false
    }

    for _ in 0 ..< pplayers {
        _ = knet.read_player_id(&probe)
        _ = knet.read_string_limited(&probe, PLAYER_NAME_MAX_BYTES)
        _ = knet.read_u64(&probe)

        for _ in 0 ..< pcols {
            _ = knet.read_i64(&probe)
        }
    }

    _ = knet.read_bool(&probe)
    pdenied := int(knet.read_u16(&probe))

    if !knet.reader_admit_count(&probe, pdenied, 16) {
        return false
    }

    for _ in 0 ..< pdenied {
        _ = knet.read_u64(&probe)
        _ = knet.read_player_id(&probe)
    }

    _ = knet.read_u32(&probe)
    pentities := int(knet.read_u16(&probe))

    if !knet.reader_admit_count(&probe, pentities, 28) {
        return false
    }

    for _ in 0 ..< pentities {
        if !spawn_tuple_probe(&probe) {
            return false
        }
    }

    if probe.err || len(knet.reader_remaining(&probe)) != 0 {
        return false
    }

    // The successor carries every player's profile row into the resumed run:
    // keep_profiles=true lifts the table over the run reset (see session_init).
    session_init(s, true) // resolves + stores s.allocator (a fresh session's first start)
    context.allocator = ses_allocator(s) // the resumed roster's name/stat clones below ride the stored allocator
    s.is_host = true
    s.ctx.is_authority = true
    s.me = me
    s.ctx.me = me
    s.joined = true

    r := knet.reader_make(backup)
    s.next_player = knet.Player_Id(knet.read_u64(&r))
    old_host := knet.Player_Id(knet.read_u64(&r)) // who wrote this backup; its entities re-own to us
    cols := int(knet.read_u8(&r))

    if r.err || cols == 0 || cols > MAX_STAT_COLS {     // 0: even a fresh run has "ping"
        return false
    }

    for n in s.stat_names {     // replace the init-time default schema wholesale
        delete(n)
    }

    clear(&s.stat_names)

    for _ in 0 ..< cols {
        append(&s.stat_names, strings.clone(knet.read_string_limited(&r, STAT_NAME_MAX_BYTES)))
    }

    players := int(knet.read_u16(&r))

    if r.err {
        return false
    }

    for _ in 0 ..< players {
        id := knet.read_player_id(&r)
        pname := knet.read_string_limited(&r, PLAYER_NAME_MAX_BYTES)
        hash := knet.read_u64(&r)
        row: [MAX_STAT_COLS]i64

        for i in 0 ..< cols {
            row[i] = knet.read_i64(&r)
        }

        if r.err {
            return false
        }

        mine := id == me
        s.players[id] = Player {
            id        = id,
            name      = strings.clone(mine ? name : pname),
            peer      = mine ? HOST_PEER : NO_PEER,
            connected = mine,
        }

        if hash != 0 {
            s.tokens[hash] = id
        }

        s.stats[id] = row
    }

    // The ban list and lock survive the takeover (written by
    // session_snapshot right after the roster).
    s.locked = knet.read_bool(&r)
    nden := int(knet.read_u16(&r))

    if r.err {
        return false
    }

    for _ in 0 ..< nden {
        h := knet.read_u64(&r)
        s.denied[h] = knet.read_player_id(&r)
    }

    next_net := knet.Net_Id(knet.read_u32(&r))
    entities := int(knet.read_u16(&r))

    if r.err {
        return false
    }

    for _ in 0 ..< entities {
        apply_spawn_tuple(s, &r)

        if r.err {
            session_init(s, true)
            return false
        }
    }

    knet.registry_reserve_ids(&s.reg, next_net)
    knet.registry_commit_shadows(&s.reg)

    // Re-own the orphans. The previous host was streaming every entity it owned
    // under its own player id (wanderers, mobs, carried props: anything alive and
    // moving that a game spawned with `owner = ses.me` on the host). That id is
    // gone, so those entities have no one to stream them and would freeze on
    // every screen. The successor is the new authority and takes them over.
    // Host-authoritative deltas (owner = PLAYER_ID_INVALID: static world,
    // flora) already flow from whoever is_host and need no move; a
    // still-connected client's entities keep their owner and resume when that
    // client rejoins. Only the previous host's entities are stranded, and only
    // they move here. This runs before `replicating`, so no SES_SETOWNER goes
    // out (nobody to tell yet; the corrected owner arrives with the SES_WORLD
    // every rejoiner gets); Ev_Owner_Changed still fires, so a game that
    // attaches an entity to its owner adopts it here.
    // The previous host's own avatar is the exception: it is parked, with the
    // owner left as the departed seat, exactly like a disconnected client's
    // body, so the token holder who reconnects reseats and re-embodies it. The
    // session tells the two apart by the entity's declared kind
    // (session_set_avatar_type, from the `entity=Runner:2,avatar` tag); an
    // undeclared avatar is treated as an NPC by this sweep and adopted, so
    // declare it.
    if old_host != me && old_host != knet.PLAYER_ID_INVALID {
        orphans := make([dynamic]knet.Net_Id, context.temp_allocator)

        for id, type in s.types {
            if session_owner_of(s, id) == old_host && !session_is_avatar_type(s, type) {
                append(&orphans, id)
            }
        }

        for id in orphans {
            session_set_owner(s, id, me)
        }
    }

    s.replicating = true // the world is live: rejoiners get SES_WORLD + stats
    s.stats_dirty = true
    return true
}
