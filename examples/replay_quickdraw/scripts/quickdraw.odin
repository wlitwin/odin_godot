//gd:extends Node2D
//gd:class ReplayQuickdraw
package replay_quickdraw

import "core:fmt"
import "core:math"
import "core:strings"
import gd "godot:godot"
import "godot:launch"
import r "godot:replay"
import history "godot:replay/history"
import play "godot:replay/play"
import v "godot:replay/view"
import rgd "godot:replay/godot"
import game "../shared/duel"
import co "godot:replay/comms"
import dg "godot:replay/telemetry"
import lb "godot:replay/lobby"
import flow "../shared/feedback"
import debuggd "godot:replay/godot/debug"
import inputgd "godot:replay/godot/input"
import scenegd "godot:replay/godot/scene"
import shellgd "godot:replay/godot/shell"

// This game's Godot-facing Replay instantiations.
Session :: rgd.Session(game.World, game.Control, game.Action, game.Event, game.SEATS)
Room :: rgd.Room(game.World, game.Control, game.Action, game.Event, game.SEATS)
Shell :: shellgd.Shell(game.World, game.Control, game.Action, game.Event, game.SEATS)

// The lobby around the session: RQ_* launch settings, the player profile,
// invite parties and browser saves (see replay/godot/shell).
SHELL :: shellgd.Config {
    env            = "RQ",
    name           = "quickdraw",
    content        = game.CONTENT,
    port           = 49460,
    player         = "Gunner",
    slot           = "duel",
    title          = "Q U I C K D R A W",
    chat_key       = "rq_chat",
    score_key      = "rq_scores",
    observer_names = true,
}

ReplayQuickdraw :: struct {
    owner:                                                    gd.Node2d,
    lobby_scene:                                              gd.Packed_Scene `gd:"export"`,
    chat_scene:                                               gd.Packed_Scene `gd:"export"`,
    score_scene:                                              gd.Packed_Scene `gd:"export"`,
    settings:                                                 rgd.Settings `gd:"prefix=session"`,
    ui:                                                       Quickdraw_UI,
    comms:                                                    co.Comms,
    diagnostics:                                              dg.Diagnostics,
    contacts:                                                 rgd.Contact_View(2, game.BODY_COUNT),
    views_ready, keyboard_captured, name_submitted:           bool,
    display_name:                                             lb.Name,
    name_sequence:                                            u64,
    shell:                                                    Shell,
    restored_tick, restored_hash:                             u64,
    restored_exact:                                           bool,
    status:                                                   gd.Label `gd:"onready=Status"`,
    session:                                                  ^Session,
    standalone:                                               Session,
    room:                                                     Room,
    gunners, drones, bullets, rings:                          scenegd.Nodes2,
    feedback:                                                 flow.Feedback,
    drawn:                                                    [game.SEATS]game.Player,
    local_aim:                                                u16,
    beam_origin:                                              [game.SEATS][2]f32,
    beam_time:                                                [game.SEATS]f64,
    beam_aim:                                                 [game.SEATS]u16,
    beam_id:                                                  [game.SEATS]r.Event_Id,
    ready:                                                    bool,
    bot:                                                      string,
    capture_shots, cover_course:                              bool,
    capture_frame_at, capture_frame_us:                       u64,
    sample_id:                                                u32,
    started, last_receipt, painted_epoch:                     u64,
    local_shots, watched_shots, local_lobs, speculative_lobs: u32,
    last_lob:                                                 u64,
    lob_held:                                                 bool,
    lob_cue_ttl:                                              f64,
    lob_cue_pending, lob_cue_max_ms:                          u64,
    lob_cues_drawn:                                           u32,
    lob_waiting:                                              bool,
    lob_requested_ms, lob_pending_key, lob_visible_max_ms:    u64,
    lob_visible_count:                                        u32,
    stopping:                                                 bool,
    seated:                                                   bool,
    view_epoch:                                               u64,
    manual:                                                   bool,
    manual_move:                                              [2]i8,
    manual_drone:                                             i8,
    manual_buttons:                                           u8,
    manual_target:                                            u16,
    recovery_probe:                                           Recovery_Probe,
}

replay_quickdraw_ready :: proc(self: ^ReplayQuickdraw) {
    self.session = &self.standalone
    controls()
    self.views_ready =
        scenegd.nodes_load(&self.gunners, self.owner, "res://views/gunner.tscn", game.SEATS) &&
        scenegd.nodes_load(&self.drones, self.owner, "res://views/drone.tscn", game.SEATS) &&
        scenegd.nodes_load(&self.bullets, self.owner, "res://views/bullet.tscn", 64) &&
        scenegd.nodes_load(&self.rings, self.owner, "res://views/landing_ring.tscn", flow.RING_LIMIT) &&
        flow.init(&self.feedback)

    if !self.views_ready || !co.init(&self.comms) || !dg.init(&self.diagnostics) {
        gd.print("REPLAY_QUICKDRAW_FAIL views/social")
        return
    }

    self.cover_course = launch.setting(SHELL.env, "course") == "cover"
    self.capture_shots = launch.setting_int(SHELL.env, "capture", 0) == 1
    self.bot = strings.clone(launch.setting(SHELL.env, "bot"))
    // A coordinated test launcher selects its Room through RQ_COORD_PORT and
    // starts it unless RQ_AUTO=0 or RQ_ROLE says otherwise.
    auto := launch.setting_int(SHELL.env, "coord_port", 0) != 0 && launch.setting_int(SHELL.env, "auto", 1) != 0
    role := auto ? launch.Role.Solo : .Lobby

    if !shellgd.open(
        &self.shell,
        SHELL,
        game.model(),
        self.owner,
        self.status,
        {self.lobby_scene, self.chat_scene, self.score_scene},
        persist = self.bot == "",
        role = role,
        settings = &self.settings,
    ) {
        return
    }

    ui_ready(self)

    ui_frame(self)
    gd.print("REPLAY_QUICKDRAW_UI_READY")
}

connect_duel :: proc(self: ^ReplayQuickdraw, run: shellgd.Launch) {
    if self.ready || !self.views_ready || !shellgd.launch_allowed(&self.shell, run) {
        return
    }

    opts := rgd.SESSION_OPTIONS
    opts.role = run.role
    port := int(gd.range_get_value(self.shell.ui.port))

    if port < 1 || port > 65535 {
        ui_notice(self, "Use a port from 1 to 65535.")
        return
    }

    text := gd.line_edit_get_text(self.shell.ui.name)
    name, valid := lb.name(gd.gd_string_to_odin(text))
    gd.free_string(text)

    if !valid {
        ui_notice(self, "Enter a display name.")
        return
    }

    token, profile_ok := shellgd.profile_connect(&self.shell, name)

    if !profile_ok {
        return
    }

    self.display_name = name
    gd.set_text(self.shell.ui.name, lb.text(&name))
    address := gd.line_edit_get_text(self.shell.ui.address)
    defer gd.free_string(address)
    host := strings.trim_space(gd.gd_string_to_odin(address))

    if (opts.role == .Client || opts.role == .Observer) && host == "" {
        ui_notice(self, "Enter a host address.")
        return
    }

    opts.address = host
    opts.port = u16(port)
    opts.token = token
    opts.network.hz, opts.network.lead, opts.network.snapshot_every, opts.network.watch_delay = 60, 4, 3, 6
    opts.network.content = game.CONTENT
    opts.remote_observed = true
    opts.discover_epoch = launch.setting_int(SHELL.env, "coord_port", 0) == 0
    opts.latency_ms = u32(launch.setting_int(SHELL.env, "latency", 0))
    opts.jitter_ms = u32(launch.setting_int(SHELL.env, "jitter", 0))
    opts.loss_permyriad = u32(launch.setting_int(SHELL.env, "loss", 0))
    opts.duplicate_permyriad = u32(launch.setting_int(SHELL.env, "duplicate", 0))

    if !rgd.session_comms_enable(&opts) || !debuggd.session_diagnostics_enable(&opts) {
        ui_notice(self, "Could not configure social channels.")
        return
    }

    initial := game.initial(
        launch.setting_int(SHELL.env, "norewind", 0) == 0,
        opts.role == .Server,
        u8(clamp(launch.setting_int(SHELL.env, "gold", 0), 0, 255)),
        run.manual,
    )
    err := run.resume ? resume_duel(self, opts) : open_session(self, initial, opts, run.party)

    if err != .None {
        if !run.resume {
            ui_notice(self, fmt.tprintf("Connection failed: %v", err))
        }

        gd.print(fmt.tprintf("RQ_CONNECT_FAILED %v", err))
        return
    }

    self.ready = true
    self.started = gd.time_get_ticks_msec(gd.singleton_time())
    gd.control_release_focus(self.shell.ui.name)
    gd.control_release_focus(self.shell.ui.address)
    gd.control_release_focus(gd.spin_box_get_line_edit(self.shell.ui.port))
    ui_notice(
        self,
        run.resume ? "Saved duel restored." : opts.role == .Client || opts.role == .Observer ? "Joining the duel…" : "Duel open — invite players, then start.",
    )
    gd.print("REPLAY_QUICKDRAW_READY")
}

controls :: proc() {
    if gd.has_action("rq_left") {
        return
    }

    names := [9]string {
        "rq_left",
        "rq_right",
        "rq_up",
        "rq_down",
        "rq_buy",
        "rq_drone_left",
        "rq_drone_right",
        "rq_drone_up",
        "rq_drone_down",
    }
    keys := [9]u8{'A', 'D', 'W', 'S', 'B', 'J', 'L', 'I', 'K'}

    for name, i in names {
        inputgd.bind_key(name, gd.Key(keys[i]))
    }

    inputgd.bind_key("rq_dash", .Space)
    inputgd.bind_mouse("rq_fire", .Left)
    inputgd.bind_mouse("rq_lob", .Right)
}

sample :: proc(self: ^ReplayQuickdraw, tick: u64, seat: r.Seat) -> game.Control {
    c: game.Control

    if self.stopping || seat == r.NO_SEAT || self.keyboard_captured {
        return c
    }

    if self.manual {
        c = {
            move    = self.manual_move,
            drone   = {self.manual_drone, 0},
            buttons = self.manual_buttons,
        }

        if self.manual_target > 0 && self.manual_target <= game.SEATS {
            d := self.drawn[self.manual_target - 1].position - self.drawn[seat].position
            c.aim = game.aim(math.atan2(d[1], d[0]))
        }

        return c
    }

    if self.bot != "" {
        c.drone[0] = (tick / 96) % 2 == 0 ? 1 : -1

        if self.bot == "strafer" {
            period := self.cover_course ? u64(150) : 72
            c.move[1] = (tick / period) % 2 == 0 ? 1 : -1
        } else if self.bot == "orbit" {
            c.move = {
                math.cos(f32(tick) * 0.021) > 0 ? i8(1) : i8(-1),
                math.sin(f32(tick) * 0.021) > 0 ? i8(1) : i8(-1),
            }

            if tick % 120 == 0 {
                c.buttons |= game.DASH
            }
        }

        if self.cover_course && self.bot == "deadeye" && self.drawn[seat].position.y > 175 {
            c.move[1] = -1
        }

        if self.bot != "strafer" {
            if tick % 90 == 0 && self.bot != "lobber" {
                c.buttons |= game.FIRE
            }

            if tick % 54 == 0 && launch.setting_int(SHELL.env, "nolob", 0) == 0 {
                c.buttons |= game.LOB
            }
        }

        origin := self.drawn[seat].position
        best := f32(1e30)

        for player, i in self.drawn {
            if r.Seat(i) == seat || !player.connected || player.hp <= 0 {
                continue
            }

            d := player.position - origin
            n := d[0] * d[0] + d[1] * d[1]

            if n < best {
                best = n
                c.aim = game.aim(math.atan2(d[1], d[0]))
            }
        }

        return c
    }

    if gd.is_action_pressed("rq_left") {
        c.move[0] -= 1
    }

    if gd.is_action_pressed("rq_right") {
        c.move[0] += 1
    }

    if gd.is_action_pressed("rq_up") {
        c.move[1] -= 1
    }

    if gd.is_action_pressed("rq_down") {
        c.move[1] += 1
    }

    if gd.is_action_pressed("rq_drone_left") {
        c.drone[0] -= 1
    }

    if gd.is_action_pressed("rq_drone_right") {
        c.drone[0] += 1
    }

    if gd.is_action_pressed("rq_drone_up") {
        c.drone[1] -= 1
    }

    if gd.is_action_pressed("rq_drone_down") {
        c.drone[1] += 1
    }

    if gd.is_action_pressed("rq_fire") {
        c.buttons |= game.FIRE
    }

    if gd.is_action_pressed("rq_dash") {
        c.buttons |= game.DASH
    }

    if gd.is_action_pressed("rq_lob") {
        c.buttons |= game.LOB
    }

    mouse := gd.canvas_item_get_local_mouse_position(self.owner)
    d := mouse - self.drawn[seat].position
    c.aim = game.aim(math.atan2(d[1], d[0]))
    return c
}

// Reuse the model's validated query on the retained frame. This runs only in
// presentation, after the authoritative decision, and cannot affect replay.
capture_shot_decision :: proc(self: ^ReplayQuickdraw, event: game.Event, tick: u64) {
    tl := &self.session.server.timeline
    frame, has_frame := r.read(tl, tick)
    batch, has_input := r.read_input(tl, tick)
    gd.print(
        fmt.tprintf(
            "SHOT_DECISION shooter=%d sample=%d tick=%d judged=%d status=%v hit=%d",
            r.seat_number(event.seat),
            event.key,
            tick,
            event.judged_tick,
            event.query,
            r.seat_number(event.target),
        ),
    )

    if !has_frame || !has_input {
        return
    }

    boxes, recorded := history.read(&frame.state.history, tick)

    if !recorded {
        return
    }

    query := game.shot_query(&frame.state, batch.views[event.seat], boxes, tick)

    if !query.available {
        return
    }

    dir := game.direction(event.aim)
    wall := game.wall_limit(event.position, dir)

    for box, i in query.value {
        if !box.active || r.Seat(i) == event.seat {
            continue
        }

        ray := play.ray_circle(event.position, dir, box.position, box.radius, 800)
        gd.print(
            fmt.tprintf(
                "SHOT_TARGET shooter=%d sample=%d tick=%d target=%d x=%.3f y=%.3f ray=%.3f wall=%.3f",
                r.seat_number(event.seat),
                event.key,
                tick,
                i + 1,
                box.position.x,
                box.position.y,
                ray,
                wall,
            ),
        )
    }
}

replay_quickdraw_process :: proc(self: ^ReplayQuickdraw, dt: f64) {
    if !self.shell.opened {
        return
    }

    if run, ok := shellgd.frame(&self.shell, self.session, self.ready); ok {
        connect_duel(self, run)
    }

    self.keyboard_captured = ui_input(self)
    defer ui_frame(self)

    if !self.ready {
        return
    }

    if self.capture_shots {
        current := gd.time_get_ticks_usec(gd.singleton_time())
        self.capture_frame_us = self.capture_frame_at != 0 ? current - self.capture_frame_at : 0
        self.capture_frame_at = current
    }

    now := gd.time_get_ticks_msec(gd.singleton_time())
    frame, available := rgd.session_state(self.session)
    seat := rgd.session_seat(self.session)

    if available && !self.seated {
        self.seated = true
        gd.print(fmt.tprintf("RQ_SEATED seat=%d", r.seat_number(seat)))
    }

    if available && frame.state.started && seat != r.NO_SEAT && !self.stopping && !self.keyboard_captured {
        player := frame.state.players[seat]

        if gd.is_action_just_pressed("rq_buy") || (self.bot != "" && !player.boots && player.gold > 0) {
            issue(self, game.Action{item = 1})
        }
    }

    control := sample(self, frame.tick + 1, seat)

    if self.capture_shots && control.buttons & game.FIRE != 0 && seat != r.NO_SEAT {
        self.sample_id += 1
        control.sample_id = self.sample_id

        for target, i in self.drawn {
            if !target.connected || r.Seat(i) == seat {
                continue
            }

            gd.print(
                fmt.tprintf(
                    "SHOT_INPUT shooter=%d sample=%d tick=%d frame=%d ms=%d target=%d x=%.3f y=%.3f aim=%d",
                    r.seat_number(seat),
                    control.sample_id,
                    frame.tick + 1,
                    gd.engine_get_process_frames(gd.singleton_engine()),
                    now,
                    i + 1,
                    target.position.x,
                    target.position.y,
                    control.aim,
                ),
            )
        }
    }

    self.local_aim = control.aim
    lob := control.buttons & game.LOB != 0

    if lob &&
       available &&
       seat != r.NO_SEAT &&
       frame.state.players[seat].hp > 0 &&
       frame.state.players[seat].lob_cd == 0 &&
       !self.lob_waiting {
        self.lob_requested_ms, self.lob_waiting = now, true
    }

    if !lob {
        self.lob_waiting = false
    }

    self.lob_held = lob
    err := self.room.ready ? rgd.room_frame(&self.room, dt, control) : rgd.session_frame(self.session, dt, control)

    if err != .None {
        gd.print(fmt.tprintf("REPLAY_QUICKDRAW_FAIL frame %v", err))
        return
    }

    epoch := self.session.authority ? self.session.server.cfg.epoch : self.session.client.cfg.epoch
    reset :=
        epoch != self.view_epoch || (!self.session.authority && self.painted_epoch != self.session.client.view_reset)

    if reset {
        self.view_epoch = epoch
        self.name_submitted = false
        self.name_sequence = 0
        self.last_receipt = 0
        scenegd.nodes_clear(&self.gunners)
        scenegd.nodes_clear(&self.drones)
        scenegd.nodes_clear(&self.bullets)
        self.lob_cue_ttl, self.lob_cue_pending = 0, 0
        self.beam_time, self.beam_id, self.last_lob, self.lob_pending_key, self.lob_waiting = {}, {}, 0, 0, false
    }

    if !self.session.authority && self.painted_epoch != self.session.client.view_reset {
        self.painted_epoch = self.session.client.view_reset
        gd.print(fmt.tprintf("RQ_VIEW_RESET count=%d baseline=%d", self.painted_epoch, self.session.client.baseline))
    }

    feedback_prepare(self, dt)
    changes: [320]v.Change(game.Net_Event)
    n := rgd.session_changes(self.session, changes[:])

    for change in changes[:n] {
        result := change.occurrence.value

        if result.kind == .Action_Result &&
           result.seat == seat &&
           (change.kind == .Confirm || change.confirmed) &&
           result.sequence > self.last_receipt {
            self.last_receipt = result.sequence

            if result.sequence == self.name_sequence && !result.applied {
                self.name_submitted = false
            }
        }

        if change.occurrence.value.kind != .Gameplay {
            continue
        }

        event := change.occurrence.value.value
        flow.change(
            &self.feedback,
            v.Change(game.Event) {
                kind = change.kind,
                occurrence = {change.occurrence.id, event},
                previous = change.previous.value,
                confirmed = change.confirmed,
            },
        )

        if event.kind == .Shot && event.seat != r.NO_SEAT {
            if self.capture_shots && event.key != 0 && change.kind != .Begin {
                gd.print(
                    fmt.tprintf(
                        "SHOT_CHANGE shooter=%d sample=%d tick=%d kind=%v frame=%d ms=%d",
                        r.seat_number(event.seat),
                        event.key,
                        change.occurrence.id.tick,
                        change.kind,
                        gd.engine_get_process_frames(gd.singleton_engine()),
                        now,
                    ),
                )
            }

            if change.kind == .Cancel {
                if self.beam_id[event.seat] == change.occurrence.id {
                    self.beam_time[event.seat] = 0
                }

                continue
            }

            if change.occurrence.id.epoch != epoch {
                continue
            }

            if change.kind == .Update && self.beam_id[event.seat] == change.occurrence.id {
                self.beam_aim[event.seat] = event.aim
                self.beam_origin[event.seat] = event.position
            }

            if change.kind != .Begin {
                continue
            }

            self.beam_origin[event.seat] = event.position
            self.beam_time[event.seat], self.beam_aim[event.seat] = 0.09, event.aim
            self.beam_id[event.seat] = change.occurrence.id

            if self.capture_shots && event.key != 0 {
                gd.print(
                    fmt.tprintf(
                        "SHOT_FEEDBACK shooter=%d sample=%d frame=%d ms=%d frame_us=%d",
                        r.seat_number(event.seat),
                        event.key,
                        gd.engine_get_process_frames(gd.singleton_engine()),
                        now,
                        self.capture_frame_us,
                    ),
                )

                if self.session.authority {
                    capture_shot_decision(self, event, change.occurrence.id.tick)
                }
            }

            if event.seat == seat {
                self.local_shots += 1
            } else {
                self.watched_shots += 1
            }

            if !self.session.authority {
                gd.print(
                    fmt.tprintf(
                        "RQ_SHOT_EFFECT from=%d tick=%d local=%v",
                        r.seat_number(event.seat),
                        change.occurrence.id.tick,
                        event.seat == seat,
                    ),
                )
            }

            if self.session.authority {
                gd.print(
                    fmt.tprintf(
                        "RQ_SHOT seat=%d tick=%d judged=%d status=%v",
                        r.seat_number(event.seat),
                        change.occurrence.id.tick,
                        event.judged_tick,
                        event.query,
                    ),
                )
            }
        }

        if event.kind == .Hit && change.kind == .Begin && self.session.authority {
            gd.print(fmt.tprintf("RQ_HIT by=%d on=%d", r.seat_number(event.seat), r.seat_number(event.target)))
        }

        if event.kind == .Lobbed && change.kind == .Cancel && event.key == self.last_lob {
            self.lob_cue_ttl, self.lob_cue_pending = 0, 0
        }

        if event.kind == .Lobbed && change.kind == .Begin && event.seat == seat && event.key != self.last_lob {
            self.local_lobs += 1
            self.lob_cue_ttl, self.lob_cue_pending = .10, event.key
            self.last_lob = event.key
            self.lob_pending_key = event.key
            predicted, _ := rgd.session_state(self.session)

            if !self.session.authority && self.session.client.authority_frame.state.lobs < predicted.state.lobs {
                self.speculative_lobs += 1
            }
        }
    }

    for &ttl in self.beam_time {
        ttl = max(ttl - dt, 0)
    }

    paint(self)
    feedback_rings(self)
    social_frame(self)

    if self.room.ready && (self.manual || launch.setting_int(SHELL.env, "probe", 0) == 1) {
        observe_recovery(self)
    }

    if self.lob_cue_pending != 0 && seat != r.NO_SEAT {
        if node, exists := scenegd.nodes_get(&self.gunners, u64(seat) + 1);
           exists && gd.canvas_item_is_visible(gd.get_node_as(node, "Gun/LobCue", gd.Canvas_Item)) {
            self.lob_cues_drawn += 1
            self.lob_cue_max_ms = max(self.lob_cue_max_ms, now - self.lob_requested_ms)
            self.lob_cue_pending = 0
        }
    }

    self.lob_cue_ttl = max(0, self.lob_cue_ttl - dt)

    if self.lob_pending_key != 0 {
        if _, exists := scenegd.nodes_get(&self.bullets, self.lob_pending_key); exists {
            self.lob_visible_count += 1
            self.lob_visible_max_ms = max(
                self.lob_visible_max_ms,
                gd.time_get_ticks_msec(gd.singleton_time()) - self.lob_requested_ms,
            )
            self.lob_pending_key = 0
            self.lob_waiting = false
        }
    }

    seconds := launch.setting_int(SHELL.env, "test_seconds", 0)

    if seconds > 0 {
        if now - self.started > u64(seconds) * 1000 {
            self.stopping = true
        }

        // Drain the 70-tick projectile lifetime and network/watch delay before
        // printing the final results. The authority stays available for both clients.
        if now - self.started > u64(seconds + (self.session.authority ? 5 : 3)) * 1000 {
            truth, _ := rgd.session_state(self.session)

            if !self.session.authority {
                truth = self.session.client.authority_frame
            }

            gd.print(
                fmt.tprintf(
                    "RQ_RESULT authority=%v shots=%d hits=%d lobs=%d lands=%d buys=%d invalid=%d local=%d watched=%d predicted_lobs=%d",
                    self.session.authority,
                    truth.state.shots,
                    truth.state.hits,
                    truth.state.lobs,
                    truth.state.lands,
                    truth.state.buys,
                    truth.state.expired_queries,
                    self.local_shots,
                    self.watched_shots,
                    self.speculative_lobs,
                ),
            )
            stats := self.session.authority ? self.session.server.stats : self.session.client.stats
            gd.print(
                fmt.tprintf(
                    "RQ_METRICS throw_cues=%d throw_cue_max_ms=%d visible_lobs=%d lob_visible_max_ms=%d corrections=%d replay_ticks=%d rx_bytes=%d tx_bytes=%d rejected_views=%d expired_views=%d resyncs=%d stalls=%d",
                    self.lob_cues_drawn,
                    self.lob_cue_max_ms,
                    self.lob_visible_count,
                    self.lob_visible_max_ms,
                    stats.corrections,
                    stats.replayed_ticks,
                    stats.rx_bytes,
                    stats.tx_bytes,
                    stats.rejected_views,
                    stats.expired_views,
                    stats.resyncs,
                    stats.stalls,
                ),
            )
            gd.print("REPLAY_QUICKDRAW_PROCESS_OK")
            gd.scene_tree_quit(gd.get_tree(self.owner), 0)
        }
    }
}

paint :: proc(self: ^ReplayQuickdraw) {
    sample, ok := rgd.session_render_sample(self.session, &self.contacts, game.CONTACTS)

    if !ok {
        gd.set_text(self.status, "Riding into town…")
        return
    }

    seat := rgd.session_seat(self.session)
    w := sample.alpha >= 1 ? sample.to.state : sample.from.state

    if !w.started {
        scenegd.nodes_clear(&self.gunners)
        scenegd.nodes_clear(&self.drones)
        scenegd.nodes_clear(&self.bullets)
        gd.set_text(self.status, "Waiting for the match leader to start.")
        return
    }

    self.drawn = w.players

    for &player, i in self.drawn {
        player.position = self.contacts.poses[game.body(.Gunner, i).slot].position
        player.drone = self.contacts.poses[game.body(.Drone, i).slot].position
        old, next := sample.from.state.players[i], sample.to.state.players[i]

        if old.connected && next.connected && old.life == next.life {
            delta := v.angle_delta(game.angle(old.aim), game.angle(next.aim))
            player.aim = game.aim(game.angle(old.aim) + delta * sample.alpha)
        }
    }

    instances: [64]scenegd.Instance2
    bullet_colors: [64]gd.Color
    n := 0
    colors := [4]gd.Color{{0.35, 0.65, 1, 1}, {1, 0.62, 0.2, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.45, 0.9, 1}}

    for player, i in self.drawn {
        if !player.connected {
            continue
        }

        instances[n] = {
            key = u64(i + 1),
            pose = {position = player.position},
            scale = {1, 1},
            color = {1, 1, 1, 1},
        }
        n += 1
    }

    scenegd.nodes_present(&self.gunners, instances[:n])

    for player, i in self.drawn {
        flow.health(&self.feedback, i, player.life, player.hp, player.connected)

        if node, present := scenegd.nodes_get(&self.gunners, u64(i + 1)); present {
            aim := r.Seat(i) == seat ? self.local_aim : player.aim
            gd.node2d_set_rotation(gd.get_node_as(node, "Gun", gd.Node2d), f64(game.angle(aim)))
            gd.canvas_item_set_visible(
                gd.get_node_as(node, "Gun/LobCue", gd.Canvas_Item),
                r.Seat(i) == seat && self.lob_cue_ttl > 0,
            )
            beam := gd.get_node(node, "Beam")
            gd.set_bool(cast(gd.Object)beam, "visible", self.beam_time[i] > 0)
            gd.node2d_set_position(cast(gd.Node2d)beam, self.beam_origin[i] - player.position)
            gd.node2d_set_rotation(cast(gd.Node2d)beam, f64(game.angle(self.beam_aim[i])))
            gd.node2d_set_scale(
                cast(gd.Node2d)beam,
                {game.wall_limit(self.beam_origin[i], game.direction(self.beam_aim[i])) / 100, 1},
            )
        }
    }

    n = 0

    for player, i in self.drawn {
        if player.connected {
            instances[n] = {
                key = u64(i + 1),
                pose = {position = player.drone},
                scale = {1, 1},
                color = {1, 1, 1, 1},
            }
            n += 1
        }
    }

    scenegd.nodes_present(&self.drones, instances[:n])

    for player, i in self.drawn {
        if node, present := scenegd.nodes_get(&self.drones, u64(i + 1)); present {
            gd.canvas_item_set_self_modulate(gd.get_node_as(node, "Skin", gd.Canvas_Item), colors[i])
        }
    }

    n = 0

    for pose in self.contacts.poses[game.body(.Lob, 0).slot:] {
        if !pose.visible {
            continue
        }

        // spawn_key packs the firing seat in bits 4..7, including terminal
        // contacts already absent from both snapshot pools.
        owner := int((pose.life >> 4) & 15)

        if owner < 1 || owner > game.SEATS {
            continue
        }

        bullet_colors[n] = colors[owner - 1]
        instances[n] = {
            key = pose.life,
            pose = {position = pose.position},
            scale = {1, 1},
            color = {1, 1, 1, 1},
        }
        n += 1
    }

    scenegd.nodes_present(&self.bullets, instances[:n])

    for instance, i in instances[:n] {
        if node, present := scenegd.nodes_get(&self.bullets, instance.key); present {
            gd.canvas_item_set_self_modulate(gd.get_node_as(node, "Skin", gd.Canvas_Item), bullet_colors[i])
        }
    }

    if seat != r.NO_SEAT {
        player := w.players[seat]
        gd.set_text(
            self.status,
            fmt.tprintf(
                "HP %d   Gold %d   Kills %d   Deaths %d   %s",
                player.hp,
                player.gold,
                player.kills,
                player.deaths,
                player.boots ? "BOOTS" : "",
            ),
        )
    }

    if seat == r.NO_SEAT {
        gd.set_text(self.status, "Watching the duel · Enter chat · Tab scores")
    }

    if self.room.ready &&
       (self.session.fenced ||
               self.room.phase == .Freezing ||
               self.room.phase == .Releasing ||
               self.room.phase == .Claiming ||
               self.room.phase == .Recovering) {
        gd.set_text(self.status, "Host changing… reconnecting to the match.")
    }
}

replay_quickdraw_exit_tree :: proc(self: ^ReplayQuickdraw) {
    flow.destroy(&self.feedback)
    scenegd.nodes_destroy(&self.rings)
    co.destroy(&self.comms)
    dg.destroy(&self.diagnostics)
    scenegd.nodes_destroy(&self.gunners)
    scenegd.nodes_destroy(&self.drones)
    scenegd.nodes_destroy(&self.bullets)

    if self.room.ready {
        rgd.room_close(&self.room)
    } else if self.session != nil {
        rgd.session_close(self.session)
    }

    shellgd.close(&self.shell)
    delete(self.bot)
}
