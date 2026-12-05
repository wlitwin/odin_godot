package replay_net_test

import "core:fmt"
import "core:slice"
import "core:testing"
import r "godot:replay"
import net "godot:replay/net"
import transport "godot:replay/transport"
import view "godot:replay/view"

Catchup_Report :: struct {
    late_ticks, recovered_after, max_margin, resyncs: int,
    min_scale, max_scale:                             f64,
}

// Run the authority and every client on a 60 Hz wall clock. The first client
// stops (no pump, no step) for `paused` ticks, then resumes with one long
// frame, as a descheduled process does. Its fixed-step clock steps at most
// eight ticks for that frame and drops the rest, so it resumes behind the
// authority. Count authority ticks that run without that player's own input.
catchup_run :: proc(t: ^testing.T, latency: u32, paused: u64) -> (report: Catchup_Report) {
    f: Fixture
    fixture_init(&f, {latency_ticks = latency, retry_ticks = 3})
    defer fixture_destroy(&f)
    clocks: [3]r.Clock

    for &clock in clocks {
        r.clock_init(&clock, 60)
    }

    c := &f.clients[0]
    stopped_until := u64(0)
    stopped_from := u64(max(u64))
    frame_ms := [3]u64{}
    report.min_scale, report.max_scale = 10, 0
    report.recovered_after = -1

    for tick in 0 ..< u64(900) {
        if tick == 400 {
            stopped_from, stopped_until = f.clock, f.clock + paused
        }

        assert(transport.memory_advance(&f.network, f.clock))
        now := f.clock * 1000 / 60
        assert(net.server_pump(&f.server, now) == .None)

        for &client, i in f.clients {
            if i == 0 && f.clock >= stopped_from && f.clock < stopped_until {
                continue
            }

            dt := frame_ms[i] == 0 ? f64(1) / 60 : f64(now - frame_ms[i]) / 1000
            frame_ms[i] = now
            catchups := client.stats.snapshot_catchups
            assert(net.client_pump(&client, now) == .None)

            if client.stats.snapshot_catchups != catchups {
                r.clock_init(&clocks[i], 60)
                dt = 0
            }

            count, ok := r.clock_add(&clocks[i], dt * client.clock_scale)
            assert(ok)

            for _ in 0 ..< count {
                if client.phase == .Running && !client.spectator {
                    err := net.client_step(&client, Control{move = 1})
                    assert(err == .None || err == .Capacity)
                }

                r.clock_consume(&clocks[i])
            }

            changes: [512]view.Change(net.Net_Event(Event))

            for view.drain(&client.journal, changes[:]) > 0 {}
        }

        if f.clock >= stopped_until && stopped_until != 0 {
            report.min_scale = min(report.min_scale, c.clock_scale)
            report.max_scale = max(report.max_scale, c.clock_scale)
        }

        // Does the authority hold this player's own input for the tick it runs next?
        due := f.server.timeline.head + 1
        present := true

        for peer, index in f.server.peers {
            if peer.seat == 1 && peer.phase == .Running {
                slot := f.server.inputs[index * f.server.cfg.history + int(due % u64(f.server.cfg.history))]
                present = slot.tick == due
            }
        }

        if stopped_until != 0 && f.clock >= stopped_until {
            if !present {
                report.late_ticks += 1
                report.recovered_after = -1
            } else if report.recovered_after < 0 {
                report.recovered_after = int(f.clock - stopped_until)
            }

            if f.clock > stopped_until + 300 {
                report.max_margin = max(report.max_margin, int(c.input_timing.arrival_lead))
            }
        }

        assert(net.server_step(&f.server) == .None)
        f.clock += 1
    }

    report.resyncs = int(c.stats.resyncs)
    testing.expect_value(t, c.phase, net.Phase.Running)
    return
}

@(test)
stalled_client_inputs_recover_in_bounded_time :: proc(t: ^testing.T) {
    latency := u32(7)
    // Input turnaround: the input travels to the authority, and a snapshot
    // reporting it travels back on the snapshot cadence.
    turnaround := 2 * int(latency) + int(net.DEFAULT_CONFIG.snapshot_every)

    for paused in ([]u64{12, 16, 20, 30, 45}) {
        report := catchup_run(t, latency, paused)
        // The resumed frame steps at most eight ticks; the rest is dropped time.
        dropped := max(int(paused) - 8, 0)
        // One report of how late the inputs arrive, then the deficit and the
        // three-tick reserve are stepped at twice the tick rate.
        bound := turnaround + dropped + 3 + 4
        testing.expectf(t, report.late_ticks <= bound, "paused=%d late=%d bound=%d", paused, report.late_ticks, bound)
        testing.expectf(t, report.recovered_after == report.late_ticks, "paused=%d late again after recovery", paused)
        testing.expectf(t, report.max_margin <= 7, "paused=%d overshoot margin=%d", paused, report.max_margin)
        testing.expect(t, report.max_scale <= 2 && report.min_scale >= 0.9)
        testing.expect_value(t, report.resyncs, 0)
        fmt.printf(
            "INPUT_CATCHUP paused=%d late=%d bound=%d max_margin=%d scale=[%.3f,%.3f]\n",
            paused,
            report.late_ticks,
            bound,
            report.max_margin,
            report.min_scale,
            report.max_scale,
        )
    }
}

// Drops every unreliable packet the client sends while `dropping` is set, as
// ENet's packet throttle does at zero: inputs, snapshot acknowledgements and
// heartbeats.
Input_Blackout :: struct {
    base:     transport.Transport,
    dropping: bool,
    dropped:  int,
}

input_blackout_wire :: proc(b: ^Input_Blackout) -> transport.Transport {
    return {
        user = b,
        send = proc(
            user: rawptr,
            to: transport.Peer_Id,
            channel: transport.Channel,
            bytes: []u8,
        ) -> transport.Send_Result {
            b := cast(^Input_Blackout)user

            if b.dropping && channel == .Unreliable {
                b.dropped += 1
                return .Sent
            }

            return transport.send(&b.base, to, channel, bytes)
        },
        receive = proc(user: rawptr, out: []u8) -> transport.Received {
            return transport.receive(&(cast(^Input_Blackout)user).base, out)
        },
        poll = proc(user: rawptr) {
            transport.poll(&(cast(^Input_Blackout)user).base)
        },
        status = proc(user: rawptr) -> transport.Status {
            return transport.status(&(cast(^Input_Blackout)user).base)
        },
        connected = proc(user: rawptr, id: transport.Peer_Id) -> bool {
            return transport.peer_connected(&(cast(^Input_Blackout)user).base, id)
        },
    }
}

// Lost inputs are not late inputs. While every unreliable packet from the
// client is dropped, the authority's latest report names an old input whose
// turnaround keeps growing. The client must not take that for a deficit and
// step ahead: once delivery resumes it would send far too early.
@(test)
lost_inputs_do_not_start_a_catch_up :: proc(t: ^testing.T) {
    for lost in ([]int{10, 20, 40}) {
        f: Fixture
        fixture_init(&f, {latency_ticks = 7, retry_ticks = 3})
        clocks: [3]r.Clock

        for &clock in clocks {
            r.clock_init(&clock, 60)
        }

        for _ in 0 ..< 300 {
            timed_step(&f, &clocks, true)
        }

        c := &f.clients[0]
        b := Input_Blackout {
            base     = c.wire,
            dropping = true,
        }
        c.wire = input_blackout_wire(&b)

        for _ in 0 ..< lost {
            timed_step(&f, &clocks, true)
        }

        b.dropping = false
        max_margin, max_scale := f64(-100), f64(0)

        for _ in 0 ..< 400 {
            timed_step(&f, &clocks, true)
            max_margin = max(max_margin, c.input_timing.arrival_lead)
            max_scale = max(max_scale, c.clock_scale)
        }

        testing.expect(t, b.dropped > 0)
        testing.expect_value(t, c.stats.input_catchups, u64(0))
        testing.expectf(
            t,
            max_margin <= 7 && max_scale <= 1.1,
            "lost=%d margin=%.0f scale=%.2f",
            lost,
            max_margin,
            max_scale,
        )
        testing.expect(t, c.input_timing.arrival_lead >= 0 && c.input_timing.arrival_lead <= 7)
        testing.expect_value(t, c.stats.resyncs, u64(0))
        fmt.printf(
            "INPUT_LOSS lost=%d max_margin=%.0f max_scale=%.2f final_margin=%.0f\n",
            lost,
            max_margin,
            max_scale,
            c.input_timing.arrival_lead,
        )
        fixture_destroy(&f)
    }
}

// One frame on a compressed local clock, as a probe that drives the Session from
// a single engine callback does: the first client's pump time advances `pump_ms`
// while its fixed-step clock advances `dt`. The authority and the other clients
// keep their ordinary 60 Hz schedule. Returns the ticks the first client stepped.
compressed_frame :: proc(f: ^Fixture, clocks: ^[3]r.Clock, wall: ^u64, pump_ms: u64, dt: f64) -> (steps: int) {
    assert(transport.memory_advance(&f.network, f.clock))
    now := f.clock * 1000 / 60
    assert(net.server_pump(&f.server, now) == .None)
    wall^ += pump_ms

    for &client, i in f.clients {
        catchups := client.stats.snapshot_catchups
        assert(net.client_pump(&client, i == 0 ? wall^ : now) == .None)

        if client.stats.snapshot_catchups != catchups {
            r.clock_init(&clocks[i], 60)
        }
    }

    assert(net.server_step(&f.server) == .None)

    for &client, i in f.clients {
        count, ok := r.clock_add(&clocks[i], (i == 0 ? dt : f64(1) / 60) * client.clock_scale)
        assert(ok)

        for _ in 0 ..< count {
            if client.phase == .Running && !client.spectator {
                head := client.timeline.head
                err := net.client_step(&client, Control{move = 1})
                assert(err == .None || err == .Capacity)

                if i == 0 && client.timeline.head > head {
                    steps += 1
                }
            }

            r.clock_consume(&clocks[i])
        }

        changes: [512]view.Change(net.Net_Event(Event))

        for view.drain(&client.journal, changes[:]) > 0 {}
    }

    f.clock += 1
    return
}

// Prediction rebuilt from a snapshot ahead of it is already positioned for the
// current authority tick. A report about an input sent before that rebuild
// describes the abandoned prediction, so it must not start a catch-up, whatever
// the local clock read when it arrived.
@(test)
snapshot_catchup_retires_older_input_reports :: proc(t: ^testing.T) {
    f: Fixture
    fixture_init(&f, {latency_ticks = 3, retry_ticks = 3})
    defer fixture_destroy(&f)
    clocks: [3]r.Clock

    for &clock in clocks {
        r.clock_init(&clock, 60)
    }

    c := &f.clients[0]
    wall := u64(0)

    for _ in 0 ..< 300 {
        compressed_frame(&f, &clocks, &wall, 17, f64(1) / 60)
    }

    // The authority runs well past the prediction lead while this client does
    // not run at all; on the compressed clock no pump gap shows it.
    for _ in 0 ..< 40 {
        assert(transport.memory_advance(&f.network, f.clock))
        assert(net.server_pump(&f.server, f.clock * 1000 / 60) == .None)
        assert(net.server_step(&f.server) == .None)
        f.clock += 1
    }

    catchups := c.stats.snapshot_catchups
    started, stale_start := 0, 0

    for frame in 0 ..< 300 {
        catching := c.input_timing.catching
        compressed_frame(&f, &clocks, &wall, u64(frame % 2), f64(1) / 60)

        // Only a report about an input sampled after the rebuild may start one.
        if c.input_timing.catching && !catching {
            started += 1

            if c.input_timing.last_echo <= c.input_timing.settled_tick {
                stale_start += 1
            }
        }
    }

    testing.expect(t, c.stats.snapshot_catchups > catchups && c.input_timing.settled_tick > 0)
    testing.expect_value(t, stale_start, 0)
    testing.expect(t, started <= 1)
    testing.expect(t, c.input_timing.arrival_lead >= 0 && c.input_timing.arrival_lead <= 7)
    testing.expect_value(t, c.stats.resyncs, u64(0))
}

// A catch-up adds the measured ticks through the steps the client actually takes
// at the faster rate, so the time between pumps does not change how far it goes.
@(test)
catch_up_is_counted_in_steps :: proc(t: ^testing.T) {
    extras: [4]int

    for pump_ms, variant in ([]u64{0, 1, 17, 40}) {
        f: Fixture
        fixture_init(&f, {latency_ticks = 7, retry_ticks = 3})
        clocks: [3]r.Clock

        for &clock in clocks {
            r.clock_init(&clock, 60)
        }

        c := &f.clients[0]
        wall := u64(0)

        for _ in 0 ..< 300 {
            compressed_frame(&f, &clocks, &wall, 17, f64(1) / 60)
        }

        // Pumps continue but the fixed-step clock stands still: the client falls
        // behind without a pump gap, and not so far that a snapshot overtakes
        // its prediction.
        for _ in 0 ..< 8 {
            compressed_frame(&f, &clocks, &wall, 17, 0)
        }

        catchups := c.stats.snapshot_catchups

        for _ in 0 ..< 200 {
            extras[variant] += compressed_frame(&f, &clocks, &wall, pump_ms, f64(1) / 60) - 1
        }

        // One catch-up restores the three-tick reserve and stops there.
        testing.expect_value(t, c.stats.snapshot_catchups, catchups)
        testing.expect_value(t, c.stats.input_catchups, u64(1))
        testing.expectf(t, extras[variant] >= 5, "pump_ms=%d stepped %d extra ticks", pump_ms, extras[variant])
        testing.expectf(
            t,
            c.input_timing.arrival_lead >= 2 && c.input_timing.arrival_lead <= 4,
            "pump_ms=%d margin %.0f",
            pump_ms,
            c.input_timing.arrival_lead,
        )
        fmt.printf(
            "INPUT_CATCHUP_STEPS pump_ms=%d extra=%d margin=%.0f\n",
            pump_ms,
            extras[variant],
            c.input_timing.arrival_lead,
        )
        fixture_destroy(&f)
    }

    // How often the client pumps does not change how far it catches up.
    testing.expect(t, slice.max(extras[:]) - slice.min(extras[:]) <= 1)
}
