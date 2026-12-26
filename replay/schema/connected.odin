package replay_schema

import "base:intrinsics"

// Connected format v1. A record-oriented transport supplies the exact length.
// Bit pattern 11010xxx identifies v1 and xxx stores the tick width minus one.
// The full epoch, content and schema are implicit in the negotiated context.
// The canonical checksum stays in place immediately before the payload.
CONNECTED_TAG :: u8(0xd0)
CONNECTED_HEADROOM :: HEADER_BYTES - 11

connected_saving :: proc(tick: u64) -> int {
    width := max(1, 8 - int(intrinsics.count_leading_zeros(tick)) / 8)
    return HEADER_BYTES - (10 + width)
}

is_connected_packet :: proc(bytes: []u8) -> bool {
    return len(bytes) > 0 && bytes[0] & 0xf8 == CONNECTED_TAG
}

// Read only routing information. The returned kind and tick are untrusted.
// Use inspect for a standalone envelope and unpack for validation.
packet_route :: proc(src: []u8) -> (kind: u16, tick: u64, ok: bool) {
    if !is_connected_packet(src) {
        meta, _, report := inspect(src)
        return meta.kind, meta.tick, report.error == .None
    }
    width := 1 + int(src[0] & 7)
    if len(src) < 10 + width ||
       len(src) > 1024 * 1024 + 10 + width ||
       src[1] == 0 ||
       (width > 1 && src[width + 1] == 0) {return}
    return u16(src[1]), read_bits(src[2:2 + width], false), true
}

// Only for a locally packed, disposable send buffer. The returned suffix
// aliases the input. A kind outside the v1 range keeps its full envelope.
shorten_packet :: proc(src: []u8) -> []u8 {
    meta, _, report := inspect(src)
    if report.error != .None || meta.kind > 255 {return src}
    skip := connected_saving(meta.tick)
    width := HEADER_BYTES - 10 - skip
    dst := src[skip:]
    dst[0], dst[1] = CONNECTED_TAG | u8(width - 1), u8(meta.kind)
    write_bits(dst[2:2 + width], meta.tick, false)
    return dst
}

// Receive into buffer[CONNECTED_HEADROOM:] and pass the slice through the
// final received byte. Restore only the omitted prefix. As for inspect,
// the returned view is still untrusted until unpack or unpack_bytes checks
// the peer's original checksum and the logical schema. Never re-sign it.
restore_packet :: proc(buffer: []u8, fingerprint: u64, expected: Envelope_Meta) -> []u8 {
    if len(buffer) < CONNECTED_HEADROOM + 11 || expected.epoch == 0 {return nil}
    src := buffer[CONNECTED_HEADROOM:]
    if !is_connected_packet(src) {return nil}
    kind, tick, ok := packet_route(src)
    if !ok || kind != expected.kind {return nil}
    dst := buffer[CONNECTED_HEADROOM - connected_saving(tick):]
    prefix(dst, fingerprint, {kind, expected.epoch, tick, expected.content}, len(dst) - HEADER_BYTES)
    return dst
}
