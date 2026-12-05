package replay_transport_test
import "core:testing"
import transport "godot:replay/transport"

@(test)
delay_and_remap_drop_retired_packets_without_dropping_other_peers :: proc(t: ^testing.T) {
    network: transport.Memory
    assert(transport.memory_init(&network, cfg = {3, 16, 1200, 64}))
    defer transport.memory_destroy(&network)
    endpoints: [3]transport.Memory_Endpoint

    for &e, i in endpoints {
        assert(transport.memory_open(&network, &e, transport.Peer_Id(i + 1)))
    }

    defer for &e in endpoints {
        wire := transport.memory_transport(&e)
        transport.close(&wire)
    }

    a, b, c :=
        transport.memory_transport(&endpoints[0]),
        transport.memory_transport(&endpoints[1]),
        transport.memory_transport(&endpoints[2])
    delay: transport.Delay
    assert(transport.delay_init(&delay, b, 100, 4))
    wire := transport.delay_transport(&delay)
    defer transport.close(&wire)
    mapping: transport.Remap
    bindings := [2]transport.Peer_Mapping{{101, 1}, {303, 3}}
    assert(transport.remap_init(&mapping, wire, bindings[:]))
    mapped := transport.remap_transport(&mapping)
    old, other, fresh := [1]u8{11}, [1]u8{33}, [1]u8{22}
    assert(transport.send(&a, 2, .Reliable, old[:]) == .Sent)
    assert(transport.send(&c, 2, .Reliable, other[:]) == .Sent)
    transport.memory_advance(&network, 1)
    transport.poll(&wire)
    testing.expect_value(t, transport.peer_generation(&mapped, 101), u64(1))
    transport.close(&a)
    assert(transport.memory_open(&network, &endpoints[0], 1))
    a = transport.memory_transport(&endpoints[0])
    assert(transport.send(&a, 2, .Reliable, fresh[:]) == .Sent)
    transport.memory_advance(&network, 2)
    transport.delay_time(&delay, 200)
    transport.poll(&wire)
    dst: [8]u8
    packet := transport.receive(&mapped, dst[:])
    testing.expect(t, packet.state == .Received && packet.from == 303 && dst[0] == 33)
    testing.expect_value(t, transport.receive(&mapped, dst[:]).state, transport.Receive_State.Empty)
    transport.delay_time(&delay, 400)
    packet = transport.receive(&mapped, dst[:])
    testing.expect(t, packet.state == .Received && packet.from == 101 && packet.generation == 2 && dst[0] == 22)
    testing.expect_value(t, delay.retired, u64(1))
    testing.expect_value(t, transport.peer_generation(&mapped, 101), u64(2))
}

@(test)
router_retires_queued_and_pending_reliable_packets_on_replacement :: proc(t: ^testing.T) {
    network: transport.Memory
    assert(transport.memory_init(&network, cfg = {2, 16, 1200, 64}))
    defer transport.memory_destroy(&network)
    endpoints: [2]transport.Memory_Endpoint

    for &e, i in endpoints {
        assert(transport.memory_open(&network, &e, transport.Peer_Id(i + 1)))
    }

    defer for &e in endpoints {
        wire := transport.memory_transport(&e)
        transport.close(&wire)
    }

    a, b := transport.memory_transport(&endpoints[0]), transport.memory_transport(&endpoints[1])
    router: transport.Router
    cfg := transport.DEFAULT_ROUTER_CONFIG
    cfg.packets_per_lane = 1
    assert(
        transport.router_init(
            &router,
            b,
            proc(user: rawptr, from: transport.Peer_Id, channel: transport.Channel, bytes: []u8) -> int {
                return 0
            },
            cfg,
        ),
    )
    defer transport.router_destroy(&router)
    lane := transport.router_transport(&router, 0)
    bytes := [1]u8{11}
    assert(transport.send(&a, 2, .Reliable, bytes[:]) == .Sent)
    assert(transport.send(&a, 2, .Reliable, bytes[:]) == .Sent)
    transport.memory_advance(&network, 1)
    assert(transport.router_pump(&router, 1))
    testing.expect(t, router.pending)
    transport.close(&a)
    assert(transport.memory_open(&network, &endpoints[0], 1))
    a = transport.memory_transport(&endpoints[0])
    bytes[0] = 22
    assert(transport.send(&a, 2, .Reliable, bytes[:]) == .Sent)
    transport.memory_advance(&network, 2)
    assert(transport.router_pump(&router, 2))
    output: [8]u8
    packet := transport.receive(&lane, output[:])
    testing.expect(t, packet.state == .Received && packet.generation == 2 && output[0] == 22)
    testing.expect_value(t, router.stats.retired, u64(2))
    testing.expect_value(t, transport.peer_generation(&lane, 1), u64(2))
}

@(test)
fragments_retire_completion_pending_and_outgoing_work_and_reset_delivery_frontier :: proc(t: ^testing.T) {
    f: Fragment_Fixture
    fragment_fixture_init(&f)
    defer fragment_fixture_destroy(&f)
    assert(transport.memory_set_faults(&f.memory, transport.DEFAULT_FAULTS))
    transport.fragments_destroy(&f.fragments[1])
    cfg := transport.DEFAULT_FRAGMENT_CONFIG
    cfg.messages = 1
    assert(
        transport.fragments_init(&f.fragments[1], transport.memory_transport(&f.ends[1]), proc(user: rawptr) -> u64 {
                return (cast(^Fragment_Fixture)user).now
            }, &f, cfg),
    )
    a, b := transport.fragments_transport(&f.fragments[0]), transport.fragments_transport(&f.fragments[1])
    bytes := [8]u8 {
        0 = 11,
    }
    out: [8]u8
    assert(transport.send(&a, 2, .Reliable, bytes[:]) == .Sent)
    fragment_fixture_step(&f)
    fragment_fixture_step(&f)
    testing.expect_value(t, transport.receive(&b, out[:]).state, transport.Receive_State.Received)

    for _ in 0 ..< 2 {
        assert(transport.send(&a, 2, .Reliable, bytes[:]) == .Sent)
    }

    fragment_fixture_step(&f)
    fragment_fixture_step(&f)
    testing.expect(t, f.fragments[1].pending && f.fragments[1].rx_bytes == 8)
    assert(transport.send(&b, 1, .Reliable, bytes[:]) == .Sent)
    old := transport.memory_transport(&f.ends[0])
    transport.close(&old)
    transport.fragments_destroy(&f.fragments[0])
    assert(transport.memory_open(&f.memory, &f.ends[0], 1))
    assert(
        transport.fragments_init(&f.fragments[0], transport.memory_transport(&f.ends[0]), proc(user: rawptr) -> u64 {
                return (cast(^Fragment_Fixture)user).now
            }, &f),
    )
    a = transport.fragments_transport(&f.fragments[0])
    bytes[0] = 99
    assert(transport.send(&a, 2, .Reliable, bytes[:]) == .Sent)
    fragment_fixture_step(&f)
    fragment_fixture_step(&f)
    packet := transport.receive(&b, out[:])
    testing.expect(t, packet.state == .Received && packet.generation == 2 && out[0] == 99)
    testing.expect_value(t, f.fragments[1].stats.retired, u64(3))
    testing.expect_value(t, f.fragments[1].tx_bytes, 0)
    testing.expect_value(t, len(f.fragments[1].delivered), 1)
}

@(test)
incomplete_fragments_cannot_be_spliced_with_a_reused_message_id :: proc(t: ^testing.T) {
    f: Fragment_Fixture
    fragment_fixture_init(&f)
    defer fragment_fixture_destroy(&f)
    assert(transport.memory_set_faults(&f.memory, transport.DEFAULT_FAULTS))
    f.fragments[0].cfg.packets_per_poll = 1
    a, b := transport.fragments_transport(&f.fragments[0]), transport.fragments_transport(&f.fragments[1])
    bytes: [2000]u8

    for &byte in bytes {
        byte = 11
    }

    assert(transport.send(&a, 2, .Reliable, bytes[:]) == .Sent)
    transport.poll(&a)
    f.now = 1
    transport.memory_advance(&f.memory, f.now)
    transport.poll(&b)
    testing.expect_value(t, f.fragments[1].rx_bytes, 2000)
    old := transport.memory_transport(&f.ends[0])
    transport.close(&old)
    transport.fragments_destroy(&f.fragments[0])
    assert(transport.memory_open(&f.memory, &f.ends[0], 1))
    assert(
        transport.fragments_init(&f.fragments[0], transport.memory_transport(&f.ends[0]), proc(user: rawptr) -> u64 {
                return (cast(^Fragment_Fixture)user).now
            }, &f),
    )
    a = transport.fragments_transport(&f.fragments[0])

    for &byte in bytes {
        byte = 99
    }

    assert(transport.send(&a, 2, .Reliable, bytes[:]) == .Sent)
    fragment_fixture_step(&f)
    fragment_fixture_step(&f)
    out: [2000]u8
    packet := transport.receive(&b, out[:])
    testing.expect(t, packet.state == .Received && packet.count == 2000 && packet.generation == 2)

    for byte in out {
        testing.expect_value(t, byte, u8(99))
    }

    testing.expect_value(t, f.fragments[1].stats.retired, u64(1))
}

@(test)
unversioned_adapters_keep_their_existing_packet_contract :: proc(t: ^testing.T) {
    network: transport.Memory
    assert(transport.memory_init(&network, cfg = {2, 8, 1200, 32}))
    defer transport.memory_destroy(&network)
    endpoints: [2]transport.Memory_Endpoint

    for &e, i in endpoints {
        assert(transport.memory_open(&network, &e, transport.Peer_Id(i + 1)))
    }

    defer for &e in endpoints {
        wire := transport.memory_transport(&e)
        transport.close(&wire)
    }

    a, b := transport.memory_transport(&endpoints[0]), transport.memory_transport(&endpoints[1])
    // Existing custom wrappers may not yet expose the optional callback. Their
    // packets stay unversioned, rather than acquiring inconsistent inner metadata.
    legacy := transport.Transport {
        user = &b,
        receive = proc(user: rawptr, dst: []u8) -> transport.Received {
            return transport.receive(cast(^transport.Transport)user, dst)
        },
        status = proc(user: rawptr) -> transport.Status {
            return .Connected
        },
    }
    delay: transport.Delay
    assert(transport.delay_init(&delay, legacy, 20, 2))
    wrapped := transport.delay_transport(&delay)
    defer transport.close(&wrapped)
    bytes := [2]u8{7, 8}
    assert(transport.send(&a, 2, .Reliable, bytes[:]) == .Sent)
    transport.memory_advance(&network, 1)
    transport.poll(&wrapped)
    transport.delay_time(&delay, 30)
    out: [2]u8
    small := transport.receive(&wrapped, out[:1])
    testing.expect_value(t, small.state, transport.Receive_State.Buffer_Too_Small)
    packet := transport.receive(&wrapped, out[:])
    testing.expect(t, packet.state == .Received && packet.generation == 0 && out == bytes)
    testing.expect_value(t, delay.retired, u64(0))
}
