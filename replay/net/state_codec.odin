package replay_net

import r "godot:replay"
import sc "godot:replay/schema"
import tr "godot:replay/transport"

// Fixed canonical bytes keep delta baselines and packet budgets independent
// of a native State's size. Change id whenever the byte interpretation changes.
State_Layout :: struct {
    id:    u64,
    bytes: int,
}

// Optional public value codec. The game owns the portable representation,
// range checks and reconstruction. The runner still owns packet metadata,
// validated held controls, action results, delivery and correction. Callbacks
// are pure and must reject malformed data. Decode starts with a zero State.
State_Codec :: struct($State: typeid) {
    layout: State_Layout,
    encode: proc(value: State, dst: []u8) -> bool,
    decode: proc(src: []u8, dst: ^State) -> bool,
}

@(private)
state_layout_valid :: proc(layout: State_Layout) -> bool {
    return layout == {} || layout.id != 0 && layout.bytes > 0 && layout.bytes <= tr.MAX_PACKET_BYTES - sc.HEADER_BYTES
}

@(private)
state_codec_valid :: proc(codec: State_Codec($S)) -> bool {
    if codec.layout == {} {
        return codec.encode == nil && codec.decode == nil
    }

    return (
        state_layout_valid(codec.layout) &&
        codec.encode != nil &&
        codec.decode != nil &&
        r.value_supported(S) &&
        sc.allows_custom_public_codec(S)
    )
}

@(private)
snapshot_bytes :: proc(c: ^Codecs) -> int {
    return c.snapshot.wire_size + c.layout.bytes
}

@(private)
welcome_bytes :: proc(c: ^Codecs) -> int {
    return c.welcome.wire_size + c.layout.bytes
}

@(private)
largest_packet :: proc(c: ^Codecs) -> int {
    return max(welcome_bytes(c), max(snapshot_bytes(c), c.facts.wire_size)) + sc.HEADER_BYTES
}

// Keep the metadata in the regular validated schemas. For a custom payload,
// the frame's state field holds the codec ID, followed after the prefix by
// exactly layout.bytes. A malformed prefix never invokes the game decoder.
@(private)
welcome_fields :: proc(dst: ^Welcome_Packet($D, $C, $N), src: ^Welcome_Packet($S, C, N)) {
    dst.generation = src.generation
    dst.serial = src.serial
    dst.seat = src.seat
    dst.echo_ms = src.echo_ms
    dst.action_settled = src.action_settled
    dst.action_received = src.action_received
    dst.completed_count = src.completed_count
    dst.completed = src.completed
    dst.frame.tick = src.frame.tick
    dst.held = src.held
}

@(private)
snapshot_fields :: proc(dst: ^Snapshot_Packet($D, $C, $N), src: ^Snapshot_Packet($S, C, N)) {
    dst.snapshot_id = src.snapshot_id
    dst.generation = src.generation
    dst.serial = src.serial
    dst.action_settled = src.action_settled
    dst.input_newest = src.input_newest
    dst.frame.tick = src.frame.tick
    dst.held = src.held
}

@(private)
pack_welcome :: proc(
    c: ^Codecs,
    codec: State_Codec($S),
    packet: ^Welcome_Packet(S, $C, $N),
    meta: sc.Envelope_Meta,
    dst: []u8,
) -> bool {
    if c.layout.id == 0 {
        return sc.pack(&c.welcome, packet^, meta, dst).error == .None
    }

    prefix: Welcome_Packet(u64, C, N)
    welcome_fields(&prefix, packet)
    prefix.frame.state = c.layout.id

    if len(dst) < sc.HEADER_BYTES + welcome_bytes(c) {
        return false
    }

    body := dst[sc.HEADER_BYTES:sc.HEADER_BYTES + welcome_bytes(c)]

    if sc.encode(&c.welcome, prefix, body).error != .None {
        return false
    }

    payload := body[c.welcome.wire_size:]
    clear_bytes(payload)

    if !codec.encode(packet.frame.state, payload) {
        return false
    }

    return sc.pack_bytes(c.welcome.fingerprint, meta, body, dst).error == .None
}

@(private)
unpack_welcome :: proc(
    c: ^Codecs,
    codec: State_Codec($S),
    packet: ^Welcome_Packet(S, $C, $N),
    src: []u8,
    meta: sc.Envelope_Meta,
) -> bool {
    if c.layout.id == 0 {
        _, report := sc.unpack(&c.welcome, packet, src, meta)
        return report.error == .None
    }

    _, body, report := sc.unpack_bytes(c.welcome.fingerprint, src, meta)

    if report.error != .None || len(body) != welcome_bytes(c) {
        return false
    }

    prefix: Welcome_Packet(u64, C, N)

    if sc.decode(&c.welcome, &prefix, body[:c.welcome.wire_size]).error != .None || prefix.frame.state != c.layout.id {
        return false
    }

    value: S

    if !codec.decode(body[c.welcome.wire_size:], &value) {
        return false
    }

    welcome_fields(packet, &prefix)
    packet.frame.state = value
    return true
}

@(private)
encode_snapshot :: proc(c: ^Codecs, codec: State_Codec($S), packet: ^Snapshot_Packet(S, $C, $N), dst: []u8) -> bool {
    if c.layout.id == 0 {
        return sc.encode(&c.snapshot, packet^, dst).error == .None
    }

    prefix: Snapshot_Packet(u64, C, N)
    snapshot_fields(&prefix, packet)
    prefix.frame.state = c.layout.id

    if len(dst) != snapshot_bytes(c) || sc.encode(&c.snapshot, prefix, dst).error != .None {
        return false
    }

    payload := dst[c.snapshot.wire_size:]
    clear_bytes(payload)
    return codec.encode(packet.frame.state, payload)
}

@(private)
decode_snapshot :: proc(c: ^Codecs, codec: State_Codec($S), packet: ^Snapshot_Packet(S, $C, $N), src: []u8) -> bool {
    if c.layout.id == 0 {
        return sc.decode(&c.snapshot, packet, src).error == .None
    }

    if len(src) != snapshot_bytes(c) {
        return false
    }

    prefix: Snapshot_Packet(u64, C, N)

    if sc.decode(&c.snapshot, &prefix, src[:c.snapshot.wire_size]).error != .None ||
       prefix.frame.state != c.layout.id {
        return false
    }

    value: S

    if !codec.decode(src[c.snapshot.wire_size:], &value) {
        return false
    }

    snapshot_fields(packet, &prefix)
    packet.frame.state = value
    return true
}

@(private)
clear_bytes :: proc(bytes: []u8) {
    for &b in bytes {
        b = 0
    }
}
