package replay_test
import "core:testing"
import r "godot:replay"

@(test)
control_capture_buffers_tick_edges_and_suppresses_held_buttons_across_gates :: proc(t: ^testing.T) {
    c: r.Control_Capture
    r.controls_capture(&c, 0, 1, 1)
    testing.expect(t, c.buttons.held == 0 && c.buttons.pressed == 1 && c.buttons.released == 1)
    r.controls_capture(&c, 0, 0, 0)
    testing.expect_value(t, c.buttons.pressed, u64(1))
    r.controls_consume(&c)
    testing.expect_value(t, c.buttons, r.Buttons{})
    r.controls_capture(&c, 1, 1, 0)
    r.controls_capture(&c, 1, 0, 0, {.Paused})
    testing.expect_value(t, c.buttons, r.Buttons{})
    r.controls_capture(&c, 1, 0, 0)
    testing.expect_value(t, c.buttons, r.Buttons{})
    r.controls_capture(&c, 0, 0, 1)
    testing.expect_value(t, c.buttons, r.Buttons{})
    r.controls_consume(&c)
    r.controls_capture(&c, 1, 1, 0)
    testing.expect(t, c.buttons.held == 1 && c.buttons.pressed == 1)
    r.controls_capture(&c, 1, 0, 0, {.Unfocused, .Menu})
    testing.expect(t, c.blocked)
    r.controls_capture(&c, 0, 0, 1, {.Menu})
    r.controls_capture(&c, 0, 0, 0)
    r.controls_capture(&c, 2, 2, 0)
    testing.expect(t, !c.blocked && c.buttons.held == 2 && c.buttons.pressed == 2)
}

@(test)
buttons_down_counts_a_tap_between_ticks_once :: proc(t: ^testing.T) {
    FIRE :: 2
    b: r.Buttons
    testing.expect(t, !r.buttons_down(b, FIRE))
    // Pressed and released within one render frame: held is already up.
    r.buttons_set(&b, 1 << FIRE)
    r.buttons_set(&b, 0)
    testing.expect(t, b.held == 0 && r.buttons_down(b, FIRE))
    testing.expect(t, !r.buttons_down(b, 0))
    r.buttons_consume(&b)
    testing.expect(t, !r.buttons_down(b, FIRE))
    // Held across ticks it stays down after each consume.
    r.buttons_set(&b, 1 << FIRE)
    r.buttons_consume(&b)
    testing.expect(t, r.buttons_down(b, FIRE))
}

@(test)
buttons_axis_cancels_opposites_and_stops_at_a_gate_until_release :: proc(t: ^testing.T) {
    LEFT, RIGHT, UP, DOWN :: 1, 2, 3, 4
    b := r.Buttons {
        held = 1 << RIGHT | 1 << UP,
    }
    testing.expect_value(t, r.buttons_axis(b, LEFT, RIGHT, UP, DOWN), [2]i8{1, -1})
    b.held = 1 << LEFT | 1 << RIGHT | 1 << DOWN
    testing.expect_value(t, r.buttons_axis(b, LEFT, RIGHT, UP, DOWN), [2]i8{0, 1})
    b.held = 1 << LEFT
    testing.expect_value(t, r.buttons_axis(b, LEFT, RIGHT, UP, DOWN), [2]i8{-1, 0})
    // Pressed alone is not a direction: only held buttons move.
    b = {
        pressed = 1 << RIGHT,
    }
    testing.expect_value(t, r.buttons_axis(b, LEFT, RIGHT, UP, DOWN), [2]i8{})

    // Right held through a pause stays still after it, while a direction
    // pressed after the pause moves at once.
    c: r.Control_Capture
    c_right, c_up := u64(1) << RIGHT, u64(1) << UP
    r.controls_capture(&c, c_right, c_right, 0)
    testing.expect_value(t, r.buttons_axis(c.buttons, LEFT, RIGHT, UP, DOWN), [2]i8{1, 0})
    r.controls_capture(&c, c_right, 0, 0, {.Paused})
    testing.expect_value(t, r.buttons_axis(c.buttons, LEFT, RIGHT, UP, DOWN), [2]i8{})
    r.controls_capture(&c, c_right, 0, 0)
    testing.expect_value(t, r.buttons_axis(c.buttons, LEFT, RIGHT, UP, DOWN), [2]i8{})
    r.controls_capture(&c, c_right | c_up, c_up, 0)
    testing.expect_value(t, r.buttons_axis(c.buttons, LEFT, RIGHT, UP, DOWN), [2]i8{0, -1})
    r.controls_capture(&c, c_up, 0, c_right)
    r.controls_capture(&c, c_right | c_up, c_right, 0)
    testing.expect_value(t, r.buttons_axis(c.buttons, LEFT, RIGHT, UP, DOWN), [2]i8{1, -1})
}
