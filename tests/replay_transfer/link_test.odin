package replay_transfer_test

import "core:testing"
import recovery "godot:replay/recovery"
import transfer "godot:replay/transfer"
import transport "godot:replay/transport"

@(test)
gameplay_recovery_and_application_transfers_have_distinct_consumers :: proc(t: ^testing.T) {
    m: transport.Memory
    transport.memory_init(&m, cfg = {2, 16, 65536, 128})
    defer transport.memory_destroy(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    wa, wb := transport.memory_transport(&a), transport.memory_transport(&b)
    defer transport.close(&wa)
    defer transport.close(&wb)
    l: recovery.Link(u64, u8, u8, u8, 2)
    defer recovery.link_destroy(&l)
    cfg := recovery.DEFAULT_LINK_CONFIG
    cfg.application_handles = proc(
        user: rawptr,
        from: transport.Peer_Id,
        channel: transport.Channel,
        bytes: []u8,
    ) -> bool {
        return transfer.handles(bytes)
    }
    testing.expect(t, recovery.link_init(&l, wb, cfg))
    game := [3]u8{1, 2, 3}
    transport.send(&wa, 2, .Reliable, game[:])
    content := packet(game[:], 1)
    defer delete(content)
    old, application: transfer.Sender
    defer transfer.sender_destroy(&old)
    defer transfer.sender_destroy(&application)
    testing.expect_value(t, recovery.sender_init(&old, SCOPE, 2, wa, archive_kind = PAYLOAD_KIND), transfer.Error.None)
    testing.expect_value(
        t,
        transfer.sender_init(&application, SCOPE, 2, wa, archive_kind = PAYLOAD_KIND),
        transfer.Error.None,
    )
    transfer.sender_begin(&old, content, 0)
    transfer.sender_begin(&application, content, 0)
    transfer.sender_update(&old, 0)
    transfer.sender_update(&application, 0)
    transport.memory_advance(&m, 1)
    testing.expect(t, recovery.link_pump(&l, 1))
    primary, background, app := recovery.link_game_transport(&l), l.background, recovery.link_application_transport(&l)
    buffer: [1200]u8
    testing.expect_value(t, transport.receive(&primary, buffer[:]).count, 3)
    p := transport.receive(&background, buffer[:])
    testing.expect_value(t, p.state, transport.Receive_State.Received)
    testing.expect(t, recovery.handles(buffer[:p.count]) && !transfer.handles(buffer[:p.count]))
    p = transport.receive(&app, buffer[:])
    testing.expect_value(t, p.state, transport.Receive_State.Received)
    testing.expect(t, transfer.handles(buffer[:p.count]) && !recovery.handles(buffer[:p.count]))
    testing.expect_value(t, transport.receive(&primary, buffer[:]).state, transport.Receive_State.Empty)
}
