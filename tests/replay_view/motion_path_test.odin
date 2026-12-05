package replay_view_test

import "core:testing"
import view "godot:replay/view"

@(test)
turns_and_lifetimes_are_render_keys :: proc(t: ^testing.T) {
    Key :: view.Motion_Key(2)
    // The straight line between snapshots misses a turn at tick 12.
    a := Key{10, {0, 0}, 7, true}
    b := Key{14, {0, 0}, 7, true}

    for tick in u64(10) ..= 14 {
        p := view.motion_path(a, b, tick, 0)
        view.motion_key(&p, Key{12, {4, 0}, 7, true})
        draw := view.motion_sample(p)
        testing.expect_value(t, draw.position.x, f32(4) - 2 * abs(f32(tick) - 12))
    }

    p := view.motion_path(a, b, 12, .5)
    view.motion_key(&p, Key{12, {4, 0}, 7, true})
    view.motion_key(&p, Key{13, {4, 0}, 7, false})
    testing.expect_value(t, view.motion_sample(p).position.x, f32(4))
    p = view.motion_path(a, b, 13, 0)
    view.motion_key(&p, Key{13, {4, 0}, 7, false})
    testing.expect(t, !view.motion_sample(p).visible)
    p = view.motion_path(a, Key{14, {20, 0}, 8, true}, 13, .9)
    testing.expect_value(t, view.motion_sample(p), a)
    p = view.motion_path(Key{10, {}, 0, false}, b, 10, .9)
    view.motion_key(&p, Key{11, {8, 0}, 7, true})
    testing.expect(t, !view.motion_sample(p).visible)
}
