package main
import "core:fmt"
import r "godot:replay"
import net "godot:replay/net"
import old "../replay_snapshot_compat/reference"
import transport "godot:replay/transport"
import view "godot:replay/view"

World :: struct {
    sequence: u64,
    value:    u8,
}

Control :: struct {
    sequence: u64,
    value:    u8,
    spare:    [64]u8,
}

observe :: proc(w: ^World, c: [2]Control) {
    if c[1].sequence > w.sequence {
        w^ = {c[1].sequence, c[1].value}
    }
}

// The reference runner's step takes seat masks; the current one takes seat sets.
model :: proc($M: typeid) -> M {
    m := M {
        control_timing = .Latest_Observation,
        control_valid = proc(c: Control) -> bool {
            return c.value < 200
        },
        state_valid = proc(w: World) -> bool {
            return w.value < 200
        },
        hold = proc(c: Control) -> Control {
            return c
        },
    }

    when M == net.Model(World, Control, u8, u8, 2) {
        m.step = proc(w: ^World, c: [2]Control, _, _: r.Seats, _: ^r.Step(u8)) {
            observe(w, c)
        }
    } else {
        m.step = proc(w: ^World, c: [2]Control, _, _: u64, _: ^r.Step(u8)) {
            observe(w, c)
        }
    }

    return m
}

run :: proc(old_server, old_client: bool) {
    memory: transport.Memory
    assert(transport.memory_init(&memory, 77, {2, 512, 8192, 16384}, {latency_ticks = 4, retry_ticks = 3}))
    defer transport.memory_destroy(&memory)
    ends: [2]transport.Memory_Endpoint

    for &e, i in ends {
        assert(transport.memory_open(&memory, &e, transport.Peer_Id(i + 1)))
    }

    defer for &e in ends {
        wire := transport.memory_transport(&e)
        transport.close(&wire)
    }

    ns: net.Server(World, Control, u8, u8, 2)
    os: old.Server(World, Control, u8, u8, 2)
    nc: net.Client(World, Control, u8, u8, 2)
    oc: old.Client(World, Control, u8, u8, 2)
    defer net.server_destroy(&ns)
    defer old.server_destroy(&os)
    defer net.client_destroy(&nc)
    defer old.client_destroy(&oc)

    if old_server {
        assert(
            old.server_init(
                &os,
                r.Frame(World){},
                model(old.Model(World, Control, u8, u8, 2)),
                transport.memory_transport(&ends[0]),
                local_seat = 1,
            ) ==
            .None,
        )
    } else {
        assert(
            net.server_init(
                &ns,
                r.Frame(World){},
                model(net.Model(World, Control, u8, u8, 2)),
                transport.memory_transport(&ends[0]),
                host_seat = 0,
            ) ==
            .None,
        )
    }

    if old_client {
        assert(
            old.client_init(
                &oc,
                model(old.Model(World, Control, u8, u8, 2)),
                transport.memory_transport(&ends[1]),
                old.Token{0 = 2},
            ) ==
            .None,
        )
    } else {
        assert(
            net.client_init(
                &nc,
                model(net.Model(World, Control, u8, u8, 2)),
                transport.memory_transport(&ends[1]),
                net.Token{0 = 2},
            ) ==
            .None,
        )
    }

    contract := old_server ? os.contract : ns.contract
    mixed := old_client != old_server
    // Identical game state isolates the framing change at admission.
    assert(contract == (old_client ? oc.contract : nc.contract))

    for tick in u64(0) ..< 350 {
        transport.memory_advance(&memory, tick)
        now := tick * 16

        if old_server {
            assert(old.server_pump(&os, now) == .None)
            assert(old.server_step(&os) == .None)
        } else {
            assert(net.server_pump(&ns, now) == .None)
            assert(net.server_step(&ns) == .None)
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

        c := Control {
            sequence = tick,
            value    = u8(tick % 199),
        }

        if nc.phase == .Running {
            err := net.client_step(&nc, c)
            assert(err == .None || err == .Capacity)
        }

        changes: [512]view.Change(net.Net_Event(u8))

        for view.drain(&nc.journal, changes[:]) > 0 {}
    }

    assert(!mixed)
    frame, _ := r.current(&ns.timeline)
    state := frame.state
    assert(ns.stats.rejected_inputs == 0 && ns.stats.compact_recent_facts > 0)
    assert(state.sequence > 330)
    assert(nc.phase == .Running && nc.stats.resyncs == 0)
    assert(nc.compact_observations_negotiated && nc.stats.compact_observations > 0)

    fmt.printf(
        "RECENT_FACTS_COMPAT_OK old_server=%v old_client=%v bundles=%d saved=%d\n",
        old_server,
        old_client,
        ns.stats.compact_recent_facts,
        ns.stats.recent_fact_bytes_saved,
    )
    fmt.printf(
        "OBSERVATION_COMPAT_OK old_server=%v old_client=%v received=%d compact=%d\n",
        old_server,
        old_client,
        state.sequence,
        nc.stats.compact_observations,
    )
}

main :: proc() {
    run(true, false)
    run(false, true)
    run(false, false)
    fmt.println("REPLAY_OBSERVATION_COMPAT_OK")
}
