package watch_failover_corpus
import "core:reflect"
import r "godot:replay"
import p2p "godot:replay/p2p"
import recovery "godot:replay/recovery"
import transport "godot:replay/transport"
import c "../rejoin_corpus"

verify_case :: proc(seed: u64) -> u64 {
    f: c.Fixture
    assert(
        transport.memory_init(
            &f.network,
            seed,
            {3, 512, 1024, 8192},
            {latency_ticks = 3, jitter_ticks = 2, loss_permyriad = 1000, duplicate_permyriad = 1000, retry_ticks = 3},
        ),
    )
    defer transport.memory_destroy(&f.network)

    defer {
        for &peer in f.peers {
            p2p.destroy(&peer)
        }

        for &endpoint in f.endpoints {
            wire := transport.memory_transport(&endpoint)
            transport.close(&wire)
        }
    }

    cfg := p2p.DEFAULT_CONFIG
    cfg.history = 128
    roster := c.ROSTER

    for &peer, i in f.peers {
        assert(transport.memory_open(&f.network, &f.endpoints[i], roster[i]))
        assert(
            p2p.init(
                &peer,
                r.Frame(c.World){},
                c.model(),
                c.ROSTER,
                r.Seat(i),
                transport.memory_transport(&f.endpoints[i]),
                cfg,
            ) ==
            .None,
        )
    }

    // Check the callable and its owner before running input through the callback.
    for &peer in f.peers {
        assert(peer.model.step == c.step && peer.timeline.user == &peer.model)
    }

    for _ in 0 ..< 180 {
        c.cycle(&f, 90)
    }

    network: transport.Memory
    assert(
        transport.memory_init(
            &network,
            seed + 80,
            {2, 512, 8192, 8192},
            {latency_ticks = 2, jitter_ticks = 1, loss_permyriad = 1000, duplicate_permyriad = 1000, retry_ticks = 3},
        ),
    )
    defer transport.memory_destroy(&network)
    ends: [2]transport.Memory_Endpoint

    for &endpoint, i in ends {
        assert(transport.memory_open(&network, &endpoint, transport.Peer_Id(i + 1)))
    }

    defer {
        for &endpoint in ends {
            wire := transport.memory_transport(&endpoint)
            transport.close(&wire)
        }
    }

    watch: p2p.Watch(c.World, c.Input, c.Event, 3)
    source: p2p.Watch_Source(c.World, c.Input, c.Event, 3)
    defer p2p.watch_destroy(&watch)
    defer p2p.watch_source_destroy(&source)
    transfer := recovery.DEFAULT_CONFIG
    transfer.retry_ms, transfer.timeout_ms = 30, 500
    assert(
        p2p.watch_init(
            &watch,
            r.Frame(c.World){},
            c.model(),
            c.ROSTER,
            1,
            transport.memory_transport(&ends[1]),
            77,
            cfg,
            transfer,
        ) ==
        .None,
    )
    assert(p2p.watch_source_init(&source, &f.peers[0], 2, transport.memory_transport(&ends[0]), 77, transfer) == .None)

    for segment in 0 ..< 3 {
        target := u64(180 + segment * 90)

        for _ in 0 ..< 400 {
            c.cycle(&f, target)
            assert(transport.memory_advance(&network, f.clock))
            assert(p2p.watch_source_pump(&source, f.clock * 1000 / 60) == .None)
            assert(p2p.watch_pump(&watch, f.clock * 1000 / 60) == .None)
        }

        frame, known := p2p.watch_current(&watch)
        truth, _ := r.current(&f.peers[0].timeline)
        assert(
            known &&
            frame.tick == target &&
            reflect.equal(frame, truth) &&
            watch.states[watch.active].chain == f.peers[0].chain,
        )

        for &peer in f.peers {
            assert(peer.phase == .Running && peer.timeline.confirmed == target && peer.chain == f.peers[0].chain)
        }

        if segment < 2 {
            reset := watch.reset
            point, error := p2p.watch_rebind(
                &watch,
                1,
                transport.memory_transport(&ends[1]),
                u64(78 + segment),
                f.clock * 1000 / 60,
            )
            assert(error == .None)
            kept, _ := p2p.watch_current(&watch)
            assert(reflect.equal(kept, frame) && watch.reset == reset)
            p2p.watch_source_destroy(&source)
            assert(
                p2p.watch_source_init(
                    &source,
                    &f.peers[segment + 1],
                    2,
                    transport.memory_transport(&ends[0]),
                    u64(78 + segment),
                    transfer,
                    resume = &point,
                ) ==
                .None,
            )
        }
    }

    assert(watch.stats.rebinds == 2 && watch.stats.resets == 1 && !watch.rebind_pending)
    return watch.states[watch.active].chain
}
