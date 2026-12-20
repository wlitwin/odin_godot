package replay_telemetry_test

import "core:testing"
import telemetry "godot:replay/telemetry"
import schema "godot:replay/schema"
import transport "godot:replay/transport"

Fixture :: struct {
    memory:       transport.Memory,
    endpoints:    [3]transport.Memory_Endpoint,
    host, client: telemetry.Diagnostics,
    now:          u64,
}

HOST :: telemetry.Binding {
    peer       = 1,
    generation = 11,
    seat       = 1,
}
GUEST :: telemetry.Binding {
    peer       = 2,
    generation = 22,
    seat       = 2,
}
AUTHORITY :: telemetry.Binding {
    peer       = 1,
    generation = 22,
}
SCOPE :: telemetry.Scope{7, 1, 19}

open :: proc(f: ^Fixture) {
    assert(transport.memory_init(&f.memory, 33, {3, 256, telemetry.PACKET_BYTES, 16384}, {latency_ticks = 20, retry_ticks = 1}))

    for &ep, i in f.endpoints {
        assert(transport.memory_open(&f.memory, &ep, transport.Peer_Id(i + 1)))
    }

    assert(telemetry.init(&f.host))
    assert(telemetry.init(&f.client))
}

close :: proc(f: ^Fixture) {
    telemetry.destroy(&f.host)
    telemetry.destroy(&f.client)

    for &ep in f.endpoints {
        wire := transport.memory_transport(&ep)
        transport.close(&wire)
    }

    transport.memory_destroy(&f.memory)
}

pump :: proc(f: ^Fixture, until: u64, scope := SCOPE, enabled := true, generation := u64(22)) {
    for f.now < until {
        f.now += 10
        assert(transport.memory_advance(&f.memory, f.now))
        guest, authority := GUEST, AUTHORITY
        guest.generation, authority.generation = generation, generation
        assert(
            telemetry.configure(
                &f.host,
                transport.memory_transport(&f.endpoints[0]),
                scope,
                true,
                HOST,
                []telemetry.Binding{guest},
                enabled,
                f.now,
            ),
        )
        assert(
            telemetry.configure(
                &f.client,
                transport.memory_transport(&f.endpoints[1]),
                scope,
                false,
                guest,
                []telemetry.Binding{authority},
                enabled,
                f.now,
            ),
        )
        telemetry.frame(&f.host)
        telemetry.frame(&f.client)
    }
}

inject :: proc(
    f: ^Fixture,
    from: int,
    to: transport.Peer_Id,
    packet: telemetry.Packet,
    epoch := u64(1),
    channel := transport.Channel.Unreliable,
) {
    bytes: [telemetry.PACKET_BYTES]u8
    assert(
        schema.pack(&f.host.codec, packet, {kind = telemetry.PACKET_KIND, epoch = epoch, content = 19}, bytes[:]).error ==
        .None,
    )
    wire := transport.memory_transport(&f.endpoints[from - 1])
    assert(transport.send(&wire, to, channel, bytes[:f.host.codec.wire_size + schema.HEADER_BYTES]) == .Sent)
}

@(test)
round_trip_is_measured_on_authority_clock_and_relayed_to_client :: proc(t: ^testing.T) {
    f: Fixture
    open(&f)
    defer close(&f)
    pump(&f, 1300)

    for d in ([]^telemetry.Diagnostics{&f.host, &f.client}) {
        local, remote := telemetry.read(d, 1), telemetry.read(d, 2)
        testing.expect(t, local.present && local.known && local.round_trip_ms == 0)
        testing.expect(t, remote.present && remote.known && remote.round_trip_ms == 40)
        testing.expect(t, !telemetry.read(d, 3).present)
    }

    testing.expect_value(t, f.host.rejected, u64(0))
    testing.expect_value(t, f.client.rejected, u64(0))
}

@(test)
loss_expires_samples_and_resume_refreshes_them :: proc(t: ^testing.T) {
    f: Fixture
    open(&f)
    defer close(&f)
    pump(&f, 1300)
    transport.memory_set_faults(&f.memory, {loss_permyriad = 10000, retry_ticks = 1})
    pump(&f, 8000)
    testing.expect(t, !telemetry.read(&f.host, 2).known && !telemetry.read(&f.client, 2).known)
    transport.memory_set_faults(&f.memory, {latency_ticks = 30, retry_ticks = 1})
    pump(&f, 14100) // outstanding lost probe expires, then the next report arrives
    testing.expect_value(t, telemetry.read(&f.host, 2).round_trip_ms, u32(60))
    testing.expect_value(t, telemetry.read(&f.client, 2).round_trip_ms, u32(60))
}

@(test)
migration_fencing_and_generation_rebind_clear_old_values :: proc(t: ^testing.T) {
    f: Fixture
    open(&f)
    defer close(&f)
    pump(&f, 1300)
    pump(&f, 1310, enabled = false)
    testing.expect(t, !telemetry.read(&f.host, 2).known && !telemetry.read(&f.client, 1).known)
    pump(&f, 1320, scope = {7, 2, 19}, generation = 23)
    testing.expect(t, !telemetry.read(&f.host, 2).known && !telemetry.read(&f.client, 2).known)
    inject(&f, 1, 2, {version = 1, room = 7, binding = 22, sequence = 999, kind = .Report})
    pump(&f, 1400, scope = {7, 2, 19}, generation = 23)
    testing.expect(t, f.client.rejected > 0)
    pump(&f, 2600, scope = {7, 2, 19}, generation = 23)
    testing.expect(t, telemetry.read(&f.host, 2).known && telemetry.read(&f.client, 2).known)
}

@(test)
forged_reports_wrong_peer_channel_duplicate_and_unsolicited_echo_are_rejected :: proc(t: ^testing.T) {
    f: Fixture
    open(&f)
    defer close(&f)
    pump(&f, 1300)
    packet := telemetry.Packet {
        version  = 1,
        room     = 7,
        binding  = 22,
        sequence = 999,
        kind     = .Report,
    }
    inject(&f, 3, 2, packet)
    inject(&f, 2, 1, packet)
    inject(&f, 1, 2, packet, channel = .Reliable)
    packet.kind = .Echo
    inject(&f, 2, 1, packet)
    packet.kind, packet.sequence = .Report, f.client.report_seen
    inject(&f, 1, 2, packet)
    pump(&f, 1400)
    testing.expect_value(t, f.host.rejected, u64(2))
    testing.expect_value(t, f.client.rejected, u64(3))
    testing.expect_value(t, telemetry.read(&f.client, 2).round_trip_ms, u32(40))
}

@(test)
invalid_config_is_transactional_and_disconnected_rows_disappear :: proc(t: ^testing.T) {
    f: Fixture
    open(&f)
    defer close(&f)
    pump(&f, 1300)
    wire := transport.memory_transport(&f.endpoints[0])
    bad := GUEST
    bad.seat = 1
    testing.expect(t, !telemetry.configure(&f.host, wire, SCOPE, true, HOST, []telemetry.Binding{bad}, true, f.now))
    testing.expect_value(t, telemetry.read(&f.host, 2).round_trip_ms, u32(40))
    testing.expect(
        t,
        !telemetry.configure(&f.host, wire, SCOPE, true, HOST, []telemetry.Binding{GUEST}, true, f.now - 1),
    )
    testing.expect(t, telemetry.configure(&f.host, wire, SCOPE, true, HOST, nil, true, f.now))
    testing.expect(t, !telemetry.read(&f.host, 2).present)
}

@(test)
stall_discards_pending_probe_without_manufacturing_high_ping :: proc(t: ^testing.T) {
    f: Fixture
    open(&f)
    defer close(&f)
    pump(&f, 20)
    f.now = 9000
    pump(&f, 9010)
    testing.expect(t, !telemetry.read(&f.host, 2).known)
    pump(&f, 10300)
    testing.expect_value(t, telemetry.read(&f.host, 2).round_trip_ms, u32(40))
}

@(test)
report_values_validate_before_replacing_known_roster :: proc(t: ^testing.T) {
    f: Fixture
    open(&f)
    defer close(&f)
    pump(&f, 1300)
    packet := telemetry.Packet {
        version  = 1,
        room     = 7,
        binding  = 22,
        sequence = 999,
        kind     = .Report,
    }
    packet.rows[1] = {
        present       = true,
        known         = true,
        round_trip_ms = 5000,
    }
    inject(&f, 1, 2, packet)
    packet.rows[1] = {
        known = true,
    }
    inject(&f, 1, 2, packet)
    pump(&f, 1400)
    testing.expect_value(t, f.client.rejected, u64(2))
    testing.expect_value(t, telemetry.read(&f.client, 2).round_trip_ms, u32(40))
}

@(test)
slow_round_trip_is_not_overwritten_by_next_probe_interval :: proc(t: ^testing.T) {
    f: Fixture
    open(&f)
    defer close(&f)
    transport.memory_set_faults(&f.memory, {latency_ticks = 700, retry_ticks = 1})
    pump(&f, 4000)
    testing.expect_value(t, telemetry.read(&f.host, 2).round_trip_ms, u32(1400))
    testing.expect_value(t, telemetry.read(&f.client, 2).round_trip_ms, u32(1400))
}

@(test)
backpressure_does_not_start_a_round_trip_clock :: proc(t: ^testing.T) {
    d: telemetry.Diagnostics
    assert(telemetry.init(&d))
    defer telemetry.destroy(&d)

    blocked :: proc(_: rawptr, _: transport.Peer_Id, _: transport.Channel, _: []u8) -> transport.Send_Result {
        return .Backpressure
    }

    assert(telemetry.configure(&d, {send = blocked}, SCOPE, true, HOST, []telemetry.Binding{GUEST}, true, 1000))
    telemetry.frame(&d)
    testing.expect_value(t, d.peers[0].pending, u64(0))
    testing.expect(t, !telemetry.read(&d, 2).known)
    testing.expect_value(t, d.peers[0].next_send, u64(2000))
}

@(test)
authority_replacement_and_observers_do_not_reuse_player_rows :: proc(t: ^testing.T) {
    f: Fixture
    open(&f)
    defer close(&f)
    pump(&f, 1300)
    observer := GUEST
    observer.seat = 0
    assert(telemetry.configure(&f.host, {}, SCOPE, true, HOST, []telemetry.Binding{observer}, true, f.now))
    testing.expect(t, !telemetry.read(&f.host, 2).present)
    other := AUTHORITY
    other.peer = 3
    assert(telemetry.configure(&f.client, {}, SCOPE, false, GUEST, []telemetry.Binding{other}, true, f.now))
    testing.expect(t, !telemetry.read(&f.client, 1).present && !telemetry.read(&f.client, 2).known)
}
