package replay_scrapyard

import "core:fmt"
import gd "godot:godot"
import "godot:launch"
import recording "../shared/recording"
import debuggd "godot:replay/godot/debug"

recording_ready :: proc(self: ^ReplayScrapyard) {
    if !self.development {
        return
    }

    parent := gd.get_node(self.owner, "UI/Menu/Scroll/Column")

    if !debuggd.debug_recording_init(&self.recording, parent) {
        return
    }

    save := self.menu_save
    gd.node_move_child(parent, self.recording.button, gd.Int(gd.node_get_index(save, false) + 1))
    tooltip := gd.new_string_odin(
        "Export recent simulation frames, controls, actions and verdicts for offline debugging",
    )
    gd.control_set_tooltip_text(self.recording.button, tooltip)
    gd.free_string(tooltip)
}

recording_frame :: proc(self: ^ReplayScrapyard) {
    if !self.recording.pending {
        return
    }

    if !self.development || !self.session.ready {
        self.recording.pending = false
        return
    }

    started := gd.time_get_ticks_usec(gd.singleton_time())
    path := launch.setting(SCRAP_ENV, "recording_path", "user://scrapyard.rplrec")

    if self.session.authority {
        debuggd.debug_recording_frame(
            &self.recording,
            &self.session.server.timeline,
            recording.CONTEXT,
            path,
            "scrapyard.rplrec",
        )
    } else {
        debuggd.debug_recording_frame(
            &self.recording,
            &self.session.client.timeline,
            recording.CONTEXT,
            path,
            "scrapyard.rplrec",
        )
    }

    result := self.recording.last
    gd.print(
        fmt.tprintf(
            "RSY_RECORDING exports=%d first=%d head=%d bytes=%d error=%v storage=%v authority=%v usec=%d",
            self.recording.exports,
            result.first,
            result.last,
            result.bytes,
            result.error,
            result.storage,
            self.session.authority,
            gd.time_get_ticks_usec(gd.singleton_time()) - started,
        ),
    )
}
