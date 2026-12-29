// Is worker dispatch worthwhile for a visibility query? Measure a warm
// synchronous partition and the same partition split across two cores.
// The outputs remain separate so the worker case pays no merge cost.
package benchmark

import r "godot:kit/render"
import "core:fmt"
import "core:mem"
import "core:slice"
import "core:sync"
import "core:thread"
import "core:time"

Job :: struct {
    view: r.View,
    rows: []r.Row,
    full, reduced: r.Stream,
    start, done: sync.Sema,
    stop: bool,
}

run :: proc(job: ^Job) {
    r.partition(&job.view, job.rows, 1, &job.full, &job.reduced)
    r.submitted(&job.full)
    r.submitted(&job.reduced)
}

worker :: proc(data: rawptr) {
    job := (^Job)(data)
    for {
        sync.sema_wait(&job.start)
        if job.stop {return}
        run(job)
        sync.sema_post(&job.done)
    }
}

check :: proc(all, a, b: ^r.Stream) {
    assert(all.used == a.used + b.used)
    for row, i in a.rows[:a.used] {assert(row == all.rows[i])}
    for row, i in b.rows[:b.used] {assert(row == all.rows[i + a.used])}
}

measure :: proc(count: int) {
    source := make([]r.Row, count)
    defer delete(source)
    for &row, i in source {
        row[3], row[11] = f32(i*71 % 641)-320, f32(i*43 % 479)-239
        row[0], row[5], row[10], row[15] = 1, 1, 1, 1
    }
    track: mem.Tracking_Allocator
    mem.tracking_allocator_init(&track, context.allocator)
    defer mem.tracking_allocator_destroy(&track)
    ctx := context
    ctx.allocator = mem.tracking_allocator(&track)
    view := r.View{reach=225, forward={0,0,-1}, focal_pixels=800, detail_pixels=16,
        sides={{.7,0,.7},{-.7,0,.7},{0,.8,.6},{0,-.8,.6}}}
    all := Job{rows=source,view=view}
    a := Job{rows=source[:count/2],view=view}
    b := Job{rows=source[count/2:],view=view}
    defer {
        for job in ([3]^Job{&all,&a,&b}) {
            r.destroy(&job.full)
            r.destroy(&job.reduced)
        }
    }
    t := thread.create_and_start_with_data(&b, worker, init_context=ctx)
    defer {
        b.stop = true
        sync.sema_post(&b.start)
        thread.join(t)
        thread.destroy(t)
    }
    N :: 500
    parallel, serial: [N]i64
    allocs: i64
    for i in -64..<N {
        context = ctx
        x := f32(i % 32)
        all.view.eye.x, a.view.eye.x, b.view.eye.x = x, x, x
        if i == 0 {allocs = track.total_allocation_count}
        start := time.tick_now()
        run(&all)
        mid := time.tick_now()
        sync.sema_post(&b.start)
        run(&a)
        sync.sema_wait(&b.done)
        end := time.tick_now()
        if i >= 0 {
            serial[i] = time.duration_nanoseconds(time.tick_diff(start,mid))
            parallel[i] = time.duration_nanoseconds(time.tick_diff(mid,end))
        }
        check(&all.full,&a.full,&b.full)
        check(&all.reduced,&a.reduced,&b.reduced)
    }
    slice.sort(serial[:])
    slice.sort(parallel[:])
    fmt.printf("rows=%d serial_p50/p95_us=%.2f/%.2f split_p50/p95_us=%.2f/%.2f steady_allocs=%d\n",
        count, f64(serial[N/2])*.001, f64(serial[N*95/100])*.001,
        f64(parallel[N/2])*.001, f64(parallel[N*95/100])*.001,track.total_allocation_count-allocs)
}

main :: proc() {
    for n in ([4]int{2048,8192,16384,65536}) {measure(n)}
}
