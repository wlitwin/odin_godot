package kit_sim

// tick holds the fixed simulation tick and the adaptive lead controller.
//
// Unlike knet.Ticker (which paces the wire under frame-rate gameplay), this ticker
// paces the simulation itself: every tick it produces is a call into the tick
// procedures, on the server and speculatively on clients. Two additions justify a
// separate type:
//
//   * Timescale. A client must keep its simulation a lead ahead of the server's, so
//     that its input for tick T arrives just before the server simulates T. Latency
//     drifts, and the lead must follow. Dropping or bursting whole ticks to adjust
//     would make every predicted entity jump, so the clock bends instead: the
//     accumulator consumes frame time scaled by up to SCALE_NUDGE_MAX (2%, below what
//     a player perceives, about 1.2 ticks per second of correction at 60 Hz), and the
//     lead converges over a second or two. Past LEAD_DEEP_TICKS of error the fine bend
//     is no longer enough and a ladder takes over: going forward, a jump (the head may
//     skip ticks); going back, a coarse bend (the head may not rewind). Both steps are
//     in the ingest procedure of lane.odin, where the error is measured.
//   * A catch-up cap measured in ticks behind, not ticks per frame. A stalled client
//     (window drag, tab switch) must fast-forward back to server pace, which is
//     resimulation-style work that the reconcile step already bounds, but a stall of
//     several seconds resumes from now instead of replaying the gap: past
//     MAX_CATCHUP_TICKS the backlog is dropped and the session re-anchors.
//
// The control loop uses the input-ack echo in the batch header: the client measures
// how far its inputs ran ahead of the server's simulation (input_ack minus the batch
// tick, in lane.odin's ingest) and lead_control turns the error into a timescale.
// knet.Clock_Sync provides the cold-start estimate before the first batch arrives.

import knet "godot:kit/net"

// The clock never bends more than this, so corrections stay below what a player perceives.
SCALE_NUDGE_MAX :: 0.02

// The bend for the deep step, used for a surplus too big to absorb gradually. 25% at
// 60 Hz sheds about 15 ticks a second, so a 30-tick surplus is gone in about two
// seconds, where the 2% fine bend would take half a minute. Every surplus tick is
// input latency, and while a deep surplus lasts every lane_rewound query clamps to the
// authority's envelope, so lag compensation judges shots against an old world.
SCALE_NUDGE_DEEP :: 0.25

// The error at which gradual bending is no longer enough. Both deep steps share this
// threshold, so they hand off to the fine bend at the same place and cannot work
// against each other.
//
// The two directions are asymmetric. A deep deficit (the client is behind) jumps the
// head forward: skipped ticks are never simulated or recorded, and the server holds
// the last input through the gap. A deep surplus (the client is needlessly far ahead,
// with inputs pooling on the server) cannot be jumped the other way: those ticks are
// already simulated and their inputs already sent under those numbers, so rewinding
// the head would reissue a tick the server has answered and corrupt a record indexed
// by tick. The head only ever moves forward, so the only way to shed a surplus is to
// run slowly.
//
// The cold start lands near its target and not in a surplus: until the first ack the
// probe runs the head at double pace for about a round trip, and an ack of an input
// stamped before the last probe or jump never triggers another jump (lane.odin's
// ingest). A surplus comes from a round trip that shrinks after the lead was built for
// a longer one, or from an authority that fell behind (a hitch drops its backlog while
// clients keep time). When the surplus is past the authority's lead_max the client's
// inputs are refused, but the authority still acknowledges them, so this step sees the
// surplus and sheds it while the inputs keep flowing.
//
// Holding the head still to let the server catch up does not work: a stalled client
// stops sending inputs, the server's buffer drains, and this same controller reads the
// drained buffer as a deficit and jumps forward, so the lead oscillates. The
// correction must keep the input stream continuous, which is why it is a bend and
// never a stall.
LEAD_DEEP_TICKS :: 8.0

// A frame owing more ticks than this drops its backlog (sim_ticker_advance returns at
// most this many). At 60 Hz a stall of half a second fast-forwards; beyond that the
// session re-anchors instead of replaying a dead gap.
MAX_CATCHUP_TICKS :: 32

Sim_Ticker :: struct {
    dt:    f64, // seconds per tick: the fixed dt that tick procedures implicitly step
    acc:   f64,
    tick:  u64, // ticks simulated so far (the client's predicted tick head)
    scale: f64, // timescale: 1.0 nominal, bent by lead_control within ±SCALE_NUDGE_MAX
}

sim_ticker_make :: proc(hz := DEFAULT_SIM_HZ) -> Sim_Ticker {
    assert(hz > 0)
    return Sim_Ticker{dt = 1.0 / f64(hz), scale = 1.0}
}

// Feed a frame's elapsed time; returns how many simulation ticks to run this frame.
// Time flows through the scale, so a bent clock accumulates faster or slower wall
// time per tick. The whole timescale mechanism is this one multiplication.
sim_ticker_advance :: proc(t: ^Sim_Ticker, frame_dt: f64) -> int {
    t.acc += frame_dt * t.scale
    n := 0

    for t.acc >= t.dt && n < MAX_CATCHUP_TICKS {
        t.acc -= t.dt
        t.tick += 1
        n += 1
    }

    if n == MAX_CATCHUP_TICKS {
        t.acc = 0 // stall backlog dropped; the session re-anchors the lead
    }

    return n
}

// The lead: how many ticks ahead of the server a client runs.

// Cold-start estimate from the clock sync, before any margin feedback exists: one way
// of transit for the input (rtt/2), a jitter allowance (the quality number: a
// wobbling link needs more headroom than a slow steady one), and `slack` ticks of
// de-jitter buffer on the server side. It rounds up: arriving a fraction early is a
// buffer, arriving a fraction late is a held input. The lane's anchor is seeded from
// this (slack = its margin) as soon as the first snapshot arrives; lead_control
// adjusts from there.
lead_target :: proc(clock: ^knet.Clock_Sync, dt: f64, jitter_mult := 2.0, slack_ticks := 1) -> int {
    seconds := clock.rtt / 2 + clock.jitter * jitter_mult
    ticks := int((seconds + dt - 1e-9) / dt) // ceil in tick units
    return max(ticks, 1) + slack_ticks
}

// Bend the clock toward closing `error_ticks`:
//
//   error > 0  means the client is behind where it should be (the server's margin is
//              shrinking, inputs arriving late): run fast.
//   error < 0  means wasted latency (inputs pooling on the server): run slow.
//
// It is proportional with saturation: the full nudge applies from |error| >= 2 ticks
// and tapers linearly inside that, so small steady errors fade without oscillation and
// the scale returns to 1.0 as the error disappears. Call it once per margin update (or
// per frame; it gives the same result for the same error). The session glue computes
// error as target_lead minus measured_margin.
lead_control :: proc(t: ^Sim_Ticker, error_ticks: f64, nudge := SCALE_NUDGE_MAX) {
    p := clamp(error_ticks / 2.0, -1.0, 1.0)
    t.scale = 1.0 + p * nudge
}
