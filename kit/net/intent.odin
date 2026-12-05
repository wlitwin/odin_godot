package kit_net

// intent is the bookkeeping half of the intent -> command -> result pipeline.
//
// A client issuing a predicted command allocates a sequence number, captures
// the entity's declared fields (fields_capture), applies the command
// optimistically, and records a Pending entry. The host's result either
// confirms (the entry is discarded and nothing replays; the intent id is how
// echoed effects are matched) or rejects (the caller restores the captured
// fields). An entry whose result never arrives times out and is handed back
// for the same revert, so a prediction cannot leak.
//
// The host side keeps a per-peer Dedup_Window so duplicated, reordered or
// replayed commands (retransmits, reconnect replays) execute exactly once.
//
// This file is pure bookkeeping and never touches entities itself. The session
// layer owns entity lookup and calls fields_restore with the returned
// snapshots (an entity may despawn while a prediction is pending; resolving
// Net_Id to a pointer is the registry's job).

// Unique per (issuing peer, session). It is a u32 sequence: about 4 billion
// commands per peer per session. Wraparound is not handled.
Intent_Seq :: distinct u32

Pending :: struct {
    seq:         Intent_Seq,
    entity:      Net_Id,
    cmd:         u16, // command index; with `args`, enough to re-run the prediction
    args:        []u8, // the command's serialized args (owned copy; may be empty)
    predicted:   bool, // owns speculative state and a revert; false = an action tracked only for its result
    replayable:  bool, // explicit because a valid no-arg command also has empty bytes
    revert:      []u8, // fields_capture buffer (shadow layout); freed via pending_dispose
    issued_tick: u64,
}

// Free a Pending's owned buffers. Every path that pops an entry (confirm,
// reject, expire, despawned-entity cleanup) must end here exactly once.
pending_dispose :: proc(p: Pending) {
    delete(p.revert)
    delete(p.args)
}

Pending_Table :: struct {
    next_seq: Intent_Seq,
    entries:  [dynamic]Pending,
}

pending_table_make :: proc(allocator := context.allocator) -> Pending_Table {
    return Pending_Table{next_seq = 1, entries = make([dynamic]Pending, 0, 16, allocator)}
}

pending_table_destroy :: proc(t: ^Pending_Table) {
    for e in t.entries {
        pending_dispose(e)
    }

    delete(t.entries)
    t.entries = nil
}

// Allocate the next intent sequence and record the pending prediction. `revert`
// ownership moves into the table. This entry point is bookkeeping only (no
// cmd or args), so the prediction is not replayable; the command loop uses
// pending_record.
pending_add :: proc(t: ^Pending_Table, entity: Net_Id, revert: []u8, now_tick: u64) -> Intent_Seq {
    seq := t.next_seq
    t.next_seq += 1
    pending_record(t, seq, entity, 0, nil, revert, now_tick, replayable = false)
    return seq
}

// Record a pending prediction under an already-allocated seq. The command loop
// allocates the seq when it writes the message header (command_begin), but only
// records the pending entry if the predicted run actually applied. `args` (an
// owned copy of the serialized command args) is what makes the prediction
// replayable when authoritative state lands on top of it mid-flight.
pending_record :: proc(
    t: ^Pending_Table,
    seq: Intent_Seq,
    entity: Net_Id,
    cmd: u16,
    args: []u8,
    revert: []u8,
    now_tick: u64,
    predicted := true,
    replayable := true,
) {
    append(
        &t.entries,
        Pending {
            seq = seq,
            entity = entity,
            cmd = cmd,
            args = args,
            predicted = predicted,
            replayable = replayable,
            revert = revert,
            issued_tick = now_tick,
        },
    )
}

// Track a sent, non-predicted action so its confirmation, rejection or timeout
// stays observable. It owns no gameplay snapshot and never takes part in
// replay or the client write-guard exemption.
pending_record_receipt :: proc(t: ^Pending_Table, seq: Intent_Seq, entity: Net_Id, cmd: u16, now_tick: u64) {
    pending_record(t, seq, entity, cmd, nil, nil, now_tick, predicted = false, replayable = false)
}

@(private = "file")
pending_take :: proc(t: ^Pending_Table, seq: Intent_Seq) -> (p: Pending, ok: bool) {
    for e, i in t.entries {
        if e.seq == seq {
            p = e
            ordered_remove(&t.entries, i) // keep order: reverts must undo newest-first
            return p, true
        }
    }

    return {}, false
}

// The host confirmed the prediction: the optimistic state stands. The revert
// buffer is freed here because there is nothing to undo and, importantly,
// nothing to replay; the caller uses the seq to match and suppress the echoed
// transition's effects.
pending_confirm :: proc(t: ^Pending_Table, seq: Intent_Seq) -> bool {
    p, ok := pending_take(t, seq)

    if ok {
        pending_dispose(p)
    }

    return ok
}

// The host rejected the prediction (or it can no longer apply). Returns the
// pending record; the caller restores the fields (it owns entity resolution)
// and must call pending_dispose(p) afterwards.
pending_reject :: proc(t: ^Pending_Table, seq: Intent_Seq) -> (p: Pending, ok: bool) {
    return pending_take(t, seq)
}

// Pop every entry older than `max_age_ticks` into `expired` (appended). The
// caller reverts each exactly as for a rejection: a result that never arrives
// must behave as an explicit rejection. Entries are returned oldest first.
pending_expire :: proc(t: ^Pending_Table, now_tick: u64, max_age_ticks: u64, expired: ^[dynamic]Pending) {
    for i := 0; i < len(t.entries); {
        if now_tick - t.entries[i].issued_tick >= max_age_ticks {
            append(expired, t.entries[i])
            ordered_remove(&t.entries, i)
        } else {
            i += 1
        }
    }
}

pending_count :: proc(t: ^Pending_Table) -> int {
    n := 0

    for &entry in t.entries {
        if entry.predicted {
            n += 1
        }
    }

    return n
}

// All authority results still owed, including non-predicted actions.
pending_action_count :: proc(t: ^Pending_Table) -> int {
    return len(t.entries)
}

// ---------------------------------------------------------------------------
// Host-side per-peer dedup: a 64-command sliding window over the peer's intent
// sequences. accept() answers "is this the first time this seq is seen?".
// Duplicates within the window, already-seen seqs, and anything older than the
// window are all rejected (a command 64 or more behind the newest is a stale
// retransmit, not a new command).

Dedup_Window :: struct {
    latest: Intent_Seq, // highest seq accepted so far (0 = none yet)
    window: u64, // bit i = (latest - i) was seen, bit 0 = latest itself
}

dedup_accept :: proc(d: ^Dedup_Window, seq: Intent_Seq) -> bool {
    if seq == 0 {
        return false // 0 is never a valid sequence (tables start at 1)
    }

    if d.latest == 0 || seq > d.latest {
        shift := u64(seq - d.latest) // d.latest == 0 gives a large shift, so the window clears, which is correct

        if d.latest == 0 {
            shift = 64
        }

        if shift >= 64 {
            d.window = 1
        } else {
            d.window = (d.window << shift) | 1
        }

        d.latest = seq
        return true
    }

    back := u64(d.latest - seq)

    if back >= 64 {
        return false // older than the window: stale duplicate
    }

    bit := u64(1) << back

    if d.window & bit != 0 {
        return false // already executed
    }

    d.window |= bit
    return true // late-but-new arrival within the window
}
