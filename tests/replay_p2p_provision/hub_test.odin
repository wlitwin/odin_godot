package p2p_provision_test

import "core:testing"
import authority "godot:replay/authority"
import p2p_provision "godot:replay/p2p/provision"
import provision "godot:replay/provision"
import schema "godot:replay/schema"
import transport "godot:replay/transport"

Hub_Fixture :: struct {
    base:   Fixture,
    hub:    p2p_provision.Hub,
    client: provision.Client,
}

hub_setup :: proc(f: ^Hub_Fixture) {
    b := &f.base
    assert(
        transport.memory_init(
            &b.memory,
            cfg = {2, 128, transport.MAX_PACKET_BYTES, 8192},
            faults = {latency_ticks = 1, retry_ticks = 3},
        ),
    )

    for &e, i in b.endpoints {
        assert(transport.memory_open(&b.memory, &e, transport.Peer_Id(i + 1)))
    }

    cfg := p2p_provision.HUB_CONFIG
    cfg.content, cfg.rooms = 55, 1
    assert(
        p2p_provision.hub_open(
            &f.hub,
            cfg,
            nil,
            commit,
            &b.ledger,
            {b, clock},
            transport.memory_transport(&b.endpoints[0]),
            {b, random},
        ) ==
        .None,
    )
    assert(provision.client_open(&f.client, transport.memory_transport(&b.endpoints[1]), {b, clock}))
}

hub_destroy :: proc(f: ^Hub_Fixture) {
    provision.client_close(&f.client)
    p2p_provision.hub_close(&f.hub)
    destroy(&f.base)
}

hub_call :: proc(f: ^Hub_Fixture, q: provision.Request) -> provision.Reply {
    assert(provision.client_begin(&f.client, q) == .None)

    for _ in 0 ..< 100 {
        b := &f.base
        b.now += 10
        assert(transport.memory_advance(&b.memory, b.now / 10))
        assert(provision.client_pump(&f.client) == .None)
        wire := transport.memory_transport(&b.endpoints[0])
        buffer: [transport.MAX_PACKET_BYTES]u8

        for _ in 0 ..< 32 {
            packet := transport.receive(&wire, buffer[:])

            if packet.state != .Received {
                break
            }

            p2p_provision.hub_receive(&f.hub, packet.from, buffer[:packet.count])
        }

        if f.client.complete {
            return f.client.reply
        }
    }

    panic("P2P enrollment reply missing")
}

create_request :: proc(room: u64 = 871) -> provision.Request {
    return {
        version = provision.PROTOCOL,
        verb = .Create,
        room = room,
        content = 55,
        claim = ADMIN,
        endpoint = address(),
    }
}

@(test)
existing_enrollment_client_creates_invites_and_joins_fixed_p2p_room :: proc(t: ^testing.T) {
    f: Hub_Fixture
    hub_setup(&f)
    defer hub_destroy(&f)
    creator := hub_call(&f, create_request())
    testing.expect(t, creator.result == .None && !creator.grant.can_host && !creator.grant.trusted_authority)
    before := f.base.ledger.writes
    retry := hub_call(&f, create_request())
    testing.expect(t, retry.grant == creator.grant && f.base.ledger.writes == before)
    testing.expect_value(t, hub_call(&f, create_request(872)).result, provision.Error.Capacity)
    q := provision.Request {
        version = provision.PROTOCOL,
        verb    = .Invite,
        room    = 871,
        content = 55,
        claim   = ADMIN,
        ticket  = INVITE,
        role    = .Trusted_Peer,
        uses    = 1,
    }
    testing.expect_value(t, hub_call(&f, q).result, provision.Error.Denied)
    q.role = .Player
    testing.expect_value(t, hub_call(&f, q).result, provision.Error.None)
    q = {
        version  = provision.PROTOCOL,
        verb     = .Join,
        room     = 871,
        content  = 55,
        claim    = CLAIM,
        ticket   = INVITE,
        endpoint = address(45002),
    }
    joined := hub_call(&f, q)
    testing.expect(t, joined.result == .None && joined.grant.identity == (authority.Identity{2, 1}))
    before = f.base.ledger.writes
    testing.expect_value(t, hub_call(&f, q).grant, joined.grant)
    testing.expect_value(t, f.base.ledger.writes, before)
    room := p2p_provision.hub_room(&f.hub, 871)
    assert(room != nil)
    reg, error := p2p_provision.registry(room)
    testing.expect(t, error == .None && reg.match.session == 871 && reg.match.count == 2)
    // Existing durable client enrollment records accept the no-authority grant.
    journal: provision.Enrollment_Journal
    assert(provision.enrollment_open(&journal, "wss://example.invalid/p2p", 55))
    defer provision.enrollment_close(&journal)
    assert(provision.enrollment_loaded(&journal, {}, false, 0))
    assert(provision.enrollment_begin(&journal, q))
    assert(provision.enrollment_receipt(&journal, 1))
    assert(provision.enrollment_accept(&journal, joined))
    assert(provision.enrollment_receipt(&journal, 2))
    granted, ready := provision.enrollment_grant(&journal)
    testing.expect(t, ready && granted == joined.grant)
}

@(test)
hub_refuses_malformed_requests_rate_limits_and_fences_uncertain_creation :: proc(t: ^testing.T) {
    f: Hub_Fixture
    hub_setup(&f)
    defer hub_destroy(&f)
    f.base.ledger.lost_ack = true
    testing.expect_value(t, hub_call(&f, create_request()).result, provision.Error.Storage)
    testing.expect(t, f.hub.poisoned && f.base.ledger.bundle.enrollment.record.room == 871)
    f.base.ledger.lost_ack = false
    testing.expect_value(t, hub_call(&f, create_request()).result, provision.Error.Storage)
    p2p_provision.hub_close(&f.hub)
    cfg := p2p_provision.HUB_CONFIG
    cfg.content, cfg.rooms = 55, 1
    existing := [1]p2p_provision.Bundle{f.base.ledger.bundle}
    cfg.players = 3
    testing.expect_value(
        t,
        p2p_provision.hub_open(
            &f.hub,
            cfg,
            existing[:],
            commit,
            &f.base.ledger,
            {&f.base, clock},
            transport.memory_transport(&f.base.endpoints[0]),
            {&f.base, random},
        ),
        provision.Error.Invalid,
    )
    cfg.players = 2
    assert(
        p2p_provision.hub_open(
            &f.hub,
            cfg,
            existing[:],
            commit,
            &f.base.ledger,
            {&f.base, clock},
            transport.memory_transport(&f.base.endpoints[0]),
            {&f.base, random},
        ) ==
        .None,
    )
    testing.expect_value(t, hub_call(&f, create_request()).result, provision.Error.None)
    before := f.base.ledger.writes
    q := create_request()
    q.uses = 1
    bytes: [provision.PACKET_BYTES]u8
    count := schema.HEADER_BYTES + f.hub.codecs.request.wire_size
    assert(
        schema.pack(&f.hub.codecs.request, q, {kind = provision.REQUEST_KIND, epoch = u64(provision.PROTOCOL), content = 55}, bytes[:count]).error ==
        .None,
    )
    testing.expect(t, !p2p_provision.hub_receive(&f.hub, 2, bytes[:count]) && f.base.ledger.writes == before)
    limited := false

    for _ in 0 ..< 20 {
        if hub_call(&f, create_request()).result == .Rate_Limited {
            limited = true
        }
    }

    testing.expect(t, limited && f.hub.limited > 0 && f.base.ledger.writes == before)
}
