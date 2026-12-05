package cave_owner_test

import "core:testing"
import net "godot:replay/net"
import owned "godot:replay/owned"
import game "../../examples/replay_cavecrawl/shared/owner_cave"

// The owner profile's validators are generated (replay_model.gen.odin): field
// rules on its own fields, then its invariants, which apply the base cave's
// rules and the owned-stream rules.
@(test)
owner_generated_validators_hold_the_boundaries :: proc(t: ^testing.T) {
    testing.expect(t, game.control_valid({move = {1, -1}}))
    testing.expect(t, !game.control_valid({move = {2, 0}}))
    bad_sample := game.Control {
        avatar = {value = {rotation = 1}},
    }
    testing.expect(t, !game.control_valid(bad_sample), "an owned sample outside the pose rules")

    testing.expect(t, game.action_valid({verb = .Take}))
    testing.expect(t, !game.action_valid({verb = .None}), "the base cave's action rules apply")
    testing.expect(t, !game.action_valid({verb = .Take, index = 64}))
    testing.expect(t, !game.action_valid({verb = .Take, origin_kind = transmute(game.Origin_Kind)u8(7)}))
    testing.expect(
        t,
        !game.action_valid({verb = .Take, origin = {value = {rotation = 1}}}),
        "an accepted pose carries no origin",
    )

    w := game.initial()
    testing.expect(t, game.state_valid(w))
    depth := w
    depth.depth = 3
    testing.expect(t, !game.state_valid(depth), "the base cave's state rules apply")
    epoch := w
    epoch.epoch = 0
    testing.expect(t, !game.state_valid(epoch))
    prop := w
    prop.prop.key = owned.Key{2, 0, 2}
    testing.expect(t, !game.state_valid(prop))

    m := game.model()
    testing.expect(t, m.step != nil && m.action != nil && m.reset_player != nil && m.hold != nil)
    testing.expect_value(t, m.control_timing, net.Control_Timing.Latest_Observation)
    testing.expect_value(t, m.action_timing, net.Action_Timing.Receipt)
    testing.expect(t, m.authority.id == 1 && m.authority.apply != nil)
}
