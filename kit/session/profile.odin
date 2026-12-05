package kit_session

// The player profile: a typed per-player record for lobby state that would
// otherwise be built from stat columns and app channels: picks, loadout,
// cosmetics, ready flags, declared meta. In scriptgen games it is one
// recursively validated canonical raw struct per seat, with the ownership rule
// the rest of Kit follows: every row has one writer, its player.
//
//   Pick :: struct { look, iron: u8, ready: bool }
//
//   // The declaration (scriptgen games): tag the Session field. The install
//   // is generated into the ready thunk and the row's canonical shape is
//   // included in the wire fingerprint, so a changed Pick refuses the join:
//   ses: ksess.Session `gd:"profile=Pick"`
//
//   // (raw Kit users install by hand in ready(), before *_start:)
//   ksess.session_profile_install(&self.ses, Pick)
//
//   // My row: write freely, read instantly (the local copy is the row):
//   ksess.session_profile_mine(&self.ses, Pick).look += 1
//
//   // Anyone's row, as this peer sees it (arrives host-relayed, reliable).
//   // session_roster gives the stable draw order (sorted by seat id):
//   for p in ksess.session_roster(&self.ses) {
//       pick, _ := ksess.session_profile_of(&self.ses, p.id, Pick)
//       draw_row(p, pick)
//   }
//
// Design points:
//   * Local copy first: your own click renders this frame from your own
//     row; the round trip only carries it to everyone else. (A delay on your
//     own click reads as a broken button at 2 Hz.)
//   * One serializer: the row is the wire bytes (plain data, fixed size), so
//     there are no hand-matched write_u8/read_u8 pairs to drift apart.
//   * Sending is automatic: the session compares my row once per network tick
//     and sends the change; there is no "remember to declare" call. When a seat
//     is taken (a rejoin or a fresh join), the current row is sent by itself.
//   * Late joiners receive the whole table after their welcome; every peer
//     holds every row, so a host takeover already has all of them.
//
// What this is not: host-validated inventory (rows are the player's own
// statement, which fits the trust model for friends playing together; put
// host-authored truth in replicated entity fields), and not a per-frame pose
// channel (rows travel reliably at stat cadence; use streams for poses).
//
// The game reacts through Ev_Profile_Changed{player}, fired on every peer
// whose view of a row changed (the host sees updates arrive, clients see the
// relay), and never for your own local writes (you made them, so repainting is
// yours to do). Drop-in lobbies can key their spawn gate on it; see
// docs/kit/session.md (player profiles).

import "base:intrinsics"
import "core:mem"
import knet "godot:kit/net"

// A row may carry a small loadout, not an inventory dump: the same plain-data
// and bounded discipline as replicated fields applies.
PROFILE_MAX_SIZE :: 256

Ev_Profile_Changed :: struct {
    player: knet.Player_Id,
}

// The byte-level table (one per session; the typed views below wrap it).
@(private)
Profile_Table :: struct {
    size:   int, // 0 = never installed
    rows:   map[knet.Player_Id][]u8,
    shadow: []u8, // my row as last sent; the baseline for the automatic send's comparison
    dirty:  bool, // host: relay goes out on the next low-rate tick
}

// Install the profile type: pre-start wiring, on both ends, with the same T.
// Scriptgen games declare it instead (`ses: ksess.Session \`gd:"profile=T"\``):
// the install is generated into the ready thunk and the row's field-by-field
// shape is included in NET_FINGERPRINT, so a profile mismatch refuses the join.
// A raw Kit user calling this directly gets only the runtime guard: a T that
// differs in size degrades to dropped rows (never a torn one), but a
// same-size layout change misreads rows silently; the declaration form catches that.
session_profile_install :: proc(s: ^Session, $T: typeid) {
    #assert(
        size_of(T) <= PROFILE_MAX_SIZE,
        "a profile row is a loadout, not an inventory dump — shrink it or blob it",
    )
    #assert(
        intrinsics.type_is_nearly_simple_compare(T) && !intrinsics.type_is_pointer(T),
        "profile rows are POD — no strings, slices, maps, or pointers (the row IS the wire bytes)",
    )
    assert(s.prof_size == 0 || s.prof_size == size_of(T), "session_profile_install called twice with different types")
    // prof_size is the wiring part (it survives re-initialization; session_init
    // restores the table from it after each run reset); prof.size is the live
    // copy the table's own procs read.
    s.prof_size = size_of(T)
    s.prof.size = size_of(T)
}

@(private = "file")
prof_row :: proc(s: ^Session, pid: knet.Player_Id, make_missing: bool) -> []u8 {
    if row, ok := s.prof.rows[pid]; ok {
        return row
    }

    if !make_missing {
        return nil
    }

    row := make([]u8, s.prof.size)
    s.prof.rows[pid] = row
    return row
}

// My row, writable; the local copy is this memory. The session compares it
// against what was last sent once per network tick and sends the change itself.
// Write it whenever you like: before a seat exists (a lobby pick ahead of
// hosting or joining) it is a pending row kept outside the run, and it lands
// under your seat id the moment you take one (host_start or welcome), where
// the automatic send ships it. There is no "am I joined yet" check and no need
// to send again on seating. (A pending row is your latest choice: it wins over
// the welcome table's older copy of you on a rejoin.) Unseated means no seat id
// yet, or the seat is gone (kicked); a row written between two runs under a
// stale seat id is discarded with that run like every other row. Keep
// persistent meta in your own record and send it from the `_seated` hook.
session_profile_mine :: proc(s: ^Session, $T: typeid) -> ^T {
    assert(s.prof.size == size_of(T), "session_profile_mine before session_profile_install (or with a different T)")
    context.allocator = ses_allocator(s) // a first read creates my row (prof_row): owned run state, freed in prof_destroy

    if s.me == knet.PLAYER_ID_INVALID || !s.joined {
        if s.prof_pending == nil {
            s.prof_pending = make([]u8, s.prof.size)
        }

        return cast(^T)raw_data(s.prof_pending)
    }

    return cast(^T)raw_data(prof_row(s, s.me, true))
}

// Host: a joiner's row that arrived with its JOIN hello. File it under the
// seat exactly as a received update would be (the relay goes out at the next
// stats cadence; the host's own view changed, so its Ev_Profile_Changed fires).
// The one difference from an update: it is filed before Ev_Player_Joined, so a
// seat never exists without its row.
@(private)
prof_adopt :: proc(s: ^Session, pid: knet.Player_Id, bytes: []u8) {
    if s.prof.size == 0 || len(bytes) != s.prof.size {
        return
    }

    context.allocator = ses_allocator(s)
    row := prof_row(s, pid, true)

    if mem.compare(row, bytes) == 0 {
        return
    }

    copy(row, bytes)
    s.prof.dirty = true
    append(&s.events, Ev_Profile_Changed{player = pid})
}

// Seat taken (host_start or client welcome): the pending pre-seat row, if any,
// becomes my row, replacing whatever the run held under my id (a welcome
// table's stale copy of me: my latest choice wins). The automatic send ships it
// from here like any row.
@(private)
prof_seat :: proc(s: ^Session) {
    if s.prof_pending == nil {
        return
    }

    context.allocator = ses_allocator(s)

    if s.prof.size == len(s.prof_pending) {
        row := prof_row(s, s.me, true)
        copy(row, s.prof_pending)
    }

    delete(s.prof_pending)
    s.prof_pending = nil
}

// Anyone's row, as this peer currently sees it (a value copy; a zero row until
// their first update arrives). Reading your own returns your live row.
session_profile_of :: proc(s: ^Session, pid: knet.Player_Id, $T: typeid) -> (p: T, ok: bool) {
    if s.prof.size != size_of(T) {
        return {}, false
    }

    row := prof_row(s, pid, false)

    if row == nil {
        return {}, false
    }

    return (cast(^T)raw_data(row))^, true
}

// (Draw order comes from session_roster, which is already sorted by seat id.)

// ---------------------------------------------------------------------------
// The wire part (driven from the network tick and the packet switch; no game calls).

@(private)
prof_destroy :: proc(t: ^Profile_Table) {
    for _, row in t.rows {
        delete(row)
    }

    delete(t.rows)
    delete(t.shadow)
    t^ = {}
}

// Per network tick, on both roles: has my row changed since the last send? On
// the host its row lands directly (the host is the relay); a client sends it.
// The shadow is updated either way, so an unchanged row costs one memcmp and zero bytes.
@(private)
prof_tick :: proc(s: ^Session) {
    if s.prof.size == 0 || s.me == knet.PLAYER_ID_INVALID {
        return
    }

    row := prof_row(s, s.me, true)

    if s.prof.shadow == nil {
        s.prof.shadow = make([]u8, s.prof.size)
    } else if mem.compare(row, s.prof.shadow) == 0 {
        return
    }

    copy(s.prof.shadow, row)

    if s.is_host {
        s.prof.dirty = true
        return
    }

    w := knet.writer_make()
    defer knet.writer_destroy(&w)
    knet.write_u8(&w, SES_DECLARE)
    knet.write_u16(&w, u16(s.prof.size))
    append(&w.buf, ..row)
    session_send_packet(s, HOST_PEER, knet.writer_bytes(&w), .Reliable)
}

// Host: an update arrived. The row is its player's statement, taken verbatim. A
// size mismatch means a different build (the fingerprint check refuses those at
// join); the row is dropped whole rather than torn.
@(private)
prof_handle_declare :: proc(s: ^Session, from: knet.Player_Id, r: ^knet.Reader) {
    n := int(knet.read_u16(r))

    if r.err || s.prof.size == 0 || n > PROFILE_MAX_SIZE || n != s.prof.size {
        r.err = true
        return
    }

    bytes := knet.reader_view(r, n)

    if r.err || len(knet.reader_remaining(r)) != 0 {
        r.err = true
        return
    }

    row := prof_row(s, from, true)
    copy(row, bytes)
    s.prof.dirty = true
    append(&s.events, Ev_Profile_Changed{player = from})
}

// Host: the relay of the whole table, like stats (small and rare, so no delta
// scheme that could go wrong). Broadcast when dirty; sent to one peer after its
// welcome.
@(private)
prof_send :: proc(s: ^Session, to_peer := BROADCAST_PEER) {
    if s.prof.size == 0 {
        return
    }

    w := knet.writer_make()
    defer knet.writer_destroy(&w)
    knet.write_u8(&w, SES_PROFILES)
    knet.write_u16(&w, u16(s.prof.size))
    assert(len(s.prof.rows) <= int(max(u16)))
    assert(len(s.prof.rows) <= knet.MAX_CONTAINER_ITEMS)
    knet.write_u16(&w, u16(len(s.prof.rows)))

    for pid, row in s.prof.rows {
        knet.write_player_id(&w, pid)
        append(&w.buf, ..row)
    }

    if to_peer == BROADCAST_PEER {
        broadcast(s, knet.writer_bytes(&w), .Reliable)
    } else {
        session_send_packet(s, to_peer, knet.writer_bytes(&w), .Reliable)
    }
}

// Client: the relay arrives. Adopt every row but mine (my row is the local
// copy; the relay of it exists for everyone else), and report which views changed.
@(private)
prof_handle_table :: proc(s: ^Session, r: ^knet.Reader) {
    n := int(knet.read_u16(r))
    count := int(knet.read_u16(r))

    if r.err ||
       s.prof.size == 0 ||
       n > PROFILE_MAX_SIZE ||
       n != s.prof.size ||
       !knet.reader_admit_count(r, count, 8 + n) {
        r.err = true
        return
    }

    // Validate the complete table before creating/replacing any row.
    probe := r^

    for _ in 0 ..< count {
        _ = knet.read_player_id(&probe)
        _ = knet.reader_view(&probe, n)
    }

    if probe.err || len(knet.reader_remaining(&probe)) != 0 {
        r.err = true
        return
    }

    for _ in 0 ..< count {
        pid := knet.read_player_id(r)
        bytes := knet.reader_view(r, n)

        if pid == s.me {
            continue
        }

        row := prof_row(s, pid, true)

        if mem.compare(row, bytes) != 0 {
            copy(row, bytes)
            append(&s.events, Ev_Profile_Changed{player = pid})
        }
    }
}
