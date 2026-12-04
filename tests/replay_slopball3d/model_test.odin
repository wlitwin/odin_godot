package replay_slopball3d_test

import "core:testing"
import net "godot:replay/net"
import game "../../examples/replay_slopball3d/shared/pitch"

// Slopball 3D's validators are generated from its field tags and invariant hooks
// (replay_model.gen.odin); these are the values its rules accept and refuse.
@(test)
slopball3d_generated_validators_hold_the_boundaries :: proc(t: ^testing.T) {
    testing.expect(t, game.control_valid({intent = {-1, 1}}))
    testing.expect(t, !game.control_valid({intent = {2, 0}}))
    testing.expect(t, !game.control_valid({intent = {0, -2}}))
    testing.expect(t, game.action_valid({start = true}))
    testing.expect(t, !game.action_valid({}))
    testing.expect(t, !game.action_valid({start = true, restart_round = 1}))

    w := game.initial()
    testing.expect(t, game.state_valid(w))

    for minimum in ([4]u8{0, 1, game.SEATS, game.SEATS + 1}) {
        x := w
        x.minimum = minimum
        testing.expect_value(t, game.state_valid(x), minimum >= 1 && minimum <= game.SEATS)
    }

    for challenger in ([3]u16{0, game.SEATS, game.SEATS + 1}) {
        x := w
        x.challenger = challenger
        testing.expect_value(t, game.state_valid(x), challenger <= game.SEATS)
    }

    won := w
    won.won = 3
    testing.expect(t, !game.state_valid(won))
    target := w
    target.goals_to = 0
    testing.expect(t, !game.state_valid(target))
    score := w
    score.left = score.goals_to + 1
    testing.expect(t, !game.state_valid(score), "a score cannot pass its target")
    round := w
    round.round = 0
    testing.expect(t, !game.state_valid(round))

    m := game.model()
    testing.expect_value(t, m.control_timing, net.Control_Timing.Latest_Observation)
    testing.expect(t, m.event_policy != nil && m.reset_player != nil)
}
