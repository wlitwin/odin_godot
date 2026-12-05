package replay_quickdraw

import "core:fmt"
import gd "godot:godot"
import r "godot:replay"
import rgd "godot:replay/godot"
import co "godot:replay/comms"
import dg "godot:replay/telemetry"
import game "../shared/duel"
import debuggd "godot:replay/godot/debug"
import inputgd "godot:replay/godot/input"
import scenegd "godot:replay/godot/scene"
import shellgd "godot:replay/godot/shell"
import rui "godot:replay/godot/ui"
import gui "godot:ui"

// The session shell (replay/godot/shell) adopts the lobby, chat box and
// scoreboard scenes in res://ui/, fills the name, address, port and save
// fields, runs the chat and scoreboard keys, and shows the lobby rows that fit
// runs, parties and browser saves. The game fills the roster, decides who may
// start, and drives the HUD.
Quickdraw_UI :: struct {
    was_playing: bool,
}

ui_notice :: proc(self: ^ReplayQuickdraw, text: string) {
    shellgd.notice(&self.shell, text)
}

// The game's own controls beside the shell's: the save key.
ui_ready :: proc(self: ^ReplayQuickdraw) {
    inputgd.bind_key("rq_save", .F5)
}

// An entry button opens a direct session, or begins a party when a party
// service is configured; the party's run then arrives from shellgd.frame.
@(gd_method)
replay_quickdraw_on_entry :: proc(self: ^ReplayQuickdraw, which: gd.Int) {
    if run, ok := shellgd.enter(&self.shell, shellgd.Entry(which), self.ready); ok {
        connect_duel(self, run)
    }
}

@(gd_method)
replay_quickdraw_on_rejoin_party :: proc(self: ^ReplayQuickdraw) {
    shellgd.party_rejoin(&self.shell, &self.room, self.ready)
}

@(gd_method)
replay_quickdraw_on_copy_party :: proc(self: ^ReplayQuickdraw) {
    shellgd.party_copy(&self.shell)
}

@(gd_method)
replay_quickdraw_on_start :: proc(self: ^ReplayQuickdraw) {
    if !self.ready {
        return
    }

    _, err := issue(self, game.Action{start = true})

    if err != .None {
        ui_notice(self, fmt.tprintf("Could not start: %v", err))
    }
}

@(gd_method)
replay_quickdraw_on_leave :: proc(self: ^ReplayQuickdraw) {
    if !self.ready || !shellgd.leave(&self.shell) {
        return
    }

    if self.room.ready {
        rgd.room_close(&self.room)
    } else {
        rgd.session_close(self.session)
    }

    self.session = &self.standalone
    feedback_restart(self)
    co.destroy(&self.comms)
    dg.destroy(&self.diagnostics)
    co.init(&self.comms)
    dg.init(&self.diagnostics)
    self.ready, self.stopping, self.seated, self.name_submitted = false, false, false, false
    self.name_sequence, self.view_epoch, self.painted_epoch, self.last_receipt = 0, 0, 0, 0
    self.lob_cue_ttl, self.lob_cue_pending, self.lob_cue_max_ms, self.lob_cues_drawn = 0, 0, 0, 0
    self.contacts = {}
    self.drawn = {}
    self.beam_time = {}
    self.beam_id = {}
    self.beam_aim = {}
    self.local_shots, self.watched_shots, self.local_lobs, self.speculative_lobs = 0, 0, 0, 0
    self.last_lob, self.lob_pending_key, self.lob_visible_max_ms, self.lob_visible_count = 0, 0, 0, 0
    self.lob_held, self.lob_waiting = false, false
    self.recovery_probe = {}
    scenegd.nodes_clear(&self.gunners)
    scenegd.nodes_clear(&self.drones)
    scenegd.nodes_clear(&self.bullets)
    self.restored_tick, self.restored_hash = 0, 0
    self.restored_exact = false
    self.ui = {}
    ui_notice(self, "Host a duel or join one.")
    ui_frame(self)
}

@(gd_method)
replay_quickdraw_on_chat :: proc(self: ^ReplayQuickdraw, text: string) {
    shellgd.chat_say(&self.shell, &self.comms, text)
}

// The chat, scoreboard and save keys. Returns whether the keyboard belongs to
// a text field, so gameplay ignores it this frame.
ui_input :: proc(self: ^ReplayQuickdraw) -> bool {
    if shellgd.keys(&self.shell, &self.comms, self.ready) {
        return true
    }

    if self.ready && gd.is_action_just_pressed("rq_save") {
        replay_quickdraw_on_save(self)
        return true
    }

    return false
}

ui_frame :: proc(self: ^ReplayQuickdraw) {
    u := &self.ui

    if !self.shell.opened {
        return
    }

    frame, ok := rgd.session_authority_state(self.session)

    if ok {
        u.was_playing = frame.state.started
    }

    playing := self.ready && (ok ? frame.state.started : self.room.ready && u.was_playing)
    defer shellgd.status(&self.shell, self.session, &self.room, self.ready, playing, self.views_ready)
    lobby := &self.shell.lobby
    leader := ok ? game.leader(&frame.state) : r.NO_SEAT
    seat := rgd.session_seat(self.session)
    count := 0

    if ok {
        for player in frame.state.players {
            count += int(player.connected)
        }
    }

    gui.lobby_show_menu(lobby, !self.ready, self.ready && ok && !playing && seat != r.NO_SEAT && seat == leader)
    gd.base_button_set_disabled(
        lobby.start_btn,
        !ok ||
        seat == r.NO_SEAT ||
        !self.name_submitted ||
        self.session.fenced ||
        frame.state.names[seat] != self.display_name,
    )

    if !self.ready {
        return
    }

    if !ok {
        if self.room.ready && u.was_playing {
            gd.set_text(self.status, "Host changing… reconnecting to the match.")
        }

        return
    }

    if seat != r.NO_SEAT && !self.name_submitted {
        if frame.state.names[seat] == self.display_name {
            self.name_submitted = true
        } else {
            sequence, err := issue(self, game.Action{name = self.display_name})

            if err == .None {
                self.name_submitted = true
                self.name_sequence = sequence
            }
        }
    }

    gui.lobby_refresh(lobby, game_roster(self, &frame.state))
}

// The match's seats as the stock lobby and scoreboard draw them: the leader
// crowned, departed players kept with "away" for their ping, and the
// scoreboard's own columns.
GAME_COLUMNS := [4]string{"kills", "deaths", "gold", "ping"}

game_roster :: proc(self: ^ReplayQuickdraw, w: ^game.World) -> gui.Roster {
    seating := rui.Seating {
        names  = w.names[:],
        leader = game.leader(w),
    }

    for player, i in w.players {
        seat := r.Seat(i)

        if player.connected {
            seating.present += {seat}
        }

        if player.initialized {
            seating.listed += {seat}
        }
    }

    roster := rui.session_roster(self.session, seating, &self.diagnostics)
    roster.columns = GAME_COLUMNS[:]

    for &row in roster.rows {
        seat := r.Seat(row.id - 1) // row ids count from 1
        row.cells = make([]string, len(GAME_COLUMNS), context.temp_allocator)
        player := w.players[seat]
        row.cells[0] = fmt.tprintf("%d", player.kills)
        row.cells[1] = fmt.tprintf("%d", player.deaths)
        row.cells[2] = fmt.tprintf("%d", player.gold)
        row.cells[3] = ping_cell(self, row)
    }

    return roster
}

// A row's ping cell: its measured round trip, "—" before one is known, and
// "away" for a departed player.
ping_cell :: proc(self: ^ReplayQuickdraw, row: gui.Roster_Row) -> string {
    ping := dg.read(&self.diagnostics, r.Seat(row.id - 1))
    return !row.present ? "away" : ping.known ? fmt.tprintf("%d", ping.round_trip_ms) : "—"
}

social_frame :: proc(self: ^ReplayQuickdraw) {
    frame, ok := rgd.session_authority_state(self.session)
    rgd.session_comms_frame(&self.comms, self.session, ok ? frame.state.names[:] : nil, self.display_name)
    debuggd.session_diagnostics_frame(&self.diagnostics, self.session)

    shellgd.chat_frame(&self.shell, &self.comms, self.ready)

    if !ok {
        return
    }

    gui.score_refresh(&self.shell.score, game_roster(self, &frame.state))
}

// `wanted` selects a player by number, counted from 1; "seat" reports the local
// player's number, 0 without a seat.
@(gd_method)
replay_quickdraw_ui_probe :: proc(self: ^ReplayQuickdraw, key: string, wanted: gd.Int = 1) -> gd.Int {
    if key == "ready" {
        return gd.Int(self.ready)
    }

    if key == "chat_ready" {
        return gd.Int(self.comms.enabled)
    }

    if key == "chat_lines" {
        return gd.Int(self.comms.line_count)
    }

    if key == "named_observer" {
        return gd.Int(self.comms.local.spectator && self.comms.local.observer_name_allowed)
    }

    if key == "typing" {
        return gd.Int(gui.chat_typing(&self.shell.chat))
    }

    frame, ok := rgd.session_authority_state(self.session)

    if key == "state_ready" {
        return gd.Int(ok)
    }

    if !ok {
        return -1
    }

    switch key {
    case "tick":
        return gd.Int(frame.tick)
    case "started":
        return gd.Int(frame.state.started)
    case "seat":
        return gd.Int(r.seat_number(rgd.session_seat(self.session)))
    case "players":
        n := 0

        for player in frame.state.players {
            if player.connected {
                n += 1
            }
        }

        return gd.Int(n)
    }

    if wanted < 1 || wanted > game.SEATS {
        return -1
    }

    p := frame.state.players[wanted - 1]

    switch key {
    case "connected":
        return gd.Int(p.connected)
    case "x":
        return gd.Int(p.position[0])
    case "y":
        return gd.Int(p.position[1])
    case "drone_x":
        return gd.Int(p.drone[0])
    case "shots":
        return gd.Int(frame.state.shots)
    case "lobs":
        return gd.Int(frame.state.lobs)
    case "gold":
        return gd.Int(p.gold)
    case "boots":
        return gd.Int(p.boots)
    case "kills":
        return gd.Int(p.kills)
    case "deaths":
        return gd.Int(p.deaths)
    case "hp":
        return gd.Int(p.hp)
    case "dash":
        return gd.Int(p.dash_cd)
    case "ping_known":
        return gd.Int(dg.read(&self.diagnostics, r.Seat(wanted - 1)).known)
    }

    return -1
}
