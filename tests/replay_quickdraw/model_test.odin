package replay_quickdraw_test

import "core:testing"
import r "godot:replay"
import lobby "godot:replay/lobby"
import game "../../examples/replay_quickdraw/shared/duel"

// Quickdraw's validators are generated from its field tags and invariant hooks
// (replay_model.gen.odin); these are the values its rules accept and refuse.
@(test)
quickdraw_generated_controls_and_actions :: proc(t: ^testing.T) {
    testing.expect(
        t,
        game.control_valid({move = {-1, 1}, drone = {1, -1}, buttons = game.FIRE | game.DASH | game.LOB}),
    )
    testing.expect(t, !game.control_valid({move = {2, 0}}))
    testing.expect(t, !game.control_valid({drone = {0, -2}}))
    testing.expect(t, !game.control_valid({buttons = 8}))

    name, _ := lobby.name("Ada")
    testing.expect(t, game.action_valid({item = 1}))
    testing.expect(t, game.action_valid({start = true}))
    testing.expect(t, game.action_valid({name = name}))
    testing.expect(t, !game.action_valid({item = 2}))
    testing.expect(t, !game.action_valid({}))
    testing.expect(t, !game.action_valid({item = 1, start = true}))
    bad := name
    bad.length = lobby.NAME_BYTES + 1
    testing.expect(t, !game.action_valid({name = bad}))
}

@(test)
quickdraw_generated_state_validator :: proc(t: ^testing.T) {
    w := game.initial()
    testing.expect(t, game.state_valid(w))

    for hp in ([4]i32{-1, 0, 3, 4}) {
        x := w
        x.players[0].hp = hp
        testing.expect_value(t, game.state_valid(x), hp >= 0 && hp <= 3)
    }

    cooldowns := w
    cooldowns.players[1].dash_cd = game.DASH_CD
    cooldowns.players[1].fire_cd = game.FIRE_CD
    cooldowns.players[1].lob_cd = game.LOB_CD
    testing.expect(t, game.state_valid(cooldowns))
    cooldowns.players[1].lob_cd = game.LOB_CD + 1
    testing.expect(t, !game.state_valid(cooldowns))

    offset := w
    offset.spawn_offset = 2
    testing.expect(t, !game.state_valid(offset))

    unstarted := w
    unstarted.started = false
    testing.expect(t, !game.state_valid(unstarted), "an automatic match is always started")

    alive := w
    alive.players[2].initialized = true
    testing.expect(t, !game.state_valid(alive), "an initialized player has a life")
    alive.players[2].life = 1
    testing.expect(t, game.state_valid(alive))

    for life in ([4]u16{0, 1, game.LOB_LIFE, game.LOB_LIFE + 1}) {
        x := w
        _, ok := r.pool_insert(&x.bullets, game.Bullet{key = 1, life = life, owner = 0})
        testing.expect(t, ok)
        testing.expect_value(t, game.state_valid(x), life >= 1 && life <= game.LOB_LIFE)
    }

    for owner in ([3]r.Seat{r.NO_SEAT, game.SEATS - 1, game.SEATS}) {
        x := w
        _, _ = r.pool_insert(&x.bullets, game.Bullet{key = 1, life = 1, owner = owner})
        testing.expect_value(t, game.state_valid(x), owner == game.SEATS - 1)
    }

    unkeyed := w
    _, _ = r.pool_insert(&unkeyed.bullets, game.Bullet{life = 1})
    testing.expect(t, !game.state_valid(unkeyed), "a bullet has a key")

    named := w
    named.names[0].length = lobby.NAME_BYTES + 1
    testing.expect(t, !game.state_valid(named))

    m := game.model()
    testing.expect(t, m.step_view != nil && m.action != nil && m.event_owner != nil && m.reset_player != nil)
}
