package replay_large_test

import "core:testing"
import r "godot:replay"
import n "godot:replay/net"
import lobby "godot:replay/lobby"
import tr "godot:replay/transport"
import v "godot:replay/view"

N :: r.NET_SEATS

World :: struct {
    joined, acted: r.Seats,
    movement:      [N]i32,
}

Control :: struct {
    move: i8,
}

Action :: struct {
    take: bool,
}

Event :: struct {
    count: u8,
}

Server :: n.Server(World, Control, Action, Event, N)
Client :: n.Client(World, Control, Action, Event, N)
Checkpoint :: n.Checkpoint(World, Control, Action, N)

step :: proc(w: ^World, controls: [N]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.joined = (w.joined + joins) - leaves

    for c, i in controls {
        w.movement[i] += i32(c.move)
    }
}

take :: proc(w: ^World, seat: r.Seat, action: Action, ctx: ^r.Step(Event)) -> bool {
    if !action.take || seat not_in w.joined {
        return false
    }

    w.acted += {seat}

    if seat == 0 {
        for i in 0 ..< n.GAME_EVENTS {
            r.emit(ctx, 1, u64(i + 1), Event{u8(i)})
        }
    }

    return true
}

// Compact one control-scale displacement and two membership flags per
// seat. Both the standard schema and custom codec exercise seat 63.
encode :: proc(value: World, dst: []u8) -> bool {
    if len(dst) != N {
        return false
    }

    for x, i in value.movement {
        if x < 0 || x > 62 {
            return false
        }

        dst[i] = u8(x)

        if r.Seat(i) in value.joined {
            dst[i] |= 64
        }

        if r.Seat(i) in value.acted {
            dst[i] |= 128
        }
    }

    return true
}

decode :: proc(src: []u8, dst: ^World) -> bool {
    if len(src) != N {
        return false
    }

    for x, i in src {
        if x & 63 == 63 {
            return false
        }

        dst.movement[i] = i32(x & 63)

        if x & 64 != 0 {
            dst.joined += {r.Seat(i)}
        }

        if x & 128 != 0 {
            dst.acted += {r.Seat(i)}
        }
    }

    return true
}

@(test)
full_room_actions_and_checkpoint :: proc(t: ^testing.T) {
    full_room(t, false)
    full_room(t, true)
}

full_room :: proc(t: ^testing.T, custom: bool) {
    l := lobby.initial(N)
    testing.expect(t, lobby.valid(l))

    when N == 64 {
        testing.expect(t, lobby.text(&l.names[63]) == "Seat 64")
    }

    model := n.Model(World, Control, Action, Event, N) {
        step = step,
        action = take,
        control_valid = proc(c: Control) -> bool {
            return c.move >= -1 && c.move <= 1
        },
        action_valid = proc(a: Action) -> bool {
            return a.take
        },
        state_valid = proc(w: World) -> bool {
            return w.acted - w.joined == {}
        },
        hold = proc(c: Control) -> Control {
            return c
        },
    }

    if custom {
        model.state_codec = {
            layout = {1, N},
            encode = encode,
            decode = decode,
        }
    }

    cfg := n.DEFAULT_CONFIG
    cfg.hz, cfg.history, cfg.lead, cfg.max_prediction, cfg.max_future = 30, 32, 4, 18, 16
    cfg.max_rewind = 10
    cfg.packets_per_pump = 256
    cfg.snapshot_history = 4
    cfg.egress_bytes_per_second, cfg.egress_bytes_per_pump = 8 * 1024 * 1024, 512 * 1024
    memory: tr.Memory
    assert(tr.memory_init(&memory, cfg = {N + 1, 1024, 8192, 32768}))
    defer tr.memory_destroy(&memory)
    endpoints: [N + 1]tr.Memory_Endpoint

    for &ep, i in endpoints {
        assert(tr.memory_open(&memory, &ep, tr.Peer_Id(i + 1)))
    }

    server := new(Server)
    defer free(server)
    assert(n.server_init(server, r.Frame(World){}, model, tr.memory_transport(&endpoints[0]), cfg) == .None)
    defer n.server_destroy(server)
    clients := make([]Client, N)
    defer delete(clients)

    for &c, i in clients {
        assert(
            n.client_init(&c, model, tr.memory_transport(&endpoints[i + 1]), n.Token{0 = u8(i + 1)}, cfg = cfg) ==
            .None,
        )
    }

    defer {
        for &c in clients {
            n.client_destroy(&c)
        }
    }

    peak := 0
    settled: r.Seats

    for tick in 0 ..< 65 {
        assert(tr.memory_advance(&memory, u64(tick)))
        now := u64(tick) * 1000 / u64(cfg.hz)
        assert(n.server_pump(server, now) == .None)

        for &c in clients {
            assert(n.client_pump(&c, now) == .None)
        }

        assert(n.server_step(server) == .None)
        events: [n.WIRE_EVENTS]r.Occurrence(n.Net_Event(Event))
        count, err := r.copy_events(&server.timeline, server.timeline.head, events[:])
        assert(err == .None)
        peak = max(peak, count)

        for &c, i in clients {
            if tick == 18 {
                testing.expect_value(t, n.client_seat(&c), r.Seat(i))
                _, error := n.client_issue(&c, Action{true})
                assert(error == .None)
            }

            if c.phase == .Running {
                assert(n.client_step(&c, Control{tick >= 10 && tick < 24 ? 1 : 0}) == .None)
            }

            changes: [256]v.Change(n.Net_Event(Event))

            for v.drain(&c.journal, changes[:]) > 0 {}

            outcomes: [1]n.Action_Outcome
            recovered: [1]bool

            if n.client_outcomes(&c, outcomes[:], recovered[:]) == 1 {
                testing.expect(t, outcomes[0].applied && !recovered[0])
                settled += {r.Seat(i)}
            }
        }
    }

    truth, ok := r.current(&server.timeline)
    assert(ok)
    testing.expect_value(t, truth.state.joined, r.seats_below(N))
    testing.expect_value(t, truth.state.acted, r.seats_below(N))
    testing.expect_value(t, settled, r.seats_below(N))
    testing.expect_value(t, peak, n.GAME_EVENTS + N)

    for &c, i in clients {
        frame, found := r.current(&c.timeline)
        testing.expect(t, found && frame.state.acted == truth.state.acted)
        testing.expect(t, truth.state.movement[i] > 0 && frame.state.movement == truth.state.movement)
    }

    cp, copy: Checkpoint
    defer n.checkpoint_destroy(&cp)
    defer n.checkpoint_destroy(&copy)
    assert(n.checkpoint_capture(server, &cp) == .None)
    bytes, err := n.checkpoint_encode(&cp, model)
    assert(err == .None)
    defer delete(bytes)
    testing.expect_value(t, n.checkpoint_decode(&copy, bytes, model, 1), n.Error.None)
    testing.expect(t, len(copy.peers) == N && copy.frame.state.acted == r.seats_below(N))
}
