package replay_net_test
import "core:testing"
import r "godot:replay"
import net "godot:replay/net"
import transport "godot:replay/transport"
import schema "godot:replay/schema"
import view "godot:replay/view"

Large_Parts_World :: struct {
    tick: u64,
    data: [60000]u8,
}

@(test)
maximum_sized_world_uses_more_than_128_small_parts_without_partial_publication :: proc(t: ^testing.T) {
    large_parts_check(t, false)
}

@(test)
maximum_sized_world_recovers_two_erased_data_shards_per_group :: proc(t: ^testing.T) {
    large_parts_check(t, true)
}

large_parts_check :: proc(t: ^testing.T, erase: bool) {
    memory: transport.Memory
    assert(transport.memory_init(&memory, 73, {2, 512, 65536, 32768}))
    defer transport.memory_destroy(&memory)
    ends: [2]transport.Memory_Endpoint

    for &e, i in ends {
        assert(transport.memory_open(&memory, &e, transport.Peer_Id(i + 1)))
    }

    defer for &e in ends {
        wire := transport.memory_transport(&e)
        transport.close(&wire)
    }

    model := net.Model(Large_Parts_World, Control, Action, Event, 2) {
        step = proc(w: ^Large_Parts_World, controls: [2]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
            w.tick = ctx.tick

            for &b, i in w.data {
                b = u8(ctx.tick) ~ u8(i)
            }
        },
        control_valid = control_valid,
        hold = hold,
        action_valid = action_valid,
        state_valid = proc(w: Large_Parts_World) -> bool {
            return true
        },
    }
    cfg := net.DEFAULT_CONFIG
    cfg.unreliable_packet_limit = 512
    cfg.snapshot_every = 1
    cfg.packets_per_pump = 256
    cfg.egress_bytes_per_second = 4 * 1024 * 1024
    server: net.Server(Large_Parts_World, Control, Action, Event, 2)
    client: net.Client(Large_Parts_World, Control, Action, Event, 2)
    assert(
        net.server_init(
            &server,
            r.Frame(Large_Parts_World){},
            model,
            transport.memory_transport(&ends[0]),
            cfg,
            host_seat = 0,
        ) ==
        .None,
    )
    defer net.server_destroy(&server)
    assert(net.client_init(&client, model, transport.memory_transport(&ends[1]), net.Token{0 = 2}, cfg = cfg) == .None)
    defer net.client_destroy(&client)
    client.lz4_snapshots_enabled = false
    max_index: u16

    for tick in u64(0) ..< 40 {
        assert(transport.memory_advance(&memory, tick))
        assert(net.server_pump(&server, tick * 1000 / 60) == .None)
        assert(net.client_pump(&client, tick * 1000 / 60) == .None)
        assert(net.server_step(&server) == .None)

        for p, i in memory.packets {
            if p.active && p.from == 1 {
                bytes := memory.bytes[i * memory.config.packet_bytes:i * memory.config.packet_bytes + p.count]
                meta, _, report := schema.inspect(bytes)

                if report.error == .None && meta.kind == 17 {
                    max_index = max(
                        max_index,
                        u16(bytes[schema.HEADER_BYTES + 36]) | u16(bytes[schema.HEADER_BYTES + 37]) << 8,
                    )
                    testing.expect(t, p.count <= 512 && p.channel == .Unreliable)
                    index := int(bytes[schema.HEADER_BYTES + 36]) | int(bytes[schema.HEADER_BYTES + 37]) << 8

                    if erase && index % 8 < 2 {
                        memory.packets[i].active = false
                    }
                }
            }
        }

        if client.phase == .Running {
            err := net.client_step(&client, Control{})
            assert(err == .None || err == .Capacity)
        }

        changes: [512]view.Change(net.Net_Event(Event))

        for view.drain(&client.journal, changes[:]) > 0 {}
    }

    testing.expect(t, max_index >= 128)

    if erase {
        testing.expect(t, client.stats.snapshot_shards_recovered > 100)
    }

    testing.expect(t, client.authority_frame.tick > 35)

    for b, i in client.authority_frame.state.data {
        testing.expect_value(t, b, u8(client.authority_frame.tick) ~ u8(i))
    }

    testing.expect_value(t, client.stats.rejected_packets, u64(0))
    testing.expect_value(t, client.stats.resyncs, u64(0))
}
