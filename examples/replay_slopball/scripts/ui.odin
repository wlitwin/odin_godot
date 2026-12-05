package replay_slopball

import "core:fmt"
import gd "godot:godot"
import r "godot:replay"
import rgd "godot:replay/godot"
import co "godot:replay/comms"
import dg "godot:replay/telemetry"
import net "godot:replay/net"
import own "godot:replay/owned"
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
Slopball_UI :: struct {
    again:       gd.Button,
    epoch:       u64,
    round_seen:  u32,
    was_playing: bool,
}

PITCH_COLUMNS := [2]string{"team", "ping"}

ui_notice :: proc(self: ^ReplaySlopball, text: string) {
    shellgd.notice(&self.shell, text)
}

// The game's own controls beside the shell's: Again and the save key.
ui_ready :: proc(self: ^ReplaySlopball) {
    self.ui.again = gd.get_node_as(self.owner, "UI/Again", gd.Button)
    gd.connect_to(self.ui.again, "pressed", self.owner, "on_again")
    inputgd.bind_key("rsl_save", .F5)
}

// An entry button opens a direct session, or begins a party when a party
// service is configured; the party's run then arrives from shellgd.frame.
@(gd_method)
replay_slopball_on_entry :: proc(self: ^ReplaySlopball, which: gd.Int) {
    if run, ok := shellgd.enter(&self.shell, shellgd.Entry(which), self.ready); ok {
        connect_pitch(self, run)
    }
}

@(gd_method)
replay_slopball_on_rejoin_party :: proc(self: ^ReplaySlopball) {
    shellgd.party_rejoin(&self.shell, &self.room, self.ready)
}

@(gd_method)
replay_slopball_on_copy_party :: proc(self: ^ReplaySlopball) {
    shellgd.party_copy(&self.shell)
}

@(gd_method)
replay_slopball_on_start :: proc(self: ^ReplaySlopball) {
    if !self.ready {
        return
    }

    _, err := issue(self, game.Action{start = true})

    if err != .None {
        ui_notice(self, fmt.tprintf("Could not start: %v", err))
    }
}

@(gd_method)
replay_slopball_on_again :: proc(self: ^ReplaySlopball) {
    if !self.ready {
        return
    }

    frame, ok := rgd.session_authority_state(self.session)

    if !ok {
        return
    }

    _, err := issue(self, game.Action{restart_round = frame.state.round})

    if err != .None {
        ui_notice(self, fmt.tprintf("Could not restart: %v", err))
    }
}

@(gd_method)
replay_slopball_on_leave :: proc(self: ^ReplaySlopball) {
    if !self.ready || !shellgd.leave(&self.shell) {
        return
    }

    if self.room.ready {
        rgd.room_close(&self.room)
    } else {
        rgd.session_close(self.session)
    }

    self.session = &self.standalone
    co.destroy(&self.comms)
    dg.destroy(&self.diagnostics)
    co.init(&self.comms)
    dg.init(&self.diagnostics)
    self.ready, self.have_world, self.reported, self.name_submitted = false, false, false, false
    self.restored_tick, self.restored_hash = 0, 0
    self.restored_exact, self.save_seeded, self.save_seed_checked = false, false, false
    self.restored_ball = {}
    self.save_seed = {}
    self.world = {}
    self.intent = {}
    self.buttons = {}
    self.kick_left = 0
    self.started_ms, self.finished_ms, self.last_revision, self.name_sequence = 0, 0, 0, 0
    self.kicks, self.previews, self.goals_seen = 0, 0, 0
    self.recovery_probe = {}
    self.ui = {
        again = self.ui.again,
    }
    self.view_round = 0
    reset_bodies(self)
    ui_notice(self, "Host a pitch or join one.")
    ui_frame(self)
}

@(gd_method)
replay_slopball_on_chat :: proc(self: ^ReplaySlopball, text: string) {
    shellgd.chat_say(&self.shell, &self.comms, text)
}

// The chat, scoreboard and save keys. Returns whether the keyboard belongs to
// a text field, so gameplay ignores it this frame.
ui_input :: proc(self: ^ReplaySlopball) -> bool {
    if shellgd.keys(&self.shell, &self.comms, self.ready) {
        return true
    }

    if self.ready && gd.is_action_just_pressed("rsl_save") {
        replay_slopball_on_save(self)
        return true
    }

    return false
}

// The pitch's seats as the stock lobby and scoreboard draw them. Departed
// players keep their rows; the scoreboard adds team and ping columns. Only
// the leader may start, once enough players are present and named.
pitch_roster :: proc(self: ^ReplaySlopball, w: ^game.World) -> gui.Roster {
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
    roster.columns = PITCH_COLUMNS[:]

    for &row in roster.rows {
        seat := r.Seat(row.id - 1) // row ids count from 1
        ping := dg.read(&self.diagnostics, seat)
        row.cells = make([]string, len(PITCH_COLUMNS), context.temp_allocator)
        row.cells[0] = game.team(seat) == 1 ? "LEFT" : "RIGHT"
        row.cells[1] = !row.present ? "away" : ping.known ? fmt.tprintf("%d", ping.round_trip_ms) : "—"
    }

    seat := rgd.session_seat(self.session)
    roster.can_start =
        !w.started &&
        seat != r.NO_SEAT &&
        seat == seating.leader &&
        card(seating.present) >= int(w.minimum) &&
        self.name_submitted &&
        !self.session.fenced &&
        w.names[seat] == self.display_name
    return roster
}

ui_frame :: proc(self: ^ReplaySlopball) {
    u := &self.ui

    if !self.shell.opened {
        return
    }

    frame, ok := rgd.session_authority_state(self.session)

    if ok {
        epoch := self.session.authority ? self.session.server.cfg.epoch : self.session.client.cfg.epoch

        if u.epoch != epoch {
            u.epoch = epoch
            self.name_submitted = false
            self.name_sequence = 0
        }

        u.was_playing = frame.state.started
    }

    playing := self.ready && (ok ? frame.state.started : self.room.ready && u.was_playing)
    defer shellgd.status(&self.shell, self.session, &self.room, self.ready, playing, self.views_ready)
    lobby := &self.shell.lobby
    roster: gui.Roster

    if ok {
        roster = pitch_roster(self, &frame.state)
    }

    leader := ok ? game.leader(&frame.state) : r.NO_SEAT
    seat := rgd.session_seat(self.session)
    count := 0

    for row in roster.rows {
        count += int(row.present)
    }

    gui.lobby_show_menu(lobby, !self.ready, self.ready && ok && !playing && seat != r.NO_SEAT && seat == leader)
    gd.base_button_set_disabled(lobby.start_btn, !roster.can_start)
    gd.canvas_item_set_visible(
        u.again,
        self.ready && ok && frame.state.won != 0 && seat != r.NO_SEAT && seat == leader,
    )
    gd.base_button_set_disabled(u.again, !ok || count < int(frame.state.minimum) || self.session.fenced)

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

    gui.lobby_refresh(lobby, roster)
}

social_frame :: proc(self: ^ReplaySlopball) {
    frame, ok := rgd.session_authority_state(self.session)
    rgd.session_comms_frame(&self.comms, self.session, ok ? frame.state.names[:] : nil, self.display_name)
    debuggd.session_diagnostics_frame(&self.diagnostics, self.session)
    u := &self.ui

    if ok && self.session.authority && self.comms.enabled && u.round_seen != frame.state.round {
        if u.round_seen != 0 {
            co.system(&self.comms, fmt.tprintf("Match %d starts", frame.state.round))
        }

        u.round_seen = frame.state.round
    }

    shellgd.chat_frame(&self.shell, &self.comms, self.ready)

    if !ok {
        return
    }

    score := frame.state
    gd.set_text(
        gd.get_node(self.shell.score.root, "Column/Score"),
        fmt.tprintf("LEFT %d — %d RIGHT", score.left, score.right),
    )
    gui.score_refresh(&self.shell.score, pitch_roster(self, &frame.state))
}

@(gd_method)
replay_slopball_ui_probe :: proc(self: ^ReplaySlopball, key: string, wanted: gd.Int = 1) -> gd.Int {
    if key == "ready" {
        return gd.Int(self.ready)
    }

    if key == "chat_ready" {
        return gd.Int(self.comms.enabled)
    }

    if key == "named_observer" {
        return gd.Int(self.comms.local.spectator && self.comms.local.observer_name_allowed)
    }

    if key == "typing" {
        return gd.Int(gui.chat_typing(&self.shell.chat))
    }

    if key == "kicks" {
        return gd.Int(self.kicks)
    }

    if key == "ball_solver" {
        return gd.Int(scenegd.body2_simulating(&self.bodies[game.SEATS]))
    }

    frame, ok := rgd.session_authority_state(self.session)

    if key == "state_ready" {
        return gd.Int(ok)
    }

    if !ok {
        return -1
    }

    w := frame.state

    if key == "restart_seeded" {
        if w.round < 2 || w.tick >= w.kickoff_until {
            return 0
        }

        for &body, i in self.bodies {
            if i < game.SEATS && !w.players[i].connected {
                continue
            }

            state := i == game.SEATS ? w.ball : w.players[i].body
            expected := i == game.SEATS ? own.Pose2{position = {320, 180}} : game.spawn(r.Seat(i))
            actual := scenegd.body2_read(&body)

            if body.driver.scope != own.scope(state) || body.preview {
                return 0
            }

            for value, axis in actual.position {
                if abs(value - expected.position[axis]) > 0.001 {
                    return 0
                }
            }

            for value in actual.linear {
                if abs(value) > 0.001 {
                    return 0
                }
            }
        }

        return 1
    }

    switch key {
    case "round":
        return gd.Int(w.round)
    case "handoffs":
        return gd.Int(w.handoffs)
    case "tick":
        return gd.Int(frame.tick)
    case "started":
        return gd.Int(w.started)
    case "seat":
        return gd.Int(r.seat_number(rgd.session_seat(self.session)))
    case "left":
        return gd.Int(w.left)
    case "right":
        return gd.Int(w.right)
    case "winner":
        return gd.Int(w.won)
    case "owner":
        return gd.Int(w.ball.owner)
    case "players":
        count := 0

        for player in w.players {
            if player.connected {
                count += 1
            }
        }

        return gd.Int(count)
    }

    // Probes name a player by number, counting from 1.
    if wanted < 1 || wanted > game.SEATS {
        return -1
    }

    seat := r.Seat(wanted - 1)
    player := w.players[seat]

    switch key {
    case "connected":
        return gd.Int(player.connected)
    case "named":
        return gd.Int(player.named)
    case "team":
        return gd.Int(game.team(seat))
    case "x":
        return gd.Int(player.body.value.position[0])
    case "y":
        return gd.Int(player.body.value.position[1])
    case "ping_known":
        return gd.Int(dg.read(&self.diagnostics, seat).known)
    }

    return -1
}

issue :: proc(self: ^ReplaySlopball, a: game.Action) -> (u64, net.Error) {
    if self.room.ready {
        return rgd.room_issue(&self.room, a)
    }

    return rgd.session_issue(self.session, a)
}

reset_bodies :: proc(self: ^ReplaySlopball) {
    for &body in self.bodies {
        if !body.ready {
            continue
        }

        node, kind, skin, origin, angle := body.body, body.kind, body.skin, body.skin_origin, body.skin_angle
        scenegd.body2_suspend(&body)

        if skin != nil {
            gd.node2d_set_position(skin, origin)
            gd.node2d_set_rotation(skin, gd.Float(angle))
        }

        scenegd.body2_destroy(&body)
        assert(scenegd.body2_attach(&body, node, kind, skin))
        scenegd.body2_suspend(&body)
        gd.canvas_item_set_visible(cast(gd.Canvas_Item)node, false)
        gd.collision_object2d_set_collision_layer(cast(gd.Collision_Object2d)node, 0)
        gd.collision_object2d_set_collision_mask(cast(gd.Collision_Object2d)node, 0)

        if kind == .Character {
            gd.character_body2d_set_velocity(cast(gd.Character_Body2d)node, {})
        }
    }
}
