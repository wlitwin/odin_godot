package enrollment_test

import "core:testing"
import provision "godot:replay/provision"

@(test)
creator_invites_are_stable_scoped_capabilities_and_codes_roundtrip :: proc(t: ^testing.T) {
    e: provision.Enrollment_Journal
    setup(&e)
    defer provision.enrollment_close(&e)
    assert(provision.enrollment_begin(&e, request()))
    assert(provision.enrollment_receipt(&e, 1))
    assert(provision.enrollment_accept(&e, response(&e)))
    assert(provision.enrollment_receipt(&e, 2))
    q, ok := provision.creator_invite(e.record, .Trusted_Peer, 3)
    testing.expect(t, ok && provision.request_valid(q))
    retry, valid := provision.creator_invite(e.record, .Trusted_Peer, 3)
    testing.expect(t, valid && retry == q)
    testing.expect(t, q.ticket != q.claim && q.ticket != e.record.grant.key)
    changed, _ := provision.creator_invite(e.record, .Player, 3)
    testing.expect(t, changed.ticket != q.ticket)
    changed, _ = provision.creator_invite(e.record, .Trusted_Peer, 2)
    testing.expect(t, changed.ticket != q.ticket)
    changed, _ = provision.creator_invite(e.record, .Trusted_Peer, 3, 1)
    testing.expect(t, changed.ticket != q.ticket)
    other := e.record
    other.service, _ = provision.service_url("wss://other.example.test")
    changed, _ = provision.creator_invite(other, .Trusted_Peer, 3)
    testing.expect(t, changed.ticket != q.ticket)
    code, encoded := provision.ticket_code({q.room, q.ticket})
    testing.expect(t, encoded)
    ticket, decoded := provision.ticket_parse(string(code[:]))
    testing.expect(t, decoded && ticket == (provision.Ticket{q.room, q.ticket}))
    code[21] = 'g'
    _, decoded = provision.ticket_parse(string(code[:]))
    testing.expect(t, !decoded)
    _, decoded = provision.ticket_parse(
        "RP1.0000000000000000.0000000000000000000000000000000000000000000000000000000000000000",
    )
    testing.expect(t, !decoded)
    _, encoded = provision.ticket_code({max(u64), {0 = 1}})
    testing.expect(t, encoded)
}
