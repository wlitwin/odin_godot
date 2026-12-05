//gd:extends Node2D
//gd:class Quickdraw
package quickdraw

// ----------------------------------------------------------------------------
// Quickdraw: a top-down western duel built on the simulation lane and lag
// compensation. The revolver is hitscan, judged with lane_rewound so shots land
// where the shooter's screen aimed; movement is server-simulated and
// client-predicted; hp and score stay on the delta lane. Files: net.odin (lobby
// handlers), world.odin (spawning), gunner.odin, bullet.odin and drone.odin
// (entities), this file (input, shots, respawns). Test lines start with QD_.
// ----------------------------------------------------------------------------

import "core:fmt"
import "core:math"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import ksim "godot:kit/sim"
import gui "godot:ui"
import khud "godot:kit/hud"

MSG_SESSION :: u8(0)
DEFAULT_PORT :: 4189

Respawn :: struct {
    id: knet.Net_Id,
    at: u64, // lane tick
}

Quickdraw :: struct {
    owner:                               gd.Node2d,
    ses:                                 ksess.Session,
    comms:                               kcomms.Comms,
    boot:                                kboot.Boot,
    lane:                                ksim.Lane,
    // The Inspector's Session group: the lobby's title, status line and
    // control legend, the minimum player count, and the other settings a
    // designer tunes. quickdraw.tscn stores their values.
    session:                             kboot.Settings,
    netgraph:                            khud.Netgraph, // network overlay (round-trip time, resimulation spikes)
    running:                             bool,
    started:                             bool,
    gunner_scene:                        gd.Packed_Scene `gd:"entity=Gunner:1"`,
    bullet_scene:                        gd.Packed_Scene `gd:"entity=Bullet:2"`,
    drone_scene:                         gd.Packed_Scene `gd:"entity=Drone:3"`,

    // The generated census answers entity queries (gunner_of, gunner_mine,
    // gunner_owned_by, gunner_all). The only pointer cached here is my
    // avatar, which input sampling and the bots read every tick.
    me_gun:                              ^Gunner,

    // Host scratch.
    kills_col:                           ksess.Stat_Col,
    deaths_col:                          ksess.Stat_Col,
    respawns:                            [dynamic]Respawn,

    // Launch roles and test probes.
    auto_peers:                          int,
    bot:                                 string, // QD_BOT: "" | "orbit" | "strafer" | "deadeye"
    capture_shots, cover_course, no_lob: bool,
    sample_id:                           u32,
    capture_frame_at, capture_frame_us:  u64,
    shot_count:                          int,
    gear_seen:                           u8, // my avatar's last shown gear; the test times how soon a purchase shows locally

    // Edge-ordering probe (the QD_EDGE test line). `frame` counts _process
    // calls; the authority stamps it onto a gunner whenever it writes hp from
    // inside a tick, and gunner_hp_edge reads it back to report whether the
    // edge pass saw that write on the same frame or a frame later.
    // gunner_hp_edge explains what this checks.
    frame:                               u64,
    edge_same:                           int, // hp edges the authority saw on the writing frame
    edge_late:                           int, // hp edges it saw a frame or more later (a failure)
    lead_ticks:                          int, // client-side frame counter for the once-a-second QD_LEAD trace
}

now_s :: knet.now_s

quickdraw_ready :: proc(self: ^Quickdraw) {
    net_cfg := kboot.network_profile(.Listen_Server_Action)
    // rewind_max = 30 ticks is a generous half-second absolute limit on how far
    // back a shot is judged, because a quickdraw favors the shooter. Each
    // seat's actual limit is tighter, derived from the RTT and jitter the
    // authority measures and from lane timing. smooth_cut makes large respawn
    // jumps cut instead of gliding. Both are validated overrides on top of the
    // named network profile.
    net_cfg.lane.smooth_cut = 48
    net_cfg.lane.rewind_max = 30
    net_cfg.lane.judge_live = gd.env_int("QD_NOREWIND", 0) != 0

    // The generated wire fingerprint makes the handshake refuse a join from a
    // mismatched build (Deny_Reason.Version) instead of misreading its data.
    // The lobby text and the minimum player count come from the Session group
    // in quickdraw.tscn.
    if !quickdraw_net_attach(
        self,
        kboot.Options {
            msg_kind = MSG_SESSION,
            env      = "QD", // launch settings QD_PORT/_NAME/_TOKEN, plus QD_LATENCY link simulation
        },
        net_cfg,
    ) {
        return
    }

    // The generated attach also sets up the simulation lane from the
    // @(gd_sample) and @(gd_step) attributes (typed procs, input size and the
    // step's authority check all come from the declarations). The listen-server
    // action profile supplies 60 Hz ticks and 20 Hz snapshots. The half-second
    // rewind limit covers a shooter's view, which is transit plus lead plus
    // watch delay old (about 400 ms at the test's 240 ms RTT); competitive
    // games should lower it. judge_live (QD_NOREWIND) turns rewind off, as the
    // test's control case; try it to feel the difference.

    // The network overlay from kit/hud, shown by default. Its resimulation
    // sparkline stays flat while the connection is calm and spikes when a lost
    // input or a misprediction makes the client replay.
    self.netgraph = khud.netgraph_make(self.owner)
    khud.netgraph_show(&self.netgraph, true)

    install_controls()
    self.no_lob = gd.env_int("QD_NOLOB", 0) != 0
    self.cover_course = gd.env_string("QD_COURSE", "") == "cover"
    self.capture_shots = gd.env_string("QD_CAPTURE", "") == "1"
    self.bot = gd.env_string("QD_BOT", "", context.allocator)

    role := gd.env_string("QD_ROLE", "")

    switch role {
    case "host":
        self.auto_peers = gd.env_int("QD_PEERS", 2)
        quickdraw_on_host(self)
    case "join":
        quickdraw_on_join(self)
    case "solo":
        self.auto_peers = 1
        quickdraw_on_host(self)
    case "serve":
        self.auto_peers = gd.env_int("QD_PEERS", 2)
        quickdraw_on_serve(self)
    }

    // A scripted match starts once enough players are seated. The count is
    // checked wherever it can change: here (a solo host is the only player)
    // and in quickdraw_player_joined_then, which runs on each join.
    quickdraw_try_start(self)
    gd.print("QD_UI_READY")
}

quickdraw_try_start :: proc(self: ^Quickdraw) {
    if self.started || self.auto_peers <= 0 {
        return
    }

    if ksess.session_count(&self.ses, connected_only = true, players_only = true) >= self.auto_peers {
        quickdraw_on_start(self) // does nothing on non-hosts or once the match has started
    }
}

quickdraw_process :: proc(self: ^Quickdraw, delta: f64) {
    if !self.running {
        return
    }

    if self.capture_shots {
        current := gd.time_get_ticks_usec(gd.singleton_time())
        self.capture_frame_us = self.capture_frame_at != 0 ? current - self.capture_frame_at : 0
        self.capture_frame_at = current
    }

    self.frame += 1 // the edge-ordering probe's clock (gunner_hp_edge)

    // boot_pump runs the transport, the session and the simulation lane
    // (simulate or predict, then present) before it returns.
    events, _, _ := kboot.boot_pump(&self.boot, delta, now_s())

    // With a lane attached, boot_net_stats also fills the simulation
    // statistics: rates, drops, input lead and gaps, acknowledgement and
    // rewind, replay cost, commands, snapshots and AOI.
    ng := kboot.boot_net_stats(&self.boot)
    khud.netgraph_refresh(&self.netgraph, ng)

    // Lead trace: a diagnostic, not a game rule; it only prints. If a client
    // paces its input lead badly, the only symptom on the authority is clamped
    // rewinds, so the evidence sits on both ends of the connection: the host
    // counts clamps in QD_SHOT below, and each client prints the lead it
    // actually settled at. The overlay computes this value every frame but only
    // shows it on screen, so without this line a mispaced lead would leave no
    // trace in a test log. Once a second is enough to watch a cold start
    // settle and cheap enough to leave in.
    if !ksim.lane_is_authority(&self.lane) {
        self.lead_ticks += 1

        if self.lead_ticks % 60 == 0 {
            gd.print(
                fmt.tprintf(
                    "QD_LEAD tick=%d lead=%d resims=%d rendersat=%d",
                    ksim.lane_now(&self.lane),
                    ng.lead,
                    self.lane.stat_resims,
                    self.lane.stat_render_sat,
                ),
            )
        }
    }

    // The shop: a command scheduled on the simulation tick, issued like any
    // co-op command (from a key press or from the bots). Your gear changes on
    // your next tick and the server's verdict arrives a round trip later. The
    // test watches the gear change below: QD_GEAR_LOCAL prints as soon as my
    // screen shows the boots, about 15 ticks before the authority's answer can
    // arrive at the test's 240 ms RTT.
    if self.me_gun != nil {
        buy :=
            gd.is_action_just_pressed("qd_buy") ||
            (self.bot != "" && self.me_gun.gear == 0 && self.me_gun.gold >= BOOTS_PRICE)

        if buy && knet.command_ok(gunner_buy_cmd(&self.boot, self.me_gun, GEAR_BOOTS)) {
            gd.print(fmt.tprintf("QD_BUY_SENT tick=%d", ksim.lane_now(&self.lane)))
        }

        if self.me_gun.gear != self.gear_seen {
            self.gear_seen = self.me_gun.gear
            gd.print(fmt.tprintf("QD_GEAR_LOCAL gear=%d tick=%d", self.me_gun.gear, ksim.lane_now(&self.lane)))
        }
    }

    // The session event handlers are the @(gd_hook) procedures below, matched
    // by name. The generated quickdraw_events dispatches each event and
    // applies the role checks.
    quickdraw_events(self, events)
}

// ---- session event handlers -------------------------------------------------

@(gd_hook)
quickdraw_welcomed :: proc(self: ^Quickdraw, me: knet.Player_Id) {
    gd.print(fmt.tprintf("QD_SEATED me=%d", u64(me)))
}

// Runs on the authority when a player joins: announce the arrival, spawn a
// gunner for a new player who joins mid-match, and start a scripted match once
// enough players are seated. The generated dispatch calls it only on the host.
@(gd_hook)
quickdraw_player_joined_then :: proc(self: ^Quickdraw, id: knet.Player_Id, rejoin: bool) {
    if p, ok := ksess.session_player(&self.ses, id); ok {
        kcomms.comms_welcome(&self.comms, id, rejoin, fmt.tprintf("%s steps into the dust", p.name))
    }

    if self.started && !rejoin {
        spawn_gunner(self, id)
    }

    quickdraw_try_start(self)
}

@(gd_hook)
quickdraw_host_left :: proc(self: ^Quickdraw) {
    gui.lobby_set_status(&self.boot.ui, "The marshal left — duel's off")
    gd.print("QD_HOST_LEFT")
}

@(gd_hook)
quickdraw_entity_spawned :: proc(self: ^Quickdraw, id: knet.Net_Id, type: ksess.Entity_Type, owner: knet.Player_Id) {
    _ = owner

    // The spawn fields are set, so place the node here for the first time
    // instead of waiting for the entity's _process. Godot does not call
    // _process on a node added during another node's _process, which is when
    // host-step spawns and delayed arrivals happen, so the spawn frame would
    // otherwise render at the origin. From then on the entity's _process keeps
    // it placed. A predicted bullet that the authority's spawn has just taken
    // over reads its presented pose here, because lane_present ran inside
    // boot_pump before this dispatch.
    if node, has := kboot.boot_node(&self.boot, id); has {
        if body, is_2d := gd.cast_class(node, gd.Node2d); is_2d {
            switch type {
            case GUNNER_TYPE:
                if e, ok := gunner_of(&self.boot, id); ok {
                    gd.node2d_set_position(body, {e.x, e.y})
                }
            case DRONE_TYPE:
                if e, ok := drone_of(&self.boot, id); ok {
                    gd.node2d_set_position(body, {e.x, e.y})
                }
            case BULLET_TYPE:
                if e, ok := bullet_of(&self.boot, id); ok {
                    gd.node2d_set_position(body, {e.x, e.y})
                }
            }
        }
    }

    if !self.started {
        self.started = true
        gd.canvas_item_set_visible(self.boot.ui.root, false)
        gd.canvas_item_set_visible(self.boot.legend, true)
        gd.print("QD_STARTED")
    }
}

@(gd_hook)
quickdraw_join_denied :: proc(self: ^Quickdraw, reason: ksess.Deny_Reason) {
    gd.print(fmt.tprintf("QD_DENIED reason=%v", reason))
}

@(gd_hook)
quickdraw_join_failed :: proc(self: ^Quickdraw) {
    gd.print("QD_JOIN_FAILED")
}

// ---- the input sample: the ONE place that touches hardware -------------------

install_controls :: proc "contextless" () {
    if gd.has_action("qd_left") {
        return
    }

    bind :: proc "contextless" (action: string, keys: ..i64) {
        gd.add_action(action)

        for k in keys {
            gd.action_add_key(action, k)
        }
    }

    bind("qd_left", i64('A'), i64(gd.Key.Left))
    bind("qd_right", i64('D'), i64(gd.Key.Right))
    bind("qd_up", i64('W'), i64(gd.Key.Up))
    bind("qd_down", i64('S'), i64(gd.Key.Down))
    bind("qd_dash", i64(gd.Key.Space))
    bind("qd_buy", i64('B'))
    // The DRONE's own steer keys — a SECOND input class, distinct from WASD, so
    // a player flies the companion while their gunner strafes on the same tick.
    bind("qd_drone_left", i64('J'))
    bind("qd_drone_right", i64('L'))
    bind("qd_drone_up", i64('I'))
    bind("qd_drone_down", i64('K'))
    gd.add_action("qd_fire")
    gd.action_add_mouse_button("qd_fire", i64(gd.Mouse_Button.Left))
    gd.add_action("qd_lob")
    gd.action_add_mouse_button("qd_lob", i64(gd.Mouse_Button.Right))
}

// Record the pose handed to Godot as well as the pose the bot used to aim.
capture_fire_input :: proc(g: ^Quickdraw, tick: u64, input: ^Gunner_Input) {
    if !g.capture_shots || input.buttons & BTN_FIRE == 0 || g.me_gun == nil {
        return
    }

    g.sample_id += 1
    input.sample_id = g.sample_id

    for tracked in gunner_all(&g.boot) {
        gun := tracked.entity

        if gun == g.me_gun {
            continue
        }

        drawn := gd.node2d_get_position(gun.owner)
        gd.print(
            fmt.tprintf(
                "SHOT_INPUT shooter=%d sample=%d tick=%d frame=%d ms=%d target=%d x=%.3f y=%.3f aim=%d",
                u64(g.ses.me),
                input.sample_id,
                tick,
                g.frame,
                gd.time_get_ticks_msec(gd.singleton_time()),
                gun.pid,
                drawn.x,
                drawn.y,
                input.aim,
            ),
        )
    }
}

@(gd_sample)
qd_sample :: proc(self: ^Quickdraw, tick: u64, input: ^Gunner_Input) {
    input^ = {}
    defer capture_fire_input(self, tick, input)

    if self.bot != "" {
        bot_sample(self, tick, input)
        return
    }

    typing := bool(gd.control_has_focus(self.boot.chat.input, false))

    if !typing {
        if gd.is_action_pressed("qd_left") {
            input.move[0] -= 1
        }

        if gd.is_action_pressed("qd_right") {
            input.move[0] += 1
        }

        if gd.is_action_pressed("qd_up") {
            input.move[1] -= 1
        }

        if gd.is_action_pressed("qd_down") {
            input.move[1] += 1
        }

        if gd.is_action_pressed("qd_dash") {
            input.buttons |= BTN_DASH
        }

        if gd.is_action_pressed("qd_fire") {
            input.buttons |= BTN_FIRE
        }

        if gd.is_action_pressed("qd_lob") {
            input.buttons |= BTN_LOB
        }
    }

    if self.me_gun != nil {
        m := gd.canvas_item_get_global_mouse_position(self.owner)
        input.aim = angle_to_wire(math.atan2(f32(m.y) - self.me_gun.y, f32(m.x) - self.me_gun.x))
    }
}

// The SECOND @(gd_sample) — one per input CLASS. It fills the drone's steer,
// the class scriptgen routes to Drone_Input; the gunner's mouse-and-WASD sample
// above fills Gunner_Input. Two device reads, two windows, one packet.
@(gd_sample)
drone_sample :: proc(self: ^Quickdraw, tick: u64, input: ^Drone_Input) {
    input^ = {}

    if self.bot != "" {
        // A deterministic HORIZONTAL sweep. It is ORTHOGONAL to the strafer's
        // VERTICAL gunner patrol on purpose: the drone's motion is then a
        // fingerprint of its OWN input class — a pure left-right drift with a
        // steady y — that the avatar's stick could not have produced. If the
        // two classes crossed, the drone would track the gunner instead.
        input.steer[0] = (tick / 96) % 2 == 0 ? 1 : -1
        return
    }

    typing := bool(gd.control_has_focus(self.boot.chat.input, false))

    if !typing {
        if gd.is_action_pressed("qd_drone_left") {
            input.steer[0] -= 1
        }

        if gd.is_action_pressed("qd_drone_right") {
            input.steer[0] += 1
        }

        if gd.is_action_pressed("qd_drone_up") {
            input.steer[1] -= 1
        }

        if gd.is_action_pressed("qd_drone_down") {
            input.steer[1] += 1
        }
    }
}

// The test bots: deterministic input through the same sample path a player
// uses.
//
//   orbit    circles and takes potshots (used by the solo test)
//   strafer  patrols up and down at full speed and never fires: the moving target
//   deadeye  stands still and fires at the nearest gunner where its own screen
//            draws it; under latency that aim is accurate but old, which is
//            exactly the shot lag compensation exists to honor
//   lobber   stands still and lobs the slow projectile on a fixed cadence
bot_sample :: proc(g: ^Quickdraw, tick: u64, input: ^Gunner_Input) {
    switch g.bot {
    case "strafer":
        // Vertical patrol, perpendicular to the duel's line of fire, on
        // purpose: lag error on a crossing target is sideways, and sideways
        // error is what makes a hitscan miss. A target moving along the line
        // of fire is hit however old the aim is, so it would test nothing.
        period := g.cover_course ? u64(150) : 72
        input.move[1] = (tick / period) % 2 == 0 ? 1 : -1
        return
    case "deadeye":
        if g.cover_course && g.me_gun != nil && g.me_gun.y > 175 {
            input.move[1] = -1
        }

        if tick % 90 == 0 {
            input.buttons |= BTN_FIRE
        }

        // ...and lobs the slow projectile on its own cadence: the predicted
        // bullet leaves its muzzle at once, and the authority's spawn takes it
        // over later.
        if !g.no_lob && tick % 54 == 0 {
            input.buttons |= BTN_LOB
        }
    case "lobber":
        // Stands still and lobs the slow projectile at the nearest gunner on
        // its own cadence; the shooter in the predicted-spawn test.
        if tick % 54 == 0 {
            input.buttons |= BTN_LOB
        }
    case:
        a := f32(tick) * 0.021
        input.move[0] = math.cos(a) > 0.3 ? 1 : (math.cos(a) < -0.3 ? -1 : 0)
        input.move[1] = math.sin(a) > 0.3 ? 1 : (math.sin(a) < -0.3 ? -1 : 0)

        if tick % 75 == 0 {
            input.buttons |= BTN_FIRE
        }
    }

    aim := f32(0)

    if g.me_gun != nil {
        best := f32(1e9)

        for tracked in gunner_all(&g.boot) {
            gun := tracked.entity

            if gun == g.me_gun || gun.hp <= 0 {
                continue
            }

            dx := gun.x - g.me_gun.x // presented position: where my screen shows them
            dy := gun.y - g.me_gun.y
            d := dx * dx + dy * dy

            if d < best {
                best = d
                aim = math.atan2(dy, dx)
            }
        }
    }

    input.aim = angle_to_wire(aim)
}

// ---- the shot: a _then procedure and an _fx procedure ---------------------------
//
// gunner_tick returns `fired` as a tick payload, and generated code routes it
// with all the role checks: the _then consequence runs on the authority, and
// the _fx presentation runs on every screen at its own presentation time (the
// form with `mine`: never during resimulation, never twice, and on watchers at
// the watch clock). Neither procedure needs a role check of its own.

// Authority only: the shot's consequences. The hitscan shot is judged where
// the shooter's screen aimed (damage goes on the delta lane); the lob spawns
// the authoritative bullet, with a real net id announced to every peer, on the
// same tick the client already predicted its own.
@(gd_hook)
gunner_tick_then :: proc(g: ^Quickdraw, self: ^Gunner, by: knet.Player_Id, fired: bool, lobbed: bool, sample_id: u32) {
    if fired {
        adjudicate_shot(g, self.net_id, self, by, self.aim, ksim.lane_now(&g.lane), sample_id)
    }

    if lobbed {
        lob_bullet(g, self, by)
        gd.print(fmt.tprintf("QD_LOB_HOST by=%d tick=%d", u64(by), ksim.lane_now(&g.lane)))
    }
}

// Every screen (the form with `mine`): each screen draws the tracer when it
// shows the shot: the shooter's at the moment of firing (mine, live pass), the
// authority's live, and watchers' when their watch clock reaches the shot's
// tick, from the delayed barrel that fired it (the payload travels in a
// reliable SIM_FACT message and the lane handles the timing). The lob's
// predicted spawn happens only when `mine` is true on a client: the
// authority's real bullet comes from the _then above, and a hosting player's
// shot is already authoritative, so predicting it too would make two bullets.
@(gd_hook)
gunner_tick_fx :: proc(g: ^Quickdraw, self: ^Gunner, mine: bool, fired: bool, lobbed: bool, sample_id: u32) {
    if fired {
        gunner_beam(self, self.aim)

        if g.capture_shots && sample_id != 0 {
            gd.print(
                fmt.tprintf(
                    "SHOT_FEEDBACK shooter=%d sample=%d frame=%d ms=%d frame_us=%d",
                    self.pid,
                    sample_id,
                    g.frame,
                    gd.time_get_ticks_msec(gd.singleton_time()),
                    g.capture_frame_us,
                ),
            )
        }

        if mine {
            gd.print("QD_FIRE")
        } else {
            gd.print(fmt.tprintf("QD_TRACER pid=%d", self.pid))
        }
    }

    if lobbed && mine && !ksim.lane_is_authority(&g.lane) {
        lob_bullet(g, self, g.ses.me)
        gd.print(fmt.tprintf("QD_LOB_LOCAL tick=%d", ksim.lane_now(&g.lane)))
    }
}

// Spawn the lob's bullet at the muzzle, aimed. The generated bullet_spawn
// handles both roles: on the authority (called from the _then) it creates a
// real net id to announce; on this client (called from the _fx) it creates a
// local predicted node, flying now, that the authority's spawn will later take
// over. Set the flight, then send.
lob_bullet :: proc(g: ^Quickdraw, gun: ^Gunner, owner: knet.Player_Id) {
    b, bid := bullet_spawn(&g.boot, owner)

    if b == nil {
        return
    }

    dx, dy := math.cos(gun.aim), math.sin(gun.aim)
    b.x = gun.x + dx * (GUN_R + 4)
    b.y = gun.y + dy * (GUN_R + 4)
    b.vx = dx * LOB_SPEED
    b.vy = dy * LOB_SPEED
    b.life = LOB_LIFE
    b.pid = u8(owner)
    kboot.boot_spawn_send(&g.boot, bid)
    // Place the node at the muzzle now. A client's predicted bullet gets no
    // Ev_Spawned until the authority's spawn takes it over, and its own
    // _process first runs next frame (it was added during _process), so
    // without this line it would render one frame at the origin. On the host
    // this is the position quickdraw_entity_spawned just set from inside
    // boot_spawn_send.
    gd.node2d_set_position(b.owner, {b.x, b.y})
}

// Authority only, at the purchase's execution tick: the confirmed purchase,
// which the network test looks for in the dedicated server's log.
@(gd_hook)
gunner_buy_then :: proc(g: ^Quickdraw, self: ^Gunner, by: knet.Player_Id, item: u8) {
    gd.print(fmt.tprintf("QD_BUY by=%d item=%d tick=%d", u64(by), item, ksim.lane_now(&g.lane)))
}

// The authority world pass: respawns and the test's position probe.
// `authority` makes the lane run it on the host only.
@(gd_step = "authority")
qd_step :: proc(self: ^Quickdraw, tick: u64) {
    run_respawns(self, tick)

    if tick % 60 == 0 {
        for tracked in gunner_all(&self.boot) {
            gun := tracked.entity
            gd.print(
                fmt.tprintf(
                    "QD_POS tick=%d id=%d x=%.1f y=%.1f hp=%d gear=%d gold=%d",
                    tick,
                    u32(tracked.id),
                    gun.x,
                    gun.y,
                    gun.hp,
                    gun.gear,
                    gun.gold,
                ),
            )
        }

        // The drones' authoritative positions, showing the second input class
        // arriving on the server. Each drone follows its own steer input
        // (horizontal, steady y), never its owner's gunner input.
        for tracked in drone_all(&self.boot) {
            d := tracked.entity
            gd.print(
                fmt.tprintf("QD_DRONE tick=%d id=%d pid=%d x=%.1f y=%.1f", tick, u32(tracked.id), d.pid, d.x, d.y),
            )
        }
    }
}

adjudicate_shot :: proc(
    g: ^Quickdraw,
    shooter_id: knet.Net_Id,
    gun: ^Gunner,
    pid: knet.Player_Id,
    a: f32,
    tick: u64,
    sample_id: u32,
) {
    sx, sy := gun.x, gun.y // the shooter's own pose stays live either way
    dx, dy := math.cos(a), math.sin(a)
    best := shot_wall_limit(sx, sy, a)
    victim := knet.Net_Id(0)

    // Between begin and end every other gunner stands where the shooter's
    // screen showed them, so the hit test is written inline here. judge_live
    // (set by QD_NOREWIND for the test) is a Lane_Config setting, so the same
    // calls work with rewind on or off.
    wall := best
    clamp_before := g.lane.stat_rewind_clamped
    judged := ksim.lane_rewound_begin(&g.lane, pid)

    for tracked in gunner_all(&g.boot) {
        target := tracked.entity

        if tracked.id == shooter_id || target.hp <= 0 {
            continue
        }

        if g.capture_shots && sample_id != 0 {
            ray := ray_body(sx, sy, dx, dy, target.x, target.y, FIRE_RANGE)
            gd.print(
                fmt.tprintf(
                    "SHOT_TARGET shooter=%d sample=%d tick=%d target=%d x=%.3f y=%.3f ray=%.3f wall=%.3f",
                    u64(pid),
                    sample_id,
                    tick,
                    target.pid,
                    target.x,
                    target.y,
                    ray,
                    wall,
                ),
            )
        }

        t := ray_body(sx, sy, dx, dy, target.x, target.y, best)

        if t < best {
            best = t
            victim = tracked.id
        }
    }

    ksim.lane_rewound_end(&g.lane)

    // The result reaches every screen as state (hp, on the delta lane); the
    // tracer already went out with the tick's `fired` payload (gunner_tick_fx).
    g.shot_count += 1
    // `depth` is how far back this shot was actually judged; `clamped` is the
    // lane's running count of rewind queries limited by the measured link, the
    // render hint or the absolute rewind limit. A shallow shot whose clamp
    // count just rose means lag compensation lost history the client claimed
    // to have seen; a badly paced client lead shows exactly this on every shot.
    gd.print(
        fmt.tprintf(
            "QD_SHOT by=%d tick=%d judged=%d depth=%d clamped=%d",
            u64(pid),
            tick,
            judged,
            tick - judged,
            g.lane.stat_rewind_clamped,
        ),
    )

    if g.capture_shots && sample_id != 0 {
        target_seat := victim != 0 ? u64(kboot.boot_entity_owner(&g.boot, victim)) : u64(0)
        status := g.lane.judge_live || judged == tick ? "Live" : "Historical"
        gd.print(
            fmt.tprintf(
                "SHOT_DECISION shooter=%d sample=%d tick=%d judged=%d status=%s clamped=%v hit=%d",
                u64(pid),
                sample_id,
                tick,
                judged,
                status,
                g.lane.stat_rewind_clamped != clamp_before,
                target_seat,
            ),
        )
    }

    if victim == 0 {
        return
    }

    hit, _ := gunner_of(&g.boot, victim)
    vpid := kboot.boot_entity_owner(&g.boot, victim)
    hit.hp -= 1
    hit.hp_frame = g.frame // the edge-ordering probe: WHEN the authority wrote it
    gd.print(fmt.tprintf("QD_HIT by=%d on=%d hp=%d", u64(pid), u64(vpid), hit.hp))

    if hit.hp <= 0 {
        ksess.session_stat_add(&g.ses, pid, g.kills_col, 1)
        ksess.session_stat_add(&g.ses, vpid, g.deaths_col, 1)
        gun.gold += 1 // the bounty — the shop's purse fills authority-side
        append(&g.respawns, Respawn{id = victim, at = tick + RESPAWN_TICKS})
        gd.print(fmt.tprintf("QD_KILL by=%d on=%d", u64(pid), u64(vpid)))
    }
}

// Host: respawn dead gunners by writing their predicted fields directly,
// outside any tick proc, since the authority's state is final. Clients learn
// it from the next batch; the jump exceeds smooth_cut, so it cuts instead of
// gliding.
run_respawns :: proc(g: ^Quickdraw, tick: u64) {
    for i := 0; i < len(g.respawns); {
        if g.respawns[i].at > tick {
            i += 1
            continue
        }

        id := g.respawns[i].id
        ordered_remove(&g.respawns, i)
        gun, ok := gunner_of(&g.boot, id)

        if !ok {
            continue
        }

        spot := SPAWNS[int(gun.pid) % len(SPAWNS)]
        gun.x = spot[0]
        gun.y = spot[1]
        gun.vx = 0
        gun.vy = 0
        gun.hp = MAX_HP
        gun.hp_frame = g.frame // same stamp, from the AUTHORITY world pass
        gd.print(fmt.tprintf("QD_RESPAWN pid=%d", gun.pid))
    }
}

// Game-owned state; the generated finalizer releases the standard Kit stack afterward.
quickdraw_finalize :: proc(self: ^Quickdraw) {
    kboot.retire_nodes(self.netgraph.label)
    delete(self.respawns)
    delete(self.bot)
}
