package replay_perception_test

import "core:testing"
import sense "godot:replay/perception"

@(test)
continuous_exposure :: proc(t: ^testing.T) {
    tr: sense.Track
    s := sense.Sample {
        key      = 3,
        position = {2, 0, 0},
    }

    for tick in 1 ..= 8 {
        sense.observe(&tr, tick, s, 3, 7, 60)
        sense.observe(&tr, tick, s, 0, 0, 60)
        testing.expect(t, sense.recognized(&tr) == (tick >= 4) && sense.ready(&tr) == (tick >= 8))
    }

    copy := tr
    s.position.x += .1
    sense.observe(&copy, 9, s, 3, 7, 60)
    sense.observe(&tr, 9, s, 3, 7, 60)
    testing.expect(t, copy == tr && tr.velocity.x > 0)
    sense.observe(&tr, 10, {}, 3, 7, 60)
    testing.expect(t, !sense.recognized(&tr) && !sense.ready(&tr) && tr.velocity == sense.Point{})
    sense.observe(&tr, 11, s, 3, 7, 60)
    sense.observe(&tr, 14, s, 3, 7, 60)
    testing.expect(t, !sense.recognized(&tr) && tr.since == 14)
    s.key = 1
    sense.observe(&tr, 15, s, 3, 7, 60)
    testing.expect(t, tr.since == 15 && tr.velocity == sense.Point{})
}

@(test)
noise_and_turning :: proc(t: ^testing.T) {
    hint: sense.Cue
    sense.suggest(&hint, 10, {0, 0, 1}, 1, 4, 20)
    sense.suggest(&hint, 11, {0, 0, 2}, 1, 4, 20)
    testing.expect(t, !sense.audible(&hint, 13) && sense.audible(&hint, 14) && hint.point.z == 1)
    sense.suggest(&hint, 15, {0, 0, 3}, 2, 2, 7)
    testing.expect(t, !sense.audible(&hint, 16) && sense.audible(&hint, 17) && !sense.audible(&hint, 22) && hint.point.z == 3)
    rate, yaw := f32(0), f32(0)

    for i in 0 ..< 96 {
        prev := rate
        yaw += sense.turn(&rate, (i < 11 ? f32(2) : -1) - yaw, .067, .009)
        testing.expect(t, abs(rate - prev) < .00901 && abs(rate) <= .067)
    }

    testing.expect(t, abs(yaw + 1) < .0001)
}
