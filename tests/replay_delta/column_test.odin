package replay_delta_test

import d "godot:replay/delta"
import "core:testing"

@(test)
column_roundtrip :: proc(t: ^testing.T) {
    for width in 1 ..= 64 {
        for count in 0 ..= width {
            before, after: [64]i32

            for i in 0 ..< count {
                before[width - i - 1] = i32(1) << uint(i % 32)

                if i % 2 == 0 {
                    before[width - i - 1] *= -1
                }
            }

            scratch: [257]u8
            n, ok := d.encode_column(before[:width], scratch[:])
            testing.expect(t, ok)
            after[0] = 7
            _, short := d.decode_column(scratch[:n - 1], after[:width])
            testing.expect(t, !short && after[0] == 7)
            used, decoded := d.decode_column(scratch[:n], after[:width])
            testing.expect(t, decoded && n == used && before == after)
        }
    }

    dst: [1]i32
    _, mask := d.decode_column([]u8{129, 2, 1}, dst[:])
    _, invalid := d.decode_column([]u8{33, 0}, dst[:])
    testing.expect(t, !mask && !invalid)
}
