//gd:extends Node3D
//gd:class Slopball3
package slopball3d

// ----------------------------------------------------------------------------
// Slopball3d: slopball in 3D. The RigidBody3D ball falls under gravity, is
// kicked with loft and tumbles; its rotation replicates as a quaternion. Each
// peer moves its own CharacterBody3D kicker and streams its pose; one peer at a
// time simulates the ball through play.Puppet3, and the host gives that job to
// the last player to touch it. The files match slopball's. Tests: run.sh (solo)
// and native_run.sh (three peers, positions compared in centimeters).
// ----------------------------------------------------------------------------

import "core:fmt"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import gui "godot:ui"
import khud "godot:kit/hud"
import play "godot:play"

MSG_SESSION :: u8(0) // the message-kind byte that carries all kit/session traffic

// KICKER3_TYPE and BALL3_TYPE are generated from the entity= tags on the scene
// fields below. Each tag names the entity type and its stable wire number.

DEFAULT_PORT :: 4189

// Meters and meters/second — the 2D pitch's pixel numbers divided by 40.
KICKER_SPEED :: f32(3.75)
KICK_REACH :: f32(0.65) // how close the ball must be to kick it
KICK_POWER :: f32(6.5) // horizontal impulse (ball mass 1: ~its Δv)
KICK_LOFT :: f32(2.2) // upward component: a 3D kick arcs, which also exercises y and rotation
DRIBBLE_R :: f32(0.55) // contact-nudge range (capsule 0.25 + ball 0.2 + a hair)
DRIBBLE_NUDGE :: f32(0.35) // per-contact-frame impulse — a push, not a shot
TOUCH_R :: f32(1.1) // ownership radius, wider than contact on purpose (see slopball: a grant takes a round trip)
GRANT_COOL :: 0.45 // minimum seconds between ball-ownership grants, so a crowd does not flip it every tick
GRANT_EDGE :: f32(0.3) // a challenger must be this much closer than the current owner
CHALLENGE_HOLD :: 0.3 // a moving ball changes owner only after the challenger stays closer this long
BALL_SLOW :: f32(1.5) // m/s: under this the ball is "at rest" — first touch grants instantly
INTENT_SPEED :: f32(0.015) // m/tick a challenger must move: a kicker standing still never takes ownership
CONTACT_R :: f32(0.55) // touching distance: inside it a challenger waits only a third of CHALLENGE_HOLD
KICKOFF_HOLD :: 1.2 // ball frozen at center after a goal/kickoff
GOAL_MOUTH_NEAR :: f32(3.25) // the mouth spans this z range on both goal lines
GOAL_MOUTH_FAR :: f32(5.75)

Slopball3 :: struct {
    owner:           gd.Node3d,
    ses:             ksess.Session,
    comms:           kcomms.Comms,
    boot:            kboot.Boot,
    // The Inspector's Session group: the lobby's title, status line and
    // control legend, the minimum player count (1, so a lone host may start
    // and kick the ball around), and the other settings a designer tunes.
    // slopball3d.tscn stores their values.
    session:         kboot.Settings,
    running:         bool, // transport up (hosting or joining)
    started:         bool, // the world reached this peer

    // The scene for each entity type. Each `entity=Name:id` tag declares a
    // factory entry: scriptgen generates the type constants and the factory
    // table, and the generated attach (in ready(), below) creates and frees them.
    kicker_scene:    gd.Packed_Scene `gd:"entity=Kicker3:1"`,
    ball_scene:      gd.Packed_Scene `gd:"entity=Ball3:2"`,
    kickers:         map[knet.Net_Id]^Kicker3,
    avatar_of:       map[knet.Player_Id]knet.Net_Id,
    me_kick:         ^Kicker3, // my avatar (nil until spawned)
    ball:            ^Ball3,
    ball_id:         knet.Net_Id,

    // Host scratch (empty elsewhere).
    grant_at:        f64, // earliest time of the next ball-ownership grant (GRANT_COOL)
    challenger:      knet.Player_Id, // who is contesting the moving ball...
    challenge_since: f64, // ...and since when (CHALLENGE_HOLD)
    kickoff_at:      f64, // until when the ball rests at center
    goals_to:        int, // first to N takes the match (SLOP3_GOALS)

    // Presentation and test state.
    netgraph:        khud.Netgraph, // network overlay: coop statistics and the traffic row
    auto_peers:      int, // env role: auto-start when this many are seated (0 = lobby UI)
    bot:             string, // SLOP3_BOT: "", "striker", "chaser", "idle"
    kick_cool:       f64,
    report_tick:     u64, // last SB3_BALL print (convergence probe)
    done:            bool, // test: SLOPBALL3D_DONE printed
}

now_s :: knet.now_s

slopball3_ready :: proc(self: ^Slopball3) {
    // The same timing as the 2D slopball: 60 Hz streams, an interpolation
    // delay of about three samples, and physics stepped at the network rate
    // (a 120 Hz session over 60 Hz physics would only stream duplicate poses).
    hz := gd.env_int("SLOP3_HZ", 60)
    net_cfg := kboot.network_profile(.Friends_Coop)
    net_cfg.session.tick_hz = hz
    net_cfg.session.interp_delay = f64(gd.env_int("SLOP3_INTERP_MS", max(3000 / hz, 16))) / 1000.0
    gd.engine_set_physics_ticks_per_second(gd.singleton_engine(), gd.Int(hz))

    // The lobby text and the minimum player count come from the Session group
    // in slopball3d.tscn.
    if !slopball3_net_attach(
        self,
        kboot.Options {
            msg_kind = MSG_SESSION,
            env      = "SLOP3", // launch settings SLOP3_PORT/_NAME/_TOKEN, plus SLOP3_LATENCY link simulation
            spatial  = true, // 3D game: Node3D stage/world containers
        },
        net_cfg,
    ) {
        return
    }

    // The generated factory (from the entity= tags above) creates and frees
    // the scenes under boot.world; world.odin's *_spawned and *_freed hooks
    // keep this struct's kicker maps and ball pointer current.
    self.goals_to = gd.env_int("SLOP3_GOALS", 3)
    self.bot = gd.env_string("SLOP3_BOT", "", context.allocator)
    self.netgraph = khud.netgraph_make(self.owner)
    khud.netgraph_show(&self.netgraph, true)
    install_controls()

    // Test scripts pick a role through SLOP3_ROLE; without it the player uses
    // the lobby. `solo` hosts and starts at once: the same code, nobody joins.
    role := gd.env_string("SLOP3_ROLE", "")

    switch role {
    case "host":
        self.auto_peers = gd.env_int("SLOP3_PEERS", 1)
        slopball3_on_host(self)
    case "join":
        slopball3_on_join(self)
    case "solo":
        self.auto_peers = 1
        slopball3_on_host(self)
    }

    // A scripted match starts once enough players are seated. The count is
    // checked wherever it can change: here (a solo host is the only player)
    // and in slopball3_player_joined_then, which runs on each join.
    slopball3_try_start(self)
    gd.print("SB3_UI_READY")
}

slopball3_try_start :: proc(self: ^Slopball3) {
    if self.started || self.auto_peers <= 0 {
        return
    }

    if ksess.session_count(&self.ses, connected_only = true) >= self.auto_peers {
        slopball3_on_start(self) // does nothing on non-hosts or once the match has started
    }
}

slopball3_process :: proc(self: ^Slopball3, delta: f64) {
    if !self.running {
        return
    }

    events, _, ticks := kboot.boot_pump(&self.boot, delta, now_s())

    if self.started {
        drive_my_kicker(self, delta)
        // Run the authority step once per network tick. The generated
        // slopball3_step does nothing on clients, and runs the same-frame edge
        // pass after the loop.
        slopball3_step(self, ticks)
        ball_report(self)
    }

    // Complete co-op link, traffic, malformed, policy, and rate telemetry.
    khud.netgraph_refresh(&self.netgraph, kboot.boot_net_stats(&self.boot))

    // The game's session event handlers are the @(gd_hook) procedures below,
    // matched by name. The generated slopball3_events dispatches each event
    // and applies the role checks.
    slopball3_events(self, events)
}

// ---- session event handlers -------------------------------------------------

@(gd_hook)
slopball3_welcomed :: proc(self: ^Slopball3, me: knet.Player_Id) {
    gd.print(fmt.tprintf("SB3_SEATED me=%d", u64(me)))
}

// Runs on the authority when a player joins: announce the arrival, spawn a
// kicker for a new player who joins mid-match, and start a scripted match once
// enough players are seated. The generated dispatch calls it only on the host.
@(gd_hook)
slopball3_player_joined_then :: proc(self: ^Slopball3, id: knet.Player_Id, rejoin: bool) {
    if p, ok := ksess.session_player(&self.ses, id); ok {
        kcomms.comms_welcome(&self.comms, id, rejoin, fmt.tprintf("%s takes the pitch", p.name))
    }

    if self.started && !rejoin {
        spawn_kicker(self, id)
    }

    slopball3_try_start(self)
}

// A player who leaves keeps their seat, but must not keep the ball: a ball
// owned by someone who left would freeze mid-air on every screen. Runs on the
// authority, which takes ball ownership back.
@(gd_hook)
slopball3_player_left_then :: proc(self: ^Slopball3, id: knet.Player_Id) {
    if self.ball != nil && ksess.session_owner_of(&self.ses, self.ball_id) == id {
        ksess.session_set_owner(&self.ses, self.ball_id, self.ses.me)
        gd.print("SB3_BALL_RECLAIMED")
    }
}

@(gd_hook)
slopball3_host_left :: proc(self: ^Slopball3) {
    gui.lobby_set_status(&self.boot.ui, "The host left — this match is over")
    gd.print("SB3_HOST_LEFT")
}

// Runs on every peer once an entity's spawn fields have arrived. The first
// spawn means the world has reached this peer. For the ball, apply the current
// owner (a late joiner may arrive while a client is simulating it) and show a
// score already in progress: spawn values set the baseline for
// ball3_score_edge without firing it.
@(gd_hook)
slopball3_entity_spawned :: proc(self: ^Slopball3, id: knet.Net_Id, type: ksess.Entity_Type, owner: knet.Player_Id) {
    if type == KICKER3_TYPE {
        if k, ok := kicker3_of(&self.boot, id); ok {
            // The spawn fields are set, so move the body to the spawned pos
            // once (the scene instanced it at the origin, inside the corner
            // walls). This runs on the spawn frame on every peer (on the host,
            // from inside boot_spawn_send), so nothing sees the body unplaced.
            gd.node3d_set_position(k.owner, k.pos)

            if k.mine {
                self.me_kick = k // kicker3_spawned set `mine`; the body is now placed
            }
        }
    }

    if !self.started {
        self.started = true
        gd.canvas_item_set_visible(self.boot.ui.root, false)
        gd.canvas_item_set_visible(self.boot.legend, true)
        gd.print("SB3_STARTED")
    }

    if id == self.ball_id && self.ball != nil {
        play.puppet3_born(&self.ball.puppet) // place the body from the spawned fields before choosing its simulator
        set_ball_owner(self, ksess.session_owner_of(&self.ses, id))

        if self.ball.score.l != 0 || self.ball.score.r != 0 {
            gui.lobby_set_status(&self.boot.ui, fmt.tprintf("%d — %d", self.ball.score.l, self.ball.score.r))
        }
    }

    gd.print(fmt.tprintf("SB3_SPAWN id=%d mine=%v", u32(id), owner == self.ses.me))
}

@(gd_hook)
slopball3_owner_changed :: proc(self: ^Slopball3, id: knet.Net_Id, owner: knet.Player_Id, prev: knet.Player_Id) {
    _ = prev

    if id == self.ball_id {
        set_ball_owner(self, owner)
        gd.print(fmt.tprintf("SB3_BALL_OWNER player=%d", u64(owner)))
    }
}

@(gd_hook)
slopball3_join_denied :: proc(self: ^Slopball3, reason: ksess.Deny_Reason) {
    gd.print(fmt.tprintf("SB3_DENIED reason=%v", reason))
}

@(gd_hook)
slopball3_join_failed :: proc(self: ^Slopball3) {
    gd.print("SB3_JOIN_FAILED")
}

// set_ball_owner hands the ball's simulation to `owner`: that peer's physics solver
// runs the body, and every other peer freezes it and follows the stream.
set_ball_owner :: proc(self: ^Slopball3, owner: knet.Player_Id) {
    if self.ball == nil {
        return
    }

    p := self.ball.puppet.pos
    gd.print(
        fmt.tprintf(
            "SB3_BALL_OWNER owner=%d mine=%v x=%.2f y=%.2f z=%.2f",
            u64(owner),
            owner == self.ses.me,
            p.x,
            p.y,
            p.z,
        ),
    )
    play.puppet3_set_owned(&self.ball.puppet, owner == self.ses.me)
}

// Runs on every peer when the replicated score changes, so goals and the match
// result need no separate message from the host. Score is one field, so a goal
// that changes both a team's count and `won` fires this once with the whole old
// and new values. A late joiner's initial score (say 3-2) sets the baseline
// without firing it; slopball3_entity_spawned above shows it instead.
@(gd_hook)
ball3_score_edge :: proc(g: ^Slopball3, self: ^Ball3, old, new: Score) {
    if new.l != old.l || new.r != old.r {
        gui.lobby_set_status(&g.boot.ui, fmt.tprintf("%d — %d", new.l, new.r))
        gd.print(fmt.tprintf("SB3_SCORE l=%d r=%d", new.l, new.r))
    }

    if new.won != 0 && old.won == 0 {
        side := new.won == 1 ? "LEFT" : "RIGHT"
        gui.lobby_set_status(&g.boot.ui, fmt.tprintf("%s takes the match %d—%d", side, new.l, new.r))
        gd.print(fmt.tprintf("SB3_MATCH winner=%d", new.won))

        if !g.done {
            g.done = true
            gd.print("SLOPBALL3D_DONE")
        }
    }
}

// ball_report prints the ball's position in centimeters on every peer at the
// same session ticks, so native_run.sh can check that all screens agree.
// Whole centimeters keep the test's arithmetic in plain shell integers.
ball_report :: proc(self: ^Slopball3) {
    if self.ball == nil {
        return
    }

    t := ksess.session_tick_no(&self.ses)

    if t == 0 || t == self.report_tick || t % 30 != 0 {
        return
    }

    self.report_tick = t
    own, warp, ring := -1, -1, -1

    if e, eok := knet.registry_get(&self.ses.reg, self.ball_id); eok {
        own = int(e.owner)
        warp = int(e.warp)
        ring = int(e.stream.count)
    }

    p := self.ball.puppet.pos
    q := transmute([4]f32)self.ball.puppet.rot // rotation check: a settled ball's
    // orientation must agree across screens. An error in the quaternion's encoding
    // or interpolation shows here even though the position comparison cannot see it.
    bp := gd.node3d_get_position(self.ball.owner)
    gd.print(
        fmt.tprintf(
            "SB3_BALL tick=%d x=%.0f y=%.0f z=%.0f qx=%.0f qw=%.0f own=%d warp=%d ring=%d mine=%v body=%.0f,%.0f,%.0f",
            t,
            p.x * 100,
            p.y * 100,
            p.z * 100,
            q[0] * 100,
            q[3] * 100,
            own,
            warp,
            ring,
            self.ball.puppet.mine,
            bp.x * 100,
            bp.y * 100,
            bp.z * 100,
        ),
    )
}

// Game-owned state; the generated finalizer releases the standard Kit stack afterward.
slopball3_finalize :: proc(self: ^Slopball3) {
    kboot.retire_nodes(self.netgraph.label)
    delete(self.kickers)
    delete(self.avatar_of)
    delete(self.bot)
}
