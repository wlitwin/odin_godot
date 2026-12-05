package replay_p2p_test
import "core:testing"
import "core:reflect"
import r "godot:replay"
import p2p "godot:replay/p2p"
import recovery "godot:replay/recovery"
import transport "godot:replay/transport"

@(test)
spectator_rebind_retains_world_fences_old_stream_and_continues_from_another_player :: proc(t: ^testing.T) {
    f: Watch_Fixture
    watch_setup(&f)
    defer watch_cleanup(&f)

    for _ in 0 ..< 240 {
        testing.expect_value(t, watch_cycle(&f, 120), p2p.Error.None)
    }

    before, known := p2p.watch_current(&f.watch)
    testing.expect(t, known && before.tick == 120)
    reset := f.watch.reset
    chain := f.watch.states[f.watch.active].chain
    anchor, error := p2p.watch_rebind(
        &f.watch,
        1,
        transport.memory_transport(&f.endpoints[1]),
        78,
        f.game.clock * 1000 / 60,
    )
    testing.expect_value(t, error, p2p.Error.None)
    retained, _ := p2p.watch_current(&f.watch)
    testing.expect(t, reflect.equal(before, retained) && f.watch.rebind_pending && f.watch.stats.rebinds == 1)
    testing.expect(
        t,
        anchor.tick == before.tick && anchor.chain == chain && f.watch.transfer.latest.archive.sequence == 0,
    )

    // Retired traffic uses the same physical sender ID. Only the new binding
    // identifies the new stream; old offers must not alter or install anything.
    for _ in 0 ..< 12 {
        testing.expect_value(t, watch_cycle(&f, 132), p2p.Error.None)
    }

    retained, _ = p2p.watch_current(&f.watch)
    testing.expect(t, reflect.equal(before, retained) && f.watch.transfer.stats.rejected > 0)
    p2p.watch_source_destroy(&f.source)
    cfg := recovery.DEFAULT_CONFIG
    cfg.retry_ms, cfg.timeout_ms = 30, 500
    testing.expect_value(
        t,
        p2p.watch_source_init(
            &f.source,
            &f.game.peers[1],
            2,
            transport.memory_transport(&f.endpoints[0]),
            78,
            cfg,
            resume = &anchor,
        ),
        p2p.Error.None,
    )

    for _ in 0 ..< 500 {
        testing.expect_value(t, watch_cycle(&f, 240), p2p.Error.None)
    }

    actual, _ := p2p.watch_current(&f.watch)
    expected, _ := r.current(&f.game.peers[1].timeline)
    testing.expect(t, reflect.equal(actual, expected) && actual.tick == 240 && !f.watch.rebind_pending)
    testing.expect_value(t, f.watch.reset, reset)
    testing.expect_value(t, f.watch.states[f.watch.active].chain, f.game.peers[1].chain)
    expect_reference(t, &f.game, 240)
}

@(test)
replacement_source_rejects_bad_or_evicted_anchors_without_changing_its_player :: proc(t: ^testing.T) {
    f: Watch_Fixture
    watch_setup(&f)
    defer watch_cleanup(&f)

    for _ in 0 ..< 160 {
        testing.expect_value(t, watch_cycle(&f, 120), p2p.Error.None)
    }

    anchor, error := p2p.watch_anchor(&f.watch)
    testing.expect_value(t, error, p2p.Error.None)
    peer := &f.game.peers[1]
    before, _ := r.current(&peer.timeline)
    chain := peer.chain

    for kind in 0 ..< 6 {
        bad := anchor

        switch kind {
        case 0:
            bad.contract += 1
        case 1:
            bad.session += 1
        case 2:
            bad.epoch += 1
        case 3:
            bad.content += 1
        case 4:
            bad.chain += 1
        case 5:
            bad.digest += 1
        }

        source: p2p.Watch_Source(World, Input, Event, 2)
        result := p2p.watch_source_init(
            &source,
            peer,
            2,
            transport.memory_transport(&f.endpoints[0]),
            78,
            resume = &bad,
        )
        testing.expect_value(t, result, kind < 4 ? p2p.Error.Invalid_Archive : p2p.Error.Diverged)
        testing.expect(t, !source.ready)
        p2p.watch_source_destroy(&source)
    }

    after, _ := r.current(&peer.timeline)
    testing.expect(t, reflect.equal(before, after) && chain == peer.chain && peer.phase == .Running)

    for _ in 0 ..< 150 {
        cycle(&f.game, 240)
    }

    source: p2p.Watch_Source(World, Input, Event, 2)
    defer p2p.watch_source_destroy(&source)
    testing.expect_value(
        t,
        p2p.watch_source_init(&source, peer, 2, transport.memory_transport(&f.endpoints[0]), 78, resume = &anchor),
        p2p.Error.History,
    )
    testing.expect(t, !source.ready && peer.phase == .Running)
}

@(test)
watch_rebind_validation_is_atomic_and_cannot_clear_divergence :: proc(t: ^testing.T) {
    f: Watch_Fixture
    watch_setup(&f)
    defer watch_cleanup(&f)

    for _ in 0 ..< 160 {
        testing.expect_value(t, watch_cycle(&f, 120), p2p.Error.None)
    }

    before, _ := p2p.watch_current(&f.watch)
    scope := f.watch.transfer.scope
    receipt := f.watch.transfer.latest
    now := f.watch.transfer.clock.now
    wire := transport.memory_transport(&f.endpoints[1])
    _, same := p2p.watch_rebind(&f.watch, 1, wire, 77, now)
    testing.expect_value(t, same, p2p.Error.Invalid_Config)
    _, back := p2p.watch_rebind(&f.watch, 1, wire, 78, now - 1)
    testing.expect_value(t, back, p2p.Error.Time)
    _, missing := p2p.watch_rebind(&f.watch, 1, {}, 78, now)
    testing.expect_value(t, missing, p2p.Error.Transport)
    _, source := p2p.watch_rebind(&f.watch, 0, wire, 78, now)
    testing.expect_value(t, source, p2p.Error.Invalid_Config)
    f.watch.states[f.watch.active].timeline.busy = true
    _, busy := p2p.watch_rebind(&f.watch, 1, wire, 78, now)
    testing.expect_value(t, busy, p2p.Error.Not_Ready)
    f.watch.states[f.watch.active].timeline.busy = false
    f.watch.error = .Diverged
    _, diverged := p2p.watch_rebind(&f.watch, 1, wire, 78, now)
    testing.expect_value(t, diverged, p2p.Error.Not_Ready)
    after, _ := p2p.watch_current(&f.watch)
    testing.expect(
        t,
        reflect.equal(before, after) &&
        scope == f.watch.transfer.scope &&
        receipt == f.watch.transfer.latest &&
        f.watch.stats.rebinds == 0,
    )
}

@(test)
replacement_source_rechecks_retention_before_its_first_publication :: proc(t: ^testing.T) {
    f: Watch_Fixture
    watch_setup(&f)
    defer watch_cleanup(&f)

    for _ in 0 ..< 160 {
        testing.expect_value(t, watch_cycle(&f, 120), p2p.Error.None)
    }

    anchor, error := p2p.watch_anchor(&f.watch)
    testing.expect_value(t, error, p2p.Error.None)
    source: p2p.Watch_Source(World, Input, Event, 2)
    defer p2p.watch_source_destroy(&source)
    testing.expect_value(
        t,
        p2p.watch_source_init(
            &source,
            &f.game.peers[1],
            2,
            transport.memory_transport(&f.endpoints[0]),
            78,
            resume = &anchor,
        ),
        p2p.Error.None,
    )

    for _ in 0 ..< 160 {
        cycle(&f.game, 240)
    }

    testing.expect_value(t, p2p.watch_source_pump(&source, f.game.clock * 1000 / 60), p2p.Error.History)
    testing.expect_value(t, source.publications, u64(0))
}

@(test)
replacement_source_cannot_skip_the_required_overlap_with_a_fresh_baseline :: proc(t: ^testing.T) {
    f: Watch_Fixture
    watch_setup(&f)
    defer watch_cleanup(&f)

    for _ in 0 ..< 160 {
        testing.expect_value(t, watch_cycle(&f, 120), p2p.Error.None)
    }

    before, _ := p2p.watch_current(&f.watch)
    _, error := p2p.watch_rebind(
        &f.watch,
        1,
        transport.memory_transport(&f.endpoints[1]),
        78,
        f.game.clock * 1000 / 60,
    )
    testing.expect_value(t, error, p2p.Error.None)
    p2p.watch_source_destroy(&f.source)

    for _ in 0 ..< 150 {
        cycle(&f.game, 240)
    }

    // Omit the anchor deliberately: normal fresh viewing would trust this
    // current baseline, but a rebind must prove the spectator's existing state.
    testing.expect_value(
        t,
        p2p.watch_source_init(&f.source, &f.game.peers[1], 2, transport.memory_transport(&f.endpoints[0]), 78),
        p2p.Error.None,
    )

    for _ in 0 ..< 100 {
        if watch_cycle(&f, 240) == .History {
            break
        }
    }

    testing.expect_value(t, f.watch.error, p2p.Error.History)
    after, _ := p2p.watch_current(&f.watch)
    testing.expect(t, reflect.equal(before, after) && f.watch.rebind_pending)
}
