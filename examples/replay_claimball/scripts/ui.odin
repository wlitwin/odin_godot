package replay_claimball

import "core:fmt"
import "core:strings"
import gd "godot:godot"
import r "godot:replay"
import rgd "godot:replay/godot"
import co "godot:replay/comms"
import dg "godot:replay/telemetry"
import net "godot:replay/net"
import game "../shared/pitch"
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
Claimball_UI :: struct {
    again:                      gd.Button,
    round_seen:                 u32,
    was_playing, announce_host: bool,
}

ui_notice :: proc(self: ^ReplayClaimball, text: string) {
    shellgd.notice(&self.shell, text)
}

// The game's own controls beside the shell's: Again and the save key.
ui_ready :: proc(self: ^ReplayClaimball) {
    self.ui.again = gd.get_node_as(self.owner, "UI/Again", gd.Button)
    gd.connect_to(self.ui.again, "pressed", self.owner, "on_again")
    inputgd.bind_key("rcb_save", .F5)
}

// An entry button opens a direct session, or begins a party when a party
// service is configured; the party's run then arrives from shellgd.frame.
@(gd_method)
replay_claimball_on_entry :: proc(self: ^ReplayClaimball, which: gd.Int) {
    if run, ok := shellgd.enter(&self.shell, shellgd.Entry(which), self.ready); ok {
        connect_pitch(self, run)
    }
}

@(gd_method)
replay_claimball_on_rejoin_party :: proc(self: ^ReplayClaimball) {
    shellgd.party_rejoin(&self.shell, &self.room, self.ready)
}

@(gd_method)
replay_claimball_on_copy_party :: proc(self: ^ReplayClaimball) {
    shellgd.party_copy(&self.shell)
}

@(gd_method)
replay_claimball_on_start :: proc(self: ^ReplayClaimball) {
    if !self.ready {
        return
    }

    _, err := issue(self, game.Action{start = true})

    if err != .None {
        ui_notice(self, fmt.tprintf("Could not start: %v", err))
    }
}

@(gd_method)
replay_claimball_on_again :: proc(self: ^ReplayClaimball) {
    frame, ok := rgd.session_authority_state(self.session)

    if !self.ready || !ok {
        return
    }

    _, err := issue(self, game.Action{restart_round = frame.state.round})

    if err != .None {
        gd.set_text(self.shell.ui.chat_notice, fmt.tprintf("Could not restart: %v", err))
    }
}

@(gd_method)
replay_claimball_on_leave :: proc(self: ^ReplayClaimball) {
    if !self.ready || !shellgd.leave(&self.shell) {
        return
    }

    close_session(self)
    co.destroy(&self.comms)
    dg.destroy(&self.diagnostics)
    co.init(&self.comms)
    dg.init(&self.diagnostics)
    self.ready, self.done, self.spiked, self.spike_visible, self.own_spike_seen, self.spike_node_start =
        false, false, false, false, false, false
    self.name_submitted = false
    self.name_sequence, self.last_verdict, self.reset_seen, self.correction_seen = 0, 0, 0, 0
    self.restored_tick, self.restored_hash = 0, 0
    self.restored_exact = false
    self.view_round, self.paint_round = 0, 0
    self.goal_seen, self.ball_reset = 0, 0
    self.smoothing = {}
    self.claim = {}
    self.flash_left = 0
    self.flash_id = {}
    self.started_ms, self.done_ms, self.spike_at_ms, self.spike_at_tick, self.spike_first_sequence = 0, 0, 0, 0, 0
    self.spike_from = {}
    self.local_kicks, self.remote_kicks, self.speculative_kicks, self.spike_applied, self.spike_rejected =
        0, 0, 0, 0, 0
    self.local_canceled, self.remote_canceled = 0, 0
    self.correction_count = 0
    self.correction_sum, self.correction_max = 0, 0
    self.claim_max, self.watched_error_max, self.predicted_error_max = 0, 0, 0
    self.fast_far_samples, self.watched_samples, self.predicted_samples = 0, 0, 0
    self.predicted_members, self.remote_kicks_while_claimed = 0, 0
    self.resync_seen = 0
    self.stall_injected = false
    scenegd.nodes_clear(&self.players)
    scenegd.nodes_clear(&self.ball)
    self.ui = {
        again = self.ui.again,
    }
    ui_notice(self, "Host a pitch or join one.")
    ui_frame(self)
}

@(gd_method)
replay_claimball_on_chat :: proc(self: ^ReplayClaimball, text: string) {
    shellgd.chat_say(&self.shell, &self.comms, text)
}

// The chat, scoreboard and save keys. Returns whether the keyboard belongs to
// a text field, so gameplay ignores it this frame.
ui_input :: proc(self: ^ReplayClaimball) -> bool {
    if shellgd.keys(&self.shell, &self.comms, self.ready) {
        return true
    }

    if self.ready && gd.is_action_just_pressed("rcb_save") {
        replay_claimball_on_save(self)
        return true
    }

    return false
}

ui_frame :: proc(self: ^ReplayClaimball) {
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
        count < int(frame.state.min_players) ||
        !self.name_submitted ||
        self.session.fenced ||
        frame.state.names[seat] != self.display_name,
    )
    gd.canvas_item_set_visible(
        u.again,
        self.ready && ok && frame.state.score.winner != 0 && seat != r.NO_SEAT && seat == leader,
    )
    gd.base_button_set_disabled(u.again, !ok || count < int(frame.state.min_players) || self.session.fenced)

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
GAME_COLUMNS := [2]string{"team", "ping"}

game_roster :: proc(self: ^ReplayClaimball, w: ^game.World) -> gui.Roster {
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
        row.cells[0] = w.players[seat].team == 1 ? "LEFT" : "RIGHT"
        row.cells[1] = ping_cell(self, row)
    }

    return roster
}

// A row's ping cell: its measured round trip, "—" before one is known, and
// "away" for a departed player.
ping_cell :: proc(self: ^ReplayClaimball, row: gui.Roster_Row) -> string {
    ping := dg.read(&self.diagnostics, r.Seat(row.id - 1))
    return !row.present ? "away" : ping.known ? fmt.tprintf("%d", ping.round_trip_ms) : "—"
}

social_frame :: proc(self: ^ReplayClaimball) {
    frame, ok := rgd.session_authority_state(self.session)
    rgd.session_comms_frame(&self.comms, self.session, ok ? frame.state.names[:] : nil, self.display_name)
    debuggd.session_diagnostics_frame(&self.diagnostics, self.session)
    u := &self.ui

    if ok && self.session.authority && self.comms.enabled && u.announce_host {
        if co.system(&self.comms, "The pitch has a new host") == .None {
            u.announce_host = false
        }
    }

    if ok && self.session.authority && u.round_seen != frame.state.round {
        if u.round_seen != 0 {
            co.system(&self.comms, fmt.tprintf("Match %d starts", frame.state.round))
        }

        u.round_seen = frame.state.round
    }

    shellgd.chat_frame(&self.shell, &self.comms, self.ready)

    if !ok {
        return
    }

    score := frame.state.score
    gd.set_text(
        gd.get_node(self.shell.score.root, "Column/Score"),
        fmt.tprintf("LEFT %d — %d RIGHT", score.left, score.right),
    )
    gui.score_refresh(&self.shell.score, game_roster(self, &frame.state))
}

@(gd_method)
replay_claimball_probe :: proc(self: ^ReplayClaimball, key: string, wanted: gd.Int = 1) -> gd.Int {
    if key == "ready" {
        return gd.Int(self.ready)
    }

    if key == "chat_ready" {
        return gd.Int(self.comms.enabled)
    }

    if key == "named_observer" {
        return gd.Int(self.comms.local.spectator && self.comms.local.observer_name_allowed)
    }

    if key == "members" {
        return gd.Int(self.predicted_members)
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
    case "epoch":
        return gd.Int(self.session.authority ? self.session.server.cfg.epoch : self.session.client.cfg.epoch)
    case "round":
        return gd.Int(frame.state.round)
    case "claim":
        return gd.Int(self.claim.weight * 1000)
    case "tick":
        return gd.Int(frame.tick)
    case "started":
        return gd.Int(frame.state.started)
    case "seat":
        return gd.Int(r.seat_number(rgd.session_seat(self.session)))
    case "players":
        count := 0

        for player in frame.state.players {
            if player.connected {
                count += 1
            }
        }

        return gd.Int(count)
    case "kicks":
        return gd.Int(frame.state.kicks)
    case "spikes":
        return gd.Int(frame.state.spikes)
    case "left":
        return gd.Int(frame.state.score.left)
    case "right":
        return gd.Int(frame.state.score.right)
    case "winner":
        return gd.Int(frame.state.score.winner)
    }

    if key == "ball_draw_x" || key == "ball_draw_y" {
        if node, found := scenegd.nodes_get(&self.ball, 1); found {
            return gd.Int(gd.node2d_get_position(node)[key == "ball_draw_x" ? 0 : 1])
        }

        return -1
    }

    // Probes name a player by number, counting from 1.
    if wanted < 1 || wanted > game.SEATS {
        return -1
    }

    seat := r.Seat(wanted - 1)
    player := frame.state.players[seat]

    if key == "draw_x" || key == "draw_y" {
        if node, found := scenegd.nodes_get(&self.players, u64(wanted)); found {
            return gd.Int(gd.node2d_get_position(node)[key == "draw_x" ? 0 : 1])
        }

        return -1
    }

    switch key {
    case "connected":
        return gd.Int(player.connected)
    case "named":
        return gd.Int(player.named)
    case "team":
        return gd.Int(player.team)
    case "x":
        return gd.Int(player.motion.position[0])
    case "y":
        return gd.Int(player.motion.position[1])
    case "ping_known":
        return gd.Int(dg.read(&self.diagnostics, seat).known)
    }

    return -1
}

@(gd_method)
replay_claimball_set_bot :: proc(self: ^ReplayClaimball, value: string) {
    delete(self.bot)
    self.bot = strings.clone(value)

    if value == "spiker" {
        self.spiked, self.spike_visible, self.own_spike_seen, self.spike_node_start = false, false, false, false
    }
}


observe_round :: proc(self: ^ReplayClaimball) {
    frame, ok := rgd.session_authority_state(self.session)

    if !ok || self.view_round == frame.state.round {
        return
    }

    self.view_round = frame.state.round
    self.done, self.spiked, self.spike_visible, self.spike_node_start, self.own_spike_seen =
        false, false, false, false, false
    self.goal_seen = 0
    self.spike_first_sequence = 0
    self.flash_left = 0
    self.flash_id = {}
    self.local_kicks, self.remote_kicks, self.speculative_kicks, self.local_canceled, self.remote_canceled =
        0, 0, 0, 0, 0
    self.spike_applied, self.spike_rejected = 0, 0
}
