// Tick-owned observation and response. The caller supplies sensory evidence,
// never a pointer to a scene, clock or target. A zero value is ready to use.
package perception

import "core:math"

Point :: [3]f32

Sample :: struct {
    key:      i32, // positive identity, zero for no current sight
    point:    Point, // visible point, e.g. the exposed part of a character
    position: Point, // observed reference position for measuring motion
}

Track :: struct {
    sample:      Sample,
    velocity:    Point,
    since, last: i32,
    recognize, respond: i32,
}

// Call once per simulation tick, including an empty sample on occlusion.
// Repeated observations in the same tick cannot accelerate recognition.
// A gap, contact change or loss requires fresh evidence. Delays are latched
// on first sight so changing range cannot move the deadline every frame.
observe :: proc(track: ^Track, tick: int, sample: Sample, recognition, response: int, hz: int) {
    if sample.key <= 0 {
        track^ = {}
        return
    }

    now := i32(tick)

    if sample.key != track.sample.key || now < track.last || now > track.last + 1 {
        track^ = {
            sample    = sample,
            since     = now,
            last      = now,
            recognize = now + i32(max(0, recognition)),
            respond   = now + i32(max(0, recognition, response)),
        }
        return
    }

    if now > track.last {
        measured := (sample.position - track.sample.position) * f32(hz)
        track.velocity += (measured - track.velocity) * .28
    }

    track.sample, track.last = sample, now
}

recognized :: proc(track: ^Track) -> bool {
    return track.sample.key > 0 && track.last >= track.recognize
}

ready :: proc(track: ^Track) -> bool {
    return recognized(track) && track.last >= track.respond
}

// Position-only stimuli, deliberately without an entity ID. A continuous
// noise can neither push its own deadline forward nor drag a listener's
// attention around every tick. A more salient event can interrupt it.
Cue :: struct {
    point:           Point,
    notice, expires: i32,
    priority:        u8,
}

suggest :: proc(c: ^Cue, tick: int, point: Point, priority: u8, latency, lifetime: int) {
    if lifetime <= latency || priority == 0 {
        return
    }

    if i32(tick) < c.expires && priority <= c.priority {
        return
    }

    c^ = {point, i32(tick + latency), i32(tick + lifetime), priority}
}

audible :: proc(c: ^Cue, tick: int) -> bool {
    return c.priority > 0 && tick >= int(c.notice) && tick < int(c.expires)
}

// Eased angular servo. Supply a signed angular error (shortest arc for
// yaw), speed in radians/tick and acceleration in radians/tick squared.
// The braking distance and a soft approach prevent oscillation.
turn :: proc(rate: ^f32, error, speed, acceleration: f32) -> f32 {
    limit := min(speed, math.sqrt(2 * acceleration * abs(error)))
    want := clamp(error * .27, -limit, limit)
    rate^ += clamp(want - rate^, -acceleration, acceleration)
    return rate^
}
