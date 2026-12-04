package replay_speedball_test

import "core:testing"
import game "../../examples/replay_speedball/shared/pitch"

// Speedball's validators are generated from its field tags and invariant hooks
// (replay_model.gen.odin); these are the values its rules accept and refuse.
@(test)
speedball_generated_validators_hold_the_boundaries :: proc(t: ^testing.T) {
    testing.expect(t, game.control_valid({move = {-1, 1}, buttons = game.KICK}))
    testing.expect(t, !game.control_valid({move = {2, 0}}))
    testing.expect(t, !game.control_valid({buttons = 2}))
    testing.expect(t, game.action_valid({spike = true}))
    testing.expect(t, game.action_valid({restart_round = 2}))
    testing.expect(t, !game.action_valid({}))
    testing.expect(t, !game.action_valid({spike = true, start = true}))

    w := game.initial()
    testing.expect(t, game.state_valid(w))

    for players in ([4]u8{0, 1, game.SEATS, game.SEATS + 1}) {
        x := w
        x.min_players = players
        testing.expect_value(t, game.state_valid(x), players >= 1 && players <= game.SEATS)
    }

    hold := w
    hold.ball.hold = game.KICKOFF_HOLD + 1
    testing.expect(t, !game.state_valid(hold))
    winner := w
    winner.score.winner = 3
    testing.expect(t, !game.state_valid(winner))
    offset := w
    offset.seat_offset = 2
    testing.expect(t, !game.state_valid(offset))
    target := w
    target.goals_to = 0
    testing.expect(t, !game.state_valid(target))
    round := w
    round.round = 0
    testing.expect(t, !game.state_valid(round))
    kick := w
    kick.players[0].kick_cd = game.KICK_CD + 1
    testing.expect(t, !game.state_valid(kick))

    won := w
    won.score.left = won.goals_to
    won.ball.reset = u32(won.goals_to)
    testing.expect(t, !game.state_valid(won), "a full score names its winner")
    won.score.winner = 1
    testing.expect(t, game.state_valid(won))
}
