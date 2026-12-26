package main
import "core:fmt"
import r "godot:replay"
import transport "godot:replay/transport"
import net "godot:replay/net"
import view "godot:replay/view"
import old "reference"

World :: struct {
    tick:   u64,
    values: [512]u32,
}

Control :: struct {
    held: bool,
}

Action :: struct {
    value: u8,
}

Event :: struct {
    value: u8,
}

advance :: proc(w: ^World, ctx: ^r.Step(Event)) {
    w.tick = ctx.tick

    for &value, i in w.values {
        value = u32(ctx.tick * 1234567) ~ u32(i * 65537)
    }
}

// The reference runner's step takes seat masks; the current one takes seat sets.
model :: proc($M: typeid) -> M {
    m := model_rules(M)

    when M == net.Model(World, Control, Action, Event, 2) {
        m.step = proc(w: ^World, _: [2]Control, _, _: r.Seats, ctx: ^r.Step(Event)) {
            advance(w, ctx)
        }
    } else {
        m.step = proc(w: ^World, _: [2]Control, _, _: u64, ctx: ^r.Step(Event)) {
            advance(w, ctx)
        }
    }

    return m
}

model_rules :: proc($M: typeid) -> M {
    return {control_valid = proc(c: Control) -> bool {
            return true
        }, hold = proc(c: Control) -> Control {
            return c
        }, action_valid = proc(a: Action) -> bool {
            return true
        }, state_valid = proc(w: World) -> bool {
            if w.tick == 0 {
                return true
            }

            for value, i in w.values {
                if value != u32(w.tick * 1234567) ~ u32(i * 65537) {
                    return false
                }
            }

            return true
        }}
}

run :: proc(old_server, old_client: bool) {
    memory: transport.Memory
    assert(transport.memory_init(&memory, 99, {2, 512, 8192, 16384}, {latency_ticks = 7, retry_ticks = 3}))
    defer transport.memory_destroy(&memory)
    ends: [2]transport.Memory_Endpoint

    for &e, i in ends {
        assert(transport.memory_open(&memory, &e, transport.Peer_Id(i + 1)))
    }

    defer for &e in ends {
        wire := transport.memory_transport(&e)
        transport.close(&wire)
    }

    ns: net.Server(World, Control, Action, Event, 2)
    os: old.Server(World, Control, Action, Event, 2)
    nc: net.Client(World, Control, Action, Event, 2)
    oc: old.Client(World, Control, Action, Event, 2)
    defer net.server_destroy(&ns)
    defer old.server_destroy(&os)
    defer net.client_destroy(&nc)
    defer old.client_destroy(&oc)
    cfg := net.DEFAULT_CONFIG
    cfg.snapshot_every = 1
    old_cfg := old.DEFAULT_CONFIG
    old_cfg.snapshot_every = 1

    if old_server {
        assert(
            old.server_init(
                &os,
                r.Frame(World){},
                model(old.Model(World, Control, Action, Event, 2)),
                transport.memory_transport(&ends[0]),
                old_cfg,
                local_seat = 1,
            ) ==
            .None,
        )
    } else {
        assert(
            net.server_init(
                &ns,
                r.Frame(World){},
                model(net.Model(World, Control, Action, Event, 2)),
                transport.memory_transport(&ends[0]),
                cfg,
                host_seat = 0,
            ) ==
            .None,
        )
    }

    if old_client {
        assert(
            old.client_init(
                &oc,
                model(old.Model(World, Control, Action, Event, 2)),
                transport.memory_transport(&ends[1]),
                old.Token{0 = 2},
                cfg = old_cfg,
            ) ==
            .None,
        )
    } else {
        assert(
            net.client_init(
                &nc,
                model(net.Model(World, Control, Action, Event, 2)),
                transport.memory_transport(&ends[1]),
                net.Token{0 = 2},
                cfg = cfg,
            ) ==
            .None,
        )
    }

    contract := old_server ? os.contract : ns.contract
    mixed := old_client != old_server
    // Identical game state isolates the framing change at admission.
    assert(contract == (old_client ? oc.contract : nc.contract))

    for tick in u64(0) ..< 400 {
        assert(transport.memory_advance(&memory, tick))
        now := tick * 1000 / 60

        if old_server {
            assert(old.server_pump(&os, now) == .None)
        } else {
            assert(net.server_pump(&ns, now) == .None)
        }

        if old_client {
            assert(old.client_pump(&oc, now) == .None)
        } else {
            assert(net.client_pump(&nc, now) == .None)
        }

        // Frozen protocol-7 runners must be rejected at admission. Never
        // deliver a connected packet under an incompatible session contract.
        if mixed {
            if old_client && oc.phase == .Rejected {
                assert(oc.rejection == .Contract && oc.authority_frame.tick == 0)
                fmt.println("REJECTED_PROTOCOL_7_CLIENT")
                return
            }
            if !old_client && nc.phase == .Rejected {
                assert(nc.rejection == .Contract && nc.authority_frame.tick == 0)
                fmt.println("REJECTED_PROTOCOL_7_SERVER")
                return
            }
            assert(old_client ? oc.phase != .Running : nc.phase != .Running)
            continue
        }

        assert(net.server_step(&ns) == .None)

        if nc.phase == .Running {
            err := net.client_step(&nc, Control{})
            assert(err == .None || err == .Capacity)
        }

        changes: [512]view.Change(net.Net_Event(Event))

        for view.drain(&nc.journal, changes[:]) > 0 {}
    }

    assert(!mixed)
    assert(nc.phase == .Running && nc.stats.resyncs == 0)
    received := nc.authority_frame.tick
    assert(received > 370 && nc.authority_frame.state.tick == received)
    assert(ns.stats.fragmented_snapshots + ns.stats.lz4_snapshots > 200)

    fmt.printf(
        "SNAPSHOT_COMPAT_OK old_server=%v old_client=%v contract=%d received=%d\n",
        old_server,
        old_client,
        contract,
        received,
    )
}

main :: proc() {
    run(true, false)
    run(false, true)
    run(false, false)
    fmt.println("REPLAY_SNAPSHOT_COMPAT_OK cases=3")
}
