package trace_wasm
import trace "godot:replay/transport/trace"
import transport "godot:replay/transport"

exercise :: proc() {
    log: trace.Log
    trace.init(&log)
    defer trace.destroy(&log)
    c: trace.Capture
    wire := trace.capture(&c, &log, transport.Transport{})
    transport.poll(&wire)
    trace.mark(&log, 1, 2)
    data, _ := trace.encode(&log)
    defer delete(data)
    decoded: trace.Log
    defer trace.destroy(&decoded)
    trace.decode(&decoded, data)
    p: trace.Replay
    wire = trace.replay(&p, &decoded)
    transport.status(&wire)
    trace.read_mark(&p, 1)
}
