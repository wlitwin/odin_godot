package replay_net_test

import "core:testing"
import net "godot:replay/net"
import r "godot:replay"
import tr "godot:replay/transport"
import sc "godot:replay/schema"
import v "godot:replay/view"

// A uniform field with one exceptional tile. Its public logical state
// exceeds the packet budget, but three little-endian words reconstruct it.
Garden :: struct {
    tiles:    [17000]u32,
    selected: u32,
}

garden_encode :: proc(w: Garden, dst: []u8) -> bool {
    if w.selected >= len(w.tiles) || len(dst) < 12 {
        return false
    }

    fill := w.tiles[(w.selected + 1) % len(w.tiles)]

    for x, i in w.tiles {
        if i != int(w.selected) && x != fill {
            return false
        }
    }

    for x, i in ([3]u32{fill, w.selected, w.tiles[w.selected]}) {
        for j in 0 ..< 4 {
            dst[i * 4 + j] = u8(x >> uint(j * 8))
        }
    }

    return true
}

garden_decode :: proc(src: []u8, dst: ^Garden) -> bool {
    if len(src) < 12 {
        return false
    }

    words: [3]u32

    for byte, i in src[:12] {
        words[i / 4] |= u32(byte) << uint(i % 4 * 8)
    }

    if words[1] >= len(dst.tiles) {
        return false
    }

    for &x in dst.tiles {
        x = words[0]
    }

    dst.selected = words[1]
    dst.tiles[dst.selected] = words[2]
    return true
}

garden_model :: proc() -> net.Model(Garden, Control, Action, Event, 2) {
    return {
        state_codec = {layout = {701, 12}, encode = garden_encode, decode = garden_decode},
        control_valid = control_valid,
        hold = hold,
        state_valid = proc(w: Garden) -> bool {
            return w.selected < len(w.tiles) && w.tiles[w.selected] <= 100
        },
        step = proc(w: ^Garden, controls: [2]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
            w.tiles[w.selected] += 1
        },
    }
}

@(test)
custom_state_contract_and_budgets :: proc(t: ^testing.T) {
    private := private_model()
    private.state_codec = {
        layout = {701, 12},
        encode = proc(value: Private_World, dst: []u8) -> bool {
            return true
        },
        decode = proc(src: []u8, dst: ^Private_World) -> bool {
            return true
        },
    }
    testing.expect_value(t, net.model_check(private).error, net.Error.Invalid_Model)
    m := garden_model()
    cfg := net.DEFAULT_CONFIG
    original, err := net.model_contract(m, cfg)
    testing.expect_value(t, err, net.Error.None)
    m.state_codec.layout.id += 1
    edited, changed := net.model_contract(m, cfg)
    testing.expect(t, changed == .None && edited != original)
    m.state_codec.layout.id -= 1
    m.state_codec.layout.bytes += 1
    resized, resized_err := net.model_contract(m, cfg)
    testing.expect(t, resized_err == .None && resized != original)
    m.state_codec.layout.bytes = tr.MAX_PACKET_BYTES - 52
    _, too_big := net.model_contract(m, cfg)
    testing.expect_value(t, too_big, net.Error.Invalid_Schema)
    m.state_codec.decode = nil
    testing.expect_value(t, net.model_check(m).error, net.Error.Invalid_Model)
    m.state_codec = {}
    _, raw_err := net.model_contract(m, cfg)
    testing.expect_value(t, raw_err, net.Error.Invalid_Schema)
}

@(test)
custom_state_join_correction_and_archive :: proc(t: ^testing.T) {
    garden_roundtrip(t, 12, false)
    garden_roundtrip(t, 2048, true)
    garden_roundtrip(t, 2048, false)
}

garden_roundtrip :: proc(t: ^testing.T, width: int, delta: bool) {
    model := garden_model()
    model.state_codec.layout.bytes = width
    memory: tr.Memory
    assert(tr.memory_init(&memory, cfg = {2, 128, 8192, 4096}))
    defer tr.memory_destroy(&memory)
    ends: [2]tr.Memory_Endpoint

    for &e, i in ends {
        assert(tr.memory_open(&memory, &e, tr.Peer_Id(i + 1)))
    }

    cfg := net.DEFAULT_CONFIG
    cfg.snapshot_every = 1
    cfg.unreliable_packet_limit = 512
    cfg.delta_snapshots = delta
    server := new(net.Server(Garden, Control, Action, Event, 2))
    client := new(net.Client(Garden, Control, Action, Event, 2))
    defer free(server)
    defer free(client)
    initial := r.Frame(Garden){}
    initial.state.selected = 16999
    initial.state.tiles[16999] = 3
    assert(net.server_init(server, initial, model, tr.memory_transport(&ends[0]), cfg) == .None)
    defer net.server_destroy(server)
    assert(net.client_init(client, model, tr.memory_transport(&ends[1]), net.Token{0 = 4}, cfg = cfg) == .None)
    defer net.client_destroy(client)
    corrupted := false

    for tick in u64(0) ..< 28 {
        assert(tr.memory_advance(&memory, tick))
        assert(net.server_pump(server, tick * 1000 / 60) == .None)
        assert(net.client_pump(client, tick * 1000 / 60) == .None)
        assert(net.server_step(server) == .None)

        if width == 12 && !corrupted && client.phase == .Running {
            for packet, i in memory.packets {
                if !packet.active || packet.from != 1 {
                    continue
                }

                start := i * memory.config.packet_bytes
                bytes := memory.bytes[start:start + packet.count]
                kind, _, routed := sc.packet_route(bytes)

                if !routed || kind != 7 {
                    continue
                }

                // A well-framed full snapshot with a bad tile index must
                // be rejected before becoming a baseline or a correction.
                canonical := capture_canonical(client, bytes)
                defer delete(canonical)
                meta, fingerprint, _ := sc.inspect(canonical)
                body := canonical[sc.HEADER_BYTES:]
                body[len(body) - 6] = 255
                assert(sc.pack_bytes(fingerprint, meta, body, canonical).error == .None)
                assert(copy(bytes, sc.shorten_packet(canonical)) == len(bytes))
                corrupted = true
                break
            }
        }

        if client.phase == .Running {
            assert(net.client_step(client, Control{}) == .None)
            changes: [128]v.Change(net.Net_Event(Event))

            for v.drain(&client.journal, changes[:]) > 0 {}
        }
    }

    testing.expect(t, client.authority_frame.tick > 22 && client.authority_frame.state.selected == 16999)
    testing.expect_value(t, client.authority_frame.state.tiles[16999], u32(client.authority_frame.tick + 3))
    testing.expect_value(t, corrupted, width == 12)
    testing.expect_value(t, client.stats.rejected_packets, u64(corrupted))

    if delta {
        testing.expect(t, client.stats.delta_snapshots > 0)
    }

    if !delta && width > 512 {
        testing.expect(t, client.stats.snapshot_parts_received > 0)
    }

    // Even with a 12-byte public codec the complete archive needs the
    // complete portable state. Codec identity is still part of its contract.
    cp, restored: net.Checkpoint(Garden, Control, Action, 2)
    defer net.checkpoint_destroy(&cp)
    defer net.checkpoint_destroy(&restored)
    assert(net.checkpoint_capture(server, &cp) == .None)
    bytes, err := net.checkpoint_encode(&cp, model)
    assert(err == .None)
    defer delete(bytes)
    testing.expect(t, len(bytes) > 68000)
    model.state_codec.layout.id += 1
    testing.expect_value(t, net.checkpoint_decode(&restored, bytes, model, 1), net.Error.Checkpoint_Contract)
    model.state_codec.layout.id -= 1
    codec: net.Checkpoint_Codec
    defer net.checkpoint_codec_destroy(&codec)
    assert(
        net.checkpoint_codec_init(&codec, Garden, Control, Action, Event, 2, layout = model.state_codec.layout) ==
        .None,
    )
    testing.expect_value(t, net.checkpoint_decode(&restored, bytes, model, 1, codec = &codec), net.Error.None)
    testing.expect(t, restored.frame.state.tiles == cp.frame.state.tiles)
}
