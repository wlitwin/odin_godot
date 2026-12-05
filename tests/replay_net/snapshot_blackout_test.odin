package replay_net_test

import "core:fmt"
import "core:testing"
import r "godot:replay"
import net "godot:replay/net"
import transport "godot:replay/transport"

// Discards every unreliable packet the authority sends to one connection while
// `dropping` is set, as ENet's packet throttle does at zero. Reliable traffic,
// and so every occurrence batch, is still sent.
Unreliable_Blackout :: struct {
    base:     transport.Transport,
    target:   transport.Peer_Id,
    dropping: bool,
    dropped:  int,
}

unreliable_blackout_wire :: proc(b: ^Unreliable_Blackout) -> transport.Transport {
    return {
        user = b,
        send = proc(
            user: rawptr,
            to: transport.Peer_Id,
            channel: transport.Channel,
            bytes: []u8,
        ) -> transport.Send_Result {
            b := cast(^Unreliable_Blackout)user

            if b.dropping && to == b.target && channel == .Unreliable {
                b.dropped += 1
                return .Sent
            }

            return transport.send(&b.base, to, channel, bytes)
        },
        receive = proc(user: rawptr, out: []u8) -> transport.Received {
            return transport.receive(&(cast(^Unreliable_Blackout)user).base, out)
        },
        poll = proc(user: rawptr) {
            transport.poll(&(cast(^Unreliable_Blackout)user).base)
        },
        status = proc(user: rawptr) -> transport.Status {
            return transport.status(&(cast(^Unreliable_Blackout)user).base)
        },
        connected = proc(user: rawptr, id: transport.Peer_Id) -> bool {
            return transport.peer_connected(&(cast(^Unreliable_Blackout)user).base, id)
        },
    }
}

// While no snapshot arrives, the client keeps receiving occurrence batches and
// predicting, but its confirmed and observed authority frame stays put. The
// first snapshot sent after the blackout is installed without a resync, within
// one network delay and one snapshot interval.
@(test)
client_recovers_from_a_snapshot_blackout_within_one_snapshot :: proc(t: ^testing.T) {
    latency := u32(7)
    f: Fixture
    fixture_init(&f, {latency_ticks = latency, retry_ticks = 3})
    defer fixture_destroy(&f)
    clocks: [3]r.Clock

    for &clock in clocks {
        r.clock_init(&clock, 60)
    }

    for _ in 0 ..< 300 {
        timed_step(&f, &clocks, true)
    }

    c := &f.clients[0]
    blackout := Unreliable_Blackout {
        base     = f.server.wire,
        dropping = true,
    }

    for peer in f.server.peers {
        if peer.seat == c.seat_number && peer.phase == .Running {
            blackout.target = peer.connection
        }
    }

    testing.expect(t, blackout.target != 0)
    f.server.wire = unreliable_blackout_wire(&blackout)
    frozen := c.authority_frame.tick

    for _ in 0 ..< 60 {
        timed_step(&f, &clocks, true)
    }

    testing.expect(t, blackout.dropped > 0)
    testing.expect_value(t, c.phase, net.Phase.Running)
    // Occurrence batches kept arriving. Only snapshots already in flight when
    // the blackout began were installed after it.
    testing.expect(t, c.facts_contiguous + u64(latency) + 2 >= f.server.timeline.head)
    testing.expect(t, c.authority_frame.tick <= frozen + u64(latency) + u64(c.cfg.snapshot_every))
    stalled := c.authority_frame.tick
    blackout.dropping = false
    recovered := -1

    for step in 0 ..< 60 {
        timed_step(&f, &clocks, true)

        if recovered < 0 && c.authority_frame.tick > stalled + 30 {
            recovered = step + 1
        }
    }

    // A snapshot sent after the blackout reaches the client after the network
    // delay and is installed in the same pump.
    bound := int(latency) + int(c.cfg.snapshot_every) + 2
    testing.expectf(t, recovered > 0 && recovered <= bound, "recovered after %d ticks, bound %d", recovered, bound)
    testing.expect_value(t, c.stats.resyncs, u64(0))
    testing.expect(t, f.server.timeline.head - c.authority_frame.tick <= u64(latency + c.cfg.snapshot_every + 1))
    fmt.printf(
        "SNAPSHOT_BLACKOUT dropped=%d stalled_at=%d recovered_after=%d bound=%d\n",
        blackout.dropped,
        stalled,
        recovered,
        bound,
    )
}
