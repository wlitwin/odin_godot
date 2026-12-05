//gd:extends Node
//gd:class UIProbe
package ui_probe

import gd "godot:godot"
import "godot:gdext"
import gui "godot:ui"
import binding "godot:ui/bindings"
import boot "godot:kit/boot"
import session "godot:kit/session"
import comms "godot:kit/comms"
import "core:fmt"

UIProbe :: struct {
    owner:       gd.Node,
    frame_count: i64,
}

@(gd_method = "owned_return")
ui_probe_validate :: proc(self: ^UIProbe, node: gd.Node, kind: i64) -> gd.String {
    result := binding.resolve(node, binding.Kind(kind))
    return gd.new_string_odin(binding.text(&result.report))
}

@(gd_method = "owned_return")
ui_probe_prepare :: proc(self: ^UIProbe, lobby, chat, score: gd.Packed_Scene) -> gd.String {
    prepared, report := gui.prepare_scenes(lobby, chat, score)
    defer gui.prepared_destroy(&prepared)
    return gd.new_string_odin(gui.binding_report_text(&report))
}

@(gd_method)
ui_probe_attach :: proc(self: ^UIProbe, lobby, chat, score: gd.Packed_Scene) -> i64 {
    b: boot.Boot
    s: session.Session
    c: comms.Comms
    before := gd.node_get_child_count(self.owner, false)
    ok := boot.boot_attach(
        &b,
        self.owner,
        &s,
        &c,
        boot.Options {
            lobby_scene = lobby,
            chat_scene = chat,
            score_scene = score,
            methods = boot.Methods{host = "noop", join = "noop", start = "noop"},
        },
    )

    if ok {
        boot.boot_detach(&b)
        comms.comms_destroy(&c)
        session.session_destroy(&s)
        return 0
    }

    return(
        b.ses == nil && b.ui_layer == nil && b.wire.node == nil && gd.node_get_child_count(self.owner, false) == before ? 1 : 2 \
    )
}

// Attach the three widgets (stock for nil scenes) under the probe and paint one
// fixed roster and chat log; runtime.gd reads the painted controls back. The
// widget nodes stay in the tree for the caller to inspect and free.
@(gd_method = "owned_return")
ui_probe_paint :: proc(self: ^UIProbe, lobby, chat, score: gd.Packed_Scene) -> gd.String {
    prepared, report := gui.prepare_scenes(lobby, chat, score)
    defer gui.prepared_destroy(&prepared)

    if report.count > 0 {
        return gd.new_string_odin(gui.binding_report_text(&report))
    }

    l, c, s, ok := gui.attach_scenes(&prepared, self.owner, "Probe")

    if !ok {
        return gd.new_string_odin("attach failed")
    }

    defer gui.lobby_destroy(&l)
    defer gui.chat_destroy(&c)
    defer gui.score_destroy(&s)
    ann := [?]string{"3", "red"}
    bo := [?]string{"1", "blue"}
    rows := [?]gui.Roster_Row {
        {name = "Ann", leader = true, host = true, local = true, present = true, cells = ann[:]},
        {name = "Bo", present = true, ping_ms = 42, cells = bo[:]},
        {name = "Cy"},
        {name = "Di", present = true, watching = true},
        {name = "Ed", present = true, ready = .Ready},
        {name = "Fy", present = true, ready = .Waiting, ping_ms = 7},
    }
    columns := [?]string{"kills", "look"}
    roster := gui.Roster {
        rows    = rows[:],
        columns = columns[:],
    }
    gui.score_hide(&s, "look")
    gui.lobby_refresh(&l, roster)
    gui.score_refresh(&s, roster)
    lines: [gui.CHAT_SHOW + 2]gui.Chat_Line

    for &line, i in lines {
        line = {
            name = "Ann",
            text = fmt.tprintf("line %d", i),
        }
    }

    lines[0] = {
        text   = "Bo joined",
        system = true,
    }
    lines[len(lines) - 1] = {
        name = "Bo",
        text = "[b]literal[/b]",
    }
    gui.chat_refresh(&c, lines[:])
    return gd.new_string_odin("")
}

@(gd_method)
ui_probe_noop :: proc(self: ^UIProbe) {}

ui_probe_process :: proc(self: ^UIProbe, delta: f64) {
    self.frame_count += 1
}

@(gd_method)
ui_probe_frames :: proc(self: ^UIProbe) -> i64 {
    return self.frame_count
}
