package p2p_provision_test

import "core:testing"
import authority "godot:replay/authority"
import admission "godot:replay/p2p/admission"
import p2p_provision "godot:replay/p2p/provision"
import rgd "godot:replay/godot"

@(test)
godot_provider_reads_committed_roster_on_every_admission :: proc(t: ^testing.T) {
    f: Fixture
    setup(&f)
    defer destroy(&f)
    provider := rgd.rendezvous_p2p_room_provider(&f.room)
    state, error := provider.state(provider.user, 0)
    testing.expect(t, error == .None && !state.active)
    g := guest(&f)
    state, error = provider.state(provider.user, 0)
    testing.expect(t, error == .None && state.active)
    reg, _ := p2p_provision.registry(&f.room)
    challenge := authority.Nonce {
        0 = 62,
    }
    proof := admission.proof(reg.match, g.identity, g.key, challenge, false)
    identity, code, accepted := provider.verify(provider.user, proof[:], challenge, false)
    testing.expect(
        t,
        accepted == .None &&
        identity == g.identity &&
        code == state.code &&
        provider.enabled(provider.user, g.identity),
    )
    lease: authority.Lease
    rpc: authority.Rpc_Client
    init_rpc(&f, g, &lease, &rpc)
    defer authority.rpc_client_destroy(&rpc)
    reply := call(&f, &rpc, {verb = .Challenge})
    reply = call(
        &f,
        &rpc,
        {verb = .Rebind, challenge = reply.challenge, incarnation = reply.registration_identity.incarnation},
    )
    testing.expect_value(t, reply.result, authority.Error.None)
    testing.expect(t, !provider.enabled(provider.user, g.identity) && provider.enabled(provider.user, lease.identity))
    _, _, accepted = provider.verify(provider.user, proof[:], challenge, false)
    testing.expect_value(t, accepted, authority.Error.Denied)
    fresh := admission.proof(reg.match, lease.identity, g.key, challenge, false)
    identity, code, accepted = provider.verify(provider.user, fresh[:], challenge, false)
    testing.expect(t, accepted == .None && identity == lease.identity && code == state.code)
    f.room.enrollment.service.coordinator.poisoned = true
    testing.expect(t, !provider.enabled(provider.user, lease.identity))
    _, error = provider.state(provider.user, 0)
    testing.expect_value(t, error, authority.Error.Storage)
}
