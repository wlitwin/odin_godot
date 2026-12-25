package replay_delta_test

import d "godot:replay/delta"
import "core:testing"

MODELS :: 2 * d.RANGE_COLUMN_MODELS + d.RANGE_BYTE_MODELS
Columns :: [2][64]i32

exercise :: proc(stream: ^d.Range_Stream, columns: ^Columns) -> bool {
    rows: d.Range_Rows
    for &col, i in columns {
        if !d.range_column(stream, i * d.RANGE_COLUMN_MODELS, &rows, col[:]) {return false}
    }
    for v in 0 ..< 256 {
        if d.range_byte(stream, 2 * d.RANGE_COLUMN_MODELS, u8(v)) != u8(v) {return false}
    }
    return true
}

@(test)
independent_range_packets :: proc(t: ^testing.T) {
    cols: Columns
    for i in 0 ..< 64 {
        cols[0][i] = i32(1) << uint(i % 32)
        if i >= 32 {cols[0][i] = ~cols[0][i]}
        if i % 5 == 0 {cols[1][i] = -1}
    }
    counts: [MODELS]d.Range_Count
    train := d.range_trainer(counts[:])
    testing.expect(t, exercise(&train, &cols))
    _, fit := d.range_finish(&train)
    testing.expect(t, fit)
    table: [MODELS * 2]u8
    model: [MODELS]d.Range_Probability
    testing.expect(t, d.range_freeze(counts[:], table[:]) && d.range_load(table[:], model[:]))
    testing.expect(t, !d.range_load(table[1:], model[:]))
    scratch := model
    packet: [2048]u8
    tx := d.range_encoder(packet[:], scratch[:])
    testing.expect(t, exercise(&tx, &cols))
    n, ok := d.range_finish(&tx)
    testing.expect(t, ok && n > 5)
    for size in 0 ..= n + 1 {
        scratch = model
        rx := d.range_decoder(packet[:size], scratch[:])
        out: Columns
        read := exercise(&rx, &out)
        _, valid := d.range_finish(&rx)
        testing.expect(t, (read && valid) == (size == n))
        if size == n {testing.expect(t, out == cols)}
    }
    scratch = model
    short := d.range_encoder(packet[:n - 1], scratch[:])
    exercise(&short, &cols)
    _, valid := d.range_finish(&short)
    testing.expect(t, !valid)
}

@(test)
range_boundaries :: proc(t: ^testing.T) {
    counts: [1]d.Range_Count
    train := d.range_trainer(counts[:])
    d.range_bit(&train, 0, 0)
    d.range_bit(&train, 0, 1)
    bytes: [8]u8
    testing.expect(t, d.range_freeze(counts[:], bytes[:2]) && bytes[0] == 0 && bytes[1] == 128)
    d.range_bit(&train, -1, 0)
    testing.expect(t, !train.valid)
    for i in 0 ..< 256 {
        bytes[0] = u8(i)
        r := d.range_decoder(bytes[:], nil)
        d.range_bit(&r, 0, 0)
        _, ok := d.range_finish(&r)
        testing.expect(t, !ok)
    }
}

@(test)
trained_columns_reset_after_loss :: proc(t: ^testing.T) {
    model: [MODELS]d.Range_Probability
    data: [MODELS * 2]u8
    state := u32(0x0f21a1ce)
    counts, reverse: [MODELS]d.Range_Count
    for pass in 0 ..< 2 {
        for i in 0 ..< 64 {
            stream := d.range_trainer(pass == 0 ? counts[:] : reverse[:])
            rows: d.Range_Rows
            values: [64]i32
            index := pass == 0 ? i : 63 - i
            values[index] = i32(index + 1)
            testing.expect(t, d.range_column(&stream, 0, &rows, values[:]))
            _, ok := d.range_finish(&stream)
            testing.expect(t, ok)
        }
    }
    testing.expect(t, counts == reverse)
    testing.expect(t, d.range_freeze(counts[:], data[:]) && d.range_load(data[:], model[:]))
    for tick in 1 ..= 512 {
        rows := tick % 64 + 1
        source: Columns
        for &col in source {
            for &x in col[:rows] {
                state = state * 1664525 + 1013904223
                if tick % 8 > int(state >> 29) {x = i32(state)}
            }
        }
        bytes: [4096]u8
        scratch := model
        tx := d.range_encoder(bytes[:], scratch[:])
        activity: d.Range_Rows
        for &col, i in source {
            testing.expect(t, d.range_column(&tx, i * d.RANGE_COLUMN_MODELS, &activity, col[:rows]))
        }
        n, ok := d.range_finish(&tx)
        testing.expect(t, ok)
        if tick % 7 == 3 {continue}
        scratch = model
        rx := d.range_decoder(bytes[:n], scratch[:])
        decoded: Columns
        activity = {}
        for &col, i in decoded {
            testing.expect(t, d.range_column(&rx, i * d.RANGE_COLUMN_MODELS, &activity, col[:rows]))
        }
        _, read := d.range_finish(&rx)
        testing.expect(t, read && source == decoded)
    }
}
