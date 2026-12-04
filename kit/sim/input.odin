package kit_sim

// input — the inputs-only-up pipeline: client ring, redundant packets, and
// the server's per-player de-jitter buffer.
//
// The trust model of this lane: clients send INPUTS, never state. An input is
// a small fixed-size POD blob (the gd:"input" struct, once scriptgen lands;
// hand-built until then), sampled once per predicted tick.
//
// THE LOSS STORY IS REDUNDANCY, NOT RETRANSMIT. Every packet carries the last
// few unacked inputs (INPUT_REDUNDANCY, default 8), so at a 60 Hz send rate a
// single input survives ~7 consecutive packet losses before it is genuinely
// gone — at which point the server's hold-last policy repeats the previous
// input for the gap tick and FLAGS it, and the client's own prediction for
// that tick reconciles like any other mispredict. No reliable channel, no
// head-of-line blocking, nothing to wait for: the same last-value taste as
// owner streams, applied to intent. The hold is brief (INPUT_HOLD_SECONDS):
// a stream that stays silent past it drives the player with the neutral
// input instead, so a stalled or refused stream never keeps a key pressed.
//
// De-jitter is a BUFFER DEPTH, not a delay line: the server consumes exactly
// one input per player per tick (input_buffer_pop). The lead-control loop
// closes over the batch header's input-ack echo — the client measures how
// far its inputs ran ahead of the server's sim and bends its clock
// (lane.odin's ingest + tick.odin's lead_control); nothing extra is shipped.
// The echo counts every input the server received, including ones it refused
// for arriving too late (already simulated) or too early (past its input
// window), so a client on either side of the window can measure how far off
// it is and steer back.

import "base:intrinsics"
import "core:math"
import "core:mem"
import knet "godot:kit/net"

// How many trailing inputs ride every packet. 8 at 60 Hz ≈ 133ms of loss
// absorbed per packet — friendslop-grade generous, and still tiny bytes.
INPUT_REDUNDANCY :: 8

// How long the authority repeats a player's last accepted input through a gap
// in their input stream: a loss burst past the redundancy window, a client
// stall, the ticks a lead jump skips, or inputs refused for running past the
// input window. Past it the player's input reads as neutral (all bytes zero)
// until a fresh input arrives. A quarter second covers an ordinary burst of
// loss without letting a stopped stream walk an avatar on its last key.
INPUT_HOLD_SECONDS :: 0.25

// INPUT_HOLD_SECONDS in ticks of an `hz` simulation, rounded up.
input_hold_ticks :: proc(hz: int) -> int {
    return max(int(math.ceil(INPUT_HOLD_SECONDS * f64(hz))), 1)
}

// Hard cap a receiver enforces on count/size before touching its buffers —
// remote input is untrusted by default, exactly like kit/net's Reader rules.
MAX_INPUT_REDUNDANCY :: 64
MAX_INPUT_SIZE :: 256

// Aggregate admission limits. Per-window bounds alone still let a seat fan a
// packet out over hundreds of registered classes, or combine several legal
// windows into one oversized message. These caps cover the whole SIM_INPUT
// payload (kind byte included) before the host allocates a per-seat buffer.
MAX_INPUT_CLASSES_PER_SEAT :: 16
MAX_INPUT_PACKET_BYTES :: 32 * 1024

// Frame-safe semantic admission for one typed input blob. scriptgen wraps an
// authored `@(gd_sample="validate")` pair in this raw runtime shape. The proc
// may clamp/normalize through `input` and returns whether the result is legal;
// it must not retain the pointer (packet/sample scratch lifetime only).
Input_Validate_Proc :: proc(user: rawptr, input: rawptr) -> bool

// Small typed building blocks used by scriptgen's @(gd_input) sanitizers. They
// live here so generated game code needs no math/reflection imports of its own.
input_finite_f16 :: proc(x: f16) -> bool {
    return !math.is_nan(x) && !math.is_inf(x)
}

input_finite_f32 :: proc(x: f32) -> bool {
    return !math.is_nan(x) && !math.is_inf(x)
}

input_finite_f64 :: proc(x: f64) -> bool {
    return !math.is_nan(x) && !math.is_inf(x)
}

input_finite :: proc {
    input_finite_f16,
    input_finite_f32,
    input_finite_f64,
}

input_unit_f32 :: proc(v: ^[$N]f32) -> bool {
    len2: f32

    for x in v^ {
        if !input_finite(x) {
            return false
        }

        len2 += x * x
    }

    if !input_finite(len2) {
        return false
    }

    if len2 > 1 {
        scale := 1 / math.sqrt(len2)

        for &x in v^ {
            x *= scale
        }
    }

    return true
}

input_unit_f64 :: proc(v: ^[$N]f64) -> bool {
    len2: f64

    for x in v^ {
        if !input_finite(x) {
            return false
        }

        len2 += x * x
    }

    if !input_finite(len2) {
        return false
    }

    if len2 > 1 {
        scale := 1 / math.sqrt(len2)

        for &x in v^ {
            x *= scale
        }
    }

    return true
}

input_unit :: proc {
    input_unit_f32,
    input_unit_f64,
}

// Raw packet bytes can contain an enum's underlying integer even when no enum
// member owns that value. Iterating an enum visits its declared values, including
// sparse enums; this does not mistake min..max for membership.
input_enum_valid :: proc(value: $T) -> bool where intrinsics.type_is_enum(T) {
    for valid in T {
        if value == valid {
            return true
        }
    }

    return false
}

// Raw fixed-size blob append/view — the packet layout carries the size once
// in its header, so per-input length prefixes would be dead bytes. The view
// read applies the Reader's sticky-error bounds rule by hand, the same move
// registry_apply_streams makes for length-skipped stream payloads.
@(private = "file")
write_blob :: proc(w: ^knet.Writer, blob: []u8) {
    append(&w.buf, ..blob)
}


// ---------------------------------------------------------------------------
// Client side: the ring of inputs already fed to prediction.

Input_Ring :: struct {
    ring: Tick_Ring, // the tick-indexed store (ring.odin)
    head: u64, // newest tick noted (0 = none yet)
    tail: u64, // oldest tick still held — the first note anchors it (a
    // client joins mid-timeline, so tick 1 usually never existed
    // here), lapping advances it
}

// `slots` must cover the resim window (the client's maximum lead) — a replay
// that reaches for a lapped input has already lost the tick it would explain.
input_ring_make :: proc(size: int, slots: int, allocator := context.allocator) -> Input_Ring {
    assert(size > 0 && size <= MAX_INPUT_SIZE)
    return Input_Ring{ring = tick_ring_make(size, slots, allocator)}
}

input_ring_destroy :: proc(r: ^Input_Ring) {
    tick_ring_destroy(&r.ring)
}

// Note the input SAMPLED FOR `tick`, right before predicting that tick — the
// same bytes a reconcile replay will hand back for it. Ticks are noted in
// order (the sim loop owns the counter); noting backwards is a caller bug.
input_note :: proc(r: ^Input_Ring, tick: u64, input: rawptr) {
    assert(tick > r.head, "inputs are noted in tick order")
    tick_ring_note(&r.ring, tick, ([^]u8)(input)[:r.ring.size])

    if r.head == 0 {
        r.tail = tick
    }

    r.head = tick

    if r.head - r.tail >= u64(r.ring.slots) {
        r.tail = r.head - u64(r.ring.slots) + 1
    }
}

// The input noted for `tick` (a view — valid until that slot laps). ok=false
// for never-noted or lapped — THE LEDGER CONTRACT (ring.odin).
input_read :: proc(r: ^Input_Ring, tick: u64) -> (input: []u8, ok: bool) {
    return tick_ring_read(&r.ring, tick)
}

// Append one input packet: the unacked window, newest-tick-inclusive.
//
//   [first_tick u64][count u8][size u16]  count × size raw input bytes
//
// `acked` is the newest tick the server has confirmed receiving (0 = none):
// everything at or before it is dead weight and drops out of the window, so
// a healthy link ships ~1-2 inputs per packet and a lossy one automatically
// widens toward `redundancy`. Returns the input count written. A 0-count
// window STILL writes the header — the sim lane composes this with the snap
// ack in one packet, and a conditionally-absent segment would desync every
// read behind it.
input_write :: proc(w: ^knet.Writer, r: ^Input_Ring, acked: u64, redundancy := INPUT_REDUNDANCY) -> int {
    assert(
        redundancy >= 0 && redundancy <= MAX_INPUT_REDUNDANCY,
        "input redundancy exceeds the receiver's u8/bounded-work contract",
    )
    // Keep release builds safe too: a bad hand-written caller must never wrap
    // the u8 count or make a receiver do more work than its advertised cap.
    redundancy_limit := clamp(redundancy, 0, MAX_INPUT_REDUNDANCY)
    // The window is the CONTIGUOUS run of noted ticks ending at head, walked
    // downward — never assumed. The ring legitimately has holes: a lead-
    // controller JUMP skips ticks wholesale (they were never simulated), and
    // the wire format can only describe a gapless run.
    first := r.head + 1 // the empty window, self-describing
    count := 0

    if r.head > 0 {
        red := min(redundancy_limit, r.ring.slots)

        for t := r.head; count < red && t > acked; t -= 1 {
            if _, ok := input_read(r, t); !ok {
                break // a hole (jump / lap): the window ends here
            }

            count += 1
            first = t

            if t == 1 {
                break
            }
        }

        if count == 0 {
            first = r.head + 1
        }
    }

    knet.write_u64(w, first)
    knet.write_u8(w, u8(count))
    knet.write_u16(w, u16(r.ring.size))

    for t := first; t < first + u64(count); t += 1 {
        blob, _ := input_read(r, t)
        write_blob(w, blob)
    }

    return count
}

// ---------------------------------------------------------------------------
// Server side: one Input_Buffer per player.

Input_Buffer :: struct {
    ring:        Tick_Ring, // the tick-indexed store (ring.odin)
    tags:        []u64, // per-tick rider, one per ring slot: the value `apply` was given for
    // the packet that delivered the tick (the sim lane rides the snap ack
    // here — it binds each input to the WORLD VIEW its sender aimed with)
    tag:         u64, // the last popped tick's rider, held-last across gaps like the input
    newest:      u64, // newest tick ever received, refused or not — the ack the client trims by
    popped:      u64, // last tick consumed (0 = none): older arrivals are stale
    held:        []u8, // what a gap tick repeats: the last popped input, zeroed (the neutral
    // input) before the first pop and once a gap outlasts hold_max
    hold_max:    u64, // gap ticks that repeat the last input before it turns neutral
    gap:         u64, // consecutive pops that found no input
    fresh_count: u64, // pops that found the exact tick
    held_count:  u64, // pops that found no input, held or neutral (the gap stat)
    fresh:       bool, // did the LAST pop find its tick (the driver's freshness bit) —
    // per-class now, so it rides the buffer instead of the peer
}

// `hold_max` is how many consecutive missing ticks repeat the last input
// before the buffer hands out the neutral input (the lane passes
// INPUT_HOLD_SECONDS in its ticks).
input_buffer_make :: proc(size: int, slots: int, hold_max: int, allocator := context.allocator) -> Input_Buffer {
    assert(size > 0 && size <= MAX_INPUT_SIZE)
    assert(hold_max >= 0)
    return Input_Buffer {
        ring = tick_ring_make(size, slots, allocator),
        tags = make([]u64, slots, allocator),
        held = make([]u8, size, allocator),
        hold_max = u64(hold_max),
    }
}

input_buffer_destroy :: proc(b: ^Input_Buffer) {
    tick_ring_destroy(&b.ring)
    delete(b.tags)
    delete(b.held)
    b.tags = nil
    b.held = nil
}

// Apply one received input packet (the input_write layout). Malformed or
// mis-sized packets set r.err and buffer nothing — remote input is untrusted.
// Duplicates (redundancy re-delivering, out-of-order arrival) and stale ticks
// (≤ popped) are skipped silently; that is the redundancy story working, not
// an error. Ticks past `max_tick`, the authority's input window, are refused:
// they never reach the ring, where they could claim the slots of ticks still
// to come. The window's earlier ticks still buffer. Returns how many genuinely
// new inputs were buffered.
//
// `newest` counts every tick received, stale and refused ones included: it is
// the acknowledgement the client trims its window by and measures its lead
// against. A refused tick counts only up to `ahead_max`, so whatever a sender
// stamps, its acknowledgement stays within that bound of the authority.
@(private)
Input_Window_Header :: struct {
    first: u64,
    count: int,
    size:  int,
}

// Read and preflight one window without consuming its blob bytes. lane_handle
// uses this on a copy of the Reader to validate an entire multi-class packet
// before applying any class; input_buffer_apply uses the same gate for direct
// callers and tests.
@(private)
input_window_header :: proc(r: ^knet.Reader, expected_size: int) -> Input_Window_Header {
    h := Input_Window_Header {
        first = knet.read_u64(r),
        count = int(knet.read_u8(r)),
        size  = int(knet.read_u16(r)),
    }

    if r.err || h.count > MAX_INPUT_REDUNDANCY || h.size != expected_size {
        r.err = true
        return h
    }

    // Validate the WHOLE window before touching the ring: this catches u64
    // tick wrap and truncation transactionally, so malformed input buffers
    // nothing rather than committing the prefix that happened to decode first.
    if h.count > 0 {
        last_delta := u64(h.count - 1)

        if h.first == 0 || h.first > max(u64) - last_delta || len(knet.reader_remaining(r)) < h.count * h.size {
            r.err = true
        }
    }

    return h
}

// The window's newest tick (0 for an empty window), for a header that passed
// input_window_header.
@(private)
input_window_last :: proc(h: Input_Window_Header) -> u64 {
    return h.count > 0 ? h.first + u64(h.count - 1) : 0
}

@(private)
input_window_validate :: proc(
    r: ^knet.Reader,
    expected_size: int,
    validate: Input_Validate_Proc = nil,
    user: rawptr = nil,
) -> (
    h: Input_Window_Header,
    ok: bool,
) {
    h = input_window_header(r, expected_size)

    if r.err {
        return h, false
    }

    for _ in 0 ..< h.count {
        blob := knet.reader_view(r, h.size)

        if r.err || (validate != nil && !validate(user, raw_data(blob))) {
            r.err = true
            return h, false
        }
    }

    return h, !r.err
}

input_buffer_apply :: proc(
    b: ^Input_Buffer,
    r: ^knet.Reader,
    tag: u64 = 0,
    max_tick := max(u64),
    ahead_max := max(u64),
    validate: Input_Validate_Proc = nil,
    user: rawptr = nil,
) -> int {
    // Direct callers get the same all-before-any semantic gate as lane_handle.
    // The probe's blob views alias the packet, so a sanitizer's clamped bytes
    // are exactly the bytes copied into the ring below.
    if validate != nil {
        probe := r^

        if _, ok := input_window_validate(&probe, b.ring.size, validate, user); !ok {
            r.err = true
            return 0
        }
    }

    h := input_window_header(r, b.ring.size)

    if r.err {
        return 0
    }

    fresh := 0

    for k in 0 ..< h.count {
        t := h.first + u64(k)
        blob := knet.reader_view(r, h.size)

        if r.err {
            return fresh
        }

        if t == 0 {
            continue
        }

        if t > max_tick {
            // Refused for running past the input window, but still
            // acknowledged: the client reads from the acknowledgement how far
            // ahead it runs and sheds the surplus (lane.odin's ingest).
            b.newest = max(b.newest, min(t, ahead_max))
            continue
        }

        if t > b.newest {
            // The ack tracks RECEIPT, stale or not: a client digging out of a
            // lead deficit needs its late inputs acknowledged to MEASURE the
            // hole (the lane's catch-up jump), and acked inputs leave the
            // redundant window either way.
            b.newest = t
        }

        if t <= b.popped {
            continue // stale: its tick already simulated (hold-last covered it)
        }

        // The buffer's own arrival guards read the stored stamp directly, then
        // note over the core (which restamps the same slot); tags rides beside.
        i := tick_ring_slot(&b.ring, t)

        if b.ring.tick[i] == t {
            continue // duplicate re-delivery
        }

        if b.ring.tick[i] > t {
            continue // slot holds a NEWER tick — never lap backwards
        }

        tick_ring_note(&b.ring, t, blob)
        b.tags[i] = tag
        fresh += 1
    }

    return fresh
}

// Consume the input for `tick` — the server calls this exactly once per
// player per simulated tick, monotonically. fresh=false means the tick never
// arrived (yet): the returned input repeats the last popped one for up to
// hold_max consecutive missing ticks and is the neutral input (all zero, as
// before the first pop) after that, and the tick proc should treat the player
// as coasting; if the real input shows up later it is stale by definition and
// dropped. The returned slice is a view valid until the next pop.
input_buffer_pop :: proc(b: ^Input_Buffer, tick: u64) -> (input: []u8, fresh: bool) {
    assert(tick > b.popped, "pops advance one tick at a time, forward only")
    b.popped = tick

    if blob, ok := tick_ring_read(&b.ring, tick); ok {
        copy(b.held, blob)
        b.tag = b.tags[tick_ring_slot(&b.ring, tick)]
        b.gap = 0
        b.fresh_count += 1
        b.fresh = true
        return b.held, true
    }

    b.held_count += 1 // b.tag holds the last real rider, like the input itself
    b.gap += 1
    b.fresh = false

    if b.gap > b.hold_max {
        mem.zero_slice(b.held) // the stream stayed silent too long: neutral, not a stuck key
    }

    return b.held, false
}

// Whole-world input resolution. Accepted authority values always win, including
// for this client's own player. Only an unknown row may use a local sample or a
// held predecessor. Complete checkpoints install that predecessor explicitly.
@(private)
world_net_input_codec :: proc(n: ^World_Network, class: u16) -> ^World_Value_Codec {
    for &c in n.config.codec.inputs {
        if c.class == class {
            return &c.codec
        }
    }

    return nil
}

@(private)
world_net_data :: proc(n: ^World_Network, data: []u8, tick: u64) -> []u8 {
    i := int(tick % WORLD_HISTORY_FRAMES) * n.value_bytes
    return data[i:i + n.value_bytes]
}

@(private)
world_net_driver_bytes :: proc(n: ^World_Network, data: []u8, driver: int) -> []u8 {
    c := world_net_input_codec(n, n.drivers[driver].class)
    return data[n.offsets[driver]:n.offsets[driver] + c.local_bytes]
}

@(private)
world_net_input :: proc(l: ^Lane, player: knet.Player_Id, class: u16) -> ([]u8, bool) {
    n := l.world.network

    for d, i in n.drivers {
        if d.player == player && d.class == class {
            for j := n.stage_count - 1; j >= 0; j -= 1 {
                if n.staged[j].tick == l.step_tick {
                    data := n.staged_data[j * n.value_bytes:(j + 1) * n.value_bytes]
                    return world_net_driver_bytes(n, data, i), true
                }
            }

            row := &n.used[l.step_tick % WORLD_HISTORY_FRAMES]

            if row.valid && row.tick == l.step_tick {
                return world_net_driver_bytes(n, world_net_data(n, n.used_data, l.step_tick), i),
                    row.origin[i] != .Unknown
            }
        }
    }

    return nil, false
}

// Read the exact canonical accepted decision, never a held prediction disguised
// as authority. The returned local bytes are borrowed until the ledger wraps.
lane_world_accepted_input :: proc(
    l: ^Lane,
    tick: u64,
    player: knet.Player_Id,
    class: u16,
) -> (
    []u8,
    World_Input_Origin,
    u64,
    World_Error,
) {
    if l == nil || l.world == nil || l.world.network == nil {
        return nil, .Unknown, 0, .Unsupported
    }

    n := l.world.network
    row := &n.accepted[tick % WORLD_HISTORY_FRAMES]

    if !row.valid || row.tick != tick {
        return nil, .Unknown, 0, .History_Missing
    }

    for d, i in n.drivers {
        if d.player == player && d.class == class && row.origin[i] != .Unknown {
            return world_net_driver_bytes(n, world_net_data(n, n.accepted_data, tick), i),
                row.origin[i],
                row.sequence[i],
                .Ok
        }
    }

    return nil, .Unknown, 0, .History_Missing
}

@(private)
world_net_operation_begin :: proc(l: ^Lane, tick: u64) -> World_Error {
    n := l.world.network

    if n == nil {
        return .Ok
    }

    n.stage_count = 0
    row := &n.used[tick % WORLD_HISTORY_FRAMES]

    if !row.valid || row.tick != tick {
        return .History_Missing
    }

    n.staged[0] = row^
    copy(n.staged_data[:n.value_bytes], world_net_data(n, n.used_data, tick))
    n.stage_count = 1
    return .Ok
}

@(private)
world_net_prepare :: proc(l: ^Lane, tick: u64) -> World_Error {
    n := l.world.network

    if n == nil {
        return .Ok
    }

    if n.stage_count == 0 || n.stage_count >= len(n.staged) {
        return .Capacity
    }

    index := n.stage_count
    prior := &n.staged[index - 1]

    if prior.tick + 1 != tick {
        return .History_Missing
    }

    row := &n.staged[index]
    row^ = {
        tick  = tick,
        valid = true,
    }
    dst := n.staged_data[index * n.value_bytes:(index + 1) * n.value_bytes]
    previous := n.staged_data[(index - 1) * n.value_bytes:index * n.value_bytes]
    accepted := &n.accepted[tick % WORLD_HISTORY_FRAMES]
    proposed := &n.proposed[tick % WORLD_HISTORY_FRAMES]

    for d, i in n.drivers {
        value := world_net_driver_bytes(n, dst, i)

        if accepted.valid && accepted.tick == tick && accepted.origin[i] != .Unknown {
            copy(value, world_net_driver_bytes(n, world_net_data(n, n.accepted_data, tick), i))
            row.origin[i] = accepted.origin[i]
            row.sequence[i] = accepted.sequence[i]
        } else if l.ses.is_host && proposed.valid && proposed.tick == tick && proposed.origin[i] == .Submitted {
            copy(value, world_net_driver_bytes(n, world_net_data(n, n.proposed_data, tick), i))
            row.origin[i] = .Submitted
            row.sequence[i] = proposed.sequence[i]
        } else if d.player == l.ses.me {
            ic := lane_class(l, d.class)

            if ic == nil {
                return .Incompatible
            }

            local, have := input_read(&ic.ring, tick)

            if !have {
                return .History_Missing
            }

            copy(value, local)
            row.origin[i] = l.ses.is_host ? .Authority : .Unknown
            row.sequence[i] = tick // stable local sample identity across retransmission
        } else {
            hold := true

            for c in n.config.codec.inputs {
                if c.class == d.class {
                    hold = c.prediction == .Hold
                }
            }

            if hold {
                copy(value, world_net_driver_bytes(n, previous, i))
            } else {
                for &b in value {
                    b = 0
                }
            }

            row.origin[i] = l.ses.is_host ? .Held : .Unknown
            row.sequence[i] = prior.sequence[i]
        }
    }

    n.stage_count += 1
    return .Ok
}

@(private)
world_net_commit_inputs :: proc(l: ^Lane) {
    n := l.world.network

    if n == nil {
        return
    }

    for row, i in n.staged[:n.stage_count] {
        n.used[row.tick % WORLD_HISTORY_FRAMES] = row
        data := n.staged_data[i * n.value_bytes:(i + 1) * n.value_bytes]
        copy(world_net_data(n, n.used_data, row.tick), data)

        if l.ses.is_host {
            n.accepted[row.tick % WORLD_HISTORY_FRAMES] = row
            copy(world_net_data(n, n.accepted_data, row.tick), data)
        }
    }
}
