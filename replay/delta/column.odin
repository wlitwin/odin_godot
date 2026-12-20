package replay_delta

import "base:intrinsics"

// A column of up to 64 signed prediction errors. A zero header means
// every prediction was exact. Otherwise choose the smaller of a packed
// dense array and a changed-row mask followed by just the nonzero values.
// Size and layout are independent of the native integer representation.
encode_column :: proc(values: []i32, dst: []u8) -> (n: int, ok: bool) {
    if len(values) < 1 || len(values) > 64 || len(dst) == 0 {
        return
    }

    changed: u64
    peak: u32

    for v, i in values {
        if v != 0 {
            changed |= u64(1) << uint(i)
            peak |= (u32(v) << 1) ~ u32(v >> 31)
        }
    }

    if changed == 0 {
        dst[0] = 0
        return 1, true
    }

    bits := 32 - int(intrinsics.count_leading_zeros(peak))
    mask_bytes := (len(values) + 7) / 8
    sparse := mask_bytes + (bits * int(intrinsics.count_ones(changed)) + 7) / 8
    dense := (bits * len(values) + 7) / 8

    if len(dst) < 1 + min(sparse, dense) {
        return
    }

    dst[0] = u8(bits)
    n = 1

    if sparse < dense {
        dst[0] |= 128

        for i in 0 ..< mask_bytes {
            dst[n] = u8(changed >> uint(i * 8))
            n += 1
        }
    }

    pending: u64
    count: uint

    for v in values {
        if sparse < dense && v == 0 {
            continue
        }

        pending |= u64((u32(v) << 1) ~ u32(v >> 31)) << count
        count += uint(bits)

        for count >= 8 {
            dst[n] = u8(pending)
            n += 1
            count -= 8
            pending >>= 8
        }
    }

    if count != 0 {
        dst[n] = u8(pending)
        n += 1
    }

    return n, true
}

decode_column :: proc(src: []u8, values: []i32) -> (n: int, ok: bool) {
    if len(values) < 1 || len(values) > 64 || len(src) == 0 {
        return
    }

    if src[0] == 0 {
        for &v in values {
            v = 0
        }

        return 1, true
    }

    bits := uint(src[0] & 127)

    if bits == 0 || bits > 32 {
        return
    }

    n = 1
    mask := ~u64(0)
    rows := len(values)

    if src[0] & 128 != 0 {
        size := (rows + 7) / 8

        if len(src) < 1 + size {
            return 0, false
        }

        mask = 0

        for i in 0 ..< size {
            mask |= u64(src[n]) << uint(i * 8)
            n += 1
        }

        if mask == 0 || mask >> uint(rows) != 0 {
            return 0, false
        }

        rows = int(intrinsics.count_ones(mask))
    }

    if len(src) < n + (rows * int(bits) + 7) / 8 {
        return 0, false
    }

    pending: u64
    count: uint
    low := (u64(1) << bits) - 1

    for &v, i in values {
        if mask & (u64(1) << uint(i)) == 0 {
            v = 0
            continue
        }

        for count < bits {
            pending |= u64(src[n]) << count
            n += 1
            count += 8
        }

        code := u32(pending & low)
        v = i32(code >> 1) ~ -i32(code & 1)
        pending >>= bits
        count -= bits
    }

    return n, true
}
