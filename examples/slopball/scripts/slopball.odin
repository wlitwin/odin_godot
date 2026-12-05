//gd:extends Node2D
//gd:class Slopball
package slopball

// ----------------------------------------------------------------------------
// Slopball: co-op soccer built from Godot physics bodies. Each peer moves its
// own CharacterBody2D kicker and streams its pose. One peer at a time simulates
// the RigidBody2D ball through play.Puppet; the host gives that job to the last
// player to touch it (host.odin). Goals and score are host-replicated ball fields.
// Files: net.odin (lobby handlers), world.odin (spawning), input.odin (local
// kicker and test bot), pitch.odin (the kickoff spot, goals and spawn points,
// read from the scene). Tests: run.sh, native_run.sh and server_run.sh.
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

// KICKER_TYPE and BALL_TYPE are generated from the entity= tags on the scene
// fields below. Each tag names the entity type and its stable wire number.

DEFAULT_PORT :: 4188

KICKER_SPEED :: f32(150)
KICK_REACH :: f32(26) // how close the ball must be to kick it
KICK_POWER :: f32(260)
DRIBBLE_R :: f32(21) // contact-nudge range (kicker 9 + ball 8 + a hair)
DRIBBLE_NUDGE :: f32(14) // per-contact-frame impulse — a push, not a shot
TOUCH_R :: f32(44) // ownership radius, wider than contact (about 17 px) on purpose:
// a grant takes about two network transits plus the interpolation delay (your
// streamed pose reaches the host, the owner change comes back), so granting
// before your foot arrives lets the touch itself run on your own machine.
GRANT_COOL :: 0.45 // minimum seconds between ball-ownership grants, so a crowd does not flip it every tick
GRANT_EDGE :: f32(12) // a challenger must be this much closer than the current owner
CHALLENGE_HOLD :: 0.3 // a moving ball changes owner only after the challenger stays
// closer for this long. A kicked ball rolling past a bystander spends about 0.3 s
// inside TOUCH_R, and taking ownership in passing shows as a stutter on every screen.
BALL_SLOW :: f32(60) // px/s: under this the ball is "at rest" — first touch grants instantly
INTENT_SPEED :: f32(0.6) // px/tick a challenger must move: a kicker standing still never
// takes ownership. Ownership exists so the toucher's kicks run locally, and the ball
// bounces off a still body on the owner's screen anyway. Without this rule a parked
// host would take a slow pass that merely rolled past it.
CONTACT_R :: f32(22) // touching distance: inside it a challenger waits only a third of CHALLENGE_HOLD
KICKOFF_HOLD :: 1.2 // ball frozen on the kickoff spot after a goal/kickoff

Slopball :: struct {
    owner:           gd.Node2d,
    ses:             ksess.Session,
    comms:           kcomms.Comms,
    boot:            kboot.Boot,
    // The Inspector's Session group: the lobby's title, status line and
    // control legend, the minimum player count (1, so a lone host may start
    // and kick the ball around), and the other settings a designer tunes.
    // slopball.tscn stores their values.
    session:         kboot.Settings,

    // The scene for each entity type. Each `entity=Name:id` tag declares a
    // factory entry: scriptgen generates the type constants and the factory
    // table, and the generated attach (in ready(), below) creates and frees them.
    kicker_scene:    gd.Packed_Scene `gd:"entity=Kicker:1"`,
    ball_scene:      gd.Packed_Scene `gd:"entity=Ball:2"`,

    // The pitch's level nodes in slopball.tscn, read into `pitch` at ready
    // (pitch.odin): the kickoff spot, the goal zones and each team's spawns.
    kickoff:         gd.Node2d `gd:"onready=Kickoff"`,
    goals:           gd.Node2d `gd:"onready=Goals"`,
    left_spawns:     gd.Node2d `gd:"onready=LeftSpawns"`,
    right_spawns:    gd.Node2d `gd:"onready=RightSpawns"`,
    pitch:           Pitch,

    // The generated census answers entity queries (kicker_of, kicker_all,
    // kicker_owned_by). These fields cache the pointers that input handling
    // and the test probes read every frame.
    me_kick:         ^Kicker, // my avatar (nil until spawned)
    ball:            ^Ball,
    ball_id:         knet.Net_Id,

    // Host scratch (empty elsewhere).
    grant_at:        f64, // earliest time of the next ball-ownership grant (GRANT_COOL)
    challenger:      knet.Player_Id, // who is contesting the moving ball...
    challenge_since: f64, // ...and since when (CHALLENGE_HOLD)
    kickoff_at:      f64, // until when the ball rests on the kickoff spot
    goals_to:        int, // first to N takes the match (SLOP_GOALS)

    // Presentation and test state.
    netgraph:        khud.Netgraph, // network overlay: coop statistics and the traffic row
    auto_peers:      int, // env role: auto-start when this many are seated (0 = lobby UI)
    bot:             string, // SLOP_BOT: "", "striker", "idle"
    kick_cool:       f64,
    report_tick:     u64, // last SB_BALL print (convergence probe)
    done:            bool, // test: SLOPBALL_DONE printed
}

now_s :: knet.now_s

slopball_ready :: proc(self: ^Slopball) {
    if !pitch_read(self) {
        return
    }

    // A physics game needs low end-to-end latency, so this one streams at 60 Hz
    // with an interpolation delay of about three samples. The Kit default of
    // 20 Hz and 100 ms suits a dungeon crawl but feels sluggish for a ball you
    // dribble. SLOP_HZ and SLOP_INTERP_MS override both for tests and tuning.
    hz := gd.env_int("SLOP_HZ", 60)
    net_cfg := kboot.network_profile(.Friends_Coop)
    net_cfg.session.tick_hz = hz
    // The interpolation delay defaults to about three samples at the chosen
    // rate (50 ms at 60 Hz, 25 ms at 120 Hz); SLOP_INTERP_MS overrides it.
    net_cfg.session.interp_delay = f64(gd.env_int("SLOP_INTERP_MS", max(3000 / hz, 16))) / 1000.0
    // The wire fingerprint check needs no setup: generated code registers
    // NET_FINGERPRINT as the session default when the library loads.
    // Physics must step at the network rate too: a 120 Hz session over 60 Hz
    // physics would only stream duplicate poses.
    gd.engine_set_physics_ticks_per_second(gd.singleton_engine(), gd.Int(hz))

    // The lobby text and the minimum player count come from the Session group
    // in slopball.tscn.
    if !slopball_net_attach(
        self,
        kboot.Options {
            msg_kind = MSG_SESSION,
            env      = "SLOP", // launch settings SLOP_PORT/_NAME/_TOKEN, plus SLOP_LATENCY link simulation
        },
        net_cfg,
    ) {
        return
    }

    // The generated factory (from the entity= tags above) creates and frees
    // the scenes under boot.world; world.odin's *_spawned and *_freed hooks
    // keep this struct's ball and kicker pointers current.
    self.goals_to = gd.env_int("SLOP_GOALS", 3)
    self.bot = gd.env_string("SLOP_BOT", "", context.allocator)
    self.netgraph = khud.netgraph_make(self.owner)
    khud.netgraph_show(&self.netgraph, true)
    install_controls()

    // Test scripts pick a role through SLOP_ROLE; without it the player uses
    // the lobby. `solo` hosts and starts at once: the same code, nobody joins.
    role := gd.env_string("SLOP_ROLE", "")

    switch role {
    case "host":
        self.auto_peers = gd.env_int("SLOP_PEERS", 1)
        slopball_on_host(self)
    case "join":
        slopball_on_join(self)
    case "solo":
        self.auto_peers = 1
        slopball_on_host(self)
    case "serve":
        // Dedicated server: it fields no kicker and starts the match once
        // SLOP_PEERS players are seated. The server's own seat never counts.
        self.auto_peers = gd.env_int("SLOP_PEERS", 2)
        slopball_on_serve(self)
    }

    // A scripted match starts once enough players are seated. The count is
    // checked wherever it can change: here (a solo host is the only player)
    // and in slopball_player_joined_then, which runs on each join.
    slopball_try_start(self)
    gd.print("SB_UI_READY")
}

slopball_try_start :: proc(self: ^Slopball) {
    if kboot.boot_phase(&self.boot) == .Playing || self.auto_peers <= 0 {
        return
    }

    if ksess.session_count(&self.ses, connected_only = true, players_only = true) >= self.auto_peers {
        slopball_on_start(self) // does nothing on non-hosts or once the match has started
    }
}

slopball_process :: proc(self: ^Slopball, delta: f64) {
    // Read the phase before the pump. `.Menu` means this peer has no seat and
    // no pending connection. boot_pump is where the phase advances, so
    // comparing `was` with the phase after the pump detects the frame the
    // world arrives (see the SB_STARTED print at the end of this proc).
    was := kboot.boot_phase(&self.boot)

    if was == .Menu {
        return
    }

    events, _, ticks := kboot.boot_pump(&self.boot, delta, now_s())

    phase := kboot.boot_phase(&self.boot)

    if phase == .Playing {
        drive_my_kicker(self, delta)
        // Run the authority step once per network tick. The generated
        // slopball_step does nothing on clients, and runs the same-frame edge
        // pass after the loop.
        slopball_step(self, ticks)
        ball_report(self)
    }

    // Network overlay: round-trip time, the link's jitter and loss, malformed
    // message drops, and bytes by message kind. `sim` stays false because this
    // game has no simulation lane.
    khud.netgraph_refresh(&self.netgraph, kboot.boot_net_stats(&self.boot))

    // The game's session event handlers are the @(gd_hook) procedures below,
    // matched by name. The generated slopball_events dispatches each event and
    // applies the role checks.
    slopball_events(self, events)

    // Print SB_STARTED once, on the frame the world arrives. boot_phase reports
    // current state and the spawn handler below runs once per entity, so the
    // change is detected here by comparing the phase before and after the pump.
    if was != .Playing && phase == .Playing {
        gd.print("SB_STARTED")
    }
}

// ---- session event handlers -------------------------------------------------

@(gd_hook)
slopball_welcomed :: proc(self: ^Slopball, me: knet.Player_Id) {
    gd.print(fmt.tprintf("SB_SEATED me=%d", u64(me)))
}

// Runs on the authority when a player joins: announce the arrival, spawn a
// kicker for a new player who joins mid-match, and start a scripted match once
// enough players are seated. The generated dispatch calls it only on the host.
@(gd_hook)
slopball_player_joined_then :: proc(self: ^Slopball, id: knet.Player_Id, rejoin: bool) {
    if p, ok := ksess.session_player(&self.ses, id); ok {
        kcomms.comms_welcome(&self.comms, id, rejoin, fmt.tprintf("%s takes the pitch", p.name))
    }

    if kboot.boot_phase(&self.boot) == .Playing && !rejoin {
        spawn_kicker(self, id)
    }

    slopball_try_start(self)
}

// A player who leaves keeps their seat, but must not keep the ball: a ball
// owned by someone who left would freeze on every screen. Runs on the
// authority, which takes ball ownership back.
@(gd_hook)
slopball_player_left_then :: proc(self: ^Slopball, id: knet.Player_Id) {
    if self.ball != nil && ksess.session_owner_of(&self.ses, self.ball_id) == id {
        ksess.session_set_owner(&self.ses, self.ball_id, self.ses.me)
        gd.print("SB_BALL_RECLAIMED")
    }
}

@(gd_hook)
slopball_host_left :: proc(self: ^Slopball) {
    gui.lobby_set_status(&self.boot.ui, "The host left — this match is over")
    gd.print("SB_HOST_LEFT")
}

// Runs on every peer once an entity's spawn fields have arrived. For the ball,
// apply the current owner (a late joiner may arrive while a client is
// simulating it) and show a score already in progress: spawn values set the
// baseline for ball_score_edge without firing it.
//
// Hiding the lobby and showing the control legend repeats on every spawn,
// which is harmless.
@(gd_hook)
slopball_entity_spawned :: proc(self: ^Slopball, id: knet.Net_Id, type: ksess.Entity_Type, owner: knet.Player_Id) {
    gd.canvas_item_set_visible(self.boot.ui.root, false)
    gd.canvas_item_set_visible(self.boot.legend, true)
    was := gd.Vector2{} // the body's position before this placement (the scene default)

    if type == KICKER_TYPE {
        if k, ok := kicker_of(&self.boot, id); ok {
            // The spawn fields are set, so move the body to the spawned x/y
            // once (the scene instanced it at the origin, inside the corner
            // walls). This runs on the spawn frame on every peer (on the host,
            // from inside boot_spawn_send), so no render, physics step or input
            // sees the body unplaced. kicker_process and drive_my_kicker move
            // it from here on.
            was = gd.node2d_get_position(k.owner)
            gd.node2d_set_position(k.owner, {k.x, k.y})

            if k.mine {
                self.me_kick = k // kicker_spawned set `mine`; the body is now placed
            }
        }
    }

    if id == self.ball_id && self.ball != nil {
        play.puppet_born(&self.ball.puppet) // place the body from the spawned fields before choosing its simulator
        set_ball_owner(self, ksess.session_owner_of(&self.ses, id))

        if self.ball.score.l != 0 || self.ball.score.r != 0 {
            gui.lobby_set_status(&self.boot.ui, fmt.tprintf("%d — %d", self.ball.score.l, self.ball.score.r))
        }
    }

    // native_run.sh compares frame= with SB_SENT, printed where the host spawns
    // the kicker. On the host they must be equal, because the spawn is applied
    // inside boot_spawn_send rather than on the next pump. was= is the position
    // the body had before placement (the scene default).
    gd.print(
        fmt.tprintf(
            "SB_SPAWN id=%d mine=%v frame=%d was=%.0f,%.0f",
            u32(id),
            owner == self.ses.me,
            gd.engine_get_process_frames(gd.singleton_engine()),
            was.x,
            was.y,
        ),
    )
}

@(gd_hook)
slopball_owner_changed :: proc(self: ^Slopball, id: knet.Net_Id, owner: knet.Player_Id, prev: knet.Player_Id) {
    _ = prev

    if id == self.ball_id {
        set_ball_owner(self, owner)
        gd.print(fmt.tprintf("SB_BALL_OWNER player=%d", u64(owner)))
    }
}

@(gd_hook)
slopball_join_denied :: proc(self: ^Slopball, reason: ksess.Deny_Reason) {
    gd.print(fmt.tprintf("SB_DENIED reason=%v", reason))
}

@(gd_hook)
slopball_join_failed :: proc(self: ^Slopball) {
    gd.print("SB_JOIN_FAILED")
}

// set_ball_owner hands the ball's simulation to `owner`: that peer's physics solver
// runs the body, and every other peer freezes it and follows the stream.
set_ball_owner :: proc(self: ^Slopball, owner: knet.Player_Id) {
    if self.ball == nil {
        return
    }

    // The new simulator starts from this peer's current view of the ball.
    // Print it at every handoff so a stale view shows up in the logs.
    gd.print(
        fmt.tprintf(
            "SB_BALL_OWNER owner=%d mine=%v x=%.0f y=%.0f",
            u64(owner),
            owner == self.ses.me,
            self.ball.puppet.x,
            self.ball.puppet.y,
        ),
    )
    play.puppet_set_owned(&self.ball.puppet, owner == self.ses.me)
}

// Runs on every peer when the replicated score changes, so goals and the match
// result need no separate message from the host. Score is one field, so a goal
// that changes both a team's count and `won` fires this once with the whole old
// and new values. A late joiner's initial score (say 3-2) sets the baseline
// without firing it; slopball_entity_spawned above shows it instead.
@(gd_hook)
ball_score_edge :: proc(g: ^Slopball, self: ^Ball, old, new: Score) {
    if new.l != old.l || new.r != old.r {
        gui.lobby_set_status(&g.boot.ui, fmt.tprintf("%d — %d", new.l, new.r))
        gd.print(fmt.tprintf("SB_SCORE l=%d r=%d", new.l, new.r))
    }

    if new.won != 0 && old.won == 0 {
        side := new.won == 1 ? "LEFT" : "RIGHT"
        gui.lobby_set_status(&g.boot.ui, fmt.tprintf("%s takes the match %d—%d", side, new.l, new.r))
        gd.print(fmt.tprintf("SB_MATCH winner=%d", new.won))

        if !g.done {
            g.done = true
            gd.print("SLOPBALL_DONE")
        }
    }
}

// ball_report prints the ball's position on every peer at the same session
// ticks, so native_run.sh can check that all screens agree.
ball_report :: proc(self: ^Slopball) {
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

    bp := gd.node2d_get_position(self.ball.owner)
    gd.print(
        fmt.tprintf(
            "SB_BALL tick=%d x=%.0f y=%.0f kick=%d own=%d warp=%d ring=%d mine=%v body=%.0f,%.0f",
            t,
            self.ball.puppet.x,
            self.ball.puppet.y,
            len(kicker_all(&self.boot)),
            own,
            warp,
            ring,
            self.ball.puppet.mine,
            bp.x,
            bp.y,
        ),
    )
}

// Game-owned state; the generated finalizer releases the standard Kit stack afterward.
slopball_finalize :: proc(self: ^Slopball) {
    kboot.retire_nodes(self.netgraph.label)
    delete(self.bot)
}
