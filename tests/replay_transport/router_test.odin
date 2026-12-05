package replay_transport_test

import "core:testing"
import transport "godot:replay/transport"

route_byte :: proc(user: rawptr, from: transport.Peer_Id, channel: transport.Channel, bytes: []u8) -> int {
    return int(bytes[0])
}

@(test)
third_lane_shares_the_background_budget_and_preserves_primary_reserve :: proc(t: ^testing.T) {
    m: transport.Memory
    transport.memory_init(&m, cfg = {2, 16, 65536, 128})
    defer transport.memory_destroy(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    wa, wb := transport.memory_transport(&a), transport.memory_transport(&b)
    defer transport.close(&wa)
    defer transport.close(&wb)
    router: transport.Router
    defer transport.router_destroy(&router)
    cfg := transport.DEFAULT_ROUTER_CONFIG
    cfg.burst_bytes, cfg.egress_per_pump, cfg.primary_reserve = 65536, 65536, 8192
    testing.expect(
        t,
        !transport.router_init(&router, wa, route_byte, cfg, lane_count = transport.MAX_ROUTER_LANES + 1),
    )
    testing.expect(t, transport.router_init(&router, wa, route_byte, cfg, lane_count = 3))
    testing.expect_value(t, len(router.lanes), 3)
    primary, backup, content :=
        transport.router_transport(&router, 0),
        transport.router_transport(&router, 1),
        transport.router_transport(&router, 2)
    bytes := make([]u8, 24000)
    defer delete(bytes)
    transport.router_pump(&router, 0)
    testing.expect_value(t, transport.send(&backup, 2, .Unreliable, bytes), transport.Send_Result.Sent)
    testing.expect_value(t, transport.send(&content, 2, .Unreliable, bytes), transport.Send_Result.Sent)
    testing.expect_value(
        t,
        transport.send(&content, 2, .Unreliable, bytes[:16000]),
        transport.Send_Result.Backpressure,
    )
    testing.expect_value(t, transport.send(&primary, 2, .Reliable, bytes[:16000]), transport.Send_Result.Sent)
    testing.expect_value(t, router.stats.tx_bytes, u64(64000))
}

@(test)
router_background_overflow_does_not_block_gameplay_and_small_reads_retain_packets :: proc(t: ^testing.T) {
    m: transport.Memory
    transport.memory_init(&m, cfg = {2, 16, 65536, 128})
    defer transport.memory_destroy(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    wa, wb := transport.memory_transport(&a), transport.memory_transport(&b)
    defer transport.close(&wa)
    defer transport.close(&wb)
    router: transport.Router
    defer transport.router_destroy(&router)
    cfg := transport.DEFAULT_ROUTER_CONFIG
    cfg.packets_per_lane = 1
    testing.expect(t, transport.router_init(&router, wb, route_byte, cfg))
    background := [3]u8{1, 7, 8}
    game := [3]u8{0, 9, 10}
    transport.send(&wa, 2, .Unreliable, background[:])
    transport.send(&wa, 2, .Unreliable, background[:])
    transport.send(&wa, 2, .Reliable, game[:])
    transport.memory_advance(&m, 1)
    transport.router_pump(&router, 1)
    primary, secondary := transport.router_transport(&router, 0), transport.router_transport(&router, 1)
    buffer: [10]u8
    testing.expect_value(t, transport.receive(&primary, buffer[:1]).state, transport.Receive_State.Buffer_Too_Small)
    packet := transport.receive(&primary, buffer[:])
    testing.expect_value(t, packet.state, transport.Receive_State.Received)
    testing.expect_value(t, packet.from, transport.Peer_Id(1))
    testing.expect_value(t, packet.channel, transport.Channel.Reliable)
    testing.expect_value(t, buffer[1], u8(9))
    testing.expect_value(t, transport.receive(&secondary, buffer[:]).state, transport.Receive_State.Received)
    testing.expect_value(t, router.stats.dropped[1], u64(1))
}

@(test)
router_preserves_reliable_queue_overflow_and_wrapped_payload_bytes :: proc(t: ^testing.T) {
    m: transport.Memory
    transport.memory_init(&m, cfg = {2, 8, 65536, 128})
    defer transport.memory_destroy(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    wa, wb := transport.memory_transport(&a), transport.memory_transport(&b)
    defer transport.close(&wa)
    defer transport.close(&wb)
    router: transport.Router
    defer transport.router_destroy(&router)
    cfg := transport.DEFAULT_ROUTER_CONFIG
    cfg.bytes_per_lane, cfg.packets_per_lane = 65536, 1
    transport.router_init(&router, wb, route_byte, cfg)
    primary := transport.router_transport(&router, 0)
    bytes := make([]u8, 40000)
    defer delete(bytes)

    for &value, i in bytes {
        value = u8(i % 251)
    }

    transport.send(&wa, 2, .Reliable, bytes[:])
    transport.send(&wa, 2, .Reliable, bytes[:])
    transport.memory_advance(&m, 1)
    transport.router_pump(&router, 1)
    testing.expect(t, router.pending)
    received := make([]u8, len(bytes))
    defer delete(received)
    testing.expect_value(t, transport.receive(&primary, received).state, transport.Receive_State.Received)
    transport.router_pump(&router, 2)
    testing.expect(t, !router.pending)
    testing.expect_value(t, transport.receive(&primary, received).state, transport.Receive_State.Received)

    for value, i in bytes {
        testing.expect_value(t, received[i], value)
    }

    testing.expect_value(t, router.stats.dropped[0], u64(0))
}

@(test)
router_combines_output_budgets_and_reserves_capacity_for_gameplay :: proc(t: ^testing.T) {
    m: transport.Memory
    transport.memory_init(&m, cfg = {2, 16, 65536, 128})
    defer transport.memory_destroy(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    wa, wb := transport.memory_transport(&a), transport.memory_transport(&b)
    defer transport.close(&wa)
    defer transport.close(&wb)
    router: transport.Router
    defer transport.router_destroy(&router)
    cfg := transport.DEFAULT_ROUTER_CONFIG
    cfg.egress_per_second, cfg.egress_per_pump, cfg.burst_bytes, cfg.primary_reserve = 8192, 65536, 65536, 8192
    transport.router_init(&router, wa, route_byte, cfg)
    primary, secondary := transport.router_transport(&router, 0), transport.router_transport(&router, 1)
    bytes := make([]u8, 20000)
    defer delete(bytes)
    testing.expect_value(t, transport.send(&primary, 2, .Reliable, bytes), transport.Send_Result.Backpressure)
    transport.router_pump(&router, 0)
    testing.expect_value(t, transport.send(&secondary, 2, .Unreliable, bytes), transport.Send_Result.Sent)
    testing.expect_value(t, transport.send(&secondary, 2, .Unreliable, bytes), transport.Send_Result.Sent)
    testing.expect_value(t, transport.send(&secondary, 2, .Unreliable, bytes), transport.Send_Result.Backpressure)
    testing.expect_value(t, transport.send(&primary, 2, .Reliable, bytes), transport.Send_Result.Sent)
    transport.router_pump(&router, 0) // repeated pumping at one timestamp cannot refill tokens
    testing.expect_value(t, transport.send(&primary, 2, .Reliable, bytes), transport.Send_Result.Backpressure)
    transport.router_pump(&router, 2000)
    testing.expect_value(t, transport.send(&primary, 2, .Reliable, bytes), transport.Send_Result.Sent)
    testing.expect(t, router.stats.tx_bytes <= u64(cfg.burst_bytes + cfg.egress_per_second * 2))
    testing.expect(t, !transport.router_pump(&router, 1999))
}
