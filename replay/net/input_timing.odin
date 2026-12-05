package replay_net

// Future input ticks the clock discipline keeps in reserve at the authority.
@(private)
INPUT_ARRIVAL_RESERVE :: 3

// Clock rate while recovering a measured input deficit: one extra tick per tick.
@(private)
INPUT_CATCHUP_SCALE :: 2.0

// Runtime observations only: no timing estimates or local clock values enter a
// gameplay frame, checkpoint, action schedule or protocol contract.
@(private)
Input_Sent :: struct {
    tick, at_ms: u64,
    valid:       bool,
}

@(private)
Input_Timing :: struct {
    last_echo, window_at, peak_ms, previous_peak_ms, turnaround_ms: u64,
    samples:                                                        u32,
    arrival_lead:                                                   f64,
    // Extra ticks still to step to restore the arrival reserve, and the last
    // input tick sampled before the prediction last moved other than one tick
    // per step (a finished catch-up, a rebuild from a snapshot, a pump gap).
    // Reports about that input or older ones describe a superseded position.
    catchup:                                                        f64,
    catching:                                                       bool,
    settled_tick:                                                   u64,
}

@(private)
client_timing_reset :: proc(c: ^Client($S, $C, $A, $E, $N)) {
    for &sent in c.input_sent {
        sent = {}
    }

    c.input_timing = {}
    c.clock_scale = 1
}

@(private)
client_note_input_sent :: proc(c: ^Client($S, $C, $A, $E, $N), tick: u64) {
    slot := &c.input_sent[tick % u64(len(c.input_sent))]

    // Keep the first successful transport submission when a window repeats a tick.
    if !slot.valid || slot.tick != tick {
        slot^ = {tick, c.now, true}
    }
}

@(private)
client_input_feedback :: proc(c: ^Client($S, $C, $A, $E, $N), newest, truth_tick: u64) {
    if c.spectator || c.model.control_timing == .Latest_Observation {
        c.clock_scale = 1
        return
    }

    if newest == 0 {
        // Before the authority has received any input there is no echo to
        // calibrate against. Gently build lead within the configured future
        // bound; existing action/input timestamps remain unchanged.
        depth := c.timeline.head >= truth_tick ? c.timeline.head - truth_tick : 0
        limit := u64(min(c.cfg.max_future - 2, c.cfg.max_prediction - 2))
        c.clock_scale = depth < limit ? 1.1 : 1
        return
    }

    timing := &c.input_timing
    margin :=
        newest >= truth_tick ? f64(min(newest - truth_tick, u64(c.cfg.max_future))) : -f64(min(truth_tick - newest, u64(c.cfg.max_future)))
    timing.arrival_lead = margin
    sent := c.input_sent[newest % u64(len(c.input_sent))]
    echoed := sent.valid && sent.tick == newest && sent.at_ms <= c.now
    turnaround := echoed ? c.now - sent.at_ms : 0
    usual := max(timing.peak_ms, timing.previous_peak_ms)

    // Preserve gentle discipline around the arrival reserve. Large oversupply
    // gets bounded faster slew, without retiming queued inputs.
    if margin > 7 {
        c.clock_scale = 0.9
    } else if margin < 0 {
        if timing.catching {
            // client_input_catchup sets the rate until the deficit is stepped.
        } else if !echoed {
            // No send record ties this report to a sampled input; recover gently.
            c.clock_scale = 1.1
        } else if newest <= timing.settled_tick || (usual != 0 && turnaround > usual) {
            // The input was sampled before the prediction last moved, or the
            // newer inputs have not arrived (lost, or slower than recent
            // turnarounds). Stepping faster cannot help until a report about
            // a current input arrives.
            c.clock_scale = 1
        } else {
            // The authority reports how late a current input arrived. Step that
            // deficit plus the reserve once; later reports of inputs sent
            // before it is stepped cannot show it and must not repeat it.
            timing.catchup = min(f64(INPUT_ARRIVAL_RESERVE) - margin, f64(c.cfg.max_future))
            timing.catching = true
        }
    } else {
        c.clock_scale = clamp(1 + (f64(INPUT_ARRIVAL_RESERVE) - margin) * 0.005, 0.98, 1.02)
    }

    // Prediction depth already at the window: running faster only stalls on
    // capacity and drops this client's controls, making its inputs later still.
    // Hold the rate until confirmation catches up.
    if c.timeline.head - c.timeline.confirmed + 2 >= u64(c.cfg.max_prediction) {
        c.clock_scale = min(c.clock_scale, 1)
    }

    if newest <= timing.last_echo {
        return
    }

    timing.last_echo = newest

    if !echoed || turnaround > c.cfg.timeout_ms {
        c.stats.timing_rejected += 1
        return
    }

    sample := turnaround

    if timing.samples == 0 {
        timing.window_at = c.now
    }

    if c.now - timing.window_at >= 1000 {
        timing.previous_peak_ms = c.now - timing.window_at >= 2000 ? 0 : timing.peak_ms
        timing.peak_ms = 0
        timing.window_at = c.now
    }

    timing.peak_ms = max(timing.peak_ms, sample)
    timing.turnaround_ms = sample
    timing.samples = min(timing.samples, max(u32) - 1) + 1
    c.stats.timing_samples += 1

    if timing.samples < 3 {
        return
    }

    // The rolling peak includes transport/application queueing and snapshot
    // cadence; four ticks provide reserve beyond that recent turnaround sample.
    peak := max(timing.peak_ms, timing.previous_peak_ms)
    measured := u32((peak * u64(c.cfg.hz) + 999) / 1000) + 4
    lead := clamp(max(measured, c.cfg.lead), c.cfg.lead, min(c.cfg.max_future - 2, c.cfg.max_prediction - 2))

    if lead != c.lead_ticks {
        c.lead_ticks = lead
        c.stats.lead_updates += 1
    }
}

// Run at INPUT_CATCHUP_SCALE while a measured deficit remains, unless the
// prediction window is nearly full. client_input_stepped spends the deficit.
@(private)
client_input_catchup :: proc(c: ^Client($S, $C, $A, $E, $N)) {
    if !c.input_timing.catching {
        return
    }

    c.clock_scale = c.timeline.head - c.timeline.confirmed + 2 >= u64(c.cfg.max_prediction) ? 1 : INPUT_CATCHUP_SCALE
}

// Count a predicted step toward a catch-up. At clock scale s each step stands
// for 1/s of a tick of local time, so it gains 1 - 1/s ticks. Counting steps,
// not elapsed local time, adds exactly the measured deficit however the caller
// paces its frames.
@(private)
client_input_stepped :: proc(c: ^Client($S, $C, $A, $E, $N), tick: u64) {
    timing := &c.input_timing

    if !timing.catching || c.clock_scale <= 1 {
        return
    }

    timing.catchup -= 1 - 1 / c.clock_scale

    if timing.catchup <= 1e-9 {
        timing.catchup, timing.catching = 0, false
        timing.settled_tick = max(timing.settled_tick, tick)
        c.clock_scale = 1
        c.stats.input_catchups += 1
    }
}

// The prediction moved without stepping its inputs one tick at a time. Reports
// about inputs sampled up to `tick` describe the old position.
@(private)
client_input_settle :: proc(c: ^Client($S, $C, $A, $E, $N), tick: u64) {
    timing := &c.input_timing
    timing.settled_tick = max(timing.settled_tick, tick)

    if timing.catching {
        timing.catchup, timing.catching = 0, false
        c.clock_scale = 1
    }
}
