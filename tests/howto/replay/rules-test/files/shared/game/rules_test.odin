package starter_game

import "core:testing"
import r "godot:replay"

// What happens in one tick of a test: how each seat moves, and which seats
// ask for the coin.
Tick :: struct {
    controls: [SEATS]Control,
    takers:   r.Seats,
}

// One tick of the game, the way the Session runs it: the step, then each
// request in seat order.
play :: proc(w: ^World, tick: Tick, ctx: ^r.Step(Event)) {
    step(w, tick.controls, {}, {}, ctx)

    for seat in tick.takers {
        action(w, seat, {take = true}, ctx)
    }
}

// A world with both seats connected and standing where the test puts them.
world_with :: proc(positions: [SEATS]i32) -> World {
    world := initial({coin = 320})
    world.connected = {0, 1}
    world.positions = positions
    return world
}

@(test)
two_players_asking_at_once_get_one_coin :: proc(t: ^testing.T) {
    timeline: r.Timeline(World, Tick, Event)
    testing.expect_value(t, r.init(&timeline, r.Frame(World){state = world_with({320, 320})}, play), r.Error.None)
    defer r.destroy(&timeline)

    testing.expect_value(t, r.advance(&timeline, Tick{takers = {0, 1}}).error, r.Error.None)

    frame, _ := r.current(&timeline)
    testing.expect_value(t, frame.state.coins, u8(0))
    testing.expect_value(t, frame.state.bags, [SEATS]u8{1, 0})
    testing.expect(t, state_valid(frame.state))
}

@(test)
a_player_out_of_reach_gets_nothing :: proc(t: ^testing.T) {
    timeline: r.Timeline(World, Tick, Event)
    testing.expect_value(t, r.init(&timeline, r.Frame(World){state = world_with({220, 420})}, play), r.Error.None)
    defer r.destroy(&timeline)

    testing.expect_value(t, r.advance(&timeline, Tick{takers = {0}}).error, r.Error.None)

    frame, _ := r.current(&timeline)
    testing.expect_value(t, frame.state.coins, u8(1))
    testing.expect_value(t, frame.state.bags, [SEATS]u8{0, 0})
}

@(test)
walking_stops_at_the_edge :: proc(t: ^testing.T) {
    timeline: r.Timeline(World, Tick, Event)
    testing.expect_value(t, r.init(&timeline, r.Frame(World){state = world_with({220, 420})}, play), r.Error.None)
    defer r.destroy(&timeline)

    // Five seconds of holding right, at 60 ticks a second.
    for _ in 0 ..< 300 {
        testing.expect_value(t, r.advance(&timeline, Tick{controls = {0 = {move = 1}}}).error, r.Error.None)
    }

    frame, _ := r.current(&timeline)
    testing.expect_value(t, frame.state.positions, [SEATS]i32{600, 420})
    testing.expect(t, state_valid(frame.state))
}

@(test)
a_late_input_changes_who_got_the_coin :: proc(t: ^testing.T) {
    timeline: r.Timeline(World, Tick, Event)
    testing.expect_value(t, r.init(&timeline, r.Frame(World){state = world_with({320, 320})}, play), r.Error.None)
    defer r.destroy(&timeline)

    // This machine believed that only seat 1 asked on tick 1 ...
    testing.expect_value(t, r.advance(&timeline, Tick{takers = {1}}).error, r.Error.None)
    testing.expect_value(t, r.advance(&timeline, Tick{}).error, r.Error.None)
    before, _ := r.current(&timeline)
    testing.expect_value(t, before.state.bags, [SEATS]u8{0, 1})

    // ... and then learns that seat 0 asked on that tick too. Replay runs the
    // ticks again with the corrected input, and seat 0, first in seat order,
    // has the coin.
    testing.expect_value(t, r.revise_input(&timeline, 1, Tick{takers = {0, 1}}).error, r.Error.None)
    after, _ := r.current(&timeline)
    testing.expect_value(t, after.state.bags, [SEATS]u8{1, 0})
    testing.expect_value(t, after.state.coins, u8(0))
}
