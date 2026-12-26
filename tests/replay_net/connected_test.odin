package replay_net_test

import sc "godot:replay/schema"
import net "godot:replay/net"
import tr "godot:replay/transport"

// Fixtures that deliberately corrupt fields operate on the canonical layout.
// Preserve the received checksum until a test explicitly recomputes it.
capture_canonical :: proc(peer: ^$P, data: []u8) -> []u8 {
    scratch := make([]u8, sc.CONNECTED_HEADROOM + len(data))
    defer delete(scratch)
    canonical := net.canonical_delivery(peer, data, scratch)
    assert(len(canonical) >= sc.HEADER_BYTES)
    result := make([]u8, len(canonical))
    copy(result, canonical)
    return result
}

// Send a mutated connected packet through the actual wire layout. Keep the
// caller's copy intact so duplicates and reordering use exactly the same bytes.
send_connected :: proc(wire: ^tr.Transport, to: tr.Peer_Id, channel: tr.Channel, canonical: []u8) -> tr.Send_Result {
    header: [sc.HEADER_BYTES]u8
    copy(header[:], canonical)
    defer copy(canonical, header[:])
    return tr.send(wire, to, channel, sc.shorten_packet(canonical))
}

payload_at :: proc(packet: []u8) -> int {
    _, tick, ok := sc.packet_route(packet)
    assert(ok && sc.is_connected_packet(packet))
    return sc.HEADER_BYTES - sc.connected_saving(tick)
}
