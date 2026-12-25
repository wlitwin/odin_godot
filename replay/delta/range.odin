package replay_delta

// Independent binary range streams. Each packet uses a private, mutable copy
// of its frozen probabilities. The caller owns all buffers and the ordering
// of contexts. Commit decoded scratch only after range_finish succeeds.
Range_Probability :: struct {
    fast, slow: u16,
}
Range_Count :: [2]u32
Range_Stream :: struct {
    mode:        enum {
        Encode,
        Decode,
        Train,
    },
    valid:       bool,
    bytes:       []u8,
    at:          int,
    models:      []Range_Probability,
    counts:      []Range_Count,
    width, code: u32,
    low:         u64,
    carry:       u8,
    pending:     int,
}

// Smoothed frequencies (zeros + 1/2) / (trials + 1). Integer arithmetic
// makes training independent of float modes, machine and traversal order.
range_freeze :: proc(counts: []Range_Count, dst: []u8) -> bool {
    if len(counts) == 0 || len(dst) != 2 * len(counts) {return false}
    for pair, i in counts {
        total := u64(pair[0]) + u64(pair[1]) + 1
        p := (65535 * (2 * u64(pair[0]) + 1) + total) / (2 * total)
        dst[2 * i], dst[2 * i + 1] = u8(p), u8(p >> 8)
    }
    return true
}

range_load :: proc(src: []u8, model: []Range_Probability) -> bool {
    if len(model) == 0 || len(src) != 2 * len(model) {return false}
    for &pair, i in model {
        p := u16(src[2 * i]) | u16(src[2 * i + 1]) << 8
        pair = {p, p}
    }
    return true
}

range_trainer :: proc(counts: []Range_Count) -> Range_Stream {
    return {mode = .Train, counts = counts, valid = len(counts) > 0}
}

range_encoder :: proc(dst: []u8, scratch: []Range_Probability) -> Range_Stream {
    return {mode = .Encode, bytes = dst, models = scratch, width = ~u32(0), pending = 1, valid = len(dst) >= 5}
}

range_decoder :: proc(src: []u8, scratch: []Range_Probability) -> Range_Stream {
    r := Range_Stream {
        mode   = .Decode,
        bytes  = src,
        models = scratch,
        width  = ~u32(0),
    }
    if len(src) < 5 || src[0] != 0 {return r}
    for b in src[1:5] {r.code = r.code << 8 | u32(b)}
    r.at, r.valid = 5, r.code < r.width
    return r
}

@(private)
range_emit :: proc(r: ^Range_Stream) {
    // Delay a possible carry through a run of FF bytes.
    if u32(r.low) < 0xff000000 || r.low >> 32 != 0 {
        if r.pending > len(r.bytes) - r.at {
            r.valid = false
            return
        }
        carry := u8(r.low >> 32)
        for r.pending > 0 {
            r.bytes[r.at] = r.carry + carry
            r.carry = 255
            r.at += 1
            r.pending -= 1
        }
        r.carry = u8(r.low >> 24)
    }
    r.pending += 1
    r.low = u64(u32(r.low) << 8)
}

// Never synthesize zeroes past the input. The encoder writes the entire
// lower endpoint, so a valid decoder finishes with no remainder or suffix.
range_finish :: proc(r: ^Range_Stream) -> (size: int, ok: bool) {
    if r.valid {
        switch r.mode {
        case .Encode:
            for _ in 0 ..< 5 {
                range_emit(r)
                if !r.valid {break}
            }
        case .Decode:
            r.valid = r.at == len(r.bytes) && r.code == 0
        case .Train:
        }
    }
    if !r.valid {return 0, false}
    r.valid = false
    return r.at, true
}

@(private)
range_split :: #force_inline proc(r: ^Range_Stream, prob: u32, value: u32) -> u32 {
    cut := u32((u64(r.width) * u64(prob)) >> 16)
    b := value
    if r.mode == .Decode {b = u32(r.code >= cut)}
    if b == 0 {
        r.width = cut
    } else {
        r.width -= cut
        if r.mode == .Decode {r.code -= cut} else {r.low += u64(cut)}
    }
    for r.width < 1 << 24 {
        r.width <<= 8
        if r.mode == .Decode {
            if r.at >= len(r.bytes) {r.valid = false; return 0}
            r.code = r.code << 8 | u32(r.bytes[r.at])
            r.at += 1
        } else {
            range_emit(r)
            if !r.valid {return 0}
        }
    }
    return b
}

// Pass 0 or 1 while encoding or training. The decoder ignores value.
range_bit :: proc(r: ^Range_Stream, index: int, value: u32) -> u32 {
    if !r.valid {return 0}
    if r.mode == .Train {
        if uint(index) >= uint(len(r.counts)) || value > 1 || r.counts[index][value] == ~u32(0) {
            r.valid = false
            return 0
        }
        r.counts[index][value] += 1
        return value
    }
    if uint(index) >= uint(len(r.models)) || (r.mode == .Encode && value > 1) {
        r.valid = false
        return 0
    }
    p := &r.models[index]
    prob := clamp((u32(p.fast) + u32(p.slow)) >> 1, 48, 65535 - 48)
    b := range_split(r, prob, value)
    if b == 0 {
        p.fast += (65535 - p.fast) >> 4
        p.slow += (65535 - p.slow) >> 7
    } else {
        p.fast -= p.fast >> 4
        p.slow -= p.slow >> 7
    }
    return b
}

RANGE_BYTE_MODELS :: 255

// One context for each internal node in a binary prefix tree.
range_byte :: proc(r: ^Range_Stream, start: int, value: u8) -> u8 {
    node := 1
    for i in 0 ..< 8 {
        b := range_bit(r, start + node - 1, (u32(value) >> uint(7 - i)) & 1)
        node = 2 * node + int(b)
    }
    return u8(node)
}
