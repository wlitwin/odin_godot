package replay_provision_test

import "core:testing"
import provision "godot:replay/provision"

@(test)
short_code_v1_vectors_and_user_input_normalization :: proc(t: ^testing.T) {
    code, valid := provision.short_code({0 = 1}, 55)
    testing.expect(t, valid && string(code[:]) == "H86Q3")
    guest, guest_ok := provision.short_ticket_parse(" h86q3\n", 55)
    watch, watch_ok := provision.short_ticket_parse("H86Q3", 55, 1)
    testing.expect(t, guest_ok && watch_ok && guest.room == 0x94e929b3c65acc76 && guest.room == watch.room)
    expected := provision.Secret {
        0x35,
        0x1c,
        0xfb,
        0xe7,
        0x00,
        0x4f,
        0x19,
        0x83,
        0xa8,
        0x00,
        0x4c,
        0x7f,
        0x7e,
        0xa7,
        0x11,
        0x2d,
        0x9e,
        0x47,
        0x05,
        0x8d,
        0x11,
        0x09,
        0x81,
        0x78,
        0x0e,
        0x6f,
        0x81,
        0xd9,
        0xf4,
        0xc2,
        0x15,
        0x4a,
    }
    testing.expect_value(t, guest.secret, expected)
    testing.expect(t, guest.secret != watch.secret)
    other, _ := provision.short_ticket_parse("H86Q3", 56)
    testing.expect(t, other.room != guest.room && other.secret != guest.secret)

    for text in ([7]string{"", "H86Q", "H86Q30", "H8OQ3", "H81Q3", "H8 Q3", "\u014186Q3"}) {
        _, ok := provision.short_ticket_parse(text, 55)
        testing.expect(t, !ok)
    }

    _, valid = provision.short_ticket_parse("H86Q3", 55, 2)
    testing.expect(t, !valid)
    _, valid = provision.short_code({}, 55)
    testing.expect(t, !valid)
    _, valid = provision.short_ticket_parse("H86Q3", 0)
    testing.expect(t, !valid)
}

@(test)
short_code_uses_existing_protocol_single_use_and_independent_member_credentials :: proc(t: ^testing.T) {
    f: Hub_Fixture
    hub_setup(&f)
    defer hub_destroy(&f)
    code, ok := provision.short_code(ADMIN, 55)
    assert(ok)
    ticket, valid := provision.short_ticket_parse(string(code[:]), 55)
    assert(valid)
    q := create_request(ticket.room)
    creator := hub_call(&f, q)
    testing.expect_value(t, creator.result, provision.Error.None)
    url, _ := provision.service_url("wss://rooms.example.test")
    record := provision.Enrollment_Record {
        version  = provision.ENROLLMENT_VERSION,
        revision = 2,
        state    = .Ready,
        service  = url,
        request  = q,
        grant    = creator.grant,
    }
    invite, issued := provision.creator_short_invite(record)
    assert(issued)
    testing.expect(
        t,
        provision.request_valid(invite) &&
        invite.role == .Player &&
        invite.uses == 1 &&
        invite.ticket == ticket.secret,
    )
    testing.expect_value(t, hub_call(&f, invite).result, provision.Error.None)
    join := provision.Request {
        version  = provision.PROTOCOL,
        verb     = .Join,
        room     = ticket.room,
        content  = 55,
        claim    = CLAIM,
        ticket   = ticket.secret,
        endpoint = address(45002),
    }
    guest := hub_call(&f, join)
    testing.expect_value(t, guest.result, provision.Error.None)
    testing.expect(t, !guest.grant.can_host && !guest.grant.trusted_authority && guest.grant.key != creator.grant.key)
    before := f.ledger.writes
    testing.expect_value(t, hub_call(&f, join).grant, guest.grant)
    testing.expect_value(t, f.ledger.writes, before)
    testing.expect_value(t, hub_call(&f, invite).result, provision.Error.None)
    join.claim = {
        0 = 77,
    }
    join.endpoint = address(45003)
    testing.expect_value(t, hub_call(&f, join).result, provision.Error.Denied)
    watch_invite, watch_valid := provision.creator_short_invite(record, 1)
    assert(watch_valid)
    testing.expect_value(t, hub_call(&f, watch_invite).result, provision.Error.None)
    watch, _ := provision.short_ticket_parse(string(code[:]), 55, 1)
    join.ticket = watch.secret
    observer := hub_call(&f, join)
    testing.expect_value(t, observer.result, provision.Error.None)
    testing.expect(
        t,
        !observer.grant.can_host && !observer.grant.trusted_authority && observer.grant.key != guest.grant.key,
    )
    _, invalid := provision.creator_short_invite(record, 2)
    testing.expect(t, !invalid)
    _, no_uses := provision.creator_short_invite(record, uses = 0)
    testing.expect(t, !no_uses)
    _, too_many := provision.creator_short_invite(record, uses = provision.SHORT_CODE_MAX_USES + 1)
    testing.expect(t, !too_many)
    // The published code is never an administrator claim.
    f.clock.now += 1000 // Refill the existing per-peer limiter before testing authorization.
    invite.claim = ticket.secret
    testing.expect_value(t, hub_call(&f, invite).result, provision.Error.Denied)
}

// A party game registers one code for several players: each guest joins with
// the same five characters until the uses run out.
@(test)
short_code_with_several_uses_seats_that_many_guests :: proc(t: ^testing.T) {
    f: Hub_Fixture
    hub_setup(&f)
    defer hub_destroy(&f)
    code, ok := provision.short_code(ADMIN, 55)
    assert(ok)
    ticket, valid := provision.short_ticket_parse(string(code[:]), 55)
    assert(valid)
    q := create_request(ticket.room)
    creator := hub_call(&f, q)
    testing.expect_value(t, creator.result, provision.Error.None)
    url, _ := provision.service_url("wss://rooms.example.test")
    record := provision.Enrollment_Record {
        version  = provision.ENROLLMENT_VERSION,
        revision = 2,
        state    = .Ready,
        service  = url,
        request  = q,
        grant    = creator.grant,
    }
    invite, issued := provision.creator_short_invite(record, uses = 3)
    assert(issued)
    testing.expect(t, provision.request_valid(invite) && invite.role == .Player && invite.uses == 3)
    testing.expect_value(t, hub_call(&f, invite).result, provision.Error.None)
    keys: [3]provision.Secret

    for i in 0 ..< 4 {
        f.clock.now += 1000 // Refill the per-peer limiter between guests.
        join := provision.Request {
            version = provision.PROTOCOL,
            verb = .Join,
            room = ticket.room,
            content = 55,
            claim = {0 = u8(80 + i)},
            ticket = ticket.secret,
            endpoint = address(u16(45010 + i)),
        }
        reply := hub_call(&f, join)

        if i < 3 {
            testing.expect_value(t, reply.result, provision.Error.None)
            testing.expect(t, !reply.grant.can_host && reply.grant.key != creator.grant.key)
            keys[i] = reply.grant.key
        } else {
            testing.expect_value(t, reply.result, provision.Error.Denied)
        }
    }

    testing.expect(t, keys[0] != keys[1] && keys[1] != keys[2] && keys[0] != keys[2])
}

@(test)
short_code_collision_cannot_replace_an_existing_creator :: proc(t: ^testing.T) {
    // Independent HMAC fixtures found by a deterministic birthday search.
    first := provision.Secret {
        0 = 0x76,
        1 = 0x05,
    }
    second := provision.Secret {
        0 = 0x17,
        1 = 0x10,
    }
    first_code, _ := provision.short_code(first, 55)
    second_code, _ := provision.short_code(second, 55)
    testing.expect(t, first_code == second_code && string(first_code[:]) == "VGP3G")
    f: Hub_Fixture
    hub_setup(&f)
    defer hub_destroy(&f)
    ticket, _ := provision.short_ticket_parse(string(first_code[:]), 55)
    q := create_request(ticket.room)
    q.claim = first
    original := hub_call(&f, q)
    assert(original.result == .None)
    before := f.ledger.writes
    q.claim = second
    testing.expect_value(t, hub_call(&f, q).result, provision.Error.Denied)
    testing.expect_value(t, f.ledger.writes, before)
    q.claim = first
    testing.expect_value(t, hub_call(&f, q).grant, original.grant)
}
