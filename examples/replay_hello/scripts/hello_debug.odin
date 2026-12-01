package replay_hello

// Optional debugging tools for the Hello scene (hello.odin). The game does not
// need them to run, and an ordinary launch creates none of their nodes. Set the
// scene's `debug_enabled` property, or launch with REPLAY_DEBUG=1, to add:
//
// - the diagnostic overlay: F8 shows or hides it, F9 audits recent history;
// - the history dock: F10 pauses to inspect any retained tick, edit fields of a
//   copied frame, then resume the original future or branch from that frame;
// - recording export, and playback of a loaded recording with an option to
//   continue the game from one of its frames.
//
// It also holds the Godot-callable pause and rewind, and the rule that controls
// held through a pause count only after they are released.
//
// Guides: replay/godot/debug/debug.md, replay/godot/debug/scrubber.md,
// replay/diagnostic/recording.md and replay/diagnostic/playback.md.

import gd "godot:godot"
import r "godot:replay"
import game "../shared/hello"
import debuggd "godot:replay/godot/debug"

Hello_Debug :: struct {
    overlay:             debuggd.Debug_Overlay,
    scrubber:            debuggd.Debug_Scrubber,
    field_editor:        debuggd.Debug_Field_Editor(game.World),
    recording:           debuggd.Debug_Recording,
    playback:            debuggd.Debug_Playback(game.World, game.Input, game.Event),
    // Whether the game was already paused when inspection or playback began.
    inspect_was_paused:  bool,
    playback_was_paused: bool,
}

replay_hello_debug_open :: proc(self: ^ReplayHello) {
    if !self.debug_enabled && gd.launch_param("REPLAY_DEBUG", "debug", "0") != "1" {
        return
    }

    debuggd.debug_overlay_init(&self.debug.overlay, self.owner, true)
    debuggd.debug_scrubber_init(&self.debug.scrubber, self.owner)
    debuggd.debug_field_editor_init(&self.debug.field_editor, self.owner, game.network_state_valid)
    debuggd.debug_recording_init(&self.debug.recording, gd.node_get_parent(self.debug.scrubber.branch))
    debuggd.debug_playback_init(&self.debug.playback, self.owner)
}

replay_hello_debug_close :: proc(self: ^ReplayHello) {
    debuggd.debug_playback_destroy(&self.debug.playback)
    debuggd.debug_recording_destroy(&self.debug.recording)
    debuggd.debug_field_editor_destroy(&self.debug.field_editor)
    debuggd.debug_scrubber_destroy(&self.debug.scrubber)
    debuggd.debug_overlay_destroy(&self.debug.overlay)
}

// Run the tools for one render frame, before the game samples input. Returns
// true when a tool owns the frame: it has painted, and the game neither reads
// input nor advances.
replay_hello_debug_frame :: proc(self: ^ReplayHello, dt: f64) -> bool {
    if replay_hello_playback_frame(self, dt) {
        return true
    }

    // A loaded recording hides the live overlay and history dock.
    if self.debug.overlay.layer != nil {
        gd.canvas_layer_set_visible(
            self.debug.overlay.layer,
            !self.debug.playback.owns_pause && self.debug.overlay.visible,
        )
    }

    if self.debug.scrubber.layer != nil {
        gd.canvas_layer_set_visible(self.debug.scrubber.layer, !self.debug.playback.owns_pause)
    }

    if self.debug.playback.owns_pause {
        gd.canvas_item_set_visible(self.effect, false)
        replay_hello_paint(self)
        return true
    }

    if self.debug.recording.pending {
        debuggd.debug_recording_frame(
            &self.debug.recording,
            &self.timeline,
            game.RECORDING_CONTEXT,
            gd.launch_param("REPLAY_RECORDING_PATH", "recording_path", "user://hello.rplrec"),
            "hello.rplrec",
        )
    }

    return replay_hello_inspection_frame(self)
}

// The overlay samples the timeline after the rest of the frame. It is idle while
// a loaded recording is on screen.
replay_hello_debug_overlay_frame :: proc(self: ^ReplayHello) {
    if !self.debug.playback.owns_pause {
        debuggd.debug_timeline_frame(&self.debug.overlay, &self.timeline)
    }
}

// Loaded recordings: opening one pauses the game, Return to game restores it,
// and Continue from recording restarts the game from the frame on screen.
replay_hello_playback_frame :: proc(self: ^ReplayHello, dt: f64) -> bool {
    switch debuggd.debug_playback_frame(&self.debug.playback, game.RECORDING_CONTEXT, game.recording_model(), dt) {
    case .Enter:
        if self.debug.scrubber.active {
            replay_hello_inspection_leave(self)
            debuggd.debug_scrubber_end(&self.debug.scrubber)
        }

        self.debug.playback_was_paused = self.clock.paused
        self.clock.paused = true
        self.clock.accumulator = 0
        self.buttons = {}
        self.flash = 0
    case .Leave:
        replay_hello_playback_leave(self)
        replay_hello_paint(self)
        return true
    case .Branch:
        frame, ok := debuggd.debug_playback_read(&self.debug.playback)

        if ok && self.epoch < max(u64) {
            replay_hello_reset_to(self, frame)
        }

        replay_hello_paint(self)
        return true
    case .None:
    }

    return false
}

// History inspection: F10 pauses the game on its current tick, Resume restores
// it with its original future, and Branch restarts the game from the selected,
// possibly edited, frame.
replay_hello_inspection_frame :: proc(self: ^ReplayHello) -> bool {
    action := debuggd.debug_scrubber_frame(&self.debug.scrubber, &self.timeline)
    debuggd.debug_field_editor_frame(&self.debug.field_editor, &self.debug.scrubber, &self.timeline)

    switch action {
    case .Inspect:
        self.debug.inspect_was_paused = self.clock.paused
        self.clock.paused = true
        self.clock.accumulator = 0
        self.buttons = {}
    case .Resume, .Invalidated:
        replay_hello_inspection_leave(self)
        replay_hello_paint(self)
        return true
    case .Branch:
        frame, ok := debuggd.debug_field_editor_read(&self.debug.field_editor)

        if ok && self.epoch < max(u64) {
            replay_hello_reset_to(self, frame)
        }

        replay_hello_paint(self)
        return true
    case .None:
    }

    if self.debug.scrubber.active {
        gd.canvas_item_set_visible(self.effect, false)
        replay_hello_paint(self)
        return true
    }

    return false
}

replay_hello_inspection_leave :: proc(self: ^ReplayHello) {
    debuggd.debug_field_editor_end(&self.debug.field_editor)
    self.clock.paused = self.debug.inspect_was_paused
    self.clock.accumulator = 0
    self.buttons = {}
    self.flash = 0
    self.debug_input_gate = true
    gd.canvas_item_set_visible(self.effect, false)
}

replay_hello_playback_leave :: proc(self: ^ReplayHello) {
    self.clock.paused = self.debug.playback_was_paused
    self.clock.accumulator = 0
    self.buttons = {}
    self.flash = 0
    self.debug_input_gate = true
    gd.canvas_item_set_visible(self.effect, false)
}

// Close inspection and playback before a reset replaces the history they show.
replay_hello_debug_end :: proc(self: ^ReplayHello) {
    if self.debug.playback.owns_pause {
        replay_hello_playback_leave(self)
        debuggd.debug_playback_end(&self.debug.playback)
    }

    if self.debug.scrubber.active {
        replay_hello_inspection_leave(self)
        debuggd.debug_scrubber_end(&self.debug.scrubber)
    }
}

// The frame a tool shows in place of the live head: the inspected, possibly
// edited, frame or the loaded recording's current frame. `showing` is false when
// no tool replaces the live frame; `ok` is false when one should but has no frame.
replay_hello_debug_shown_frame :: proc(self: ^ReplayHello) -> (frame: r.Frame(game.World), showing, ok: bool) {
    if self.debug.scrubber.active {
        frame, ok = debuggd.debug_field_editor_read(&self.debug.field_editor)

        if !ok {
            return
        }

        showing = true
    }

    if self.debug.playback.owns_pause && self.debug.playback.player.recording.ready {
        frame, ok = debuggd.debug_playback_read(&self.debug.playback)

        if !ok {
            return
        }

        showing = true
    }

    return frame, showing, true
}

// Pause or resume the fixed clock. Buffered presses and partial ticks are
// discarded, and controls held across either change count only after release.
@(gd_method)
replay_hello_pause :: proc(self: ^ReplayHello, paused: bool) {
    if self.clock.paused == paused {
        return
    }

    self.clock.paused = paused
    self.clock.accumulator = 0
    self.buttons = {}
    // Controls already held across either transition must be released first.
    self.debug_input_gate = replay_hello_input_active()
}

// Restart the game from a retained tick under a new presentation epoch. The
// original history is replaced, not rewritten.
@(gd_method)
replay_hello_rewind_to :: proc(self: ^ReplayHello, tick: gd.Int) -> bool {
    if tick < 0 {
        return false
    }

    frame, ok := r.read(&self.timeline, u64(tick))

    if !ok {
        return false
    }

    replay_hello_reset_to(self, frame)
    return true
}

// Whether gameplay controls count this frame. After a pause or a debugging tool
// sets the gate, it lifts once every gameplay control is released.
replay_hello_controls_live :: proc(self: ^ReplayHello) -> bool {
    if self.debug_input_gate && !replay_hello_input_active() {
        self.debug_input_gate = false
    }

    return !self.debug_input_gate
}

replay_hello_input_active :: proc() -> bool {
    return(
        gd.is_action_pressed("ui_accept") ||
        gd.is_action_just_pressed("ui_accept") ||
        gd.is_action_just_released("ui_accept") ||
        gd.is_action_pressed("ui_left") ||
        gd.is_action_pressed("ui_right") ||
        gd.is_action_pressed("ui_up") ||
        gd.is_action_pressed("ui_down") \
    )
}
