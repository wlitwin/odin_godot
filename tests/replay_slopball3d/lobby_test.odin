package replay_slopball3d_test
import "core:testing"
import "core:reflect"
import r "godot:replay"
import owned "godot:replay/owned"
import lobby "godot:replay/lobby"
import game "../../examples/replay_slopball3d/shared/pitch"

@(test)
manual_lobby_ignores_solver_samples_and_only_its_leader_can_start :: proc(t: ^testing.T) {
    w := game.initial(minimum = 2, manual_start = true)
    events: [32]r.Occurrence(game.Event)
    ctx := r.Step(game.Event) {
        epoch  = 1,
        tick   = 1,
        events = events[:],
    }
    game.step(&w, {}, {0, 1}, {}, &ctx)
    testing.expect(t, !w.started && game.state_valid(w))
    before := w
    controls: [game.SEATS]game.Control
    pose := w.players[1].body.value
    pose.position[0] += 0.5
    controls[1].player = {owned.scope(w.players[1].body), 1, 1, pose}
    ball := w.ball.value
    ball.position[0] += 0.3
    controls[0].ball = {owned.scope(w.ball), 1, 1, ball}
    ctx.tick = 2
    game.step(&w, controls, {}, {}, &ctx)
    testing.expect(t, reflect.equal(w.players, before.players) && reflect.equal(w.ball, before.ball))
    snapshot := w
    testing.expect(t, !game.action(&w, 1, {start = true}, &ctx))
    testing.expect(t, reflect.equal(w, snapshot))
    testing.expect(t, game.action(&w, 0, {start = true}, &ctx))
    testing.expect(t, w.started && w.kickoff_until == 2 + game.KICKOFF_TICKS)
    testing.expect_value(t, ctx.count, 1)
    testing.expect_value(t, events[0].value.kind, game.Event_Kind.Started)
    testing.expect(t, !game.action(&w, 0, {start = true}, &ctx))
    ctx.tick = 3
    controls[0] = {}
    game.step(&w, controls, {}, {}, &ctx)
    testing.expect_value(t, w.players[1].body.value.position, pose.position)
    testing.expect(t, game.state_valid(w))
}

@(test)
names_preserve_owner_scopes_and_leadership_follows_the_connected_roster :: proc(t: ^testing.T) {
    w := game.initial(minimum = 2, manual_start = true)
    events: [32]r.Occurrence(game.Event)
    ctx := r.Step(game.Event) {
        epoch  = 1,
        tick   = 1,
        events = events[:],
    }
    game.step(&w, {}, {0, 1, 2}, {}, &ctx)
    name, ok := lobby.name("Kicker Ω")
    testing.expect(t, ok)
    body := w.players[1].body
    ball := w.ball
    testing.expect(t, game.action(&w, 1, {name = name}, &ctx))
    testing.expect(t, w.names[1] == name && w.players[1].named)
    testing.expect(t, reflect.equal(w.players[1].body, body) && reflect.equal(w.ball, ball))
    before := w
    testing.expect(t, !game.action(&w, 3, {name = name}, &ctx)) // never joined
    testing.expect(t, !game.action_valid({name = name, start = true}))
    testing.expect(t, reflect.equal(w, before))
    ctx.tick = 2
    game.step(&w, {}, {}, {0}, &ctx)
    testing.expect_value(t, game.leader(&w), r.Seat(1))
    testing.expect(t, game.action(&w, 1, {start = true}, &ctx))
    testing.expect(t, game.state_valid(w) && w.players[0].initialized && !w.players[0].connected)
}

@(test)
seats_alternate_teams_spawn_in_pairs_and_own_by_seat_number :: proc(t: ^testing.T) {
    teams := [game.SEATS]u8{1, 2, 1, 2}
    spots := [game.SEATS][3]f32{{5, 0, 2.75}, {11, 0, 2.75}, {5, 0, 6.25}, {11, 0, 6.25}}

    for seat in r.Seat(0) ..< game.SEATS {
        testing.expect_value(t, game.team(seat), teams[seat])
        testing.expect_value(t, game.spawn(seat).position, spots[seat])
        testing.expect_value(t, game.owner_id(seat), u16(seat) + 1)
        testing.expect_value(t, game.owner_seat(game.owner_id(seat)), seat)
    }

    testing.expect_value(t, game.owner_id(r.NO_SEAT), u16(0))
    testing.expect_value(t, game.owner_seat(0), r.NO_SEAT)
    // A player host's ball starts with its seat; a dedicated server's with nobody.
    testing.expect_value(t, game.initial().ball.owner, game.owner_id(0))
    testing.expect_value(t, game.initial(dedicated = true).ball.owner, u16(0))
}
