package main
import "core:os"
import trace "godot:replay/transport/trace"
import schema "godot:replay/schema"
import claimball_trace "godot:tests/replay_claimball_trace/shared"

main :: proc() {
    assert(len(os.args) == 4 && (os.args[1] == "world" || os.args[1] == "effects"))
    bytes, error := os.read_entire_file(os.args[2], context.allocator)
    assert(error == nil)
    defer delete(bytes)
    log: trace.Log
    assert(trace.decode(&log, bytes) == .None)
    defer trace.destroy(&log)
    codec: schema.Schema
    assert(schema.init(&codec, claimball_trace.Frame).error == .None)
    defer schema.destroy(&codec)
    changed := false

    for e in log.entries {
        if e.operation != .Mark || e.peer != 2 {
            continue
        }

        frame: claimball_trace.Frame
        data := trace.payload(&log, e)
        assert(schema.decode(&codec, &frame, data).error == .None)

        if frame.world_tick == 0 || (os.args[1] == "effects" && frame.changes == 0) {
            continue
        }

        if os.args[1] == "world" {
            frame.world_hash ~= 1
        } else {
            frame.changes_hash ~= 1
        }

        assert(schema.encode(&codec, frame, data).error == .None)
        changed = true
        break
    }

    assert(changed)
    out, e := trace.encode(&log)
    assert(e == .None)
    defer delete(out)
    assert(os.write_entire_file(os.args[3], out) == nil)
}
