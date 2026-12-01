package replay_hello

// Read-only methods for the automated checks of the Hello scene. The game never
// calls them. GDScript test drivers call them by name: hello_test.gd in this
// example, and the drivers in tests/replay_hello_input, tests/replay_scrubber,
// tests/replay_recording and tests/replay_debug. Renaming one breaks those checks.

import "core:reflect"
import gd "godot:godot"
import r "godot:replay"

@(gd_method)
replay_hello_probe_tick :: proc(self: ^ReplayHello) -> gd.Int {
    frame, _ := r.current(&self.timeline)
    return gd.Int(frame.tick)
}

@(gd_method)
replay_hello_probe_x :: proc(self: ^ReplayHello) -> f64 {
    frame, _ := r.current(&self.timeline)
    actor, ok := r.pool_get(&frame.state.actors, frame.state.players[0])

    if !ok {
        return 0
    }

    return f64(actor.body.position[0])
}

@(gd_method)
replay_hello_probe_views :: proc(self: ^ReplayHello) -> gd.Int {
    return gd.Int(self.views.nodes.count)
}

@(gd_method)
replay_hello_probe_shots :: proc(self: ^ReplayHello) -> gd.Int {
    frame, _ := r.current(&self.timeline)
    return gd.Int(frame.state.shots)
}

@(gd_method)
replay_hello_probe_begins :: proc(self: ^ReplayHello) -> gd.Int {
    return gd.Int(self.begins)
}

// Re-executes the latest tick from its recorded input with r.audit, and reports
// whether the result matched and left the current frame unchanged.
@(gd_method)
replay_hello_probe_audit :: proc(self: ^ReplayHello) -> bool {
    frame, _ := r.current(&self.timeline)

    if frame.tick == 0 {
        return true
    }

    before := frame
    result := r.audit(&self.timeline, frame.tick)
    after, _ := r.current(&self.timeline)
    return result.error == .None && reflect.equal(before, after)
}

// State of the debugging tools in hello_debug.odin, by key; -1 for an unknown key.
@(gd_method)
replay_hello_probe_history :: proc(self: ^ReplayHello, key: string) -> gd.Int {
    s := &self.debug.scrubber

    switch key {
    case "active":
        return gd.Int(s.active)
    case "playback":
        return gd.Int(self.debug.playback.owns_pause)
    case "playback_selected":
        return gd.Int(self.debug.playback.player.selected)
    case "playback_first":
        return gd.Int(self.debug.playback.player.recording.base.tick)
    case "playback_head":
        return gd.Int(self.debug.playback.player.recording.header.head)
    case "playback_loads":
        return gd.Int(self.debug.playback.loads)
    case "playback_rejections":
        return gd.Int(self.debug.playback.rejections)
    case "playback_playing":
        return gd.Int(self.debug.playback.player.playing)
    case "exports":
        return gd.Int(self.debug.recording.exports)
    case "export_bytes":
        return gd.Int(self.debug.recording.last.bytes)
    case "edited":
        return gd.Int(self.debug.field_editor.dirty)
    case "first":
        return gd.Int(s.first)
    case "selected":
        return gd.Int(s.selected)
    case "last":
        return gd.Int(s.last)
    case "epoch":
        return gd.Int(self.epoch)
    }

    return -1
}
