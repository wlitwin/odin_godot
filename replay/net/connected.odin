package replay_net

import sc "godot:replay/schema"
import tr "godot:replay/transport"

// Protocol 8. Every kind has a single outer representation. Keep bootstrap,
// feature negotiation, resync, physics and nested records self-describing.
// Only these connected records can borrow a fingerprint from the local model.
@(private)
connected_schema :: proc(c: ^Codecs, kind: u16) -> ^sc.Schema {
    #partial switch Kind(kind) {
    case .Inputs, .Inputs_Compact:
        return &c.inputs
    case .Observation, .Observation_Compact:
        return &c.observation
    case .Action:
        return &c.action
    case .Facts, .Recent_Facts_Compact:
        return &c.facts
    case .Snapshot, .Snapshot_Delta, .Snapshot_Delta_Lz4, .Snapshot_Delta_Shuffled, .Snapshot_Compact:
        return &c.snapshot
    case .Heartbeat:
        return &c.request
    case .Snapshot_Ack, .Baseline_Miss:
        return &c.snapshot_ack
    case .Snapshot_Part, .Snapshot_Parity:
        return &c.snapshot_part
    case .Recent_Facts, .Recent_Actions:
        return &c.recent_facts
    case .Facts_Request:
        return &c.facts_request
    }
    return nil
}

// Only the transport boundary converts the outer header. Canonical frame
// bytes in caches, fragmented snapshots and fact bundles are unchanged.
@(private)
outgoing :: proc(c: ^Codecs, packet: []u8) -> []u8 {
    meta, _, report := sc.inspect(packet)
    if report.error == .None && connected_schema(c, meta.kind) != nil {
        return sc.shorten_packet(packet)
    }
    return packet
}

// Keep room to restore the prefix without moving the payload. Budget receive
// work against the expanded size, including packets from untrusted peers.
// When a full maximum-size packet fits, always offer the whole transport limit.
@(private)
receive_space :: proc(buffer: []u8, remaining: int) -> []u8 {
    n := remaining >= tr.MAX_PACKET_BYTES ? tr.MAX_PACKET_BYTES : max(0, remaining - sc.CONNECTED_HEADROOM)
    return buffer[sc.CONNECTED_HEADROOM:][:n]
}

@(private)
incoming :: proc(c: ^Codecs, cfg: ^Config, buffer: []u8, count: int) -> []u8 {
    packet := buffer[sc.CONNECTED_HEADROOM:][:count]
    kind, _, ok := sc.packet_route(packet)
    if !ok {return nil}
    schema := connected_schema(c, kind)
    if !sc.is_connected_packet(packet) {
        return schema == nil ? packet : nil
    }
    if schema == nil {return nil}
    full := sc.restore_packet(
        buffer[:sc.CONNECTED_HEADROOM + count],
        schema.fingerprint,
        {kind = kind, epoch = cfg.epoch, content = cfg.content},
    )
    if len(full) > tr.MAX_PACKET_BYTES {return nil}
    // All callers still run the ordinary unpack checks before applying data.
    return full
}

@(private)
client_send_frame :: proc(c: ^Client($S, $C, $A, $E, $N), channel: tr.Channel, packet: []u8) -> tr.Send_Result {
    bytes := outgoing(&c.codecs, packet)
    result := tr.send(&c.wire, c.authority, channel, bytes)
    if result == .Sent {
        c.stats.tx_packets += 1
        c.stats.tx_bytes += u64(len(bytes))
        c.stats.envelope_bytes_saved += u64(len(packet) - len(bytes))
    }
    return result
}

// For packet capture, routers and diagnostic tools with a known session.
// Returns a canonical view into scratch, still requiring normal unpack checks.
// Transport receive uses the same expansion directly in the receive buffer.
canonical_delivery :: proc(peer: ^$P, data, scratch: []u8) -> []u8 {
    if len(data) > tr.MAX_PACKET_BYTES || len(scratch) < sc.CONNECTED_HEADROOM + len(data) {return nil}
    copy(scratch[sc.CONNECTED_HEADROOM:], data)
    return incoming(&peer.codecs, &peer.cfg, scratch, len(data))
}
