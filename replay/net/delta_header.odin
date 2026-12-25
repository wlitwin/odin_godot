package replay_net

import "base:intrinsics"

// Retain both full digests. The generation and serial share a byte width,
// as do the baseline and target IDs. Select the fixed layout for wide IDs.
@(private)
Delta_Header :: struct {
    generation, serial, base_id, base_hash, target_id, target_hash: u64,
}

@(private)
id_width :: proc(a, b: u64) -> int {
    return 8 - int(intrinsics.count_leading_zeros(a | b | 1)) / 8
}

@(private)
delta_header_size :: proc(h: Delta_Header, compact: bool) -> int {
    if !compact {return DELTA_HEADER_BYTES}
    return min(DELTA_HEADER_BYTES, 17 + 2 * (id_width(h.generation, h.serial) + id_width(h.base_id, h.target_id)))
}

@(private)
write_delta_header :: proc(dst: []u8, h: Delta_Header, method: Kind) -> Kind {
    if len(dst) == DELTA_HEADER_BYTES {
        put64(dst[0:8], h.generation)
        put64(dst[8:16], h.serial)
        put64(dst[16:24], h.base_id)
        put64(dst[24:32], h.base_hash)
        put64(dst[32:40], h.target_id)
        put64(dst[40:48], h.target_hash)
        return method
    }
    a, b := id_width(h.generation, h.serial), id_width(h.base_id, h.target_id)
    tag := method == .Snapshot_Delta ? 0 : method == .Snapshot_Delta_Lz4 ? 1 : 2
    dst[0] = u8((a - 1) << 5 | (b - 1) << 2 | tag)
    at := 1
    for v, i in ([4]u64{h.generation, h.serial, h.base_id, h.target_id}) {
        for j in 0 ..< (i < 2 ? a : b) {
            dst[at] = u8(v >> uint(j * 8))
            at += 1
        }
    }
    put64(dst[at:], h.base_hash)
    put64(dst[at + 8:], h.target_hash)
    return .Snapshot_Compact
}

@(private)
read_delta_header :: proc(body: []u8, kind: Kind) -> (h: Delta_Header, method: Kind, size: int, ok: bool) {
    if kind != .Snapshot_Compact {
        if len(body) < DELTA_HEADER_BYTES + 2 {return}
        h = {get64(body), get64(body[8:]), get64(body[16:]), get64(body[24:]), get64(body[32:]), get64(body[40:])}
        return h, kind, DELTA_HEADER_BYTES, true
    }
    if len(body) == 0 || body[0] & 3 == 3 {return}
    a, b := int(body[0] >> 5) + 1, int((body[0] >> 2) & 7) + 1
    size = 17 + 2 * (a + b)
    if size >= DELTA_HEADER_BYTES || len(body) < size + 2 {return}
    methods := [3]Kind{.Snapshot_Delta, .Snapshot_Delta_Lz4, .Snapshot_Delta_Shuffled}
    method = methods[body[0] & 3]
    at := 1
    ids: [4]u64
    for &v, i in ids {
        for j in 0 ..< (i < 2 ? a : b) {
            v |= u64(body[at]) << uint(j * 8)
            at += 1
        }
    }
    if id_width(ids[0], ids[1]) != a ||
       id_width(ids[2], ids[3]) != b ||
       ids[0] == 0 ||
       ids[1] == 0 ||
       ids[2] == 0 ||
       ids[3] <= ids[2] {return}
    h = {ids[0], ids[1], ids[2], get64(body[at:]), ids[3], get64(body[at + 8:])}
    ok = true
    return
}
