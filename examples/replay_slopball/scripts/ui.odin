package replay_slopball

import "core:fmt"
import gd "godot:godot"
import kui "godot:kit/ui"
import rgd "godot:replay/godot"
import co "godot:replay/comms"
import dg "godot:replay/telemetry"
import net "godot:replay/net"
import own "godot:replay/owned"
import game "../shared/pitch"
import debuggd "godot:replay/godot/debug"
import inputgd "godot:replay/godot/input"
import scenegd "godot:replay/godot/scene"
import rui "godot:replay/godot/ui"

// The stock lobby, chat box and scoreboard adopt the scenes in res://ui/ and
// draw the roster and chat log. The other controls in those scenes — name,
// address and port fields, Solo/Watch, the save row, the party box, the chat
// notice and the score line — are this game's own, as are the HUD buttons.
Slopball_UI :: struct {
    lobby:                    kui.Lobby,
    chat:                     kui.Chat,
    score:                    kui.Score,
    name, address, save_path: gd.Line_Edit,
    port:                     gd.Spin_Box,
    chat_notice, save_notice: gd.Label,
    leave, save, again:       gd.Button,
    doors:                    [4]gd.Button, // Solo, Host, Join, Watch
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
    u.save_path = cast(gd.Line_Edit)gd.get_node(lobby, "Column/Saved/Path")
    u.save_notice = cast(gd.Label)gd.get_node(self.owner, "UI/SaveNotice")
    u.save = cast(gd.Button)gd.get_node(self.owner, "UI/Save")
    gd.connect_to(u.save, "pressed", self.owner, "on_save")

    for label, i in ([2]cstring{"Solo", "Host"}) {
        u.resume[i] = cast(gd.Button)gd.get_node(lobby, fmt.ctprintf("Column/Resume/%s", label))
    }

    gd.connect_to(u.resume[0], "pressed", self.owner, "on_resume_solo")
    gd.connect_to(u.resume[1], "pressed", self.owner, "on_resume_host")
    gd.set_string(
        u.save_path,
        "text",
        fmt.ctprintf(
            "%s",
            gd.IS_WEB ? slopball_param("RSL_SAVE_SLOT", "pitch") : slopball_param("RSL_SAVE", "user://slopball.replay"),
        ),
    )
    inputgd.bind_key("rsl_save", .F5)
    u.name = cast(gd.Line_Edit)gd.get_node(lobby, "Column/Name/Value")
    u.address = cast(gd.Line_Edit)gd.get_node(lobby, "Column/Address/Value")
    u.port = cast(gd.Spin_Box)gd.get_node(lobby, "Column/Address/Port")
    u.leave = cast(gd.Button)gd.get_node(self.owner, "UI/Leave")
    u.again = cast(gd.Button)gd.get_node(self.owner, "UI/Again")
    gd.connect_to(u.again, "pressed", self.owner, "on_again")
    gd.connect_to(gd.get_node(self.owner, "UI/Handoff"), "pressed", self.owner, "handoff")
    u.chat_notice = cast(gd.Label)gd.get_node(u.chat.root, "Column/Notice")
    u.doors = {
        cast(gd.Button)gd.get_node(lobby, "Column/Buttons/Solo"),
        u.lobby.host_btn,
        u.lobby.join_btn,
        cast(gd.Button)gd.get_node(lobby, "Column/Buttons/Watch"),
    }

    for method, i in ([4]cstring{"on_solo", "on_host", "on_join", "on_watch"}) {
        gd.connect_to(u.doors[i], "pressed", self.owner, method)
    }

    gd.connect_to(u.lobby.start_btn, "pressed", self.owner, "on_start")
    gd.connect_to(u.leave, "pressed", self.owner, "on_leave")
    gd.connect_to(u.chat.input, "text_submitted", self.owner, "on_chat")
    inputgd.bind_key("rsl_chat", .Enter)
    inputgd.bind_key("rsl_scores", .Tab)
    profile_ready(self)
    gd.set_string(u.address, "text", fmt.ctprintf("%s", slopball_param("RSL_ADDRESS", "127.0.0.1")))
    gd.range_set_value(u.port, f64(slopball_int("RSL_PORT", 49570)))
    ui_frame(self)
    return true
}

ui_close :: proc(self: ^ReplaySlopball) {
    kui.lobby_destroy(&self.ui.lobby)
    kui.chat_destroy(&self.ui.chat)
    kui.score_destroy(&self.ui.score)
}

@(gd_method)
replay_slopball_on_solo :: proc(self: ^ReplaySlopball) {
    connect_pitch(self, "solo", false)
}

@(gd_method)
replay_slopball_on_host :: proc(self: ^ReplaySlopball) {
    if self.online.enabled {
        online_begin(self, .Create)
    } else {
        connect_pitch(self, "host", true)
    }
}

@(gd_method)
replay_slopball_on_join :: proc(self: ^ReplaySlopball) {
    if self.online.enabled {
        online_begin(self, .Join)
    } else {
        connect_pitch(self, "client", true)
    }
}

@(gd_method)
replay_slopball_on_watch :: proc(self: ^ReplaySlopball) {
    if self.online.enabled {
        online_begin(self, .Join, true)
    } else {
        connect_pitch(self, "observer", true)
    }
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
    when gd.IS_WEB {
        if !self.room.ready && self.browser_save.slot.phase == .Writing {
            gd.set_string(self.ui.save_notice, "text", "Saving… wait before leaving.")
            return
        }
    }

    if !self.ready {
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
    self.saved_tick, self.saved_hash, self.restored_tick, self.restored_hash = 0, 0, 0, 0
    self.restored_exact, self.save_seeded, self.save_seed_checked = false, false, false
    self.restored_ball = {}
    self.save_seed = {}
    gd.set_string(self.ui.save_notice, "text", "")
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
    gd.set_string(self.ui.chat_notice, "text", "")
    kui.chat_clear_input(&self.ui.chat)
    gd.control_release_focus(self.ui.chat.input)
    kui.score_show(&self.ui.score, false)
    ui_notice(self, "Host a pitch or join one.")
    ui_frame(self)
}

@(gd_method)
replay_slopball_on_chat :: proc(self: ^ReplaySlopball, text: string) {
    if self.comms.local.spectator && !self.comms.local.observer_name_allowed {
        gd.set_string(self.ui.chat_notice, "text", "Connecting named observer chat…")
        return
    }

    result := co.say(&self.comms, text)
    self.ui.submitted = true

    if result == .None {
        kui.chat_sent(&self.ui.chat)
        gd.set_string(self.ui.chat_notice, "text", "")
    } else {
        gd.set_string(self.ui.chat_notice, "text", fmt.ctprintf("Not sent: %v", result))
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

    return(
        (self.online.enabled && bool(gd.control_has_focus(self.online.code, false))) ||
        bool(gd.control_has_focus(u.save_path, false)) ||
        bool(gd.control_has_focus(u.name, false)) ||
        bool(gd.control_has_focus(u.address, false)) ||
        bool(gd.control_has_focus(gd.spin_box_get_line_edit(u.port), false)) \
    )
}

// The pitch's seats as the stock lobby and scoreboard draw them. Departed
// players keep their rows; the scoreboard adds team and ping columns. Only
// the leader may start, once enough players are present and named.
pitch_roster :: proc(self: ^ReplaySlopball, w: ^game.World) -> kui.Roster {
    seats := rui.Seats {
        names  = w.names[:],
        leader = game.leader(w),
    }
    count := 0

    for player, i in w.players {
        bit := u64(1) << uint(i)

        if player.connected {
            seats.present |= bit
            count += 1
        }

        if player.initialized {
            seats.listed |= bit
        }
    }

    roster := rui.session_roster(self.session, seats, &self.diagnostics)
    roster.columns = PITCH_COLUMNS[:]

    for &row in roster.rows {
        seat := u16(row.id)
        ping := dg.read(&self.diagnostics, seat)
        row.cells = make([]string, len(PITCH_COLUMNS), context.temp_allocator)
        row.cells[0] = game.team(seat) == 1 ? "LEFT" : "RIGHT"
        row.cells[1] = !row.present ? "away" : ping.known ? fmt.tprintf("%d", ping.round_trip_ms) : "—"
    }

    seat := rgd.session_seat(self.session)
    roster.can_start =
        !w.started &&
        seat > 0 &&
        seat == seats.leader &&
        count >= int(w.minimum) &&
        self.name_submitted &&
        !self.session.fenced &&
        w.names[seat - 1] == self.display_name
    return roster
}

ui_frame :: proc(self: ^ReplaySlopball) {
    u := &self.ui

    if u.lobby.root == nil {
        return
    }

    defer {
        room_ui(self)
        online_status(self)
        browser_save_status(self)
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
    lobby := cast(gd.Node)u.lobby.root
    gd.canvas_item_set_visible(u.lobby.root, !playing)

    for node in ([3]cstring{"Name", "Address", "Buttons"}) {
        gd.canvas_item_set_visible(
            cast(gd.Canvas_Item)gd.get_node(lobby, fmt.ctprintf("Column/%s", node)),
            !self.ready,
        )
    }

    gd.canvas_item_set_visible(u.leave, self.ready)

    for name in ([2]cstring{"Saved", "Resume"}) {
        gd.canvas_item_set_visible(
            cast(gd.Canvas_Item)gd.get_node(lobby, fmt.ctprintf("Column/%s", name)),
            !self.ready && !gd.IS_WEB,
        )
    }

    for button in u.resume {
        gd.base_button_set_disabled(button, self.ready || !self.views_ready || slopball_int("RSL_COORD_PORT", 0) != 0)
    }

    can_save := self.ready && self.session.ready && self.session.authority && !self.room.ready && !gd.IS_WEB
    gd.canvas_item_set_visible(u.save, can_save)
    gd.base_button_set_disabled(u.save, !can_save || self.session.fenced)
    gd.canvas_item_set_visible(u.save_notice, self.ready && !self.room.ready && !gd.IS_WEB)
    kui.chat_show(&u.chat, self.ready && (self.comms.line_count > 0 || kui.chat_typing(&u.chat)))

    for door in u.doors {
        gd.base_button_set_disabled(door, self.ready || !self.views_ready || !profile_available(self))
    }

    gd.line_edit_set_editable(u.name, !self.ready)
    gd.line_edit_set_editable(u.address, !self.ready)
    gd.control_set_mouse_filter(u.port, self.ready ? .Mouse_Filter_Ignore : .Mouse_Filter_Stop)
    roster: kui.Roster

    if ok {
        roster = pitch_roster(self, &frame.state)
    }

    leader := ok ? game.leader(&frame.state) : 0
    seat := rgd.session_seat(self.session)
    count := 0

    for row in roster.rows {
        count += int(row.present)
    }

    kui.lobby_show_menu(&u.lobby, !self.ready, self.ready && ok && !playing && seat > 0 && seat == leader)
    gd.base_button_set_disabled(u.lobby.start_btn, !roster.can_start)
    gd.canvas_item_set_visible(u.again, self.ready && ok && frame.state.won != 0 && seat > 0 && seat == leader)
    gd.base_button_set_disabled(u.again, !ok || count < int(frame.state.minimum) || self.session.fenced)

    if !self.ready {
        gd.set_string(self.status, "text", "Choose Solo, Host, Join or Watch.")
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
            gd.set_string(self.status, "text", "Host changing… reconnecting to the match.")
        }

        return
    }

    if seat > 0 && !self.name_submitted {
        if frame.state.names[seat - 1] == self.display_name {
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
            gd.set_string(u.chat_notice, "text", fmt.ctprintf("Message not sent: %v", receipt.result))
        }
    }

    named_ready := !self.comms.local.spectator || self.comms.local.observer_name_allowed
    gd.line_edit_set_editable(u.chat.input, self.comms.enabled && named_ready)

    if !ok {
        return
    }

    score := frame.state
    gd.set_string(
        gd.get_node(u.score.root, "Column/Score"),
        "text",
        fmt.ctprintf("LEFT %d — %d RIGHT", score.left, score.right),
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
            expected := i == game.SEATS ? own.Pose2{position = {320, 180}} : game.spawn(u16(i + 1))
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
        return gd.Int(rgd.session_seat(self.session))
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

    if wanted < 1 || wanted > game.SEATS {
        return -1
    }

    player := w.players[wanted - 1]

    switch key {
    case "connected":
        return gd.Int(player.connected)
    case "named":
        return gd.Int(player.named)
    case "team":
        return gd.Int(game.team(u16(wanted)))
    case "x":
        return gd.Int(player.body.value.position[0])
    case "y":
        return gd.Int(player.body.value.position[1])
    case "ping_known":
        return gd.Int(dg.read(&self.diagnostics, u16(wanted)).known)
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
