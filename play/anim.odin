package play

import "core:math"

// play/anim provides presentation clocks: small float values that you advance
// each frame and read to drive a tint, a scale or a rotation. They are plain float
// math with no engine calls. By convention they live in an entity's `view`
// scratch beside the play.Edge shadows, off the wire. There are four shapes
// (decay to 0, ramp to 1, free-run a phase, and advance only while active) plus
// pulse helpers that turn a phase into an oscillation.
//
// Because they are pure, unlike play/marker they would be safe in a host tick,
// but presentation belongs in the render path, so call them there.

// decay eases a clock toward 0 at `rate` per second and returns the new value.
// It suits a hit recoil or a flash: set it to a peak on the event and read it as
// it falls.
decay :: proc(t: ^f32, dt, rate: f32) -> f32 {
    t^ = max(t^ - dt * rate, 0)
    return t^
}

// ramp eases a clock toward 1 at `rate` per second. It suits a death topple or a
// reveal: set it to a small nonzero value and it climbs to 1 and stays there.
ramp :: proc(t: ^f32, dt, rate: f32) -> f32 {
    t^ = min(t^ + dt * rate, 1)
    return t^
}

// advance moves a clock upward at `rate` (a flicker or throb phase fed to pulse).
// It never resets itself; set it to zero when the effect ends.
advance :: proc(t: ^f32, dt, rate: f32) -> f32 {
    t^ += dt * rate
    return t^
}

// hold advances the clock while `on` and sets it to 0 otherwise. It suits a bob
// that runs only while moving and stops the moment movement stops.
hold :: proc(t: ^f32, dt, rate: f32, on: bool) -> f32 {
    t^ = on ? t^ + dt * rate : 0
    return t^
}

// pulse is sin(t) in [-1, 1]; pulse01 is the same value remapped to [0, 1] for a
// tint or a scale wobble. Both only read; feed them a phase advanced by `advance`
// or `hold`.
pulse :: proc(t: f32) -> f32 {
    return math.sin(t)
}

pulse01 :: proc(t: f32) -> f32 {
    return (math.sin(t) + 1) * 0.5
}
