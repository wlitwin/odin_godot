//gd:extends Node3D
//gd:class ReplaySlopball3d
package replay_slopball3d

import "core:fmt"
import "core:math"
import "core:strings"
import gd "godot:godot"
import "godot:launch"
import "godot:gdext"
import r "godot:replay"
import p "godot:replay/play"
import own "godot:replay/owned"
import v "godot:replay/view"
import rgd "godot:replay/godot"
import game "../shared/pitch"
import co "godot:replay/comms"
import dg "godot:replay/telemetry"
import lb "godot:replay/lobby"
import debuggd "godot:replay/godot/debug"
import inputgd "godot:replay/godot/input"
import scenegd "godot:replay/godot/scene"
import shellgd "godot:replay/godot/shell"

// This game's Godot-facing Replay instantiations.
Session :: rgd.Session(game.World, game.Control, game.Action, game.Event, game.SEATS)
Room :: rgd.Room(game.World, game.Control, game.Action, game.Event, game.SEATS)
Shell :: shellgd.Shell(game.World, game.Control, game.Action, game.Event, game.SEATS)

// The lobby around the session: RS3_* launch settings, the player profile,
// invite parties and browser saves (see replay/godot/shell).
SHELL :: shellgd.Config {
    env            = "RS3",
    name           = "slopball3d",
    content        = game.CONTENT,
    port           = 49580,
    player         = "Kicker",
    slot           = "pitch",
    title          = "S L O P B A L L  3 D",
    chat_key       = "rsl_chat",
    score_key      = "rsl_scores",
    observer_names = true,
}

ReplaySlopball3d :: struct {
    owner:                                              gd.Node3d,
    lobby_scene:                                        gd.Packed_Scene `gd:"export"`,
    chat_scene:                                         gd.Packed_Scene `gd:"export"`,
    score_scene:                                        gd.Packed_Scene `gd:"export"`,
    settings:                                           rgd.Settings `gd:"prefix=session"`,
    ui:                                                 Slopball3D_UI,
    comms:                                              co.Comms,
    diagnostics:                                        dg.Diagnostics,
    shell:                                              Shell,
    display_name:                                       lb.Name,
    views_ready, keyboard_captured, name_submitted:     bool,
    name_sequence:                                      u64,
    restored_tick, restored_hash:                       u64,
    restored_exact, save_seeded, save_seed_checked:     bool,
    restored_ball, save_seed:                           own.Pose3,
    status:                                             gd.Label `gd:"onready=HUD/Status"`,
    session:                                            ^Session,
    standalone:                                         Session,
    room:                                               Room,
    recovery_probe:                                     Physics_Recovery,
    bodies:                                             [game.SEATS + 1]scenegd.Body3,
    body_layers:                                        [game.SEATS + 1][2]gd.Int,
    world:                                              game.World,
    intent:                                             [2]i8,
    buttons:                                            r.Buttons,
    bot:                                                string,
    ready, have_world, test, reported, bot_selected:    bool,
    started_ms, finished_ms, last_revision, probe_tick: u64,
    kick_left:                                          f64,
    peak_y, peak_spin:                                  f32,
    kicks, previews, goals_seen:                        u32,
    view_round:                                         u32,
}

replay_slopball3d_ready :: proc(self: ^ReplaySlopball3d) {
    self.session = &self.standalone

    if !gd.has_action("rsl_left") {
        inputgd.bind_key("rsl_left", .A)
        inputgd.bind_key("rsl_right", .D)
        inputgd.bind_key("rsl_up", .W)
        inputgd.bind_key("rsl_down", .S)
        inputgd.bind_key("rsl_kick", .Space)
    }

    for &body, i in self.bodies {
        path := i == game.SEATS ? "res://views/ball.tscn" : "res://views/kicker.tscn"
        node := scenegd.scene_instance(self.owner, path)

        if node == nil {
            slop_fail(self, "scene")
            return
        }

        skin := gd.get_node_as(node, i == game.SEATS ? "Look" : "Skin", gd.Node3d)

        if !scenegd.body3_attach(&body, cast(gd.Physics_Body3d)node, i == game.SEATS ? .Rigid : .Character, skin) {
            slop_fail(self, "body")
            return
        }

        self.body_layers[i] = {
            gd.Int(gd.collision_object3d_get_collision_layer(cast(gd.Collision_Object3d)node)),
            gd.Int(gd.collision_object3d_get_collision_mask(cast(gd.Collision_Object3d)node)),
        }

        if i != game.SEATS {
            material := gd.new_standard_material3d()

            // Raw RefCounted constructors need an explicit owned reference before
            // the setter acquires its own reference and this local one is released.
            if !gd.ref_counted_init_ref(material) {
                slop_fail(self, "material ownership")
                return
            }

            gd.base_material3d_set_albedo(cast(gd.Base_Material3d)material, gd.peer_color(i + 1))
            gd.geometry_instance3d_set_material_override(cast(gd.Geometry_Instance3d)skin, cast(gd.Material)material)

            if gd.ref_counted_unreference(material) {
                gdext.object_destroy(material)
            }

            gd.node3d_set_visible(cast(gd.Node3d)node, false)
            gd.collision_object3d_set_collision_layer(cast(gd.Collision_Object3d)node, 0)
            gd.collision_object3d_set_collision_mask(cast(gd.Collision_Object3d)node, 0)
        }
    }

    if !self.bot_selected {
        self.bot = strings.clone(launch.setting(SHELL.env, "bot"))
    }

    self.views_ready = true
    co.init(&self.comms)
    dg.init(&self.diagnostics)
    reset_bodies(self)
    // A coordinated test room hosts on its own unless RS3_ROLE says otherwise.
    role := launch.setting_int(SHELL.env, "coord_port", 0) != 0 ? launch.Role.Host : .Lobby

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
    gd.print("REPLAY_SLOPBALL3D_UI_READY")
}

connect_pitch :: proc(self: ^ReplaySlopball3d, run: shellgd.Launch) {
    if self.ready || !self.views_ready || !shellgd.launch_allowed(&self.shell, run) {
        return
    }

    options := rgd.SESSION_OPTIONS
    options.role = run.role
    port := int(gd.range_get_value(self.shell.ui.port))

    if port < 1 || port > 65535 {
        ui_notice(self, "Use a port from 1 to 65535.")
        return
    }

    value := gd.line_edit_get_text(self.shell.ui.name)
    name, valid := lb.name(gd.gd_string_to_odin(value))
    gd.free_string(value)

    if !valid {
        ui_notice(self, "Enter a display name.")
        return
    }

    token, profile_ok := shellgd.profile_connect(&self.shell, name)

    if !profile_ok {
        return
    }

    self.display_name = name
    address := gd.line_edit_get_text(self.shell.ui.address)
    defer gd.free_string(address)
    host := strings.trim_space(gd.gd_string_to_odin(address))

    if (options.role == .Client || options.role == .Observer) && host == "" {
        ui_notice(self, "Enter a host address.")
        return
    }

    options.address = host
    options.port = u16(port)
    options.token = token
    options.latency_ms = u32(launch.setting_int(SHELL.env, "latency", 0))
    options.jitter_ms = u32(launch.setting_int(SHELL.env, "jitter", 0))
    options.loss_permyriad = u32(launch.setting_int(SHELL.env, "loss", 0))
    options.duplicate_permyriad = u32(launch.setting_int(SHELL.env, "duplicate", 0))
    options.network.content, options.network.hz, options.network.lead = game.CONTENT, 60, 4
    options.network.snapshot_every, options.network.watch_delay = 1, 3
    options.discover_epoch = launch.setting_int(SHELL.env, "coord_port", 0) == 0

    if !rgd.session_comms_enable(&options) || !debuggd.session_diagnostics_enable(&options) {
        ui_notice(self, "Could not configure social channels.")
        return
    }

    minimum := u8(
        clamp(launch.setting_int(SHELL.env, "players", run.manual || options.role == .Solo ? 1 : 2), 1, game.SEATS),
    )
    goals := u8(clamp(launch.setting_int(SHELL.env, "goals", 3), 1, 255))
    gd.engine_set_physics_ticks_per_second(gd.singleton_engine(), 60)
    err :=
        run.resume ? resume_pitch(self, options) : open_session(self, game.initial(options.role == .Server, minimum, goals, run.manual), options, run.party)

    if err != .None {
        if !run.resume {
            ui_notice(self, fmt.tprintf("Connection failed: %v", err))
        }

        return
    }

    self.test = launch.setting_int(SHELL.env, "test", 0) == 1
    self.probe_tick = u64(max(launch.setting_int(SHELL.env, "probe_tick", 600), 1))
    self.started_ms, self.ready = gd.time_get_ticks_msec(gd.singleton_time()), true
    gd.control_release_focus(self.shell.ui.name)
    gd.control_release_focus(self.shell.ui.address)
    gd.control_release_focus(gd.spin_box_get_line_edit(self.shell.ui.port))
    ui_notice(self, run.resume ? "Saved pitch restored." : "Pitch open — start when everyone is ready.")
    gd.print("REPLAY_SLOPBALL3D_READY")
}

replay_slopball3d_process :: proc(self: ^ReplaySlopball3d, dt: f64) {
    if !self.shell.opened {
        return
    }

    if run, ok := shellgd.frame(&self.shell, self.session, self.ready); ok {
        connect_pitch(self, run)
    }

    self.keyboard_captured = ui_input(self)
    defer ui_frame(self)

    if !self.ready {
        return
    }

    now := gd.time_get_ticks_msec(gd.singleton_time())

    if self.test && now - self.started_ms > 45000 {
        slop_fail(self, "timeout")
        return
    }

    r.buttons_set(&self.buttons, !self.keyboard_captured && gd.is_action_pressed("rsl_kick") ? 1 : 0)

    if self.keyboard_captured || !self.have_world || !self.world.started {
        self.buttons = {}
        self.intent = {}
    }

    control := game.Control {
        intent = self.intent,
    }
    seat := rgd.session_seat(self.session)
    physics_frame := gd.engine_get_physics_frames(gd.singleton_engine())

    if seat != r.NO_SEAT && self.have_world {
        control.player, _ = scenegd.body3_sample(&self.bodies[seat], physics_frame)
        control.ball, _ = scenegd.body3_sample(&self.bodies[game.SEATS], physics_frame)
    }

    err := self.room.ready ? rgd.room_frame(&self.room, dt, control) : rgd.session_frame(self.session, dt, control)

    if err != .None {
        slop_fail(self, fmt.tprintf("frame %v", err))
        return
    }

    if self.room.ready {
        observe_recovery(self)
    }

    frame, live := rgd.session_authority_state(self.session)

    if live {
        if self.view_round != frame.state.round {
            self.view_round = frame.state.round
            self.kicks, self.previews, self.goals_seen = 0, 0, 0
            self.kick_left = 0
            self.buttons = {}
            self.intent = {}
            self.reported = false
            self.finished_ms = 0
        }

        self.world, self.have_world = frame.state, true
        self.peak_y = max(self.peak_y, frame.state.ball.value.position[1])
        spin := frame.state.ball.value.angular
        self.peak_spin = max(self.peak_spin, math.sqrt(spin[0] * spin[0] + spin[1] * spin[1] + spin[2] * spin[2]))
        presentation := frame.state

        if !self.session.authority {
            sample, ok := rgd.session_render_sample(self.session)

            if ok {
                a, b, alpha := sample.from, sample.to, sample.alpha

                for &player, i in presentation.players {
                    player.body = blended(a.state.players[i].body, b.state.players[i].body, alpha)
                }

                presentation.ball = blended(a.state.ball, b.state.ball, alpha)
            }
        }

        for &body, i in self.bodies {
            state: own.State(own.Pose3)
            shown: own.State(own.Pose3)
            active := true

            if i == game.SEATS {
                state, shown = frame.state.ball, presentation.ball
                gd.node3d_set_visible(cast(gd.Node3d)body.body, frame.state.started)
                gd.collision_object3d_set_collision_layer(cast(gd.Collision_Object3d)body.body, self.body_layers[i][0])
                gd.collision_object3d_set_collision_mask(cast(gd.Collision_Object3d)body.body, self.body_layers[i][1])
            } else {
                active = frame.state.players[i].connected
                state, shown = frame.state.players[i].body, presentation.players[i].body
                gd.node3d_set_visible(cast(gd.Node3d)body.body, active)
                gd.collision_object3d_set_collision_layer(
                    cast(gd.Collision_Object3d)body.body,
                    active ? self.body_layers[i][0] : 0,
                )
                gd.collision_object3d_set_collision_mask(
                    cast(gd.Collision_Object3d)body.body,
                    active ? self.body_layers[i][1] : 0,
                )
            }

            eligible := active && frame.state.started

            if i == game.SEATS && frame.tick < frame.state.kickoff_until {
                eligible = false
            }

            old_scope := body.driver.scope
            old_role := body.driver.role

            if err := scenegd.body3_sync(
                &body,
                state,
                game.owner_id(seat),
                self.session.authority ? self.session.server.cfg.epoch : self.session.client.cfg.epoch,
                frame.tick,
                eligible,
                dt,
                &shown,
            ); err != .None {
                slop_fail(self, fmt.tprintf("sync %v", err))
                return
            }

            // Enabling an observed scope also reseeds, even when its scope is unchanged.
            if i == game.SEATS &&
               body.driver.role == .Owner &&
               (body.driver.scope != old_scope || old_role == .Observer) {
                observe_physics_seed(self, state, scenegd.body3_read(&body))
                observe_save_seed(self, state, scenegd.body3_read(&body))
            }
        }

        if frame.state.ball.revision != self.last_revision {
            self.last_revision = frame.state.ball.revision
            gd.print(
                fmt.tprintf(
                    "RS3_OWNER tick=%d owner=%d revision=%d vx=%.3f vy=%.3f vz=%.3f",
                    frame.tick,
                    frame.state.ball.owner,
                    frame.state.ball.revision,
                    frame.state.ball.value.linear[0],
                    frame.state.ball.value.linear[1],
                    frame.state.ball.value.linear[2],
                ),
            )
        }

        gd.set_text(
            self.status,
            fmt.tprintf(
                "Slopball3D   %d : %d   Ball owner %d",
                frame.state.left,
                frame.state.right,
                frame.state.ball.owner,
            ),
        )
    } else if self.have_world {
        for &body in self.bodies {
            scenegd.body3_suspend(&body, dt)
        }
    }

    changes: [320]v.Change(game.Net_Event)

    for {
        n := rgd.session_changes(self.session, changes[:])

        if n == 0 {
            break
        }

        for change in changes[:n] {
            e := change.occurrence.value

            if e.kind == .Action_Result &&
               e.seat == seat &&
               e.sequence == self.name_sequence &&
               (change.kind == .Confirm || change.confirmed) &&
               !e.applied {
                self.name_submitted = false
            }

            if change.kind == .Begin &&
               e.kind == .Gameplay &&
               e.value.round == self.view_round &&
               e.value.kind == .Goal {
                self.goals_seen += 1
                gd.print(
                    fmt.tprintf(
                        "RS3_GOAL tick=%d left=%d right=%d",
                        change.occurrence.id.tick,
                        e.value.score[0],
                        e.value.score[1],
                    ),
                )
            }
        }
    }

    social_frame(self)

    if self.test && live && frame.tick >= self.probe_tick && !self.reported {
        if frame.state.won == 0 {
            if frame.tick > self.probe_tick + 1200 {
                slop_fail(self, "no winner")
            }

            return
        }

        self.reported, self.finished_ms = true, now + 1800
        gd.print(
            fmt.tprintf(
                "RS3_RESULT seat=%d tick=%d owner=%d revision=%d left=%d right=%d won=%d x=%.4f y=%.4f z=%.4f peak_y=%.4f peak_spin=%.4f handoffs=%d kicks=%d previews=%d goals=%d",
                r.seat_number(seat),
                frame.tick,
                frame.state.ball.owner,
                frame.state.ball.revision,
                frame.state.left,
                frame.state.right,
                frame.state.won,
                frame.state.ball.value.position[0],
                frame.state.ball.value.position[1],
                frame.state.ball.value.position[2],
                self.peak_y,
                self.peak_spin,
                frame.state.handoffs,
                self.kicks,
                self.previews,
                self.goals_seen,
            ),
        )
        gd.print("REPLAY_SLOPBALL3D_PEER_OK")
    }

    if self.finished_ms != 0 && now >= self.finished_ms {
        gd.scene_tree_quit(gd.get_tree(self.owner), 0)
    }
}

replay_slopball3d_physics_process :: proc(self: ^ReplaySlopball3d, dt: f64) {
    if !self.ready || !self.have_world {
        return
    }

    self.kick_left = max(0, self.kick_left - dt)
    seat := rgd.session_seat(self.session)

    if seat == r.NO_SEAT || !self.world.started || !self.world.players[seat].connected {
        return
    }

    actor, ball := &self.bodies[seat], &self.bodies[game.SEATS]

    if !scenegd.body3_simulating(actor) {
        return
    }

    me, target := scenegd.body3_read(actor), scenegd.body3_read(ball)
    direction: [3]f32

    if self.bot == "striker" && self.world.won == 0 {
        goal := [3]f32{game.team(seat) == 1 ? f32(16) : 0, 0, 4.5}
        direction = unit_xz(striker_target(target.position, goal) - me.position)
    } else if self.bot == "chaser" {
        direction = unit_xz(target.position - me.position)
    } else if self.bot == "" {
        if gd.is_action_pressed("rsl_left") {
            direction[0] -= 1
        }

        if gd.is_action_pressed("rsl_right") {
            direction[0] += 1
        }

        if gd.is_action_pressed("rsl_up") {
            direction[2] -= 1
        }

        if gd.is_action_pressed("rsl_down") {
            direction[2] += 1
        }

        direction = unit_xz(direction)
    }

    if self.keyboard_captured {
        direction = {}
    }

    self.intent = {}

    for axis in 0 ..< 2 {
        component := axis == 0 ? 0 : 2

        if direction[component] > 0.1 {
            self.intent[axis] = 1
        } else if direction[component] < -0.1 {
            self.intent[axis] = -1
        }
    }

    gd.character_body3d_set_velocity(
        cast(gd.Character_Body3d)actor.body,
        {direction[0] * game.KICKER_SPEED, 0, direction[2] * game.KICKER_SPEED},
    )
    gd.character_body3d_move_and_slide(cast(gd.Character_Body3d)actor.body)
    me = scenegd.body3_read(actor)
    distance := game.length_sq_xz(target.position - me.position)
    playing := self.world.won == 0 && self.world.tick >= self.world.kickoff_until

    if playing &&
       distance <= game.DRIBBLE_R * game.DRIBBLE_R &&
       target.position[1] < 0.6 &&
       game.length_sq_xz(direction) > 0 {
        if launch.setting_int(SHELL.env, "preview", 1) == 1 && scenegd.body3_preview(ball, self.world.ball) {
            self.previews += 1
        }

        if scenegd.body3_simulating(ball) &&
           game.length_sq_xz(target.linear) < game.KICKER_SPEED * game.KICKER_SPEED * 2 {
            gd.rigid_body3d_apply_central_impulse(
                cast(gd.Rigid_Body3d)ball.body,
                {direction[0] * game.DRIBBLE_NUDGE, 0, direction[2] * game.DRIBBLE_NUDGE},
            )
        }
    }

    want :=
        !self.keyboard_captured &&
        ((self.bot == "striker" && playing) || (self.bot == "" && self.buttons.pressed & 1 != 0))

    if want &&
       self.kick_left == 0 &&
       scenegd.body3_simulating(ball) &&
       distance <= game.KICK_REACH * game.KICK_REACH &&
       target.position[1] < 0.6 {
        aim := unit_xz(target.position - me.position)

        if self.bot == "striker" {
            aim = unit_xz([3]f32{game.team(seat) == 1 ? f32(16) : 0, 0, 4.5} - target.position)
        }

        gd.rigid_body3d_apply_central_impulse(
            cast(gd.Rigid_Body3d)ball.body,
            {aim[0] * game.KICK_POWER, game.KICK_LOFT, aim[2] * game.KICK_POWER},
        )
        self.kick_left = 0.25
        self.kicks += 1
        gd.print("RS3_KICK")
    }

    r.buttons_consume(&self.buttons)
}

blended :: proc(a, b: own.State(own.Pose3), alpha: f32) -> own.State(own.Pose3) {
    if own.scope(a) != own.scope(b) || a.discontinuity != b.discontinuity {
        return alpha >= 1 ? b : a
    }

    out := a
    pose := v.pose3_blend({a.value.position, a.value.rotation}, {b.value.position, b.value.rotation}, alpha)
    out.value.position, out.value.rotation = pose.position, pose.rotation
    out.value.linear = a.value.linear + (b.value.linear - a.value.linear) * alpha
    out.value.angular = a.value.angular + (b.value.angular - a.value.angular) * alpha
    return out
}

slop_fail :: proc(self: ^ReplaySlopball3d, message: string) {
    gd.print(fmt.tprintf("REPLAY_SLOPBALL3D_FAIL %s", message))
    gd.scene_tree_quit(gd.get_tree(self.owner), 1)
}

replay_slopball3d_exit_tree :: proc(self: ^ReplaySlopball3d) {
    for &body in self.bodies {
        scenegd.body3_destroy(&body)
    }

    if self.room.ready {
        rgd.room_close(&self.room)
    } else if self.session != nil {
        rgd.session_close(self.session)
    }

    shellgd.close(&self.shell)
    co.destroy(&self.comms)
    dg.destroy(&self.diagnostics)
    delete(self.bot)
}

unit_xz :: proc(v: [3]f32) -> [3]f32 {
    length := math.sqrt(game.length_sq_xz(v))
    return length > 0 ? [3]f32{v[0] / length, 0, v[2] / length} : [3]f32{}
}

// The optional fixture bot needs a reachable stance beside a wall-bound ball.
// Its normal behind-ball target can lie beyond the kicker's collision clearance.
striker_target :: proc(ball, goal: [3]f32) -> [3]f32 {
    behind := ball + unit_xz(ball - goal) * 0.1

    if behind[0] >= 0.45 && behind[0] <= 15.55 && behind[2] >= 0.45 && behind[2] <= 8.55 {
        return behind
    }

    aim := unit_xz(goal - ball)
    side := [3]f32{-aim[2], 0, aim[0]}
    a, b := ball + side * 0.6, ball - side * 0.6
    a[0], b[0] = clamp(a[0], f32(0.45), f32(15.55)), clamp(b[0], f32(0.45), f32(15.55))
    a[2], b[2] = clamp(a[2], f32(0.45), f32(8.55)), clamp(b[2], f32(0.45), f32(8.55))
    return game.length_sq_xz(a - ball) > game.length_sq_xz(b - ball) ? a : b
}
