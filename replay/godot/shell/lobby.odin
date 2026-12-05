package replay_godot_shell

import "core:fmt"
import gd "godot:godot"
import "godot:launch"
import co "godot:replay/comms"
import net "godot:replay/net"
import rgd "godot:replay/godot"
import rui "godot:replay/godot/ui"
import gui "godot:ui"

// The stock lobby, chat box and scoreboard (godot:ui) around a Replay run:
// open adopts the game's scenes, keys runs Enter-to-chat and the held
// scoreboard, chat_say and chat_frame carry the chat box over the game's
// comms, and status shows the lobby rows that fit the moment. The game fills
// the roster (rui.session_roster) and decides who may start.

// keys runs the chat and scoreboard keys once per frame (gui.chat_keys and
// gui.score_keys on Config.chat_key and Config.score_key): during a run,
// Enter opens the chat box when `comms` lets this player speak, Escape gives
// the keyboard back, and the scoreboard shows while Tab is held. Returns
// whether the keyboard belongs to a text field this frame (the chat box or
// one of the shell's fields): the game ignores its gameplay keys then.
keys :: proc(s: ^Shell($S, $C, $A, $E, $N), comms: ^co.Comms, running: bool) -> bool {
    if !s.opened {
        return false
    }

    typing := gui.chat_keys(&s.chat, s.config.chat_key, "ui_cancel", running && chat_open(s, comms))
    gui.score_keys(&s.score, s.config.score_key, running && !typing)
    return typing || focused(s)
}

// chat_say answers the chat box's text_submitted signal: it sends the line
// through `comms` and resets the box, or says in the chat notice why the line
// was not sent.
chat_say :: proc(s: ^Shell($S, $C, $A, $E, $N), comms: ^co.Comms, text: string) {
    if s.config.observer_names && comms.local.spectator && !comms.local.observer_name_allowed {
        gd.set_text(s.ui.chat_notice, "Connecting named observer chat…")
        return
    }

    if result := co.say(comms, text); result != .None {
        gd.set_text(s.ui.chat_notice, fmt.tprintf("Not sent: %v", result))
        return
    }

    gui.chat_sent(&s.chat)
    gd.set_text(s.ui.chat_notice, "")
}

// chat_frame repaints the chat box when the comms history changed, reports
// failed sends in the chat notice, lets the player type only when they may
// speak, and shows the box during a run once it has lines or the keyboard.
// Call it once per frame after rgd.session_comms_frame.
chat_frame :: proc(s: ^Shell($S, $C, $A, $E, $N), comms: ^co.Comms, running: bool) {
    if !s.opened {
        return
    }

    if s.chat_serial != comms.history_serial {
        gui.chat_refresh(&s.chat, rui.chat_lines(comms))
        s.chat_serial = comms.history_serial
    }

    for {
        receipt, found := co.poll_result(comms)

        if !found {
            break
        }

        if receipt.result != .None {
            gd.set_text(s.ui.chat_notice, fmt.tprintf("Message not sent: %v", receipt.result))
        }
    }

    gd.line_edit_set_editable(s.chat.input, comms.enabled && chat_open(s, comms))
    gui.chat_show(&s.chat, running && (comms.line_count > 0 || gui.chat_typing(&s.chat)))
}

// Whether this player may speak: with Config.observer_names, an observer
// waits until the room accepts the name it speaks under.
@(private)
chat_open :: proc(s: ^Shell($S, $C, $A, $E, $N), comms: ^co.Comms) -> bool {
    return comms.enabled && (!s.config.observer_names || !comms.local.spectator || comms.local.observer_name_allowed)
}

// Adopt the three scenes under the owner's `UI` layer, below the game's own
// controls there, or report why not.
@(private)
widgets_open :: proc(s: ^Shell($S, $C, $A, $E, $N), owner: gd.Node, scenes: Scenes) -> bool {
    layer := gd.get_node(owner, "UI")

    if layer == nil {
        gd.error("Replay shell: the owner has no UI layer for the lobby, chat and scoreboard")
        return false
    }

    prepared, report := gui.prepare_scenes(scenes.lobby, scenes.chat, scenes.score)
    defer gui.prepared_destroy(&prepared)

    if report.count > 0 {
        gui.report_binding_error(&report)
        return false
    }

    attached: bool
    s.lobby, s.chat, s.score, attached = gui.attach_scenes(&prepared, layer, s.config.title)

    if !attached {
        return false
    }

    for root, index in ([3]gd.Control{s.lobby.root, s.chat.root, s.score.root}) {
        gd.node_move_child(layer, root, gd.Int(index))
    }

    gui.chat_show(&s.chat, false)
    return true
}

@(private)
widgets_close :: proc(s: ^Shell($S, $C, $A, $E, $N)) {
    gui.lobby_destroy(&s.lobby)
    gui.chat_destroy(&s.chat)
    gui.score_destroy(&s.score)
}

// The chat box and scoreboard after a run: empty, hidden and without the
// keyboard.
@(private)
widgets_leave :: proc(s: ^Shell($S, $C, $A, $E, $N)) {
    if !s.opened {
        return
    }

    gui.chat_refresh(&s.chat, nil)
    gui.chat_clear_input(&s.chat)
    gd.control_release_focus(s.chat.input)
    gui.chat_show(&s.chat, false)
    gui.score_show(&s.score, false)
    gd.set_text(s.ui.chat_notice, "")
    gd.set_text(s.ui.save_notice, "")
    s.chat_serial = 0
}

// The lobby rows for the moment: the name, address and entry rows before a
// run, Leave during one, the native save file and resume rows before a run,
// the Save button for a direct run's authority, and the notice when a direct
// connection ended.
@(private)
lobby_status :: proc(
    s: ^Shell($S, $C, $A, $E, $N),
    session: ^rgd.Session(S, C, A, E, N),
    room: ^rgd.Room(S, C, A, E, N),
    running, playing, can_enter: bool,
) {
    u := &s.ui
    native := !gd.IS_WEB
    gd.canvas_item_set_visible(s.lobby.root, !playing)

    for row in ([3]gd.Canvas_Item{u.name_row, u.address_row, u.buttons_row}) {
        gd.canvas_item_set_visible(row, !running)
    }

    gd.canvas_item_set_visible(u.leave, running)
    gd.canvas_item_set_visible(u.saved_row, !running && native)
    gd.canvas_item_set_visible(u.resume_row, !running && native)
    coordinated := launch.setting_int(s.config.env, "coord_port", 0) != 0

    for button in u.resume {
        gd.base_button_set_disabled(button, running || !can_enter || coordinated)
    }

    can_save := running && session.ready && session.authority && !room.ready && native
    gd.canvas_item_set_visible(u.save, can_save)
    gd.base_button_set_disabled(u.save, !can_save || session.fenced)
    gd.canvas_item_set_visible(u.save_notice, running && !room.ready && native)

    for button in u.entries {
        gd.base_button_set_disabled(button, running || !can_enter || !profile_available(s))
    }

    gd.line_edit_set_editable(u.name, !running && s.name_loaded)
    gd.line_edit_set_editable(u.address, !running)
    gd.control_set_mouse_filter(u.port, running ? .Mouse_Filter_Ignore : .Mouse_Filter_Stop)

    if !running {
        gd.set_text(u.status, "Choose Solo, Host, Join or Watch.")
        gui.lobby_refresh(&s.lobby, {})
        return
    }

    if !room.ready &&
       !session.authority &&
       (session.client.phase == .Disconnected || session.client.phase == .Rejected) {
        // A WebRTC signaling server's refusal, such as "no room has that
        // code", is in the setup report (rgd.session_setup_report).
        report := rgd.session_setup_report(session)

        if reason := net.setup_message(&report); reason != "" {
            notice(s, fmt.tprintf("Connection ended: %s — leave to return to the lobby.", reason))
        } else {
            notice(s, "Connection ended — leave to return to the lobby.")
        }
    }
}
