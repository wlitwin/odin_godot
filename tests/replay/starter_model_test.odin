package replay_test

import "core:testing"
import r "godot:replay"
import game "../../build/template/replay/shared/game"

// The level main.tscn lays out: the Coin node sits at x = 320.
STARTER_LEVEL :: game.Level {
    coin = 320,
}

// The starter's validators are generated from its field tags and invariants
// (replay_model.gen.odin); these are the values its rules accept and refuse.
@(test)
starter_generated_validators_hold_the_boundaries :: proc(t: ^testing.T) {
    for move in ([3]i8{-1, 0, 1}) {
        testing.expect(t, game.control_valid({move = move}))
    }

    testing.expect(t, !game.control_valid({move = -2}))
    testing.expect(t, !game.control_valid({move = 2}))
    testing.expect(t, game.action_valid({take = true}))
    testing.expect(t, !game.action_valid({take = false}))
    testing.expect_value(t, game.hold({move = -1}), game.Control{move = -1})

    w := game.initial(STARTER_LEVEL)
    testing.expect(t, game.state_valid(w))

    lowest := w
    lowest.positions = {40, 600}
    lowest.connected = {0, 1}
    testing.expect(t, game.state_valid(lowest))

    for position in ([2]i32{39, 601}) {
        bad := w
        bad.positions[1] = position
        testing.expect(t, !game.state_valid(bad))
    }

    seats := w
    seats.connected = {2}
    testing.expect(t, !game.state_valid(seats), "a connected seat at SEATS is refused")

    taken := w
    taken.coins = 0
    taken.bags = {0, 1}
    testing.expect(t, game.state_valid(taken))
    taken.bags = {0, 0}
    testing.expect(t, !game.state_valid(taken), "the coin cannot vanish")
    taken.bags = {1, 1}
    testing.expect(t, !game.state_valid(taken), "the coin cannot be in two bags")

    doubled := w
    doubled.coins = 2
    testing.expect(t, !game.state_valid(doubled))
    doubled.coins = 0
    doubled.bags = {2, 0}
    testing.expect(t, !game.state_valid(doubled))

    for reach in ([4]i32{0, 1, 96, 97}) {
        rules := w
        rules.pickup.reach = reach
        testing.expect_value(t, game.state_valid(rules), reach >= 1 && reach <= 96)
    }

    for coin in ([4]i32{39, 40, 600, 601}) {
        level := w
        level.level.coin = coin
        testing.expect_value(t, game.state_valid(level), coin >= 40 && coin <= 600)
    }

    m := game.model()
    testing.expect(t, m.step != nil && m.action != nil && m.hold != nil)
    testing.expect(t, m.control_valid != nil && m.action_valid != nil && m.state_valid != nil)
}

// Content identity digests the pickup rules and the level: the same rules and
// level give the same value in every build, and a changed rule or a moved coin
// gives another.
@(test)
starter_content_identity_follows_the_rules :: proc(t: ^testing.T) {
    first := game.content(game.initial(STARTER_LEVEL))
    testing.expect_value(t, game.content(game.initial(STARTER_LEVEL)), first)
    testing.expect_value(t, first, u64(0xcad09f17dd9a395d))

    moved := game.initial(STARTER_LEVEL)
    moved.positions = {300, 310}
    moved.connected = {0}
    testing.expect_value(t, game.content(moved), first)

    for reach in ([3]i32{1, 25, 96}) {
        testing.expect(t, game.content(game.initial(STARTER_LEVEL, {reach = reach})) != first)
    }

    testing.expect(
        t,
        game.content(game.initial(STARTER_LEVEL, {reach = 25})) !=
        game.content(game.initial(STARTER_LEVEL, {reach = 26})),
    )
    testing.expect(t, game.content(game.initial({coin = 321})) != first)
}

// The coin's place comes from the level: a player standing at the coin takes it
// wherever the scene put it, and one standing where it used to be does not.
@(test)
starter_pickup_reaches_the_coin_the_level_places :: proc(t: ^testing.T) {
    for coin in ([2]i32{320, 500}) {
        for stand in ([2]i32{320, 500}) {
            w := game.initial({coin = coin})
            w.connected = {0}
            w.positions[0] = stand
            events: [4]r.Occurrence(game.Event)
            ctx := r.Step(game.Event) {
                events = events[:],
            }
            testing.expect_value(t, game.action(&w, 0, {take = true}, &ctx), stand == coin)
            testing.expect_value(t, w.coins, u8(stand == coin ? 0 : 1))
        }
    }
}
