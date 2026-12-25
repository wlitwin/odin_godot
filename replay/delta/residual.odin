package replay_delta

import "base:intrinsics"

// One independent set per field. Zero activity uses the last two rows
// and the number of other fields changed for this entity. Magnitude uses
// the preceding nonzero value's exponent bucket and two leading bits.
RANGE_COLUMN_MODELS :: 1 + 9 + 1 + 3 * 20 + 20 * 3
Range_Rows :: [64]u8

// Zero rows once per group, then visit each field in schema order. A
// failed read may modify scratch. The stream remains invalid until reset.
range_column :: proc(r: ^Range_Stream, start: int, rows: ^Range_Rows, values: []i32) -> bool {
    if len(values) < 1 || len(values) > len(rows^) {
        r.valid = false
        return false
    }
    reading := r.mode == .Decode
    changed: u32
    if !reading {
        for x in values {changed |= u32(x)}
    }
    if range_bit(r, start, u32(changed != 0)) == 0 {
        if reading {for &x in values {x = 0}}
        return r.valid
    }
    last, bucket := 0, 0
    any := false
    for &x, i in values {
        idx := start + 1 + 3 * int(rows[i]) + last
        if range_bit(r, idx, u32(!reading && x != 0)) == 0 {
            if reading {x = 0}
            last = max(0, last - 1)
            continue
        }
        any = true
        last = 2
        rows[i] = min(2, rows[i] + 1)
        neg := range_bit(r, start + 10, u32(!reading && x < 0)) != 0
        mag: u32
        high := 0
        if !reading {
            mag = neg ? 0 - u32(x) : u32(x)
            high = 31 - int(intrinsics.count_leading_zeros(mag))
        }
        e := 0
        for range_bit(r, start + 11 + bucket * 20 + min(e, 19), u32(e < high)) != 0 {
            e += 1
            if e > 31 {r.valid = false; return false}
        }
        bucket = e < 3 ? 1 : 2
        prefix := u32(1)
        for j in 0 ..< e {
            b := (mag >> uint(e - 1 - j)) & 1
            if j < 2 {
                position := j == 0 ? 0 : 1 + int(prefix & 1)
                b = range_bit(r, start + 71 + min(e, 19) * 3 + position, b)
            } else if r.mode != .Train && r.valid {
                b = range_split(r, 32768, b)
            }
            prefix = prefix << 1 | b
        }
        if !r.valid || prefix > 0x7fffffff + u32(neg) {
            r.valid = false
            return false
        }
        if reading {x = i32(neg ? 0 - prefix : prefix)}
    }
    if !any {r.valid = false}
    return r.valid
}
