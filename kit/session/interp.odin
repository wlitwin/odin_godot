package kit_session

// Adaptive interpolation delay: an opt-in controller for how far in the past
// remote entities render (session.interp_delay). See Session_Config.interp_adapt.
//
// Why it exists: interp_delay is one number, and one number cannot suit both a
// LAN and a 120 ms link. Interpolation is exact only while a stream's transit
// time plus jitter stays under interp_delay (see docs/kit/net.md). Tuned for a
// LAN, the delay is too short on a real link, and remote motion samples past
// the last packet (an overshoot the render clock cannot hide). Tuned for the
// worst link, it renders a LAN about 100 ms stale. Adapting avoids both.
//
// The controller is a pure function of (current delay, the link's raw need,
// dt). It carries no clock, no Session and no allocation: the session feeds it
// the worst active peer's need each tick and stores the result back into
// interp_delay, and this file's tests drive it with synthetic sequences. It is
// deliberately asymmetric:
//
//   - It grows promptly (GROW_RATE, straight at the target): headroom is
//     needed for correct interpolation. Over-delaying costs only a
//     smoothness penalty, as remote bodies briefly move at about 75% speed
//     while the buffer fills.
//   - It shrinks slowly (SHRINK_RATE, about 12 times slower) and with
//     hysteresis (only after the target has read better by SHRINK_DEADBAND for
//     SHRINK_HOLD continuous seconds, restarted by any growth). Shrinking into
//     a spike would cause the stall the delay exists to prevent, and the
//     one-way ratchet prevents oscillation.
//
// It tracks the same Clock_Sync rtt and jitter that the ping stat and the
// simulation lane's cold-start lead already read; there is no second estimator.

// Grow at this many seconds of delay per real second, straight toward the target.
GROW_RATE :: 0.25
// Shrink this slowly (per real second), about 12 times slower than GROW_RATE.
SHRINK_RATE :: 0.02
// The target must beat the current delay by this margin to count as "better"
// at all: noise inside the band is not a reason to shrink.
SHRINK_DEADBAND :: 0.010 // 10 ms
// ...and it must stay better for this many continuous seconds before a shrink
// begins. Any growth resets this to zero.
SHRINK_HOLD :: 5.0 // s
// Fixed headroom added to the raw need (rtt/2 + 2*jitter), so the target is
// always slightly above what the link strictly requires.
INTERP_MARGIN :: 0.010 // 10 ms

// The controller state. min and max are the clamp band (resolved from the
// config at *_start: min = the configured or default interp_delay, the floor
// that a set interp_delay still guarantees; max = the ceiling). delay is the
// live value the session reads. target and shrink_s are the controller's own state.
Interp_Adapt :: struct {
    min:      f64,
    max:      f64,
    delay:    f64, // the current interp_delay (what the session renders against)
    target:   f64, // last computed target (need + margin, clamped), for the netgraph and tests
    shrink_s: f64, // continuous seconds the target has read below delay minus the deadband
}

// interp_adapt_reset arms the controller at *_start. floor is the delay that a
// set interp_delay still guarantees (and the value adapting starts from);
// ceiling is the cap. Adapting begins at the floor and only grows with real link need.
interp_adapt_reset :: proc(a: ^Interp_Adapt, floor, ceiling: f64) {
    a^ = Interp_Adapt {
        min    = floor,
        max    = max(ceiling, floor), // a nonsense ceiling below the floor collapses to the floor
        delay  = floor,
        target = floor,
    }
}

// interp_adapt_update advances the controller by dt real seconds toward the
// link's raw need (want = max over active peers of rtt/2 + 2*jitter, before the
// margin). Returns the new delay (also stored in a.delay). It is pure: the same
// inputs give the same output, which the tests rely on.
interp_adapt_update :: proc(a: ^Interp_Adapt, want, dt: f64) -> f64 {
    if dt <= 0 {
        return a.delay
    }

    target := want + INTERP_MARGIN
    target = clamp(target, a.min, a.max)
    a.target = target

    cur := a.delay

    switch {
    case target > cur:
        // Grow: straight at the target, and restart the shrink countdown. A link
        // that worsens again mid-hold resets the whole 5-second countdown, by design.
        cur = min(cur + GROW_RATE * dt, target)
        a.shrink_s = 0
    case target < cur - SHRINK_DEADBAND:
        // The target reads better by more than the deadband: start (or continue)
        // the hysteresis countdown, and only shrink once it has held.
        a.shrink_s += dt

        if a.shrink_s >= SHRINK_HOLD {
            cur = max(cur - SHRINK_RATE * dt, target)
        }
    case:
        // Inside the deadband: neither grow nor commit to a shrink. Hold, and drop
        // any partial countdown, since the link is effectively where we render it.
        a.shrink_s = 0
    }

    a.delay = clamp(cur, a.min, a.max)
    return a.delay
}
