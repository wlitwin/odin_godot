package replay_provision_sqlite_test

import "core:fmt"
import "core:testing"
import authority "godot:replay/authority"
import checkpoint "godot:replay/provision/checkpoint"
import provision_sqlite "godot:replay/provision/sqlite"
import provision "godot:replay/provision"
import net "godot:replay/net"
import r "godot:replay"
import transfer "godot:replay/transfer"
import transport "godot:replay/transport"
import f "publication_fixture"

Checkpoint_Hub_Fixture :: struct {
    now:       u64,
    store:     provision_sqlite.Store,
    provision: provision.Hub,
    hub:       checkpoint.Hub,
    backend:   provision_sqlite.Checkpoint_Backend(f.World, u8, u8, u8, 1),
    memory:    transport.Memory,
    endpoints: [2]transport.Memory_Endpoint,
    leases:    [2]authority.Lease,
    rpcs:      [2]authority.Rpc_Client,
    clients:   [2]checkpoint.Client,
}

checkpoint_hub_clock :: proc(user: rawptr) -> (u64, bool) {
    return (cast(^Checkpoint_Hub_Fixture)user).now, true
}

checkpoint_hub_open :: proc(x: ^Checkpoint_Hub_Fixture, path: string) {
    assert(provision_sqlite.open(&x.store, path, true) == .None)
    transport.memory_init(
        &x.memory,
        cfg = {2, 128, transport.MAX_PACKET_BYTES, 8192},
        faults = {latency_ticks = 1, retry_ticks = 3},
    )

    for &e, i in x.endpoints {
        transport.memory_open(&x.memory, &e, transport.Peer_Id(i + 1))
    }

    cfg := provision.HUB_CONFIG
    cfg.content, cfg.rooms = 55, 2
    assert(
        provision.hub_open(
            &x.provision,
            cfg,
            nil,
            provision_sqlite.commit,
            &x.store,
            {x, checkpoint_hub_clock},
            transport.memory_transport(&x.endpoints[0]),
        ) ==
        .None,
    )
    x.backend = {
        store = &x.store,
        model = f.model(),
    }
    assert(checkpoint.hub_open(&x.hub, &x.provision, provision_sqlite.checkpoint_backend(&x.backend)) == .None)
}

checkpoint_hub_close :: proc(x: ^Checkpoint_Hub_Fixture) {
    for &c in x.clients {
        checkpoint.client_close(&c)
    }

    for &c in x.rpcs {
        authority.rpc_client_destroy(&c)
    }

    checkpoint.hub_close(&x.hub)
    provision.hub_close(&x.provision)
    provision_sqlite.close(&x.store)

    for &e in x.endpoints {
        wire := transport.memory_transport(&e)
        transport.close(&wire)
    }

    transport.memory_destroy(&x.memory)
}

checkpoint_hub_create :: proc(x: ^Checkpoint_Hub_Fixture, room: u64) {
    bytes: [provision.PACKET_BYTES]u8
    q := provision.Request {
        version = provision.PROTOCOL,
        verb = .Create,
        room = room,
        content = 55,
        claim = provision.Secret{0 = u8(room)},
        endpoint = address(),
    }
    n := provision.request_pack(&x.provision.codecs, q, bytes[:])
    assert(n > 0 && provision.hub_receive(&x.provision, 2, bytes[:n]))
    assert(checkpoint.hub_sync(&x.hub) == .None)
}

checkpoint_hub_step :: proc(x: ^Checkpoint_Hub_Fixture) {
    x.now += 10
    transport.memory_advance(&x.memory, x.now / 10)

    for &c in x.clients {
        if c.ready {
            checkpoint.client_update(&c)
        }
    }

    assert(checkpoint.hub_update(&x.hub) == .None)
    buffer: [transport.MAX_PACKET_BYTES]u8

    for i in 0 ..< 2 {
        wire := transport.memory_transport(&x.endpoints[i])

        for _ in 0 ..< 32 {
            packet := transport.receive(&wire, buffer[:])

            if packet.state != .Received {
                break
            }

            if i == 0 {
                checkpoint.hub_receive(&x.hub, packet.from, buffer[:packet.count])
            } else {
                for &c in x.clients {
                    if c.ready && checkpoint.client_receive(&c, packet.from, buffer[:packet.count]) {
                        break
                    }
                }
            }
        }
    }
}

@(test)
checkpoint_hub_mirrors_admitted_rooms_without_starting_coordinators_or_lazy_routing :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/checkpoint-hub-inventory.sqlite3", DIRECTORY)
    defer delete(path)
    x := new(Checkpoint_Hub_Fixture)
    defer free(x)
    checkpoint_hub_open(x, path)
    defer checkpoint_hub_close(x)
    testing.expect(t, len(x.hub.servers) == 2 && x.hub.servers[0] == nil && x.hub.servers[1] == nil)
    q := checkpoint.Request {
        version = checkpoint.VERSION,
        verb = .Status,
        room = 99,
        content = 55,
        sequence = 1,
        generation = 1,
        identity = {1, 1},
        nonce = {0 = 1},
    }
    bytes: [checkpoint.PACKET_BYTES]u8
    n := checkpoint.request_pack(&x.hub.codecs, q, authority.Key{0 = 1}, bytes[:])
    testing.expect(
        t,
        !checkpoint.hub_receive(&x.hub, 2, bytes[:n]) && x.hub.servers[0] == nil && x.provision.rooms[0] == nil,
    )
    checkpoint_hub_create(x, 44)
    before := x.provision.rooms[0].bundle.record
    first := x.hub.servers[0]
    testing.expect(
        t,
        first != nil && first.authority == &x.provision.rooms[0].service && before.coordinator_generation == 1,
    )
    testing.expect_value(t, checkpoint.hub_sync(&x.hub), checkpoint.Error.None)
    testing.expect(t, x.hub.servers[0] == first && x.provision.rooms[0].bundle.record == before)
    checkpoint_hub_create(x, 45)
    testing.expect(
        t,
        x.hub.servers[1] != nil && x.hub.servers[1] != first && x.provision.rooms[0].bundle.record == before,
    )
    x.provision.poisoned = true
    testing.expect_value(t, checkpoint.hub_update(&x.hub), checkpoint.Error.Storage)
    testing.expect(t, !checkpoint.hub_receive(&x.hub, 2, bytes[:n]))
}

@(test)
two_checkpoint_rooms_publish_independently_on_one_registered_transport :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/checkpoint-hub-routing.sqlite3", DIRECTORY)
    defer delete(path)
    x := new(Checkpoint_Hub_Fixture)
    defer free(x)
    checkpoint_hub_open(x, path)
    defer checkpoint_hub_close(x)

    for i in 0 ..< 2 {
        room_id := u64(44 + i)
        checkpoint_hub_create(x, room_id)
        room := provision.hub_room(&x.provision, room_id)
        assert(authority.coordinator_start(&room.service.coordinator, {1, 1}, 1, x.now) == .None)
        key := room.bundle.enrollments[0].key
        wire := transport.memory_transport(&x.endpoints[1])
        assert(authority.lease_init(&x.leases[i], {1, 1}, room_id, 55, {x, checkpoint_hub_clock}, true) == .None)
        assert(authority.rpc_client_init(&x.rpcs[i], &x.leases[i], key, authority.Nonce{0 = u8(room_id)}, wire))
        assert(authority.rpc_begin(&x.rpcs[i], {verb = .Query}) == .None)

        for _ in 0 ..< 30 {
            x.now += 10
            transport.memory_advance(&x.memory, x.now / 10)
            authority.rpc_client_pump(&x.rpcs[i])
            buffer: [transport.MAX_PACKET_BYTES]u8
            server_wire := x.provision.wire

            for _ in 0 ..< 32 {
                packet := transport.receive(&server_wire, buffer[:])

                if packet.state != .Received {
                    break
                }

                provision.hub_control_receive(&x.provision, packet.from, buffer[:packet.count])
            }

            if !x.rpcs[i].pending {
                break
            }
        }

        assert(!x.rpcs[i].pending && x.rpcs[i].reply.result == .None)
        assert(checkpoint.client_open(&x.clients[i], key, {x, checkpoint_hub_clock}, wire))
        game := new(f.Server)
        defer free(game)
        defer net.server_destroy(game)
        cfg := net.DEFAULT_CONFIG
        cfg.content, cfg.require_permit = 55, true
        assert(
            net.server_init(
                game,
                r.Frame(f.World){state = {value = u32(7 + i)}},
                f.model(),
                {},
                cfg,
                host_seat = 0,
                permit = authority.lease_permit(&x.leases[i]),
            ) ==
            .None,
        )
        assert(net.server_set_local_token(game, room.bundle.enrollments[0].token) == .None)
        net.server_local(game, 1)
        assert(net.server_step(game) == .None)
        prepared: authority.Prepared
        defer authority.prepared_destroy(&prepared)
        assert(authority.prepared_capture(&prepared, game, room_id, 7) == .None)
        q := checkpoint.Request {
            version    = checkpoint.VERSION,
            verb       = .Upload,
            room       = room_id,
            content    = 55,
            sequence   = 1,
            generation = room.bundle.record.coordinator_generation,
            identity   = {1, 1},
            nonce      = x.rpcs[i].nonce,
            contract   = game.contract,
            point      = prepared.point,
        }
        assert(checkpoint.client_begin(&x.clients[i], q, prepared.bytes) == .None)
    }

    for _ in 0 ..< 150 {
        checkpoint_hub_step(x)

        if x.clients[0].phase == .Complete && x.clients[1].phase == .Complete {
            break
        }
    }

    for &client, i in x.clients {
        testing.expect(t, client.phase == .Complete && client.reply.publication.point.scope.room == u64(44 + i))
        saved, found, error := provision_sqlite.checkpoint_load(&x.store, u64(44 + i), 55, f.model())
        defer provision_sqlite.stored_checkpoint_destroy(&saved)
        testing.expect(t, found && error == .None && saved.publication.revision == 1)
        cp: net.Checkpoint(f.World, u8, u8, 1)
        defer net.checkpoint_destroy(&cp)
        testing.expect_value(t, net.checkpoint_decode(&cp, saved.bytes, f.model(), 55), net.Error.None)
        testing.expect_value(t, cp.frame.state.value, u32(8 + i))
    }
}
