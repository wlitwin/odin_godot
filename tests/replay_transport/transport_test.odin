package replay_transport_test

import "core:reflect"
import "core:testing"
import transport "godot:replay/transport"

@(test)
queued_packets_own_bytes_and_receive_backpressure_preserves_them :: proc(t: ^testing.T) {
    m: transport.Memory
    transport.memory_init(&m, cfg = {2, 2, 8, 64})
    defer transport.memory_destroy(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    ta, tb := transport.memory_transport(&a), transport.memory_transport(&b)
    defer transport.close(&ta)
    defer transport.close(&tb)
    bytes := [2]u8{3, 4}
    testing.expect_value(t, transport.send(&ta, 2, .Reliable, bytes[:]), transport.Send_Result.Sent)
    bytes = {8, 9}
    transport.memory_advance(&m, 0)
    short: [1]u8
    received := transport.receive(&tb, short[:])
    testing.expect_value(t, received.state, transport.Receive_State.Buffer_Too_Small)
    testing.expect_value(t, received.count, 2)
    testing.expect_value(t, received.from, transport.Peer_Id(1))
    out: [8]u8
    received = transport.receive(&tb, out[:])
    testing.expect_value(t, received.state, transport.Receive_State.Received)
    testing.expect_value(t, out[0], u8(3))
    testing.expect_value(t, out[1], u8(4))
    testing.expect_value(t, transport.receive(&tb, out[:]).state, transport.Receive_State.Empty)
}

@(test)
reliable_channel_survives_blackout_in_order :: proc(t: ^testing.T) {
    m: transport.Memory
    transport.memory_init(&m, cfg = {2, 8, 8, 128}, faults = {loss_permyriad = 10000, retry_ticks = 2})
    defer transport.memory_destroy(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    ta, tb := transport.memory_transport(&a), transport.memory_transport(&b)
    defer transport.close(&ta)
    defer transport.close(&tb)

    for i in u8(1) ..= 3 {
        packet := [1]u8{i}
        transport.send(&ta, 2, .Reliable, packet[:])
    }

    drop := [1]u8{9}
    transport.send(&ta, 2, .Unreliable, drop[:])
    transport.memory_advance(&m, 10)
    out: [8]u8
    testing.expect_value(t, transport.receive(&tb, out[:]).state, transport.Receive_State.Empty)
    transport.memory_set_faults(&m, transport.DEFAULT_FAULTS)
    transport.memory_advance(&m, 12)

    for i in u8(1) ..= 3 {
        testing.expect_value(t, transport.receive(&tb, out[:]).state, transport.Receive_State.Received)
        testing.expect_value(t, out[0], i)
    }

    testing.expect_value(t, transport.receive(&tb, out[:]).state, transport.Receive_State.Empty)
    testing.expect_value(t, m.trace_dropped, 0)
}

@(test)
unreliable_duplication_and_capacity_are_explicit :: proc(t: ^testing.T) {
    m: transport.Memory
    transport.memory_init(&m, cfg = {2, 2, 4, 64}, faults = {duplicate_permyriad = 10000, retry_ticks = 1})
    defer transport.memory_destroy(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    ta, tb := transport.memory_transport(&a), transport.memory_transport(&b)
    defer transport.close(&ta)
    defer transport.close(&tb)
    packet := [1]u8{7}
    testing.expect_value(t, transport.send(&ta, 2, .Unreliable, packet[:]), transport.Send_Result.Sent)
    testing.expect_value(t, transport.send(&ta, 2, .Reliable, packet[:]), transport.Send_Result.Backpressure)
    transport.memory_advance(&m, 0)
    out: [4]u8

    for _ in 0 ..< 2 {
        testing.expect_value(t, transport.receive(&tb, out[:]).state, transport.Receive_State.Received)
    }

    transport.close(&tb)
    testing.expect_value(t, transport.send(&ta, 2, .Reliable, packet[:]), transport.Send_Result.Disconnected)
    testing.expect_value(t, transport.send(&ta, 0, .Reliable, packet[:]), transport.Send_Result.Invalid)
}

@(test)
same_seed_and_schedule_reproduce_fault_trace_and_output :: proc(t: ^testing.T) {
    first, second: transport.Memory
    cfg := transport.Memory_Config{3, 64, 8, 4096}
    faults := transport.Faults {
        latency_ticks       = 2,
        jitter_ticks        = 8,
        loss_permyriad      = 3500,
        duplicate_permyriad = 2000,
        retry_ticks         = 3,
    }
    transport.memory_init(&first, 42, cfg, faults)
    transport.memory_init(&second, 42, cfg, faults)
    defer transport.memory_destroy(&first)
    defer transport.memory_destroy(&second)
    networks := [2]^transport.Memory{&first, &second}

    for network in networks {
        a, b: transport.Memory_Endpoint
        transport.memory_open(network, &a, 1)
        transport.memory_open(network, &b, 2)
        ta, tb := transport.memory_transport(&a), transport.memory_transport(&b)
        last_reliable := -1

        for tick in u64(0) ..< 100 {
            packet := [2]u8{u8(tick), u8(tick * 3)}
            mode := tick % 2 == 0 ? transport.Channel.Reliable : transport.Channel.Unreliable
            transport.send(&ta, 2, mode, packet[:])
            transport.memory_advance(network, tick)
            out: [8]u8

            for {
                received := transport.receive(&tb, out[:])

                if received.state != .Received {
                    break
                }

                if received.channel == .Reliable {
                    testing.expect(t, int(out[0]) > last_reliable)
                    last_reliable = int(out[0])
                }
            }
        }

        transport.close(&ta)
        transport.close(&tb)
    }

    testing.expect_value(t, first.trace_dropped, 0)
    testing.expect_value(t, first.trace_hash, second.trace_hash)
    testing.expect(t, reflect.equal(first.trace[:first.trace_count], second.trace[:second.trace_count], true))
}

@(test)
real_transport_delay_preserves_backpressure_and_connection_state :: proc(t: ^testing.T) {
    m: transport.Memory
    transport.memory_init(&m, cfg = {2, 4, 8, 64})
    defer transport.memory_destroy(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    wa, wb := transport.memory_transport(&a), transport.memory_transport(&b)
    d: transport.Delay
    testing.expect(t, transport.delay_init(&d, wb, 120, 1))
    wrapped := transport.delay_transport(&d)
    defer transport.close(&wa)
    defer transport.close(&wrapped)
    bytes := [2]u8{1, 2}
    transport.send(&wa, 2, .Reliable, bytes[:])
    transport.memory_advance(&m, 0)
    transport.delay_time(&d, 10)
    transport.poll(&wrapped)
    out: [2]u8
    testing.expect_value(t, transport.receive(&wrapped, out[:]).state, transport.Receive_State.Empty)
    transport.delay_time(&d, 130)
    testing.expect_value(t, transport.receive(&wrapped, out[:1]).state, transport.Receive_State.Buffer_Too_Small)
    testing.expect_value(t, transport.receive(&wrapped, out[:]).state, transport.Receive_State.Received)
    testing.expect_value(t, out, bytes)
    testing.expect(t, transport.peer_connected(&wrapped, 1))
    transport.close(&wa)
    testing.expect(t, !transport.peer_connected(&wrapped, 1))
}

@(test)
explicit_reordering_counts_actual_overtakes_without_jitter :: proc(t: ^testing.T) {
    m: transport.Memory
    testing.expect(t, transport.memory_init(&m, cfg = {2, 8, 8, 1}))
    defer transport.memory_destroy(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    ta, tb := transport.memory_transport(&a), transport.memory_transport(&b)
    defer transport.close(&ta)
    defer transport.close(&tb)
    f := transport.DEFAULT_FAULTS
    f.reorder_permyriad = 10000
    testing.expect(t, !transport.memory_set_faults(&m, f))
    f.reorder_ticks = 4
    testing.expect(t, transport.memory_set_faults(&m, f))
    transport.send(&ta, 2, .Unreliable, []u8{1})
    transport.send(&ta, 2, .Reliable, []u8{2})
    transport.memory_advance(&m, 1)
    out: [8]u8
    rx := transport.receive(&tb, out[:])
    testing.expect(t, rx.state == .Received && out[0] == 2 && m.stats.held == 1)
    testing.expect(t, transport.memory_set_faults(&m, transport.DEFAULT_FAULTS))
    transport.send(&ta, 2, .Unreliable, []u8{3})
    transport.memory_advance(&m, 2)
    rx = transport.receive(&tb, out[:])
    testing.expect(t, rx.state == .Received && out[0] == 3 && m.stats.reordered == 0)
    transport.memory_advance(&m, 4)
    rx = transport.receive(&tb, out[:])
    testing.expect(t, rx.state == .Received && out[0] == 1 && m.stats.reordered == 1)
    testing.expect(t, m.stats.sent == 3 && m.stats.delivered == 3 && m.trace_dropped > 0)
}
