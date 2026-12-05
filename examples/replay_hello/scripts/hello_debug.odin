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
// One debuggd.Debug_Tools owns all of them, and hello.odin runs it each frame.
// This file also holds the Godot-callable pause and rewind.
//
// Guides: replay/godot/debug/debug.md, replay/godot/debug/scrubber.md,
// replay/diagnostic/recording.md and replay/diagnostic/playback.md.

import gd "godot:godot"
import "godot:launch"
import r "godot:replay"
import game "../shared/hello"
import inputgd "godot:replay/godot/input"
import debuggd "godot:replay/godot/debug"

replay_hello_debug_open :: proc(self: ^ReplayHello) {
    if !self.debug_enabled && launch.setting(HELLO_ENV, "debug", "0") != "1" {
        return
    }

    debuggd.debug_tools_open(
        &self.debug,
        self.owner,
        game.RECORDING_CONTEXT,
        game.recording_model(),
        launch.setting(HELLO_ENV, "recording_path", "user://hello.rplrec"),
    )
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
    // The change passes through the capture as a gate, which holds back every
    // control that is down at this moment until it is released.
    inputgd.sample_controls(&self.controls, CONTROLS, {.Paused})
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
