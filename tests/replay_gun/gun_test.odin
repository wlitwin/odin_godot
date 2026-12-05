package replay_gun_test

import "core:testing"
import "core:reflect"
import play "godot:replay/play"

@(test)
last_dud_clears_before_empty_starts_reload :: proc(t: ^testing.T) {
    d := play.Gun_Def{1, 3, 1000, 2}
    g: play.Gun_State
    testing.expect_value(t, play.gun_equip(&g, d), play.Gun_Error.None)
    testing.expect_value(t, play.gun_pull(&g, d).pull, play.Gun_Pull.Jammed)
    testing.expect_value(t, g.ammo, u16(0))
    testing.expect_value(t, g.spent, u32(1))

    for _ in 0 ..< 5 {
        play.gun_tick(&g, d)
    }

    testing.expect_value(t, g.mode, play.Gun_Mode.Jammed)
    testing.expect_value(t, play.gun_pull(&g, d).pull, play.Gun_Pull.Clear_Tap)
    testing.expect_value(t, play.gun_pull(&g, d).pull, play.Gun_Pull.Cleared)
    testing.expect_value(t, play.gun_pull(&g, d).pull, play.Gun_Pull.Empty)

    for _ in 0 ..< 2 {
        play.gun_tick(&g, d)
        testing.expect_value(t, play.gun_pull(&g, d).pull, play.Gun_Pull.Held)
    }

    play.gun_tick(&g, d)
    testing.expect_value(t, g.ammo, u16(1))
    testing.expect_value(t, g.mode, play.Gun_Mode.Ready)
}

@(test)
last_live_round_reloads_and_saved_state_continues :: proc(t: ^testing.T) {
    d := play.Gun_Def{3, 4, 0, 3}
    g: play.Gun_State
    play.gun_equip(&g, d, 42)

    for _ in 0 ..< 3 {
        testing.expect_value(t, play.gun_pull(&g, d).pull, play.Gun_Pull.Fired)
    }

    testing.expect_value(t, g.mode, play.Gun_Mode.Reloading)
    play.gun_tick(&g, d)
    resumed := g

    for _ in 0 ..< 40 {
        play.gun_tick(&g, d)
        play.gun_tick(&resumed, d)
        testing.expect(t, reflect.equal(play.gun_pull(&g, d), play.gun_pull(&resumed, d)))
        testing.expect(t, reflect.equal(g, resumed) && play.gun_valid(g, d))
    }
}

@(test)
invalid_and_exhausted_transitions_preserve_state :: proc(t: ^testing.T) {
    d := play.Gun_Def{1, 3, 0, 2}
    g: play.Gun_State
    play.gun_equip(&g, d)
    g.spent = max(u32)
    before := g
    testing.expect_value(t, play.gun_pull(&g, d).error, play.Gun_Error.Exhausted)
    testing.expect(t, reflect.equal(g, before))
    g.mode = .Jammed
    before = g
    testing.expect_value(t, play.gun_pull(&g, d).error, play.Gun_Error.Invalid)
    testing.expect_value(t, play.gun_tick(&g, d), play.Gun_Error.Invalid)
    testing.expect_value(t, play.gun_equip(&g, play.Gun_Def{}), play.Gun_Error.Invalid)
    testing.expect(t, reflect.equal(g, before))
}
