package replay_godot_debug

import "core:strings"
import gd "godot:godot"
import r "godot:replay"
import d "godot:replay/diagnostic"

// Every developer tool for a game that runs one local r.Timeline, owned
// together: the diagnostic overlay (F8 shows it, F9 audits), the history dock
// and its field editor (F10 inspects a retained tick), recording export, and
// playback of a loaded recording.
//
// While the history dock or a loaded recording is open, that tool owns the
// game's frame: the game draws debug_tools_shown_frame instead of its live
// head and does not advance. The bundle pauses the game's clock for that time
// and restores the earlier pause state when the tool closes. Branch and
// Continue from recording hand a complete frame back to the game, which
// restarts from it under its own reset rules.
//
// Keep the owner at a stable address from open to close: the tools' buttons
// call back into it.
Debug_Tools :: struct($S, $I, $E: typeid) {
    overlay:      Debug_Overlay,
    scrubber:     Debug_Scrubber,
    field_editor: Debug_Field_Editor(S),
    recording:    Debug_Recording,
    playback:     Debug_Playback(S, I, E),
    identity:     d.Recording_Context,
    model:        d.Recording_Model(S, I, E),
    path:         string, // where Export recording writes; owned
    open:         bool,
    holding:      bool, // a tool has paused the game's clock
    was_paused:   bool, // the clock's pause state before that
    owns_frame:   bool,
}

// Creates every tool under `parent`. `identity` and `model` check exported and
// loaded recordings, and `model.state_valid` checks field edits. A native build
// writes exports to `path`; a web build offers a download named after the
// path's last part. Returns false, with nothing created, if a tool cannot be
// created.
debug_tools_open :: proc(
    tools: ^Debug_Tools($S, $I, $E),
    parent: gd.Node,
    identity: d.Recording_Context,
    model: d.Recording_Model(S, I, E),
    path: string,
) -> bool {
    if tools.open || parent == nil {
        return false
    }

    tools.identity, tools.model = identity, model
    tools.path = strings.clone(path)
    tools.open = true

    if !debug_overlay_init(&tools.overlay, parent, true) ||
       !debug_scrubber_init(&tools.scrubber, parent) ||
       !debug_field_editor_init(&tools.field_editor, parent, model.state_valid) ||
       !debug_recording_init(&tools.recording, gd.node_get_parent(tools.scrubber.branch)) ||
       !debug_playback_init(&tools.playback, parent) {
        debug_tools_close(tools)
        return false
    }

    return true
}

debug_tools_close :: proc(tools: ^Debug_Tools($S, $I, $E)) {
    debug_playback_destroy(&tools.playback)
    debug_recording_destroy(&tools.recording)
    debug_field_editor_destroy(&tools.field_editor)
    debug_scrubber_destroy(&tools.scrubber)
    debug_overlay_destroy(&tools.overlay)
    delete(tools.path)
    tools^ = {}
}

// Runs the tools for one render frame, before the game reads input or
// advances. Returns a frame, with `branch` true, when someone chose Branch
// in the history dock or Continue from recording: the tools are closed by
// then, and the game restarts from that frame under a new presentation epoch.
debug_tools_frame :: proc(
    tools: ^Debug_Tools($S, $I, $E),
    t: ^r.Timeline(S, I, E),
    clock: ^r.Clock,
    dt: f64,
) -> (
    frame: r.Frame(S),
    branch: bool,
) {
    tools.owns_frame = false

    if !tools.open {
        return
    }

    held := tools.holding
    closing := false

    switch debug_playback_frame(&tools.playback, tools.identity, tools.model, dt) {
    case .Enter:
        // A loaded recording replaces history inspection.
        if tools.scrubber.active {
            debug_field_editor_end(&tools.field_editor)
            debug_scrubber_end(&tools.scrubber)
        }
    case .Leave:
        closing = true
    case .Branch:
        // Frames are received into their own variables and assigned one at a
        // time: a multi-value assignment loads a World-sized frame whole.
        read, ok := debug_playback_read(&tools.playback)
        frame = read
        branch = ok
        closing = true
    case .None:
    }

    // A loaded recording hides the live overlay and history dock.
    playing := tools.playback.owns_pause
    gd.canvas_layer_set_visible(tools.overlay.layer, !playing && tools.overlay.visible)
    gd.canvas_layer_set_visible(tools.scrubber.layer, !playing)

    if !playing && !closing {
        if tools.recording.pending {
            name := tools.path[strings.last_index_byte(tools.path, '/') + 1:]
            debug_recording_frame(&tools.recording, t, tools.identity, tools.path, name)
        }

        action := debug_scrubber_frame(&tools.scrubber, t)
        debug_field_editor_frame(&tools.field_editor, &tools.scrubber, t)

        if action == .Branch {
            read, ok := debug_field_editor_read(&tools.field_editor)
            frame = read
            branch = ok
        }

        debug_timeline_frame(&tools.overlay, t)
    }

    if branch {
        debug_tools_end(tools, clock)
    }

    active := tools.scrubber.active || tools.playback.owns_pause

    if active && !tools.holding {
        tools.was_paused, tools.holding = clock.paused, true
        clock.paused, clock.accumulator = true, 0
    } else if !active && tools.holding {
        clock.paused, clock.accumulator = tools.was_paused, 0
        tools.holding = false
    }

    // The frame in which a tool closes still belongs to it.
    tools.owns_frame = active || held
    return
}

// Whether a tool owns this frame: the game paints debug_tools_shown_frame and
// neither advances nor acts on gameplay input.
debug_tools_owns_frame :: proc(tools: ^Debug_Tools($S, $I, $E)) -> bool {
    return tools.owns_frame
}

// The frame a tool shows in place of the live head: the inspected, possibly
// edited, frame or the loaded recording's current frame. `showing` is false
// when no tool replaces the live frame; `ok` is false when one should but has
// no frame to show.
debug_tools_shown_frame :: proc(tools: ^Debug_Tools($S, $I, $E)) -> (frame: r.Frame(S), showing, ok: bool) {
    if tools.scrubber.active {
        edited, read := debug_field_editor_read(&tools.field_editor)

        if !read {
            return
        }

        frame = edited
        showing = true
    }

    if tools.playback.owns_pause && tools.playback.player.recording.ready {
        recorded, read := debug_playback_read(&tools.playback)

        if !read {
            return
        }

        frame = recorded
        showing = true
    }

    ok = true
    return
}

// Closes history inspection and recording playback, restoring the clock's
// pause state from before they opened. Call it before replacing the timeline
// they show, for example when the game restarts.
debug_tools_end :: proc(tools: ^Debug_Tools($S, $I, $E), clock: ^r.Clock) {
    if tools.playback.owns_pause {
        debug_playback_end(&tools.playback)
    }

    if tools.scrubber.active {
        debug_field_editor_end(&tools.field_editor)
        debug_scrubber_end(&tools.scrubber)
    }

    if tools.holding {
        clock.paused, clock.accumulator = tools.was_paused, 0
        tools.holding = false
    }
}
