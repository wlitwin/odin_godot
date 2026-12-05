package replay_p2p_test

import "core:reflect"
import "core:testing"
import r "godot:replay"
import p2p "godot:replay/p2p"
import transport "godot:replay/transport"
import game "../../examples/replay_duel/shared/duel"

@(test)
duel_projectile_lifetimes_and_deaths_converge_through_peer_rollback :: proc(t: ^testing.T) {
    network: transport.Memory
    transport.memory_init(
        &network,
        seed = 73,
        cfg = {2, 512, 8192, 65536},
        faults = {
            latency_ticks = 3,
            jitter_ticks = 2,
            loss_permyriad = 1000,
            duplicate_permyriad = 1000,
            retry_ticks = 3,
        },
    )
    defer transport.memory_destroy(&network)
    endpoints: [2]transport.Memory_Endpoint
    peers: [2]p2p.Runner(game.World, game.Input, game.Event, 2)
    roster := [2]transport.Peer_Id{1, 2}

    for &endpoint, i in endpoints {
        transport.memory_open(&network, &endpoint, roster[i])
    }

    for &peer, i in peers {
        testing.expect_value(
            t,
            p2p.init(
                &peer,
                r.Frame(game.World){state = game.initial(42)},
                game.model(),
                roster,
                r.Seat(i),
                transport.memory_transport(&endpoints[i]),
            ),
            p2p.Error.None,
        )
    }

    defer {
        for &peer in peers {
            p2p.destroy(&peer)
        }

        for &endpoint in endpoints {
            wire := transport.memory_transport(&endpoint)
            transport.close(&wire)
        }
    }

    for clock in u64(0) ..< 1800 {
        transport.memory_advance(&network, clock)

        for &peer, i in peers {
            testing.expect_value(t, p2p.pump(&peer, clock * 1000 / 60), p2p.Error.None)

            if peer.phase == .Running && peer.timeline.head < 1200 {
                result := p2p.advance(&peer, game.corpus_input(peer.timeline.head + u64(peer.cfg.delay) + 1, i))
                testing.expect(t, result.error == .None || result.error == .Waiting)
            }
        }
    }

    reference := game.initial(42)

    for tick in u64(1) ..= 1200 {
        input: [2]game.Input

        if tick > 2 {
            for &value, i in input {
                value = game.corpus_input(tick, i)
            }
        }

        storage: [64]r.Occurrence(game.Event)
        ctx := r.Step(game.Event) {
            tick   = tick,
            epoch  = 1,
            events = storage[:],
        }
        game.step(&reference, input, &ctx)
        testing.expect_value(t, ctx.error, r.Error.None)
    }

    for &peer in peers {
        frame, _ := r.current(&peer.timeline)
        testing.expect_value(t, frame.tick, u64(1200))
        testing.expect_value(t, peer.timeline.confirmed, u64(1200))
        testing.expect(t, reflect.equal(frame.state, reference))
        testing.expect(t, peer.stats.rollbacks > 0)
    }

    testing.expect_value(t, peers[0].chain, peers[1].chain)
    testing.expect(t, reference.kills[0] > 0 && reference.kills[1] > 0 && reference.shots > 50)
}
