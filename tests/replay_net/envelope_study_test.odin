package replay_net_test

import net "godot:replay/net"
import sc "godot:replay/schema"
import tr "godot:replay/transport"
import "core:testing"
import "core:fmt"
import "core:bytes"

Study_Stats :: struct {
    packets, coded, full, short: int,
    snapshot_savings:            int,
}

// Sample the messages sent in this step before the next pump delivers them.
// Transport-level retries are outside this application byte count.
study_sample :: proc(m: ^tr.Memory, start: u64, totals: ^[2]Study_Stats, host: ^$S, client: ^$C) {
    scratch: [8192 + sc.CONNECTED_HEADROOM]u8
    for item, i in m.packets {
        if !item.active || item.sequence <= start {continue}
        wire := m.bytes[i * m.config.packet_bytes:i * m.config.packet_bytes + item.count]
        row := &totals[int(item.from != 1)]
        row.packets += 1
        row.short += item.count
        if !sc.is_connected_packet(wire) {
            row.full += item.count
            continue
        }
        canonical :=
            item.from == 1 ? net.canonical_delivery(client, wire, scratch[:]) : net.canonical_delivery(host, wire, scratch[:])
        meta, fp, report := sc.inspect(canonical)
        assert(report.error == .None)
        _, _, validated := sc.unpack_bytes(fp, canonical, meta)
        assert(validated.error == .None)
        row.full += len(canonical)
        row.coded += 1
        switch meta.kind {
        case 7, 10, 17, 18, 23, 24, 33:
            row.snapshot_savings += len(canonical) - item.count
        }
        assert(bytes.equal(sc.shorten_packet(canonical), wire))
    }
}

study_report :: proc(label: string, totals: [2]Study_Stats, sent: u64, ticks, clients: int) {
    assert(totals[0].packets + totals[1].packets == int(sent))
    for x, i in totals {
        fmt.printf(
            "ENVELOPE %s %s sent=%d coded=%d bytes=%d compact=%d saved=%.2f%% kbps/client=%.3f->%.3f\n",
            label,
            i == 0 ? "down" : "up",
            x.packets,
            x.coded,
            x.full,
            x.short,
            100. * f64(x.full - x.short) / f64(x.full),
            .48 * f64(x.full) / f64(ticks * clients),
            .48 * f64(x.short) / f64(ticks * clients),
        )
        if i == 0 {
            saved := 100. * f64(x.snapshot_savings) / f64(x.full)
            fmt.printf("  Snapshot packets alone save %.2f%% of downstream bytes\n", saved)
        }
        assert(x.short < x.full)
    }
}

@(test)
envelope_bandwidth_study :: proc(t: ^testing.T) {
    steps :: 1800
    for disrupt in ([2]bool{false, true}) {
        f: Hello_Fixture
        faults := tr.DEFAULT_FAULTS
        if disrupt {
            faults.latency_ticks = 3
            faults.loss_permyriad = 100
            faults.reorder_permyriad = 100
            faults.reorder_ticks = 4
        }
        hello_fixture_init(&f, faults = faults)
        defer hello_fixture_destroy(&f)
        for _ in 0 ..< 300 {hello_fixture_step(&f)}
        stats: [2]Study_Stats
        before := f.network.stats.sent
        sent_before := f.server.stats
        for i in 0 ..< steps {
            seq := f.network.sequence
            hello_fixture_step(&f, i % 80 < 40)
            study_sample(&f.network, seq, &stats, &f.server, &f.clients[0])
        }
        testing.expect_value(t, f.server.stats.tx_bytes - sent_before.tx_bytes, u64(stats[0].short))
        testing.expect_value(
            t,
            f.server.stats.envelope_bytes_saved - sent_before.envelope_bytes_saved,
            u64(stats[0].full - stats[0].short),
        )
        study_report(disrupt ? "hello-faults" : "hello", stats, f.network.stats.sent - before, steps, 2)
        if disrupt {testing.expect(t, f.network.stats.dropped > 0 && f.network.stats.held > 0)}
        for &client in f.clients {
            testing.expect_value(t, client.stats.rejected_packets, u64(0))
            testing.expect(t, client.authority_frame.tick + 20 >= f.server.timeline.head)
        }
    }
    for lz4 in ([2]bool{false, true}) {
        f: Parts_Fixture
        parts_init(&f)
        defer parts_destroy(&f)
        f.client.lz4_snapshots_enabled = lz4
        for _ in 0 ..< 300 {parts_step(&f)}
        stats: [2]Study_Stats
        before := f.memory.stats.sent
        sent_before := f.server.stats
        for _ in 0 ..< steps {
            seq := f.memory.sequence
            parts_step(&f)
            study_sample(&f.memory, seq, &stats, &f.server, &f.client)
        }
        testing.expect_value(t, f.server.stats.tx_bytes - sent_before.tx_bytes, u64(stats[0].short))
        testing.expect_value(
            t,
            f.server.stats.envelope_bytes_saved - sent_before.envelope_bytes_saved,
            u64(stats[0].full - stats[0].short),
        )
        study_report(lz4 ? "array-lz4" : "array-parts", stats, f.memory.stats.sent - before, steps, 1)
        testing.expect_value(t, f.client.stats.rejected_packets, u64(0))
    }
}

// Exercise the public capture path and checksum checks, including an
// out-of-session record and a self-describing packet of a connected kind.
@(test)
connected_envelope_requires_known_context :: proc(t: ^testing.T) {
    f: Hello_Fixture
    hello_fixture_init(&f)
    defer hello_fixture_destroy(&f)
    c := &f.clients[0]
    src, short: [128]u8
    rebuilt: [128 + sc.CONNECTED_HEADROOM]u8
    fp := c.codecs.snapshot.fingerprint
    for tick in ([6]u64{0, 255, 256, 65535, 65536, ~u64(0)}) {
        data := []u8{1, 2, 3}
        meta := sc.Envelope_Meta{33, c.cfg.epoch, tick, c.cfg.content}
        assert(sc.pack_bytes(fp, meta, data, src[:]).error == .None)
        original := src[:sc.HEADER_BYTES + len(data)]
        testing.expect(t, net.canonical_delivery(c, original, rebuilt[:]) == nil)
        copy(short[:], original)
        packet := sc.shorten_packet(short[:len(original)])
        n := len(packet)
        testing.expect_value(t, n, len(original) - sc.connected_saving(tick))
        canonical := net.canonical_delivery(c, packet, rebuilt[:])
        testing.expect(t, bytes.equal(canonical, original))
        for i in 0 ..< n {
            testing.expect(t, !valid_sample(c, packet[:i], meta, fp))
            packet[i] ~= 1
            testing.expect(t, !valid_sample(c, packet, meta, fp))
            packet[i] ~= 1
        }
        testing.expect(t, !valid_sample(c, short[len(original) - n:len(original) + 1], meta, fp))
        testing.expect(t, net.canonical_delivery(c, packet, rebuilt[:sc.CONNECTED_HEADROOM + n - 1]) == nil)
        for mode in 0 ..< 4 {
            wrong := meta
            fingerprint := fp
            switch mode {
            case 0:
                wrong.epoch += 1
            case 1:
                wrong.content += 1
            case 2:
                fingerprint += 1
            case 3:
                wrong.kind = 1
            }
            assert(sc.pack_bytes(fingerprint, wrong, data, src[:]).error == .None)
            testing.expect(t, !valid_sample(c, sc.shorten_packet(original), meta, fp))
        }
    }
}

valid_sample :: proc(c: ^$T, packet: []u8, meta: sc.Envelope_Meta, fp: u64) -> bool {
    scratch: [256]u8
    full := net.canonical_delivery(c, packet, scratch[:])
    _, _, checked := sc.unpack_bytes(fp, full, meta)
    return checked.error == .None
}

@(test)
snapshot_uses_connected_size_at_datagram_boundary :: proc(t: ^testing.T) {
    f: Parts_Fixture
    parts_init(&f)
    defer parts_destroy(&f)
    f.server.cfg.delta_snapshots = false
    for _ in 0 ..< 80 {parts_step(&f)}
    full := sc.HEADER_BYTES + f.server.codecs.snapshot.wire_size
    // This tick still fits a one-byte timestamp. The canonical message is
    // larger than the transport limit and the connected packet fits exactly.
    limit := full - sc.connected_saving(f.server.timeline.head)
    f.server.cfg.unreliable_packet_limit = limit
    seen := false
    for _ in 0 ..< 50 {
        before := f.memory.sequence
        parts_step(&f)
        for p, i in f.memory.packets {
            if !p.active || p.from != 1 || p.sequence <= before {continue}
            kind, _, ok := sc.packet_route(f.memory.bytes[i * f.memory.config.packet_bytes:][:p.count])
            if ok && kind == 7 {
                testing.expect_value(t, p.channel, tr.Channel.Unreliable)
                testing.expect_value(t, p.count, limit)
                seen = true
            }
        }
    }
    testing.expect(t, seen)
    f.server.cfg.unreliable_packet_limit = limit - 1
    before := f.server.stats.fragmented_snapshots
    for _ in 0 ..< 50 {parts_step(&f)}
    testing.expect(t, f.server.stats.fragmented_snapshots > before)
    testing.expect_value(t, f.client.stats.rejected_packets, u64(0))
}
