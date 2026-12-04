package replay_scrapyard_test

import "core:testing"
import r "godot:replay"
import game "../../examples/replay_scrapyard/shared/game"

@(test)
lobby_departure_transfers_start_permission_without_returned_host_preemption :: proc(t: ^testing.T) {
    w := game.initial()
    storage: [32]r.Occurrence(game.Event)
    ctx := r.Step(game.Event) {
        tick   = 1,
        epoch  = 1,
        events = storage[:],
    }
    game.step(&w, [game.SEATS]game.Control{}, {0, 1, 2}, {}, &ctx)

    for seat in r.Seat(0) ..< 3 {
        game.action(&w, seat, game.Action{kind = .Ready, ready = true}, &ctx)
    }

    ctx.tick = 2
    game.step(&w, [game.SEATS]game.Control{}, {}, {0}, &ctx)
    testing.expect_value(t, w.host, r.Seat(1))
    testing.expect(t, !w.players[0].profile.ready)
    ctx.tick = 3
    game.step(&w, [game.SEATS]game.Control{}, {0}, {}, &ctx)
    testing.expect_value(t, w.host, r.Seat(1))
    game.action(&w, 0, game.Action{kind = .Ready, ready = true}, &ctx)
    testing.expect(t, !game.action(&w, 0, game.Action{kind = .Start}, &ctx))
    testing.expect(t, !game.action(&w, 2, game.Action{kind = .Start}, &ctx))
    testing.expect(t, game.action(&w, 1, game.Action{kind = .Start}, &ctx))
    testing.expect(t, game.state_valid(w))
}

@(test)
empty_lobby_keeps_manual_policy_and_dedicated_lobby_keeps_automatic_policy :: proc(t: ^testing.T) {
    storage: [32]r.Occurrence(game.Event)
    ctx := r.Step(game.Event) {
        tick   = 1,
        epoch  = 1,
        events = storage[:],
    }
    w := game.initial()
    game.step(&w, [game.SEATS]game.Control{}, {}, {0, 1, 2}, &ctx)
    testing.expect_value(t, w.host, r.Seat(0))
    ctx.tick = 2
    game.step(&w, [game.SEATS]game.Control{}, {2}, {}, &ctx)
    testing.expect_value(t, w.host, r.Seat(2))
    game.action(&w, 2, game.Action{kind = .Ready, ready = true}, &ctx)
    ctx.tick = 3
    game.step(&w, [game.SEATS]game.Control{}, {}, {}, &ctx)
    testing.expect_value(t, w.stage, game.Stage.Staging)
    w = game.initial(dedicated = true)
    game.step(&w, [game.SEATS]game.Control{}, {2}, {}, &ctx)
    game.action(&w, 2, game.Action{kind = .Ready, ready = true}, &ctx)
    ctx.tick = 4
    game.step(&w, [game.SEATS]game.Control{}, {}, {}, &ctx)
    testing.expect_value(t, w.host, r.NO_SEAT)
    testing.expect_value(t, w.stage, game.Stage.Yard)
    testing.expect(t, game.state_valid(w))
}
