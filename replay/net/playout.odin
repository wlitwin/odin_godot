package replay_net

// Estimate extra interpolation headroom in source ticks. The caller owns
// the ordinary presentation delay and the allowed lag compensation budget.
// Use one clock per independent stream of complete frames. Reinitialize on
// a new session. No clock synchronization with the sender is required.
Playout :: struct {
    last_tick, last_us: u64,
    extra: f64,
    initialized: bool,
}

playout_observe :: proc(p: ^Playout, tick, arrival_us: u64, hz: int, limit: f64) {
    if hz <= 0 || limit < 0 {return}
    if p.initialized {
        if tick <= p.last_tick || arrival_us < p.last_us {return}
        elapsed := f64(arrival_us - p.last_us) * 1e-6
        advance := f64(tick - p.last_tick)
        // A gap can be caused by a dropped frame or by a late one.
        // Allow ordinary polling phase error. Ignore a paused session.
        gap := max(elapsed * f64(hz) - 1.5, advance - 1)
        p.extra = elapsed > 1 ? 0 : clamp(max(p.extra - elapsed * .4, gap), 0, limit)
    }
    p.last_tick, p.last_us, p.initialized = tick, arrival_us, true
}

// Adjust playback speed gradually. A large interruption re-primes the
// buffer. Stale arrivals cannot move an already presented clock backwards.
playout_cursor :: proc(newest, current, step, delay, reset_gap: f64) -> f64 {
    lag := newest - current
    if lag <= 0 || step <= 0 {return current}
    if lag > max(reset_gap, delay) {return newest - delay}
    return min(newest, current + step * clamp(1 + (lag - delay) * .018, .92, 1.08))
}
