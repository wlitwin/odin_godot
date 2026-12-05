package diagnostics_wasm

import r "godot:replay"
import schema "godot:replay/schema"
import diagnostic "godot:replay/diagnostic"

State :: struct {
    value: i32,
}

@(require) instantiate :: proc() {
    timeline: r.Timeline(State, u8, u8)
    r.init(&timeline, r.Frame(State){}, proc(w: ^State, input: u8, ctx: ^r.Step(u8)) {
        w.value += i32(input)
    })
    r.advance(&timeline, u8(1))
    capture: r.Audit_Capture(State, u8, u8)
    r.audit_capture(&timeline, 1, &capture)
    r.audit_capture_destroy(&capture)
    codec: schema.Schema
    schema.init(&codec, State)
    fields: [4]schema.Difference
    schema.diff(&codec, State{1}, State{2}, fields[:])
    text := schema.diff_value(&codec, fields[0], .Left)
    delete(text)
    schema.destroy(&codec)
    recording: diagnostic.Recording(State, u8, u8)
    diagnostic.recording_capture(&recording, &timeline, diagnostic.Recording_Context{1, 2, 60})
    bytes, _ := diagnostic.recording_encode(&recording)
    diagnostic.recording_destroy(&recording)
    diagnostic.recording_decode(&recording, bytes, diagnostic.Recording_Context{1, 2, 60})
    player: diagnostic.Playback(State, u8, u8)
    diagnostic.playback_load(
        &player,
        bytes,
        diagnostic.Recording_Context{1, 2, 60},
        diagnostic.Recording_Model(State, u8, u8){step = timeline.step},
    )
    diagnostic.playback_play(&player, true)
    diagnostic.playback_advance(&player, 0.1)
    diagnostic.playback_seek(&player, 0)
    diagnostic.playback_read(&player)
    diagnostic.playback_destroy(&player)
    delete(bytes)
    diagnostic.recording_verify(
        &recording,
        diagnostic.Recording_Context{1, 2, 60},
        diagnostic.Recording_Model(State, u8, u8){step = timeline.step},
        &capture,
    )
    diagnostic.recording_destroy(&recording)
    r.audit_capture_destroy(&capture)
    r.destroy(&timeline)
}
