package replay_net_test

import "core:testing"
import r "godot:replay"
import game "../../examples/replay_hello/shared/hello"

// Hello's validators are generated from its field tags and invariants
// (replay_model.gen.odin); these are the values its rules accept and refuse.
@(test)
hello_generated_validators_hold_the_boundaries :: proc(t: ^testing.T) {
    testing.expect(t, game.control_valid({move = {-1, 1}, fire = true}))
    testing.expect(t, !game.control_valid({move = {-2, 0}}))
    testing.expect(t, !game.control_valid({move = {0, 2}}))
    testing.expect(t, game.action_valid({fire = true}))
    testing.expect(t, !game.action_valid({fire = false}))

    w := game.initial()
    testing.expect(t, game.state_valid(w))

    owner := w
    player, _ := r.pool_get(&owner.actors, owner.players[1])
    player.owner = 2
    testing.expect(t, !game.state_valid(owner), "an owner outside the two players")

    swapped := w
    swapped.players[0], swapped.players[1] = swapped.players[1], swapped.players[0]
    testing.expect(t, !game.state_valid(swapped), "a player's handle names another player's actor")

    kind := w
    player, _ = r.pool_get(&kind.actors, kind.players[0])
    player.kind = transmute(game.Kind)u8(9)
    testing.expect(t, !game.state_valid(kind), "an undeclared actor kind")

    for life in ([4]u32{0, 1, 60, 61}) {
        shot := w
        _, ok := r.pool_insert(&shot.actors, game.Actor{kind = .Projectile, owner = 0, life = life})
        testing.expect(t, ok)
        testing.expect_value(t, game.state_valid(shot), life >= 1 && life <= 60)
    }

    counted := w
    counted.actors.count += 1
    testing.expect(t, !game.state_valid(counted), "a pool count that disagrees with its live slots")

    unborn := w
    unborn.actors.generations[0] = 0
    testing.expect(t, !game.state_valid(unborn), "a live slot without a generation")

    m := game.model()
    testing.expect(t, m.step != nil && m.action != nil && m.hold != nil && m.state_valid != nil)
}
