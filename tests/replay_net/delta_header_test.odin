package replay_net_test

import "core:testing"
import "core:fmt"
import "core:reflect"
import net "godot:replay/net"
import schema "godot:replay/schema"
import transport "godot:replay/transport"

@(test)
compact_deltas_preserve_both_hashes_and_slot_identity :: proc(t: ^testing.T) {
    f: Hello_Fixture
    hello_fixture_init(&f)
    defer hello_fixture_destroy(&f)
    // Same server, same simulation, one player of each capability.
    f.clients[1].compact_deltas_enabled = false
    sizes: [2]u64
    seen: [2]int
    widths: [9]bool
    // The default fixture publishes every third tick. Cross snapshot ID 255.
    for _ in 0 ..< 1200 {
        hello_fixture_step(&f)
        for p, i in f.network.packets {
            if !p.active || p.from != 1 || (p.to != 2 && p.to != 3) {continue}
            begin := i * f.network.config.packet_bytes
            packet := f.network.bytes[begin:begin + p.count]
            meta, _, status := schema.inspect(packet)
            if status.error != .None {continue}
            index := int(p.to) - 2
            if meta.kind == 33 {
                testing.expect(t, index == 0)
                tag := packet[schema.HEADER_BYTES]
                w := int((tag >> 2) & 7) + 1
                widths[w] = true
                sizes[index] += u64(17 + 2 * (int(tag >> 5) + 1 + w))
            } else if meta.kind == 10 || meta.kind == 18 || meta.kind == 24 {
                testing.expect(t, index == 1)
                sizes[index] += 48
            } else {
                continue
            }
            seen[index] += 1
        }
    }
    fmt.println("Delta headers", sizes, "bytes for", seen, "packets")
    testing.expect(t, seen[0] > 256 && seen[0] == seen[1] && widths[1] && widths[2])
    testing.expect(t, sizes[0] * 2 < sizes[1])
    testing.expect(t, reflect.equal(f.clients[0].authority_frame.state, f.clients[1].authority_frame.state))
    for &c in f.clients {
        testing.expect_value(t, c.stats.rejected_packets, u64(0))
        testing.expect_value(t, c.stats.resyncs, u64(0))
    }
}

@(test)
compact_delta_corruption_never_publishes_or_acknowledges :: proc(t: ^testing.T) {
    f: Hello_Fixture
    hello_fixture_init(&f)
    defer hello_fixture_destroy(&f)
    packet: []u8
    for _ in 0 ..< 100 {
        hello_fixture_step(&f)
        for p, i in f.network.packets {
            if !p.active || p.from != 1 || p.to != 2 {continue}
            begin := i * f.network.config.packet_bytes
            bytes := f.network.bytes[begin:begin + p.count]
            meta, _, report := schema.inspect(bytes)
            if report.error == .None && meta.kind == 33 {
                packet = make([]u8, len(bytes))
                copy(packet, bytes)
                break
            }
        }
        if packet != nil {break}
    }
    testing.expect(t, packet != nil)
    if packet == nil {return}
    defer delete(packet)
    for &queued in f.network.packets {queued.active = false}
    c := &f.clients[0]
    head := c.snapshot_latest
    original := packet[schema.HEADER_BYTES:]
    testing.expect(t, original[0] >> 2 == 0)
    // Reserved method, impossible widths, stale generation/serial, wrong
    // target ID, wrong full target hash, disabled capability, and a valid
    // envelope whose body is too short to contain the digest pair.
    for mode in 0 ..< 8 {
        bytes := make([]u8, len(packet))
        defer delete(bytes)
        copy(bytes, packet)
        body := bytes[schema.HEADER_BYTES:]
        switch mode {
        case 0:
            body[0] |= 3
        case 1:
            body[0] |= 0xfc
        case 2:
            body[1] ~= 1
        case 3:
            body[2] ~= 1
        case 4:
            body[4] += 2
        case 5:
            body[13] ~= 1
        case 6:
            c.compact_deltas_enabled = false
        case 7:
            bytes = bytes[:schema.HEADER_BYTES + 15]; bytes[40] = 15; bytes[41], bytes[42], bytes[43] = 0, 0, 0
        }
        parts_checksum(bytes)
        before := c.stats.rejected_packets
        testing.expect_value(t, transport.send(&f.server.wire, 2, .Unreliable, bytes), transport.Send_Result.Sent)
        transport.memory_advance(&f.network, f.clock)
        net.client_pump(c, f.clock * 1000 / 60)
        testing.expect_value(t, c.snapshot_latest, head)
        testing.expect_value(t, c.stats.rejected_packets, before + 1)
        c.compact_deltas_enabled = true
    }
}
