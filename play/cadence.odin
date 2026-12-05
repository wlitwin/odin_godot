package play

// play/cadence holds two timers that take the per-frame `delta` directly. play/pace
// deadlines compare against a clock you already have (network tick, monotonic
// seconds); these two keep their own small state instead. They replace two shapes
// that every `_process` otherwise writes by hand:
//
//   * an `f32` accumulator that is added to, compared with a period, and reset
//     (spawn cadence, fire cooldown, drip timers), and
//   * a `bool` checked every frame to catch one first arrival (a replicated
//     field's first nonzero value, a one-shot scene reaction).
//
// Both are plain value state: struct fields in host or entity scratch, never wire
// state (the same rule as play/edge).

// every accumulates `dt` and returns true once per `period`, carrying the remainder
// so a long frame does not lose time (a frame of twice the period fires on this call
// and again on the next, instead of firing twice at once). For a recurring action:
//
//	if play.every(&self.spawn_acc, f32(delta), self.rate) { spawn_one(self) }
//
// Because the remainder carries over, this is a fixed-rate timer. For a cooldown
// that must not fire in a burst after a stall, use play.ready with a real clock
// (see the header of play/pace).
every :: proc "contextless" (acc: ^f32, dt, period: f32) -> bool {
    if period <= 0 {
        return false
    }

    acc^ += dt

    if acc^ < period {
        return false
    }

    acc^ -= period
    return true
}

// latch returns true exactly once: on the first call where `cond` is true. The
// stored bool remembers that it already fired, replacing a hand-written field and
// guard:
//
//	if play.latch(&self.painted, self.color != 0) { apply_team_color(self) }
latch :: proc "contextless" (fired: ^bool, cond: bool) -> bool {
    if fired^ || !cond {
        return false
    }

    fired^ = true
    return true
}
