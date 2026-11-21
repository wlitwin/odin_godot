package replay_quickdraw_test

import "core:fmt"
import "core:mem"
import "core:reflect"
import "core:slice"
import "core:testing"
import "core:time"
import r "godot:replay"
import net "godot:replay/net"
import game "../../examples/replay_quickdraw/shared/duel"

// Measure a receiving process that starts with archive bytes. The existing
// recovery tests separately check continued inputs, queued purchases and lives.
@(test)
cold_authority_restore_budget :: proc(t: ^testing.T) {
    model := game.model()
    source: net.Server(game.World, game.Controls, game.Action, game.Event, game.SEATS)
    testing.expect_value(
        t,
        net.server_init(&source, r.Frame(game.World){state = joined()}, model, {}, local_seat = 1),
        net.Error.None,
    )
    defer net.server_destroy(&source)
    net.server_set_local_token(&source, net.Token{0 = 55})

    for i in 0 ..< 30 {
        net.server_local(&source, game.Controls{buttons = i == 15 ? game.LOB : 0})
        testing.expect_value(t, net.server_step(&source), net.Error.None)
    }

    cp: net.Checkpoint(game.World, game.Controls, game.Action, game.SEATS)
    defer net.checkpoint_destroy(&cp)
    testing.expect_value(t, net.checkpoint_capture(&source, &cp), net.Error.None)
    bytes, encoded := net.checkpoint_encode(&cp, model)
    defer delete(bytes)
    testing.expect_value(t, encoded, net.Error.None)

    restore :: proc(t: ^testing.T, archive: []u8, expected: game.World) -> f64 {
        dest: net.Server(game.World, game.Controls, game.Action, game.Event, game.SEATS)
        decoded: net.Checkpoint(game.World, game.Controls, game.Action, game.SEATS)
        defer net.server_destroy(&dest)
        defer net.checkpoint_destroy(&decoded)
        start := time.tick_now()
        read := net.checkpoint_decode(&decoded, archive, game.model(), 1)

        if read != .None {
            testing.expect_value(t, read, net.Error.None)
            return 0
        }

        installed := net.server_restore(
            &dest,
            &decoded,
            game.model(),
            {},
            {epoch = 2, local_seat = 1, preserve_pending = true, retain_membership = true},
        )
        elapsed := time.duration_milliseconds(time.tick_since(start))
        testing.expect_value(t, installed, net.Error.None)
        frame, available := r.current(&dest.timeline)
        testing.expect(t, available && reflect.equal(frame.state, expected))
        return elapsed
    }

    spans: [15]f64

    for &value in spans {
        value = restore(t, bytes, cp.frame.state)
    }

    slice.sort(spans[:])

    tracking: mem.Tracking_Allocator
    mem.tracking_allocator_init(&tracking, context.allocator)
    defer mem.tracking_allocator_destroy(&tracking)

    {
        context.allocator = mem.tracking_allocator(&tracking)
        _ = restore(t, bytes, cp.frame.state)
    }

    testing.expect_value(t, tracking.current_memory_allocated, i64(0))
    fmt.printfln(
        "REPLAY_RESTORE ticks=30 n=15 snapshot_bytes=%d heap_peak_bytes=%d p50_ms=%.4f p95_ms=%.4f max_ms=%.4f",
        len(bytes),
        tracking.peak_memory_allocated,
        spans[7],
        spans[14],
        spans[14],
    )
}
