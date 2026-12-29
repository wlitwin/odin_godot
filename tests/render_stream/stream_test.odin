package render_stream_test

import "core:testing"
import "core:mem"
import r "godot:kit/render"

@(test)
storage :: proc(t: ^testing.T) {
    s: r.Stream
    defer r.destroy(&s)
    a, b: r.Row
    a[3], a[15], b[3], b[15] = 42, .8, 74, .5
    r.push(&s,a)
    r.push(&s,b)
    data: [48]f32
    testing.expect(t, r.needs_upload(&s) && r.pack(&s,data[:],16))
    testing.expect(t, data[3] == 42 && data[19] == 74 && data[35] == 42 && data[31] == .5)
    testing.expect(t, r.pack(&s,data[:],12) && data[15] == 74 && data[39] == 74)
    testing.expect(t, !r.pack(&s,data[:16],16) && !r.pack(&s,data[:],8))
    r.submitted(&s)
    storage := raw_data(s.rows)
    r.begin(&s)
    r.push(&s,a)
    testing.expect(t, !r.needs_upload(&s))
    r.submitted(&s)
    r.begin(&s)
    r.push(&s,a)
    r.push(&s,b)
    testing.expect(t, r.needs_upload(&s) && raw_data(s.rows) == storage)
    r.submitted(&s)
    r.begin(&s)
    r.push(&s,b)
    testing.expect(t, r.needs_upload(&s))
    r.begin(&s)
    testing.expect(t, !r.needs_upload(&s))
}

@(test)
camera :: proc(t: ^testing.T) {
    view := r.View{forward={0,0,-1}, reach=100, sides={{1,0,0},{0,1,0},{-1,0,0},{0,-1,0}},
                   focal_pixels=600, detail_pixels=20}
    high, low: r.Stream
    defer r.destroy(&high)
    defer r.destroy(&low)
    rows: [5]r.Row
    rows[0][11], rows[1][11], rows[2][11], rows[3][11], rows[4][11] = -10,-40,-20,-100,-120
    rows[2][3] = 1
    r.partition(&view, rows[:], 1, &high, &low)
    testing.expect(t, high.used == 2 && low.used == 2 && high.rows[1] == rows[2])
    view.focal_pixels *= 5
    r.partition(&view, rows[:], 1, &high, &low)
    testing.expect(t, high.used == 4 && low.used == 0)
    view.eye.x = 5
    r.partition(&view, rows[:], 1, &high, &low)
    testing.expect(t, high.used == 0 && low.used == 0)
}

@(test)
warm_prefix :: proc(t: ^testing.T) {
    tracker: mem.Tracking_Allocator
    mem.tracking_allocator_init(&tracker, context.allocator)
    defer mem.tracking_allocator_destroy(&tracker)
    allocations: i64
    {
        context.allocator = mem.tracking_allocator(&tracker)
        s: r.Stream
        defer r.destroy(&s)
        dst: [16*64]f32
        for i in 0..<101 {
            r.begin(&s)
            for j in 0..<(64-i%13) {
                row: r.Row
                row[3],row[15] = f32(i+j), 1
                r.push(&s,row)
            }
            assert(r.pack(&s,dst[:],16))
            r.submitted(&s)
            if i == 0 {allocations = tracker.total_allocation_count}
        }
    }
    testing.expect(t, tracker.total_allocation_count == allocations)
    testing.expect(t, tracker.current_memory_allocated == 0)
}
