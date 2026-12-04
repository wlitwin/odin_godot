package replay_claimball_test

import "core:testing"
import game "../../examples/replay_claimball/shared/pitch"

// Claimball's validators are generated from its field tags and invariant hooks
// (replay_model.gen.odin); these are the values its rules accept and refuse.
@(test)
claimball_generated_validators_hold_the_boundaries :: proc(t: ^testing.T) {
    testing.expect(t, game.control_valid({move = {-1, 1}, buttons = game.KICK}))
    testing.expect(t, !game.control_valid({move = {0, -2}}))
    testing.expect(t, !game.control_valid({buttons = 2}))
    testing.expect(t, game.action_valid({start = true}))
    testing.expect(t, !game.action_valid({}))

    w := game.initial()
    testing.expect(t, game.state_valid(w))

    projected := w
    projected.group_seat = 0
    testing.expect(t, !game.state_valid(projected), "the whole World holds no group projection")
    projected.group_seat = game.SEATS
    testing.expect(t, !game.state_valid(projected))

    outside := w
    outside.outside.valid = true
    testing.expect(t, !game.state_valid(outside))

    players := w
    players.min_players = 0
    testing.expect(t, !game.state_valid(players), "the shared rules still apply")

    m := game.model()
    testing.expect(t, m.group.id == 1 && m.group.project != nil && m.group.valid != nil)
    testing.expect(t, m.event_owner != nil && m.reset_player != nil)
}
