package replay_authority_test

import "core:testing"
import r "godot:replay"
import net "godot:replay/net"
import authority "godot:replay/authority"
import recovery "godot:replay/recovery"
import transport "godot:replay/transport"

@(test)
prepared_archive_outlives_replica_storage_and_requires_the_exact_grant_to_restore :: proc(t: ^testing.T) {
    c: authority.Coordinator
    ledger: Ledger
    setup(&c, &ledger)
    clock: Clock
    old: authority.Lease
    grant_lease(&old, &c, &clock, A)
    source, resumed: Server
    defer net.server_destroy(&source)
    defer net.server_destroy(&resumed)
    cfg := net.DEFAULT_CONFIG
    cfg.content, cfg.require_permit = 55, true
    net.server_init(&source, r.Frame(World){}, model(), {}, cfg, host_seat = 0, permit = authority.lease_permit(&old))
    net.server_set_local_token(&source, net.Token{0 = 7})
    net.server_issue(&source, Action{4})
    net.server_step(&source)
    cp: net.Checkpoint(World, Control, Action, 2)
    defer net.checkpoint_destroy(&cp)
    net.checkpoint_capture(&source, &cp)
    m: transport.Memory
    transport.memory_init(&m, cfg = {2, 32, 1200, 512})
    defer transport.memory_destroy(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    wa, wb := transport.memory_transport(&a), transport.memory_transport(&b)
    defer transport.close(&wa)
    defer transport.close(&wb)
    sender: recovery.Sender
    receiver: recovery.Receiver(World, Control, Action, Event, 2)
    defer recovery.sender_destroy(&sender)
    defer recovery.receiver_destroy(&receiver)
    scope := recovery.Scope{44, 1, 9, 55}
    recovery.sender_init(&sender, scope, 2, wa)
    recovery.receiver_init(&receiver, scope, 1, wb, model())
    recovery.sender_publish(&sender, &cp, model(), 0)
    buffer: [1200]u8

    for tick in u64(1) ..< 100 {
        transport.memory_advance(&m, tick)

        for _ in 0 ..< 32 {
            packet := transport.receive(&wa, buffer[:])

            if packet.state != .Received {
                break
            }

            recovery.sender_receive(&sender, packet.from, buffer[:packet.count], tick)
        }

        for _ in 0 ..< 32 {
            packet := transport.receive(&wb, buffer[:])

            if packet.state != .Received {
                break
            }

            recovery.receiver_receive(&receiver, packet.from, buffer[:packet.count], tick)
        }

        recovery.sender_update(&sender, tick)
        recovery.receiver_update(&receiver, tick)

        if sender.phase == .Complete {
            break
        }
    }

    testing.expect_value(t, sender.phase, recovery.Phase.Complete)
    prepared: authority.Prepared
    defer authority.prepared_destroy(&prepared)
    testing.expect_value(
        t,
        authority.prepared_copy(&prepared, &receiver, sender.acknowledged.archive),
        authority.Error.None,
    )
    recovery.receiver_destroy(&receiver) // no borrowed archive may be required after this point
    authority.coordinator_nominate(&c, A, 1, B, 9, 100)
    testing.expect_value(t, authority.coordinator_prepare(&c, B, prepared.point, 100), authority.Error.None)
    retired, _ := authority.lease_retire(&old)
    testing.expect_value(t, authority.coordinator_release(&c, A, retired, prepared.point, 100), authority.Error.None)
    new_clock := Clock {
        now = 100,
    }
    lease: authority.Lease
    authority.lease_init(&lease, B, 44, 55, clock_source(&new_clock), true)
    codec: net.Checkpoint_Codec
    defer net.checkpoint_codec_destroy(&codec)
    testing.expect_value(t, net.checkpoint_codec_init(&codec, World, Control, Action, Event, 2), net.Error.None)
    request, _ := authority.lease_request(&lease)
    testing.expect_value(
        t,
        authority.prepared_restore(&prepared, &resumed, model(), {}, &lease, codec = &codec),
        net.Error.Fenced,
    )
    testing.expect_value(t, authority.coordinator_claim(&c, B, 1, request, prepared.point, 100), authority.Error.None)
    view, _ := authority.coordinator_view(&c, 100)
    authority.lease_accept(&lease, request, view)
    testing.expect_value(
        t,
        authority.prepared_restore(&prepared, &resumed, model(), {}, &lease, codec = &codec),
        net.Error.None,
    )
    net.checkpoint_codec_destroy(&codec) // the new runtime must not borrow decoding metadata
    frame, _ := r.current(&resumed.timeline)
    testing.expect_value(t, frame.state.value, u32(4))
    testing.expect_value(t, frame.tick, cp.frame.tick)
    testing.expect_value(t, net.server_step(&source), net.Error.Fenced)
    testing.expect_value(t, net.server_step(&resumed), net.Error.None)
    frame, _ = r.current(&resumed.timeline)
    testing.expect_value(t, frame.state.value, u32(4))
    testing.expect_value(t, frame.tick, cp.frame.tick + 1)
}
