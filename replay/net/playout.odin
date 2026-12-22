package replay_net

// Estimate extra interpolation headroom in source ticks. The caller owns
// the ordinary presentation delay and the allowed lag compensation budget.
// Use one clock per independent stream of complete frames. Reinitialize on
// a new session. No clock synchronization with the sender is required.
Playout :: struct {
    last_tick, last_us: u64,
    extra, jitter: f64,
    initialized: bool,
}

playout_observe :: proc(p: ^Playout, tick, arrival_us: u64, hz: int, limit: f64, cadence := 1) {
    if hz <= 0 || limit < 0 || cadence < 1 {return}
    if p.initialized {
        if tick <= p.last_tick || arrival_us < p.last_us {return}
        elapsed := f64(arrival_us - p.last_us) * 1e-6
        advance := f64(tick - p.last_tick)
        // A gap can be caused by a dropped frame or by a late one.
        // Allow ordinary polling phase error. Ignore a paused session.
        // Retain extra headroom when small, repeated delays never cross
        // the gap threshold. Ignore early arrivals in a burst.
        interval := elapsed * f64(hz)
        period := f64(cadence)
        excess := max(0, interval - period - .12)
        p.jitter += (min(limit, excess) - p.jitter)*.10
        if p.jitter < .001 {p.jitter = 0}
        gap := max(interval - period - .5, advance - period)
        p.extra = clamp(max(p.extra - elapsed * .4, gap, p.jitter * 2), 0, limit)
        if elapsed > 1 {p.extra, p.jitter = 0, 0}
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

// Outstanding local inputs measure delivery in simulation time, including
// server queuing. They also work before the first ping and in offline tests.
// Newly observed delay raises the budget immediately. Successful corrections
// bring it back down slowly. The caller provides absolute retention limits.
Delivery :: struct {
    acknowledged: u64,
    average, jitter, high: f64,
    ready: bool,
}

delivery_observe :: proc(d: ^Delivery, submitted, acknowledged: u64) {
    if acknowledged == 0 || acknowledged <= d.acknowledged || acknowledged > submitted {return}
    sample := f64(submitted - acknowledged + 1)
    if !d.ready {
        d.average, d.ready = sample, true
    }
    d.acknowledged = acknowledged
    d.jitter += (abs(sample-d.average)-d.jitter)*.125
    d.average += (sample-d.average)*.125
    d.high = max(sample, d.high-.125)
}

delivery_budget :: proc(d: ^Delivery, submitted: u64, minimum, ceiling: int) -> int {
    if minimum < 0 || ceiling < minimum {return 0}
    pending := f64(submitted - min(submitted, d.acknowledged))
    expected := max(d.high, pending, d.average + d.jitter*4)
    return clamp(int(min(f64(ceiling), expected + 6)), minimum, ceiling)
}
