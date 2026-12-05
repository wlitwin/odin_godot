package replay_godot_input

import gd "godot:godot"
import r "godot:replay"

// Samplers that read Input Map actions by name for one render frame. They keep
// no state of their own, so a game samples once per render frame and keeps the
// result outside its World.

// Records `action` as button `button` of `b`: held follows the device, and the
// pressed and released edges stay set until r.buttons_consume, so a tap that
// begins and ends between two ticks still reaches the next tick.
sample_button :: proc(b: ^r.Buttons, action: string, button: u8 = 0) {
    assert(button < 64)
    bit := u64(1) << button
    name := gd.new_string_name_odin(action)
    defer gd.free_string_name(name)
    input := gd.singleton_input()
    held := b.held &~ bit

    if gd.input_is_action_pressed(input, name, false) {
        held |= bit
    }

    r.buttons_set(b, held)

    // Both edges can arrive in one render frame; held alone would miss them.
    if gd.input_is_action_just_pressed(input, name, false) {
        b.pressed |= bit
    }

    if gd.input_is_action_just_released(input, name, false) {
        b.released |= bit
    }
}

// Records one render frame of `actions` in a capture, actions[i] as button i,
// with the capture's gates: while any gate is set nothing counts, and a
// control held through a gate counts again only after it is released. List
// the four directions of a move here and read them with r.buttons_axis when
// movement must stop at a pause or menu like the buttons do.
sample_controls :: proc(c: ^r.Control_Capture, actions: [$N]string, gates: r.Input_Gates = {}) where N <= 64 {
    held, pressed, released: u64
    input := gd.singleton_input()

    for action, i in actions {
        bit := u64(1) << u64(i)
        name := gd.new_string_name_odin(action)
        defer gd.free_string_name(name)

        if gd.input_is_action_pressed(input, name, false) {
            held |= bit
        }

        if gd.input_is_action_just_pressed(input, name, false) {
            pressed |= bit
        }

        if gd.input_is_action_just_released(input, name, false) {
            released |= bit
        }
    }

    r.controls_capture(c, held, pressed, released, gates)
}

// The direction two Input Map actions point this render frame: -1 while only
// `negative` is held, 1 while only `positive` is held, otherwise 0. The value is
// digital, so it is exact on every peer.
sample_axis :: proc(negative, positive: string) -> i8 {
    return i8(gd.is_action_pressed(positive)) - i8(gd.is_action_pressed(negative))
}

// The direction four Input Map actions point this render frame, one sample_axis
// per axis: x from left and right, y from up and down (Godot's y grows down).
sample_move :: proc(left, right, up, down: string) -> [2]i8 {
    return {sample_axis(left, right), sample_axis(up, down)}
}
