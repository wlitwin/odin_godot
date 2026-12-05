package p2p_provision_test

import "core:testing"
import authority "godot:replay/authority"
import admission "godot:replay/p2p/admission"
import p2p_provision "godot:replay/p2p/provision"
import provision "godot:replay/provision"
import schema "godot:replay/schema"
import transport "godot:replay/transport"

ADMIN :: provision.Secret {
    0 = 41,
}
INVITE :: provision.Secret {
    0 = 42,
}
CLAIM :: provision.Secret {
    0 = 43,
}

Ledger :: struct {
    bundle:         p2p_provision.Bundle,
    writes:         int,
    fail, lost_ack: bool,
}

Fixture :: struct {
    room:      p2p_provision.Room,
    ledger:    Ledger,
    now:       u64,
    random:    u8,
    memory:    transport.Memory,
    endpoints: [2]transport.Memory_Endpoint,
}

commit :: proc(user: rawptr, expected: u64, next: p2p_provision.Bundle) -> bool {
    l := cast(^Ledger)user

    if l.fail ||
       l.bundle.enrollment.record.revision != expected ||
       next.enrollment.record.revision != expected + 1 ||
       !p2p_provision.bundle_valid(next) {
        return false
    }

    if expected != 0 &&
       (next.players != l.bundle.players || next.enrollment.record.room != l.bundle.enrollment.record.room) {
        return false
    }

    l.bundle = next
    l.writes += 1
    return !l.lost_ack
}

clock :: proc(user: rawptr) -> (u64, bool) {
    return (cast(^Fixture)user).now, true
}

random :: proc(user: rawptr, dst: []u8) -> bool {
    f := cast(^Fixture)user
    f.random += 1

    for &b in dst {
        b = f.random
    }

    return true
}

address :: proc(port: u16 = 45001) -> authority.Endpoint {
    e, ok := authority.endpoint("127.0.0.1", port)
    assert(ok)
    return e
}

setup :: proc(f: ^Fixture, players: u8 = 2) {
    assert(
        transport.memory_init(
            &f.memory,
            cfg = {2, 128, transport.MAX_PACKET_BYTES, 8192},
            faults = {latency_ticks = 1, retry_ticks = 3},
        ),
    )

    for &e, i in f.endpoints {
        assert(transport.memory_open(&f.memory, &e, transport.Peer_Id(i + 1)))
    }

    b, error := p2p_provision.make_room(871, 55, players, ADMIN, address(), {f, random})
    assert(error == .None)
    assert(
        p2p_provision.open(
            &f.room,
            b,
            commit,
            &f.ledger,
            {f, clock},
            transport.memory_transport(&f.endpoints[0]),
            {f, random},
        ) ==
        .None,
    )
}

destroy :: proc(f: ^Fixture) {
    p2p_provision.close(&f.room)

    for &e in f.endpoints {
        wire := transport.memory_transport(&e)
        transport.close(&wire)
    }

    transport.memory_destroy(&f.memory)
}

restart :: proc(f: ^Fixture) {
    p2p_provision.close(&f.room)
    assert(
        p2p_provision.open(
            &f.room,
            f.ledger.bundle,
            commit,
            &f.ledger,
            {f, clock},
            transport.memory_transport(&f.endpoints[0]),
            {f, random},
        ) ==
        .None,
    )
}

guest :: proc(f: ^Fixture) -> provision.Grant {
    ticket, error := p2p_provision.invite(&f.room, ADMIN, INVITE)
    assert(error == .None)
    g, err := p2p_provision.join(&f.room, ticket, CLAIM, address(45002))
    assert(err == .None)
    return g
}

@(test)
fixed_roster_reserves_invite_capacity_and_publishes_only_when_full :: proc(t: ^testing.T) {
    error: provision.Error
    f: Fixture
    setup(&f, 3)
    defer destroy(&f)
    _, error = p2p_provision.registry(&f.room)
    testing.expect_value(t, error, provision.Error.Not_Ready)
    creator: provision.Grant
    creator, error = p2p_provision.creator_grant(&f.room, ADMIN)
    testing.expect(t, error == .None && !creator.can_host && !creator.trusted_authority && !creator.infrastructure)
    ticket: provision.Ticket
    ticket, error = p2p_provision.invite(&f.room, ADMIN, INVITE, 2)
    testing.expect_value(t, error, provision.Error.None)
    _, error = p2p_provision.invite(&f.room, ADMIN, {0 = 90})
    testing.expect_value(t, error, provision.Error.Capacity)
    _, error = p2p_provision.invite(&f.room, {0 = 99}, {0 = 90})
    testing.expect_value(t, error, provision.Error.Denied)
    g: provision.Grant
    g, error = p2p_provision.join(&f.room, ticket, CLAIM, address(45002))
    testing.expect_value(t, error, provision.Error.None)
    _, error = p2p_provision.registry(&f.room)
    testing.expect_value(t, error, provision.Error.Not_Ready)
    _, error = p2p_provision.invite(&f.room, ADMIN, INVITE, 2)
    testing.expect_value(t, error, provision.Error.None)
    last: provision.Grant
    last, error = p2p_provision.join(&f.room, ticket, {0 = 44}, address(45003))
    testing.expect_value(t, error, provision.Error.None)
    reg: admission.Registry
    reg, error = p2p_provision.registry(&f.room)
    testing.expect(
        t,
        error == .None &&
        reg.match.session == 871 &&
        reg.match.count == 3 &&
        reg.match.members == ([8]u64{0 = 1, 1 = 2, 2 = 3}),
    )
    testing.expect(t, reg.credentials[1].key == g.key && reg.credentials[2].identity == last.identity)
    before := f.ledger.writes
    retry: provision.Grant
    retry, error = p2p_provision.join(&f.room, ticket, CLAIM, address(45002))
    testing.expect_value(t, retry, g)
    testing.expect(t, error == .None && f.ledger.writes == before)
    _, error = p2p_provision.join(&f.room, ticket, {0 = 45}, address(45004))
    testing.expect_value(t, error, provision.Error.Denied)
    restart(&f)
    restored: admission.Registry
    restored, error = p2p_provision.registry(&f.room)
    testing.expect_value(t, restored, reg)
    testing.expect(t, error == .None && f.ledger.bundle.players == 3 && f.ledger.bundle.enrollment.record.epoch == 0)
}

@(test)
revocation_releases_only_unused_reservations_and_never_recycles_members :: proc(t: ^testing.T) {
    error: provision.Error
    f: Fixture
    setup(&f, 3)
    defer destroy(&f)
    ticket, _ := p2p_provision.invite(&f.room, ADMIN, INVITE, 2)
    g: provision.Grant
    g, error = p2p_provision.join(&f.room, ticket, CLAIM, address(45002))
    testing.expect_value(t, error, provision.Error.None)
    testing.expect_value(t, p2p_provision.revoke(&f.room, ADMIN, ticket), provision.Error.None)
    _, error = p2p_provision.invite(&f.room, ADMIN, {0 = 70}, 2)
    testing.expect_value(t, error, provision.Error.Capacity)
    replacement: provision.Ticket
    replacement, error = p2p_provision.invite(&f.room, ADMIN, {0 = 70})
    testing.expect_value(t, error, provision.Error.None)
    _, error = p2p_provision.join(&f.room, ticket, {0 = 71}, address(45003))
    testing.expect_value(t, error, provision.Error.Denied)
    retry: provision.Grant
    retry, error = p2p_provision.join(&f.room, ticket, CLAIM, address(45002))
    testing.expect_value(t, retry, g)
    testing.expect_value(t, error, provision.Error.None)
    third: provision.Grant
    third, error = p2p_provision.join(&f.room, replacement, {0 = 71}, address(45003))
    testing.expect(t, error == .None && third.identity.member == 3)
    _, error = p2p_provision.invite(&f.room, ADMIN, {0 = 72})
    testing.expect_value(t, error, provision.Error.Capacity)
}

@(test)
ambiguous_join_never_exposes_uncommitted_registry_and_retry_recovers :: proc(t: ^testing.T) {
    error: provision.Error

    for lost_ack in ([2]bool{false, true}) {
        f: Fixture
        setup(&f)
        ticket, _ := p2p_provision.invite(&f.room, ADMIN, INVITE)
        before := f.room.bundle
        f.ledger.fail, f.ledger.lost_ack = !lost_ack, lost_ack
        g: provision.Grant
        g, error = p2p_provision.join(&f.room, ticket, CLAIM, address(45002))
        testing.expect(t, error == .Storage && g == (provision.Grant{}) && f.room.bundle == before)
        _, error = p2p_provision.registry(&f.room)
        testing.expect_value(t, error, provision.Error.Storage)
        f.ledger.fail, f.ledger.lost_ack = false, false
        restart(&f)
        g, error = p2p_provision.join(&f.room, ticket, CLAIM, address(45002))
        testing.expect_value(t, error, provision.Error.None)
        reg: admission.Registry
        reg, error = p2p_provision.registry(&f.room)
        testing.expect(t, error == .None && reg.credentials[1].key == g.key && f.ledger.bundle.players == 2)
        destroy(&f)
    }
}

@(test)
private_bundle_rejects_authority_rosters_and_roundtrips_fixed_count :: proc(t: ^testing.T) {
    error: provision.Error
    f: Fixture
    setup(&f)
    defer destroy(&f)
    guest(&f)

    for variation in 0 ..< 7 {
        b := f.room.bundle

        switch variation {
        case 0:
            b.players = 1
        case 1:
            b.players = 9
        case 2:
            b.enrollment.record.members[0].can_host = true
        case 3:
            b.enrollment.record.members[1].trusted_authority = true
        case 4:
            b.enrollment.record.members[1].infrastructure = true
        case 5:
            b.enrollment.invites[0].role = .Trusted_Peer
        case 6:
            b.enrollment.record.policy.lease_ms += 1
        }

        testing.expect(t, !p2p_provision.bundle_valid(b))
    }

    codec: schema.Schema
    assert(schema.init(&codec, p2p_provision.Bundle).error == .None)
    defer schema.destroy(&codec)
    bytes := make([]u8, schema.HEADER_BYTES + codec.wire_size)
    defer delete(bytes)
    testing.expect(
        t,
        schema.pack(&codec, f.room.bundle, {kind = 0x5050, epoch = u64(p2p_provision.VERSION), content = 55}, bytes).error ==
        .None,
    )
    decoded: p2p_provision.Bundle
    _, report := schema.unpack(
        &codec,
        &decoded,
        bytes,
        {kind = 0x5050, epoch = u64(p2p_provision.VERSION), content = 55},
    )
    testing.expect(t, report.error == .None && decoded == f.room.bundle && p2p_provision.bundle_valid(decoded))
}

init_rpc :: proc(
    f: ^Fixture,
    g: provision.Grant,
    lease: ^authority.Lease,
    rpc: ^authority.Rpc_Client,
    nonce: u8 = 17,
) {
    assert(authority.lease_init(lease, g.identity, g.room, g.content, {f, clock}, false) == .None)
    assert(authority.rpc_client_init(rpc, lease, g.key, {0 = nonce}, transport.memory_transport(&f.endpoints[1])))
}

call :: proc(f: ^Fixture, rpc: ^authority.Rpc_Client, command: authority.Command) -> authority.Reply {
    assert(authority.rpc_begin(rpc, command) == .None)
    assert(p2p_provision.control_receive(&f.room, 2, rpc.txb[:rpc.count]))

    for _ in 0 ..< 10 {
        f.now += 10
        assert(transport.memory_advance(&f.memory, f.now / 10))
        assert(authority.rpc_client_pump(rpc) == .None)
        reply, done := authority.rpc_completed(rpc)

        if done {
            return reply
        }
    }

    panic("missing P2P registration reply")
}

@(test)
authenticated_roster_query_and_rebind_fence_old_proof_without_changing_match :: proc(t: ^testing.T) {
    error: provision.Error
    f: Fixture
    setup(&f)
    defer destroy(&f)
    g := guest(&f)
    lease: authority.Lease
    rpc: authority.Rpc_Client
    init_rpc(&f, g, &lease, &rpc)
    defer authority.rpc_client_destroy(&rpc)
    reply := call(&f, &rpc, {verb = .Query})
    match: admission.Match
    match, error = p2p_provision.match_from_reply(reply, 871, 55, 2, g.identity)
    testing.expect_value(t, error, provision.Error.None)
    reg, _ := p2p_provision.registry(&f.room)
    testing.expect_value(t, match, reg.match)
    challenge := authority.Nonce {
        0 = 67,
    }
    old := admission.proof(match, g.identity, g.key, challenge, false)
    reply = call(&f, &rpc, {verb = .Challenge})
    testing.expect(t, reply.result == .None && reply.registration_identity.incarnation == 2)
    reply = call(
        &f,
        &rpc,
        {verb = .Rebind, challenge = reply.challenge, incarnation = reply.registration_identity.incarnation},
    )
    testing.expect_value(t, reply.result, authority.Error.None)
    testing.expect_value(t, lease.identity, (authority.Identity{2, 2}))
    reg, error = p2p_provision.registry(&f.room)
    testing.expect_value(t, error, provision.Error.None)
    _, _, denied := admission.verify(&reg, old[:], challenge, false)
    testing.expect_value(t, denied, authority.Error.Denied)
    fresh := admission.proof(reg.match, lease.identity, g.key, challenge, false)
    identity, code, accepted := admission.verify(&reg, fresh[:], challenge, false)
    testing.expect(t, accepted == .None && identity == lease.identity && code == admission.code(match))
    restart(&f)
    restored, _ := p2p_provision.registry(&f.room)
    testing.expect_value(t, restored, reg)
    retry: provision.Grant
    retry, error = p2p_provision.join(&f.room, {871, INVITE}, CLAIM, address(45002))
    testing.expect(t, error == .None && retry.identity == lease.identity && retry.key == g.key)
}

@(test)
valid_creator_mac_cannot_start_authority_or_invoke_removal_extension :: proc(t: ^testing.T) {
    error: provision.Error
    f: Fixture
    setup(&f)
    defer destroy(&f)
    guest(&f)
    g, _ := p2p_provision.creator_grant(&f.room, ADMIN)

    for verb in ([7]authority.Verb{.Start, .Renew, .Nominate, .Prepare, .Release, .Claim, .Recover_Owner}) {
        lease: authority.Lease
        rpc: authority.Rpc_Client
        init_rpc(&f, g, &lease, &rpc)
        assert(authority.rpc_begin(&rpc, {verb = verb}) == .None)
        before := f.ledger.writes
        testing.expect(t, !p2p_provision.control_receive(&f.room, 2, rpc.txb[:rpc.count]))
        testing.expect(t, f.ledger.writes == before && f.room.bundle.enrollment.record.epoch == 0)
        authority.rpc_client_destroy(&rpc)
    }

    lease: authority.Lease
    rpc: authority.Rpc_Client
    init_rpc(&f, g, &lease, &rpc)
    defer authority.rpc_client_destroy(&rpc)
    assert(authority.rpc_remove(&rpc, 1, {2, 1}) == .None)
    before := f.ledger.writes
    testing.expect(t, !p2p_provision.control_receive(&f.room, 2, rpc.txb[:rpc.count]) && f.ledger.writes == before)
    q := provision.Request {
        version = provision.PROTOCOL,
        verb = .Invite,
        room = 871,
        content = 55,
        claim = ADMIN,
        ticket = {0 = 90},
        role = .Trusted_Peer,
        uses = 1,
    }
    grant: provision.Grant
    ticket: provision.Ticket
    grant, ticket, error = p2p_provision.request(&f.room, q)
    testing.expect(
        t,
        error == .Denied &&
        grant == (provision.Grant{}) &&
        ticket == (provision.Ticket{}) &&
        f.ledger.writes == before,
    )
}

@(test)
roster_reply_requires_complete_enabled_and_matching_participants :: proc(t: ^testing.T) {
    error: provision.Error
    f: Fixture
    setup(&f)
    defer destroy(&f)
    g, _ := p2p_provision.creator_grant(&f.room, ADMIN)
    lease: authority.Lease
    rpc: authority.Rpc_Client
    init_rpc(&f, g, &lease, &rpc)
    defer authority.rpc_client_destroy(&rpc)
    reply := call(&f, &rpc, {verb = .Query})
    _, error = p2p_provision.match_from_reply(reply, 871, 55, 2, g.identity)
    testing.expect_value(t, error, provision.Error.Not_Ready)
    guest(&f)
    reply = call(&f, &rpc, {verb = .Query})

    for variation in 0 ..< 7 {
        altered := reply

        switch variation {
        case 0:
            altered.view.room += 1
        case 1:
            altered.view.content += 1
        case 2:
            altered.view.epoch = 1
        case 3:
            altered.members[1].enabled = false
        case 4:
            altered.members[1].can_host = true
        case 5:
            altered.members[2] = altered.members[1]
        case 6:
            altered.members[0].identity.incarnation += 1
        }

        _, error = p2p_provision.match_from_reply(altered, 871, 55, 2, g.identity)
        testing.expect(t, error != .None)
    }
}
