package replay_transport_trace_test
import "core:testing"
import "core:bytes"
import "core:mem"
import "base:runtime"
import transport "godot:replay/transport"
import schema "godot:replay/schema"
import trace "godot:replay/transport/trace"

Source :: struct {
    sent, polls, closed, generations, receives: int,
    packet:                                     [3]u8,
}

source_wire :: proc(s: ^Source) -> transport.Transport {
    return {
        user = s,
        send = proc(p: rawptr, to: transport.Peer_Id, ch: transport.Channel, b: []u8) -> transport.Send_Result {
            s := cast(^Source)p
            s.sent += 1
            return .Backpressure
        },
        receive = proc(p: rawptr, dst: []u8) -> transport.Received {
            s := cast(^Source)p
            s.receives += 1

            if len(dst) < 3 {
                return {state = .Buffer_Too_Small, from = 7, count = 3}
            }

            copy(dst, s.packet[:])
            return {state = .Received, from = 7, channel = .Unreliable, count = 3}
        },
        poll = proc(p: rawptr) {
            (cast(^Source)p).polls += 1
        },
        status = proc(p: rawptr) -> transport.Status {
            return .Connected
        },
        generation = proc(p: rawptr, peer: transport.Peer_Id) -> u64 {
            s := cast(^Source)p
            s.generations += 1
            return 0
        },
        close = proc(p: rawptr) {
            (cast(^Source)p).closed += 1
        },
    }
}

exercise :: proc(t: ^testing.T, wire: ^transport.Transport) {
    transport.poll(wire)
    testing.expect_value(t, transport.status(wire), transport.Status.Connected)
    testing.expect(t, transport.peer_connected(wire, 7)) // missing callback falls back to status
    b := [3]u8{1, 2, 3}
    testing.expect_value(t, transport.send(wire, 7, .Reliable, b[:]), transport.Send_Result.Backpressure)
    tiny: [1]u8
    r := transport.receive(wire, tiny[:])
    testing.expect_value(t, r.state, transport.Receive_State.Buffer_Too_Small)
    full: [3]u8
    r = transport.receive(wire, full[:])
    testing.expect_value(t, r.state, transport.Receive_State.Received)
    testing.expect(t, bytes.equal(full[:], b[:]))
    testing.expect_value(t, r.generation, u64(0))
    transport.close(wire)
}

@(test)
round_trip_preserves_calls_bytes_nil_callbacks_and_zero_generations :: proc(t: ^testing.T) {
    log: trace.Log
    testing.expect(t, trace.init(&log))
    defer trace.destroy(&log)
    source := Source {
        packet = {1, 2, 3},
    }
    capture: trace.Capture
    wire := trace.capture(&capture, &log, source_wire(&source))
    testing.expect(t, wire.connected == nil)
    exercise(t, &wire)
    testing.expect_value(t, source.generations, 2)
    testing.expect_value(t, source.receives, 2)
    testing.expect_value(t, source.closed, 1)
    trace.mark(&log, 42, 99)
    encoded, err := trace.encode(&log)
    testing.expect_value(t, err, trace.Error.None)
    defer delete(encoded)
    decoded: trace.Log
    defer trace.destroy(&decoded)
    testing.expect_value(t, trace.decode(&decoded, encoded), trace.Error.None)
    replay: trace.Replay
    wire = trace.replay(&replay, &decoded)
    testing.expect(t, wire.connected == nil)
    exercise(t, &wire)
    e, ok := trace.read_mark(&replay, 42)
    testing.expect(t, ok && e.generation == 99 && trace.finished(&replay))
    testing.expect_value(t, source.sent, 1)
    testing.expect_value(t, source.polls, 1) // replay touched no source
}

@(test)
capacity_failure_keeps_forwarding_and_cannot_masquerade_as_a_complete_log :: proc(t: ^testing.T) {
    log: trace.Log
    testing.expect(t, trace.init(&log, {1, 1}))
    defer trace.destroy(&log)
    s := Source {
        packet = {1, 2, 3},
    }
    c: trace.Capture
    wire := trace.capture(&c, &log, source_wire(&s))
    data := [3]u8{1, 2, 3}
    testing.expect_value(t, transport.send(&wire, 7, .Reliable, data[:]), transport.Send_Result.Backpressure)
    testing.expect_value(t, log.error, trace.Error.Capacity)
    transport.poll(&wire)
    testing.expect_value(t, s.polls, 1)
    _, e := trace.encode(&log)
    testing.expect_value(t, e, trace.Error.Invalid)
    p: trace.Replay
    trace.replay(&p, &log)
    testing.expect_value(t, p.error, trace.Error.Invalid)
}

@(test)
replay_reports_wrong_order_arguments_and_exhaustion :: proc(t: ^testing.T) {
    log: trace.Log
    trace.init(&log)
    defer trace.destroy(&log)
    s := Source{}
    c: trace.Capture
    wire := trace.capture(&c, &log, source_wire(&s))
    transport.poll(&wire)
    p: trace.Replay
    wire = trace.replay(&p, &log)
    transport.status(&wire)
    testing.expect_value(t, p.error, trace.Error.Operation)
    wire = trace.replay(&p, &log)
    transport.poll(&wire)
    transport.poll(&wire)
    testing.expect_value(t, p.error, trace.Error.Exhausted)
}

@(test)
decode_rejects_corruption_and_limits_without_replacing_existing_data :: proc(t: ^testing.T) {
    log: trace.Log
    trace.init(&log)
    defer trace.destroy(&log)
    trace.mark(&log, 1, 2, ([]u8{1, 2, 3}))
    encoded, e := trace.encode(&log)
    testing.expect_value(t, e, trace.Error.None)
    defer delete(encoded)
    destination: trace.Log
    trace.init(&destination)
    defer trace.destroy(&destination)
    trace.mark(&destination, 99, 100)

    for i in 0 ..< len(encoded) {
        saved := encoded[i]
        encoded[i] ~= 0x80
        err := trace.decode(&destination, encoded)
        testing.expect(t, err != .None)
        testing.expect_value(t, destination.entries[0].peer, u64(99))
        encoded[i] = saved
    }

    testing.expect_value(t, trace.decode(&destination, encoded, {1, 2}), trace.Error.Capacity)
    testing.expect_value(t, destination.entries[0].peer, u64(99))
}

@(test)
replay_checks_send_bytes_and_receive_capacity :: proc(t: ^testing.T) {
    log: trace.Log
    trace.init(&log)
    defer trace.destroy(&log)
    s := Source {
        packet = {1, 2, 3},
    }
    c: trace.Capture
    wire := trace.capture(&c, &log, source_wire(&s))
    data := [3]u8{1, 2, 3}
    transport.send(&wire, 7, .Unreliable, data[:])
    dst: [3]u8
    transport.receive(&wire, dst[:])
    player: trace.Replay
    wire = trace.replay(&player, &log)
    data[1] = 9
    transport.send(&wire, 7, .Unreliable, data[:])
    testing.expect_value(t, player.error, trace.Error.Arguments)
    wire = trace.replay(&player, &log)
    data[1] = 2
    transport.send(&wire, 7, .Unreliable, data[:])
    short: [2]u8
    transport.receive(&wire, short[:])
    testing.expect_value(t, player.error, trace.Error.Arguments)
}

@(test)
captured_bytes_are_owned_and_absent_generation_drops_raw_metadata :: proc(t: ^testing.T) {
    log: trace.Log
    trace.init(&log)
    defer trace.destroy(&log)
    original := transport.Transport {
        receive = proc(p: rawptr, dst: []u8) -> transport.Received {
            dst[0] = 42
            return {state = .Received, from = 1, count = 1, generation = 99}
        },
    }
    c: trace.Capture
    wire := trace.capture(&c, &log, original)
    dst: [1]u8
    r := transport.receive(&wire, dst[:])
    testing.expect_value(t, r.generation, u64(0))
    dst[0] = 7
    player: trace.Replay
    wire = trace.replay(&player, &log)
    r = transport.receive(&wire, dst[:])
    testing.expect_value(t, r.generation, u64(0))
    testing.expect_value(t, dst[0], u8(42))
    testing.expect(t, trace.finished(&player))
}

@(test)
forged_valid_digest_cannot_admit_oversized_receive_or_replace_destination :: proc(t: ^testing.T) {
    log: trace.Log
    trace.init(&log)
    defer trace.destroy(&log)
    source := Source {
        packet = {1, 2, 3},
    }
    capture: trace.Capture
    wire := trace.capture(&capture, &log, source_wire(&source))
    dst: [3]u8
    transport.receive(&wire, dst[:])
    data, e := trace.encode(&log)
    testing.expect_value(t, e, trace.Error.None)
    defer delete(data)
    hc, ec: schema.Schema
    schema.init(&hc, trace.Header)
    schema.init(&ec, trace.Entry)
    defer schema.destroy(&hc)
    defer schema.destroy(&ec)
    h: trace.Header
    entry: trace.Entry
    schema.decode(&hc, &h, data[:hc.wire_size])
    schema.decode(&ec, &entry, data[hc.wire_size:hc.wire_size + ec.wire_size])
    entry.count = 4
    schema.encode(&ec, entry, data[hc.wire_size:hc.wire_size + ec.wire_size])
    h.digest = schema.digest(data[:hc.wire_size - 8]) ~ schema.digest(data[hc.wire_size:])
    schema.encode(&hc, h, data[:hc.wire_size])
    kept: trace.Log
    trace.init(&kept)
    defer trace.destroy(&kept)
    trace.mark(&kept, 55, 66)
    testing.expect_value(t, trace.decode(&kept, data), trace.Error.Invalid)
    testing.expect_value(t, kept.entries[0].peer, u64(55))
}

Allocation_Gate :: struct {
    base: mem.Allocator,
    fail: bool,
}

gate_allocator :: proc(g: ^Allocation_Gate) -> mem.Allocator {
    return {
        data = g,
        procedure = proc(
            data: rawptr,
            mode: mem.Allocator_Mode,
            size, alignment: int,
            old: rawptr,
            old_size: int,
            location: runtime.Source_Code_Location,
        ) -> (
            []u8,
            mem.Allocator_Error,
        ) {
            gate := cast(^Allocation_Gate)data

            if gate.fail &&
               (mode == .Alloc || mode == .Alloc_Non_Zeroed || mode == .Resize || mode == .Resize_Non_Zeroed) {
                return nil, .Out_Of_Memory
            }

            return gate.base.procedure(gate.base.data, mode, size, alignment, old, old_size, location)
        },
    }
}

@(test)
allocation_failure_stops_recording_without_changing_transport_results :: proc(t: ^testing.T) {
    gate := Allocation_Gate {
        base = context.allocator,
    }
    log: trace.Log
    testing.expect(t, trace.init(&log, {2048, 65536}, gate_allocator(&gate)))
    defer trace.destroy(&log)
    source := Source{}
    capture: trace.Capture
    wire := trace.capture(&capture, &log, source_wire(&source))

    for _ in 0 ..< 1024 {
        transport.poll(&wire)
    }

    gate.fail = true
    transport.poll(&wire)
    testing.expect_value(t, log.error, trace.Error.Allocation)
    transport.poll(&wire)
    testing.expect_value(t, source.polls, 1026)
    testing.expect_value(t, len(log.entries), 1024)
}

@(test)
explicit_connectivity_and_pretagged_generation_round_trip_without_extra_queries :: proc(t: ^testing.T) {
    source := Source{}
    base := transport.Transport {
        user = &source,
        connected = proc(p: rawptr, id: transport.Peer_Id) -> bool {
            return id == 7
        },
        generation = proc(p: rawptr, id: transport.Peer_Id) -> u64 {
            (cast(^Source)p).generations += 1
            return 19
        },
        receive = proc(p: rawptr, dst: []u8) -> transport.Received {
            dst[0] = 8
            return {state = .Received, from = 7, count = 1, generation = 23}
        },
    }
    log: trace.Log
    trace.init(&log)
    defer trace.destroy(&log)
    capture: trace.Capture
    wire := trace.capture(&capture, &log, base)
    testing.expect(t, transport.peer_connected(&wire, 7) && !transport.peer_connected(&wire, 8))
    testing.expect_value(t, transport.peer_generation(&wire, 7), u64(19))
    dst: [1]u8
    packet := transport.receive(&wire, dst[:])
    testing.expect_value(t, packet.generation, u64(23))
    testing.expect_value(t, source.generations, 1)
    player: trace.Replay
    wire = trace.replay(&player, &log)
    testing.expect(t, transport.peer_connected(&wire, 7) && !transport.peer_connected(&wire, 8))
    testing.expect_value(t, transport.peer_generation(&wire, 7), u64(19))
    packet = transport.receive(&wire, dst[:])
    testing.expect_value(t, packet.generation, u64(23))
    testing.expect(t, trace.finished(&player))
    testing.expect_value(t, source.generations, 1)
}
