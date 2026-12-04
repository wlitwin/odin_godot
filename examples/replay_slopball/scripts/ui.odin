package replay_slopball

import "core:fmt"
import gd "godot:godot"
import kui "godot:kit/ui"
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

// The stock lobby, chat box and scoreboard adopt the scenes in res://ui/ and
// draw the roster and chat log. The session shell (replay/godot/shell) fills
// the name, address, port and save fields, drives the party box, and adjusts
// the entry buttons and the save, resume and recovery controls for parties and
// browser saves. The game drives the rest of the lobby and the HUD.
Slopball_UI :: struct {
    lobby:                    kui.Lobby,
    chat:                     kui.Chat,
    score:                    kui.Score,
    name, address:            gd.Line_Edit,
    port:                     gd.Spin_Box,
    chat_notice, save_notice: gd.Label,
    leave, save, again:       gd.Button,
    entries:                  [4]gd.Button, // Solo, Host, Join, Watch
    resume:                   [2]gd.Button,
    revision, epoch:          u64,
    round_seen:               u32,
    submitted, was_playing:   bool,
}

PITCH_COLUMNS := [2]string{"team", "ping"}

ui_notice :: proc(self: ^ReplaySlopball, text: string) {
    kui.lobby_set_status(&self.ui.lobby, text)
}

// Adopt the widget scenes under the UI layer and wire the game's controls.
// A scene whose bindings fail validation reports why and leaves the UI unbuilt.
ui_ready :: proc(self: ^ReplaySlopball) -> bool {
    u := &self.ui
    layer := gd.get_node(self.owner, "UI")
    prepared, report := kui.prepare_scenes(self.lobby_scene, self.chat_scene, self.score_scene)
    defer kui.prepared_destroy(&prepared)

    if report.count > 0 {
        kui.report_binding_error(&report)
        return false
    }

    attached: bool
    u.lobby, u.chat, u.score, attached = kui.attach_scenes(&prepared, layer, "S L O P B A L L")

    if !attached {
        return false
    }

    // Draw the widgets beneath the HUD buttons that share their space.
    gd.node_move_child(layer, u.lobby.root, 0)
    gd.node_move_child(layer, u.chat.root, 2)
    gd.node_move_child(layer, u.score.root, 3)
    lobby := cast(gd.Node)u.lobby.root
    u.save_notice = gd.get_node_as(self.owner, "UI/SaveNotice", gd.Label)
    u.save = gd.get_node_as(self.owner, "UI/Save", gd.Button)
    gd.connect_to(u.save, "pressed", self.owner, "on_save")

    for label, i in ([2]cstring{"Solo", "Host"}) {
        u.resume[i] = gd.get_node_as(lobby, fmt.tprintf("Column/Resume/%s", label), gd.Button)
    }

    gd.connect_to(u.resume[0], "pressed", self.owner, "on_resume_solo")
    gd.connect_to(u.resume[1], "pressed", self.owner, "on_resume_host")
    inputgd.bind_key("rsl_save", .F5)
    u.name = gd.get_node_as(lobby, "Column/Name/Value", gd.Line_Edit)
    u.address = gd.get_node_as(lobby, "Column/Address/Value", gd.Line_Edit)
    u.port = gd.get_node_as(lobby, "Column/Address/Port", gd.Spin_Box)
    u.leave = gd.get_node_as(self.owner, "UI/Leave", gd.Button)
    u.again = gd.get_node_as(self.owner, "UI/Again", gd.Button)
    gd.connect_to(u.again, "pressed", self.owner, "on_again")
    u.chat_notice = gd.get_node_as(u.chat.root, "Column/Notice", gd.Label)
    u.entries = {
        gd.get_node_as(lobby, "Column/Buttons/Solo", gd.Button),
        u.lobby.host_btn,
        u.lobby.join_btn,
        gd.get_node_as(lobby, "Column/Buttons/Watch", gd.Button),
    }

    for method, i in ([4]string{"on_solo", "on_host", "on_join", "on_watch"}) {
        gd.connect_to(u.entries[i], "pressed", self.owner, method)
    }

    gd.connect_to(u.lobby.start_btn, "pressed", self.owner, "on_start")
    gd.connect_to(u.leave, "pressed", self.owner, "on_leave")
    gd.connect_to(u.chat.input, "text_submitted", self.owner, "on_chat")
    inputgd.bind_key("rsl_chat", .Enter)
    inputgd.bind_key("rsl_scores", .Tab)
    return true
}

ui_close :: proc(self: ^ReplaySlopball) {
    kui.lobby_destroy(&self.ui.lobby)
    kui.chat_destroy(&self.ui.chat)
    kui.score_destroy(&self.ui.score)
}

// An entry button opens a direct session, or begins a party when a party service is
// configured; the party's run then arrives from shellgd.frame.
@(gd_method)
replay_slopball_on_solo :: proc(self: ^ReplaySlopball) {
    on_entry(self, .Solo)
}

@(gd_method)
replay_slopball_on_host :: proc(self: ^ReplaySlopball) {
    on_entry(self, .Host)
}

@(gd_method)
replay_slopball_on_join :: proc(self: ^ReplaySlopball) {
    on_entry(self, .Join)
}

@(gd_method)
replay_slopball_on_watch :: proc(self: ^ReplaySlopball) {
    on_entry(self, .Watch)
}

on_entry :: proc(self: ^ReplaySlopball, entry: shellgd.Entry) {
    if launch, ok := shellgd.enter(&self.shell, entry, self.ready); ok {
        connect_pitch(self, launch)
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
    gd.set_text(self.ui.save_notice, "")
    self.world = {}
    self.intent = {}
    self.buttons = {}
    self.kick_left = 0
    self.started_ms, self.finished_ms, self.last_revision, self.name_sequence = 0, 0, 0, 0
    self.kicks, self.previews, self.goals_seen = 0, 0, 0
    self.recovery_probe = {}
    self.ui.revision, self.ui.epoch = 0, 0
    self.ui.round_seen = 0
    self.view_round = 0
    self.ui.submitted = false
    self.ui.was_playing = false
    reset_bodies(self)
    kui.chat_refresh(&self.ui.chat, nil)
    gd.set_text(self.ui.chat_notice, "")
    kui.chat_clear_input(&self.ui.chat)
    gd.control_release_focus(self.ui.chat.input)
    kui.score_show(&self.ui.score, false)
    ui_notice(self, "Host a pitch or join one.")
    ui_frame(self)
}

@(gd_method)
replay_slopball_on_chat :: proc(self: ^ReplaySlopball, text: string) {
    if self.comms.local.spectator && !self.comms.local.observer_name_allowed {
        gd.set_text(self.ui.chat_notice, "Connecting named observer chat…")
        return
    }

    result := co.say(&self.comms, text)
    self.ui.submitted = true

    if result == .None {
        kui.chat_sent(&self.ui.chat)
        gd.set_text(self.ui.chat_notice, "")
    } else {
        gd.set_text(self.ui.chat_notice, fmt.tprintf("Not sent: %v", result))
    }
}

ui_input :: proc(self: ^ReplaySlopball) -> bool {
    u := &self.ui

    if gd.is_action_just_released("rsl_scores") {
        kui.score_show(&u.score, false)
    }

    if u.submitted {
        u.submitted = false
        return true
    }

    if kui.chat_typing(&u.chat) {
        if gd.is_action_just_pressed("ui_cancel") {
            gd.control_release_focus(u.chat.input)
        }

        return true
    }

    if self.ready &&
       self.comms.enabled &&
       (!self.comms.local.spectator || self.comms.local.observer_name_allowed) &&
       gd.is_action_just_pressed("rsl_chat") {
        kui.chat_show(&u.chat, true)
        gd.control_grab_focus(u.chat.input, false)
        return true
    }

    if self.ready && gd.is_action_just_pressed("rsl_save") {
        replay_slopball_on_save(self)
        return true
    }

    if self.ready && gd.is_action_just_pressed("rsl_scores") {
        kui.score_show(&u.score, true)
    }

    return shellgd.focused(&self.shell)
}

// The pitch's seats as the stock lobby and scoreboard draw them. Departed
// players keep their rows; the scoreboard adds team and ping columns. Only
// the leader may start, once enough players are present and named.
pitch_roster :: proc(self: ^ReplaySlopball, w: ^game.World) -> kui.Roster {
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

    if u.lobby.root == nil {
        return
    }

    defer shellgd.status(&self.shell, self.session, &self.room, self.ready)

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
    lobby := cast(gd.Node)u.lobby.root
    gd.canvas_item_set_visible(u.lobby.root, !playing)

    for node in ([3]cstring{"Name", "Address", "Buttons"}) {
        gd.canvas_item_set_visible(gd.get_node_as(lobby, fmt.tprintf("Column/%s", node), gd.Canvas_Item), !self.ready)
    }

    gd.canvas_item_set_visible(u.leave, self.ready)

    for name in ([2]cstring{"Saved", "Resume"}) {
        gd.canvas_item_set_visible(
            gd.get_node_as(lobby, fmt.tprintf("Column/%s", name), gd.Canvas_Item),
            !self.ready && !gd.IS_WEB,
        )
    }

    for button in u.resume {
        gd.base_button_set_disabled(
            button,
            self.ready || !self.views_ready || shellgd.setting_int(SHELL, "coord_port", 0) != 0,
        )
    }

    can_save := self.ready && self.session.ready && self.session.authority && !self.room.ready && !gd.IS_WEB
    gd.canvas_item_set_visible(u.save, can_save)
    gd.base_button_set_disabled(u.save, !can_save || self.session.fenced)
    gd.canvas_item_set_visible(u.save_notice, self.ready && !self.room.ready && !gd.IS_WEB)
    kui.chat_show(&u.chat, self.ready && (self.comms.line_count > 0 || kui.chat_typing(&u.chat)))

    for button in u.entries {
        gd.base_button_set_disabled(button, self.ready || !self.views_ready || !shellgd.profile_available(&self.shell))
    }

    gd.line_edit_set_editable(u.name, !self.ready)
    gd.line_edit_set_editable(u.address, !self.ready)
    gd.control_set_mouse_filter(u.port, self.ready ? .Mouse_Filter_Ignore : .Mouse_Filter_Stop)
    roster: kui.Roster

    if ok {
        roster = pitch_roster(self, &frame.state)
    }

    leader := ok ? game.leader(&frame.state) : r.NO_SEAT
    seat := rgd.session_seat(self.session)
    count := 0

    for row in roster.rows {
        count += int(row.present)
    }

    kui.lobby_show_menu(&u.lobby, !self.ready, self.ready && ok && !playing && seat != r.NO_SEAT && seat == leader)
    gd.base_button_set_disabled(u.lobby.start_btn, !roster.can_start)
    gd.canvas_item_set_visible(
        u.again,
        self.ready && ok && frame.state.won != 0 && seat != r.NO_SEAT && seat == leader,
    )
    gd.base_button_set_disabled(u.again, !ok || count < int(frame.state.minimum) || self.session.fenced)

    if !self.ready {
        gd.set_text(self.status, "Choose Solo, Host, Join or Watch.")
        kui.lobby_refresh(&u.lobby, {})
        return
    }

    if !self.room.ready &&
       !self.session.authority &&
       (self.session.client.phase == .Disconnected || self.session.client.phase == .Rejected) {
        ui_notice(self, "Connection ended — leave to open another pitch.")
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

    kui.lobby_refresh(&u.lobby, roster)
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

    if u.revision != self.comms.history_serial {
        kui.chat_refresh(&u.chat, rui.chat_lines(&self.comms))
        u.revision = self.comms.history_serial
    }

    for {
        receipt, found := co.poll_result(&self.comms)

        if !found {
            break
        }

        if receipt.result != .None {
            gd.set_text(u.chat_notice, fmt.tprintf("Message not sent: %v", receipt.result))
        }
    }

    named_ready := !self.comms.local.spectator || self.comms.local.observer_name_allowed
    gd.line_edit_set_editable(u.chat.input, self.comms.enabled && named_ready)

    if !ok {
        return
    }

    score := frame.state
    gd.set_text(
        gd.get_node(u.score.root, "Column/Score"),
        fmt.tprintf("LEFT %d — %d RIGHT", score.left, score.right),
    )
    kui.score_refresh(&u.score, pitch_roster(self, &frame.state))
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
        return gd.Int(kui.chat_typing(&self.ui.chat))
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
