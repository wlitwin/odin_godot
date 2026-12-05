package replay_transport_test

import "core:testing"
import transport "godot:replay/transport"

@(test)
logical_identity_survives_transport_ids_and_unknown_senders_remain_unadmitted :: proc(t: ^testing.T) {
    network: transport.Memory
    transport.memory_init(&network, cfg = {3, 16, 8, 128})
    defer transport.memory_destroy(&network)
    endpoints: [3]transport.Memory_Endpoint
    wires: [3]transport.Transport

    for &endpoint, i in endpoints {
        testing.expect(t, transport.memory_open(&network, &endpoint, transport.Peer_Id(1 + i)))
        wires[i] = transport.memory_transport(&endpoint)
    }

    defer for &wire in wires {
        transport.close(&wire)
    }

    mappings := [2]transport.Peer_Mapping{{10, 1}, {20, 2}}
    remaps: [2]transport.Remap

    for &remap, i in remaps {
        testing.expect(t, transport.remap_init(&remap, wires[i], mappings[:]))
    }

    a, b := transport.remap_transport(&remaps[0]), transport.remap_transport(&remaps[1])
    bytes := [2]u8{7, 9}
    out: [8]u8
    testing.expect_value(t, transport.send(&a, 20, .Reliable, bytes[:]), transport.Send_Result.Sent)
    testing.expect_value(t, transport.send(&a, 2, .Reliable, bytes[:]), transport.Send_Result.Invalid)
    transport.memory_advance(&network, 0)
    packet := transport.receive(&b, out[:])
    testing.expect_value(t, packet.state, transport.Receive_State.Received)
    testing.expect_value(t, packet.from, transport.Peer_Id(10))
    testing.expect_value(t, out[0], bytes[0])
    testing.expect(t, transport.peer_connected(&b, 10) && !transport.peer_connected(&b, 1))
    transport.send(&wires[2], 2, .Reliable, bytes[:])
    transport.memory_advance(&network, 1)
    packet = transport.receive(&b, out[:])
    testing.expect_value(t, packet.state, transport.Receive_State.Received)
    testing.expect_value(t, packet.from, transport.Peer_Id(0))
    testing.expect_value(t, transport.receive(&b, out[:]).state, transport.Receive_State.Empty)
    transport.close(&a)
    testing.expect(t, !transport.peer_connected(&b, 10))
}

@(test)
identity_bindings_reject_collisions_without_partial_installation :: proc(t: ^testing.T) {
    m: transport.Remap
    cases := [3][2]transport.Peer_Mapping{{{1, 10}, {1, 11}}, {{1, 10}, {2, 10}}, {{1, 10}, {0, 11}}}

    for invalid in cases {
        bindings := invalid
        testing.expect(t, !transport.remap_init(&m, {}, bindings[:]))
        testing.expect(t, !m.ready && m.count == 0)
    }
}
