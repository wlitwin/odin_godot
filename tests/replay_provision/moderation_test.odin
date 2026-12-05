package replay_provision_test

import "core:testing"
import authority "godot:replay/authority"
import provision "godot:replay/provision"
import transport "godot:replay/transport"

@(test)
host_removal_commits_with_enrollment_and_denies_join_retries_after_restart :: proc(t: ^testing.T) {
    room: provision.Room
    ledger: Ledger
    clock: Clock
    rng: Random
    setup(&room, &ledger, &clock, &rng)
    defer provision.close(&room)
    ticket, error := provision.invite(&room, ADMIN, INVITE, .Trusted_Peer)
    testing.expect_value(t, error, provision.Error.None)
    guest, error2 := provision.join(&room, ticket, CLAIM, address(45002))
    testing.expect_value(t, error2, provision.Error.None)
    testing.expect_value(t, authority.coordinator_start(&room.service.coordinator, {1, 1}, 1, 0), authority.Error.None)
    testing.expect_value(
        t,
        authority.coordinator_remove(&room.service.coordinator, {1, 1}, 1, guest.identity, 0),
        authority.Error.None,
    )
    testing.expect(t, !ledger.bundle.record.members[1].enabled && provision.bundle_valid(ledger.bundle))
    _, denied := provision.join(&room, ticket, CLAIM, address(45002))
    testing.expect_value(t, denied, provision.Error.Denied)
    provision.close(&room)
    clock.now = 3000
    testing.expect_value(
        t,
        provision.open(&room, ledger.bundle, commit, &ledger, {&clock, clock_read}, entropy = {&rng, random_read}),
        provision.Error.None,
    )
    _, denied = provision.join(&room, ticket, CLAIM, address(45002))
    testing.expect_value(t, denied, provision.Error.Denied)
    testing.expect(t, !room.service.coordinator.record.members[1].enabled)
    testing.expect_value(t, room.service.disabled_credentials[1].key, guest.key)
}

@(test)
hub_routes_authenticated_removal_without_changing_ordinary_rpc_schema :: proc(t: ^testing.T) {
    f: Hub_Fixture
    hub_setup(&f)
    defer hub_destroy(&f)
    creator := hub_call(&f, create_request())
    testing.expect_value(t, creator.result, provision.Error.None)
    q := provision.Request {
        version = provision.PROTOCOL,
        verb    = .Invite,
        room    = 44,
        content = 55,
        claim   = ADMIN,
        ticket  = INVITE,
        role    = .Trusted_Peer,
        uses    = 1,
    }
    testing.expect_value(t, hub_call(&f, q).result, provision.Error.None)
    guest := hub_call(
        &f,
        {
            version = provision.PROTOCOL,
            verb = .Join,
            room = 44,
            content = 55,
            claim = CLAIM,
            ticket = INVITE,
            endpoint = address(45002),
        },
    )
    lease: authority.Lease
    assert(authority.lease_init(&lease, creator.grant.identity, 44, 55, {&f.clock, clock_read}, true) == .None)
    rpc: authority.Rpc_Client
    assert(
        authority.rpc_client_init(
            &rpc,
            &lease,
            creator.grant.key,
            {0 = 13},
            transport.memory_transport(&f.endpoints[1]),
        ),
    )
    defer authority.rpc_client_destroy(&rpc)

    for operation in 0 ..< 2 {
        if operation == 0 {
            assert(authority.rpc_begin(&rpc, {verb = .Start}) == .None)
        } else {
            assert(authority.rpc_remove(&rpc, 1, guest.grant.identity) == .None)
        }

        testing.expect(t, provision.hub_control_receive(&f.hub, 2, rpc.txb[:rpc.count]))

        for _ in 0 ..< 10 {
            f.clock.now += 10
            assert(transport.memory_advance(&f.memory, f.clock.now / 10))
            assert(authority.rpc_client_pump(&rpc) == .None)

            if _, done := authority.rpc_completed(&rpc); done {
                break
            }
        }

        reply, done := authority.rpc_completed(&rpc)
        testing.expect(t, done && reply.result == .None)
    }

    testing.expect(t, !f.ledger.rooms[0].record.members[1].enabled)
}
