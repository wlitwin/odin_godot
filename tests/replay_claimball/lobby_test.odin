package replay_claimball_test

import "core:testing"
import "core:reflect"
import r "godot:replay"
import lobby "godot:replay/lobby"
import game "../../examples/replay_claimball/shared/pitch"

@(test)
manual_start_reads_boundary_roster_without_predicting_outsiders :: proc(t: ^testing.T) {
    w := game.initial(min_players = 2, manual_start = true)
    storage: [32]r.Occurrence(game.Event)
    ctx := r.Step(game.Event) {
        tick   = 1,
        epoch  = 1,
        events = storage[:],
    }
    game.step(&w, {}, {0, 1, 2}, {}, &ctx)
    testing.expect(t, !w.started && game.state_valid(w))
    controls: [game.SEATS]game.Control
    controls[0] = {
        move    = {1, 0},
        buttons = game.KICK,
    }
    position := w.players[0].motion.position
    ctx.tick = 2
    game.step(&w, controls, {}, {}, &ctx)
    testing.expect_value(t, w.players[0].motion.position, position)
    testing.expect_value(t, w.kicks, u32(0))
    guest := game.project(r.Frame(game.World){tick = 2, state = w}, 1)
    before := guest
    testing.expect_value(t, game.leader(&guest), r.Seat(0))
    testing.expect(t, !game.action(&guest, 1, {start = true}, &ctx))
    testing.expect(t, reflect.equal(guest, before))
    host := game.project(r.Frame(game.World){tick = 2, state = w}, 0)
    testing.expect(t, game.action(&host, 0, {start = true}, &ctx))
    testing.expect(t, game.group_valid(host, 0))
    testing.expect(t, host.players[1] == game.Player{} && host.players[2] == game.Player{})
    // Departed leaders are read from the boundary; the remaining roster still
    // satisfies the two-player rule without promoting outsiders into simulation.
    guest.outside.value[0].connected = false
    testing.expect_value(t, game.leader(&guest), r.Seat(1))
    testing.expect(t, game.action(&guest, 1, {start = true}, &ctx))
    testing.expect(t, game.group_valid(guest, 1))
}

@(test)
kickoff_lineup_alternates_teams_and_a_dedicated_pitch_starts_one_place_later :: proc(t: ^testing.T) {
    // Per seat, for a player host's pitch and then a dedicated one.
    spots := [2][game.SEATS][2]f32 {
        {{440, 260}, {200, 260}, {440, 100}, {200, 100}},
        {{200, 260}, {440, 100}, {200, 100}, {440, 260}},
    }
    teams := [2][game.SEATS]u8{{1, 2, 1, 2}, {2, 1, 2, 1}}
    ctx := r.Step(game.Event){}

    for dedicated, i in ([2]bool{false, true}) {
        w := game.initial(dedicated = dedicated)

        for seat in r.Seat(0) ..< game.SEATS {
            game.reset_player(&w, seat, &ctx)
            testing.expect_value(t, w.players[seat].motion.position, spots[i][seat])
            testing.expect_value(t, w.players[seat].team, teams[i][seat])
        }

        // A whole World names no projected seat.
        testing.expect_value(t, w.group_seat, r.NO_SEAT)
        testing.expect(t, game.state_valid(w))
    }
}

@(test)
profile_commands_are_owned_values_and_do_not_change_the_group :: proc(t: ^testing.T) {
    w := game.initial(manual_start = true)
    storage: [32]r.Occurrence(game.Event)
    ctx := r.Step(game.Event) {
        tick   = 1,
        epoch  = 1,
        events = storage[:],
    }
    game.step(&w, {}, {0, 1}, {}, &ctx)
    projected := game.project(r.Frame(game.World){tick = 1, state = w}, 1)
    outside := projected.outside
    name, ok := lobby.name("Blue Ω")
    testing.expect(t, ok)
    testing.expect(t, game.action(&projected, 1, {name = name}, &ctx))
    testing.expect_value(t, projected.names[1], name)
    testing.expect(
        t,
        projected.players[1].named && reflect.equal(projected.outside, outside) && game.group_valid(projected, 1),
    )
    before := projected
    testing.expect(t, !game.action(&projected, 0, {name = name}, &ctx))
    testing.expect(t, !game.action_valid({name = name, spike = true}))
    testing.expect(t, !game.action_valid({start = true, spike = true}))
    testing.expect(t, reflect.equal(projected, before))
    bad := name
    bad.bytes[47] = 1
    testing.expect(t, !game.action_valid({name = bad}))
}
