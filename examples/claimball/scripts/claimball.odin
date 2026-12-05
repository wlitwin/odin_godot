//gd:extends Node2D
//gd:class Claimball
package claimball

// ----------------------------------------------------------------------------
// Claimball: soccer where each peer predicts only its own kicker and the shared,
// contested ball (@(gd_tick="contested")); other kickers are watched. While my
// kicker influences the ball, sp_step calls lane_claim and the ball displays my
// predicted pose; otherwise it shows the watched pose, beside the remote kicker
// that touched it. Compare slopball (owner-simulated physics) and speedball
// (every peer predicts every entity).
// ----------------------------------------------------------------------------

import "core:fmt"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import ksim "godot:kit/sim"
import kui "godot:kit/ui"
import psim "godot:play/sim"

MSG_SESSION :: u8(0)
DEFAULT_PORT :: 4190

Claimball :: struct {
    owner:        gd.Node2d,
    ses:          ksess.Session,
    comms:        kcomms.Comms,
    boot:         kboot.Boot,
    lane:         ksim.Lane,
    // The Inspector's Session group: the lobby's title, status line and
    // control legend, the minimum player count, and the other settings a
    // designer tunes. claimball.tscn stores their values.
    session:      kboot.Settings,
    running:      bool,
    started:      bool,
    kicker_scene: gd.Packed_Scene `gd:"entity=Kicker:1"`,
    ball_scene:   gd.Packed_Scene `gd:"entity=Ball:2"`,

    // The generated census answers entity queries (kicker_of, kicker_all,
    // kicker_owned_by). These fields cache the pointers that input sampling,
    // the bots and the test probes read.
    me_kick:      ^Kicker,
    ball:         ^Ball,
    goals_to:     u8,

    // Whether this peer is claiming the ball: true from the tick my kicker comes
    // within CLAIM_REACH until the ball slows below RELEASE_SPEED. While set,
    // the world pass keeps calling lane_claim, so the ball displays from my
    // predicted timeline for the whole flight my kick caused; by the release
    // the two timelines nearly coincide, so the switch is invisible. This is
    // presentation state, not simulation state: only the live pass writes it.
    claiming:     bool,

    // Presentation state and test probes.
    auto_peers:   int,
    bot:          string, // CLB_BOT: "" | "striker" | "spiker" | "idle"
    done:         bool,
    spiked:       bool, // the spiker bot sent its burst (two spikes within one round trip)
    spike_seen:   bool, // the test saw the spike move the ball locally
    spike_from:   [2]f32, // ball position when the spike was sent; moving away from it shows the local prediction
}

now_s :: knet.now_s

claimball_ready :: proc(self: ^Claimball) {
    net_cfg := kboot.network_profile(.Listen_Server_Action)
    net_cfg.lane.smooth_cut = 60
    net_cfg.lane.tolerance = 0.5

    // The wire fingerprint check needs no setup: generated code registers
    // NET_FINGERPRINT as the session default when the library loads. The
    // lobby text and the minimum player count come from the Session group in
    // claimball.tscn.
    if !claimball_net_attach(
        self,
        kboot.Options {
            msg_kind = MSG_SESSION,
            env      = "CLB", // launch settings CLB_PORT/_NAME/_TOKEN, plus CLB_LATENCY link simulation
        },
        net_cfg,
    ) {
        return
    }

    // Predict-self (echo_inputs stays false, the main difference from
    // speedball): each peer ticks only its own kicker, from its own inputs, and
    // the contested ball. Remote kickers are watched: drawn one interpolation
    // delay behind but exact, with no held-input extrapolation and no constant
    // correction. In exchange the ball needs claims (sp_step): it is predicted
    // here, but which pose it displays depends on whose simulation is
    // influencing it. tolerance: drift under half a pixel is left uncorrected,
    // so reconciliation fires on real divergence, not float noise.
    install_controls()
    self.bot = gd.env_string("CLB_BOT", "", context.allocator)
    self.goals_to = u8(gd.env_int("CLB_GOALS", 3))

    role := gd.env_string("CLB_ROLE", "")

    switch role {
    case "host":
        self.auto_peers = gd.env_int("CLB_PEERS", 2)
        claimball_on_host(self)
    case "join":
        claimball_on_join(self)
    case "solo":
        self.auto_peers = 1
        claimball_on_host(self)
    case "serve":
        self.auto_peers = gd.env_int("CLB_PEERS", 2)
        claimball_on_serve(self)
    }

    // A scripted match starts once enough players are seated. The count is
    // checked wherever it can change: here (a solo host is the only player)
    // and in claimball_player_joined_then, which runs on each join.
    claimball_try_start(self)
    gd.print("CLB_UI_READY")
}

claimball_try_start :: proc(self: ^Claimball) {
    if self.started || self.auto_peers <= 0 {
        return
    }

    if ksess.session_count(&self.ses, connected_only = true, players_only = true) >= self.auto_peers {
        claimball_on_start(self) // does nothing on non-hosts or once the match has started
    }
}

claimball_process :: proc(self: ^Claimball, delta: f64) {
    if !self.running {
        return
    }

    events, _, _ := kboot.boot_pump(&self.boot, delta, now_s())

    // The spike: a command on the contested ball, issued like any command,
    // from a key press or from the spiker bot's single burst of two spikes
    // within one round trip (the second is scheduled while the first is still
    // pending). The displacement check below lets the test show that my
    // screen's ball reacted within a tick or two, a full round trip before the
    // authority's verdict could arrive.
    if self.me_kick != nil && self.ball != nil {
        b := self.ball
        me := self.me_kick
        want := gd.is_action_just_pressed("clb_spike")

        if self.bot == "spiker" && !self.spiked && b.hold == 0 && b.score.won == 0 {
            dx := b.roll.x - me.run.x
            dy := b.roll.y - me.run.y
            want = want || dx * dx + dy * dy < SPIKE_REACH * SPIKE_REACH
        }

        if want && knet.command_ok(ball_spike_cmd(&self.boot, b, me.run.x, me.run.y)) {
            if !self.spiked {
                self.spiked = true
                self.spike_from = {b.roll.x, b.roll.y}
                _ = ball_spike_cmd(&self.boot, b, me.run.x, me.run.y) // the burst's second spike
                gd.print(fmt.tprintf("CLB_SPIKE_SENT tick=%d", ksim.lane_now(&self.lane)))
            }
        }

        if self.spiked && !self.spike_seen {
            dx := b.roll.x - self.spike_from[0]
            dy := b.roll.y - self.spike_from[1]

            if dx * dx + dy * dy > 12 * 12 {
                self.spike_seen = true
                gd.print(fmt.tprintf("CLB_SPIKE_LOCAL tick=%d", ksim.lane_now(&self.lane)))
            }
        }
    }

    // The session event handlers are the @(gd_hook) procedures below, matched
    // by name. The generated claimball_events dispatches each event and
    // applies the role checks.
    claimball_events(self, events)
}

// ---- session event handlers -------------------------------------------------

@(gd_hook)
claimball_welcomed :: proc(self: ^Claimball, me: knet.Player_Id) {
    gd.print(fmt.tprintf("CLB_SEATED me=%d", u64(me)))
}

// Runs on the authority when a player joins: announce the arrival, spawn a
// kicker for a new player who joins mid-match, and start a scripted match once
// enough players are seated. The generated dispatch calls it only on the host.
@(gd_hook)
claimball_player_joined_then :: proc(self: ^Claimball, id: knet.Player_Id, rejoin: bool) {
    if p, ok := ksess.session_player(&self.ses, id); ok {
        kcomms.comms_welcome(&self.comms, id, rejoin, fmt.tprintf("%s takes the pitch", p.name))
    }

    if self.started && !rejoin {
        spawn_kicker(self, id)
    }

    claimball_try_start(self)
}

@(gd_hook)
claimball_host_left :: proc(self: ^Claimball) {
    kui.lobby_set_status(&self.boot.ui, "The host left — this match is over")
    gd.print("CLB_HOST_LEFT")
}

// Runs on every peer once an entity's spawn fields have arrived. A late
// joiner's initial score (say 3-2) is shown here, not in the ball_spawned
// census hook, which runs before the spawn fields are applied; ball_score_edge
// does not fire for initial values, which are a baseline.
@(gd_hook)
claimball_entity_spawned :: proc(self: ^Claimball, id: knet.Net_Id, type: ksess.Entity_Type, owner: knet.Player_Id) {
    _ = owner

    // The spawn fields are set, so place the node here for the first time
    // instead of waiting for the entity's _process. Godot does not call
    // _process on a node added during another node's _process, which is when
    // host-step spawns and delayed arrivals happen, so the spawn frame would
    // otherwise render at the origin. From then on the entity's _process
    // keeps it placed; a predicted entity reads its presented pose, because
    // lane_present ran in the pump before this dispatch.
    if node, has := kboot.boot_node(&self.boot, id); has {
        if body, is_2d := gd.cast_class(node, gd.Node2d); is_2d {
            switch type {
            case KICKER_TYPE:
                if e, ok := kicker_of(&self.boot, id); ok {
                    gd.node2d_set_position(body, {e.run.x, e.run.y})
                }
            case BALL_TYPE:
                if e, ok := ball_of(&self.boot, id); ok {
                    gd.node2d_set_position(body, {e.roll.x, e.roll.y})
                }
            }
        }
    }

    if !self.started {
        self.started = true
        gd.canvas_item_set_visible(self.boot.ui.root, false)
        gd.canvas_item_set_visible(self.boot.legend, true)
        gd.print("CLB_STARTED")
    }

    if type == BALL_TYPE && self.ball != nil && (self.ball.score.l != 0 || self.ball.score.r != 0) {
        kui.lobby_set_status(&self.boot.ui, fmt.tprintf("%d — %d", self.ball.score.l, self.ball.score.r))
    }
}

@(gd_hook)
claimball_join_failed :: proc(self: ^Claimball) {
    gd.print("CLB_JOIN_FAILED")
}

// Runs on every peer when the replicated score changes. Score is one field
// (see ball.odin), so a goal that changes both a team's count and `won` fires
// this once with the whole old and new values; separate fields would fire it
// twice. It runs as soon as the change arrives: the scoreboard has no place in
// the world, so there is no watched timeline to wait for. A late joiner's
// initial score is shown by claimball_entity_spawned above, because spawn
// values set the baseline without firing this.
@(gd_hook)
ball_score_edge :: proc(g: ^Claimball, self: ^Ball, old, new: Score) {
    if new.l != old.l || new.r != old.r {
        kui.lobby_set_status(&g.boot.ui, fmt.tprintf("%d — %d", new.l, new.r))
        gd.print(fmt.tprintf("CLB_SCORE l=%d r=%d", new.l, new.r))
    }

    if new.won != old.won && new.won != 0 {
        side := new.won == 1 ? "LEFT" : "RIGHT"
        kui.lobby_set_status(&g.boot.ui, fmt.tprintf("%s takes the match %d—%d", side, new.l, new.r))
        gd.print(fmt.tprintf("CLB_MATCH winner=%d", new.won))

        if !g.done {
            g.done = true
            gd.print("CLAIMBALL_DONE")
        }
    }
}

// ---- input ---------------------------------------------------------------------

install_controls :: proc "contextless" () {
    if gd.has_action("clb_left") {
        return
    }

    bind :: proc "contextless" (action: string, keys: ..i64) {
        gd.add_action(action)

        for k in keys {
            gd.action_add_key(action, k)
        }
    }

    bind("clb_left", i64('A'), i64(gd.Key.Left))
    bind("clb_right", i64('D'), i64(gd.Key.Right))
    bind("clb_up", i64('W'), i64(gd.Key.Up))
    bind("clb_down", i64('S'), i64(gd.Key.Down))
    bind("clb_kick", i64(gd.Key.Space))
    bind("clb_spike", i64('E'))
}

@(gd_sample)
sp_sample :: proc(self: ^Claimball, tick: u64, input: ^Kicker_Input) {
    input^ = {}

    if self.bot != "" {
        bot_sample(self, tick, input)
        return
    }

    typing := bool(gd.control_has_focus(self.boot.chat.input, false))

    if typing {
        return
    }

    if gd.is_action_pressed("clb_left") {
        input.move[0] -= 1
    }

    if gd.is_action_pressed("clb_right") {
        input.move[0] += 1
    }

    if gd.is_action_pressed("clb_up") {
        input.move[1] -= 1
    }

    if gd.is_action_pressed("clb_down") {
        input.move[1] += 1
    }

    if gd.is_action_pressed("clb_kick") {
        input.buttons |= BTN_KICK
    }
}

// The striker chases the ball as its own screen predicts it. When the ball is
// between it and the goal, it charges through while holding the kick button
// (holding means sampling and the tick cannot disagree about whether the ball
// was in reach); otherwise it loops round to the far side first. It fills the
// same input struct a human player does.
bot_sample :: proc(g: ^Claimball, tick: u64, input: ^Kicker_Input) {
    // The spiker walks at the ball as it predicts it and never kicks. Its one
    // move is the spike burst in claimball_process, sent once the ball is in reach.
    if g.bot == "spiker" && g.me_kick != nil && g.ball != nil && !g.spiked {
        steer := normalized({g.ball.roll.x - g.me_kick.run.x, g.ball.roll.y - g.me_kick.run.y})

        if steer.x > 0.3 {
            input.move[0] = 1
        } else if steer.x < -0.3 {
            input.move[0] = -1
        }

        if steer.y > 0.3 {
            input.move[1] = 1
        } else if steer.y < -0.3 {
            input.move[1] = -1
        }

        return
    }

    if g.bot != "striker" || g.me_kick == nil || g.ball == nil {
        return
    }

    me := g.me_kick
    b := g.ball
    gx: f32 = team_of(me.pid) == 1 ? PITCH_W : 0 // team 1 scores RIGHT
    to_goal := normalized({gx - b.roll.x, PITCH_H / 2 - b.roll.y})
    rel := gd.Vector2{b.roll.x - me.run.x, b.roll.y - me.run.y}
    aligned := rel.x * to_goal.x + rel.y * to_goal.y // >0: the ball is between me and the goal

    steer: gd.Vector2

    if aligned > 4 {
        steer = normalized(rel) // charge the ball, goalward

        if rel.x * rel.x + rel.y * rel.y < (KICK_REACH + 8) * (KICK_REACH + 8) {
            input.buttons |= BTN_KICK // held: the crossing through reach fires it
        }
    } else {
        // Loop around to the far side, never through the ball: dribbling
        // pushes the ball along the kicker's motion, so walking across it
        // herds it the wrong way and can wedge kicker and ball in a corner.
        tx := b.roll.x - to_goal.x * (KICKER_R + BALL_R + 14)
        ty := b.roll.y - to_goal.y * (KICKER_R + BALL_R + 14)
        steer = normalized({tx - me.run.x, ty - me.run.y})
        d2b := rel.x * rel.x + rel.y * rel.y
        orbit := (KICKER_R + BALL_R + 12)

        if d2b < orbit * orbit * 4 {
            // Near the ball while mispositioned: orbit tangentially with an
            // outward bias instead of walking into it.
            nrel := normalized(rel)
            tangent := gd.Vector2{-nrel.y, nrel.x}

            if tangent.x * steer.x + tangent.y * steer.y < 0 {
                tangent = {-tangent.x, -tangent.y}
            }

            steer = normalized({tangent.x - nrel.x * 0.6, tangent.y - nrel.y * 0.6})
        }
    }

    if steer.x > 0.3 {
        input.move[0] = 1
    } else if steer.x < -0.3 {
        input.move[0] = -1
    }

    if steer.y > 0.3 {
        input.move[1] = 1
    } else if steer.y < -0.3 {
        input.move[1] = -1
    }
}

// ---- the world pass: contact and the claim, on every peer -----------------------
//
// The contact and kick block is pure simulation: it reads inputs and writes
// predicted state, so it runs the same live and during resimulation. With
// predict-self only my kicker has an input here (lane_input_of returns `drives`
// true for it alone); remote kickers are watched, so their touches reach me as
// authority state, not a local guess. The claim block after it is presentation,
// so it runs only on the live pass and decides which pose the shared ball shows.

@(gd_step)
sp_step :: proc(g: ^Claimball, tick: u64) {
    b := g.ball

    if b == nil {
        return
    }

    // Test probes, printed during holds and after the match too: the host
    // reports the ball position, and a client reports the claim weight the
    // ball is displayed with (0 watched, 1 mine).
    if g.ses.is_host && tick % 60 == 0 {
        gd.print(
            fmt.tprintf("CLB_POS tick=%d x=%.1f y=%.1f l=%d r=%d", tick, b.roll.x, b.roll.y, b.score.l, b.score.r),
        )
    }

    if !g.ses.is_host && ksim.lane_live(&g.lane) && tick % 60 == 0 {
        mx, my := f32(-1), f32(-1)

        if g.me_kick != nil {
            mx = g.me_kick.run.x
            my = g.me_kick.run.y
        }

        gd.print(
            fmt.tprintf(
                "CLB_CVIEW tick=%d bx=%.1f by=%.1f mex=%.1f mey=%.1f claim=%.2f resims=%d",
                tick,
                b.roll.x,
                b.roll.y,
                mx,
                my,
                ksim.lane_claimed(&g.lane, b.net_id),
                g.lane.stat_resims,
            ),
        )
    }

    if b.score.won != 0 || b.hold > 0 {
        return
    }

    for tracked in kicker_all(&g.boot) {
        k := tracked.entity
        input, drives := ksim.lane_input_of(&g.lane, tracked.owner, Kicker_Input)

        if !drives {
            continue
        } // a pair this peer doesn't simulate (predict-self: only mine)

        dx := b.roll.x - k.run.x
        dy := b.roll.y - k.run.y
        d2 := dx * dx + dy * dy

        // Dribble with soft contact: push the ball out by half the overlap per
        // tick, and nudge its velocity along the kicker's motion rather than
        // center to center. In a deep overlap the center-to-center direction
        // flips sign from frame to frame and would throw the ball from one side
        // of your feet to the other. The nudge is capped, so contact never
        // builds past dribble pace. Contact involves two entities, so it
        // belongs in the world pass; the roller handles only the ball's flight.
        reach := KICKER_R + BALL_R

        if d2 < reach * reach {
            dist := sqrt_f32(d2)
            sep: gd.Vector2

            if dist > 0.5 {
                sep = {dx / dist, dy / dist}
            } else {
                sep = normalized({k.run.vx, k.run.vy}) // coincident: shove along my motion

                if sep.x == 0 && sep.y == 0 {
                    sep = {1, 0}
                }
            }

            overlap := reach - dist
            b.roll.x += sep.x * overlap * 0.5
            b.roll.y += sep.y * overlap * 0.5
            mv := normalized({k.run.vx, k.run.vy})

            if (mv.x != 0 || mv.y != 0) && b.roll.vx * b.roll.vx + b.roll.vy * b.roll.vy < DRIBBLE_MAX * DRIBBLE_MAX {
                b.roll.vx += mv.x * DRIBBLE_PUSH
                b.roll.vy += mv.y * DRIBBLE_PUSH
            }
        }

        // The kick takes effect on your own screen, on this tick. psim.ready
        // comes last in the condition because it re-arms the cooldown, which
        // should happen only when the press and the reach already hold.
        if input.buttons & BTN_KICK != 0 && d2 < KICK_REACH * KICK_REACH && psim.ready(&k.kick, KICK_CD) {
            aim := normalized({f32(input.move[0]), f32(input.move[1])})

            if aim.x == 0 && aim.y == 0 {
                aim = normalized({dx, dy})
            }

            b.roll.vx += aim.x * KICK_POWER
            b.roll.vy += aim.y * KICK_POWER
            // The kick moves another entity (the ball), so it cannot be a
            // payload of the kicker's own tick; it is a @(gd_event). The
            // generated ball_kicked helper applies every role and resimulation
            // check, so this call needs none.
            ball_kicked(&g.boot, k, b.roll.vx, b.roll.vy)
        }
    }

    // The claim, the main point of this example. It is presentation, not
    // simulation: it selects which pose the shared ball displays, so it runs
    // only on the live pass (resimulating past ticks must not change the live
    // claim) and writes no predicted field. While my kicker influences the ball
    // (inside CLAIM_REACH, or the ball is still fast from my kick), I claim it
    // and it displays my predicted pose at once. Otherwise it displays the
    // watched pose, so a remote touch moves it beside the remote kicker that
    // made it rather than ahead of time.
    if ksim.lane_live(&g.lane) {
        influencing := false

        if g.me_kick != nil {
            cx := b.roll.x - g.me_kick.run.x
            cy := b.roll.y - g.me_kick.run.y
            influencing = cx * cx + cy * cy < CLAIM_REACH * CLAIM_REACH
        }

        speed2 := b.roll.vx * b.roll.vx + b.roll.vy * b.roll.vy

        if influencing {
            g.claiming = true // in reach: claim, and keep the claim through the flight this touch starts
        } else if speed2 <= RELEASE_SPEED * RELEASE_SPEED {
            g.claiming = false // slow and out of reach: release; the timelines nearly coincide, so it is invisible
        }

        // Out of reach but still fast while claiming: keep the claim, because the
        // flight is the result of my kick. Releasing on distance alone would pull
        // the ball backward mid-flight (see RELEASE_SPEED in util.odin).
        if g.claiming {
            ksim.lane_claim(&g.lane, b.net_id)
        }
    }
}

// ---- the kick's presentation: a declared event ----------------------------------

// A presentation event: the world pass detects the kick (foot meets ball, two
// entities) and announces it through the generated `ball_kicked` helper. `k`
// is the only entity parameter, so scriptgen infers it as the anchor. This
// proc runs on every screen at the right time: immediately on the kicker's
// live pass (mine=true, since the touch resolved locally on that tick), live
// on the authority, and on watchers when their watch clock reaches the kick's
// tick, beside the delayed avatar that kicked. Resimulation never runs it again.
@(gd_event = "audience=everyone,timing=auto")
ball_kicked_fx :: proc(g: ^Claimball, k: ^Kicker, mine: bool, bvx, bvy: f32) {
    if mine {
        gd.print(fmt.tprintf("CLB_KICK tick=%d bvx=%.1f bvy=%.1f", ksim.lane_now(&g.lane), bvx, bvy))
    } else {
        gd.print(fmt.tprintf("CLB_KICK_SEEN bvx=%.1f bvy=%.1f", bvx, bvy))
    }
}

// ---- authority consequences: the spike and the goal ----------------------------

// Runs on the authority only, at the spike's execution tick. The spiker bot's
// burst must produce exactly two of these lines on the server.
@(gd_hook)
ball_spike_then :: proc(g: ^Claimball, self: ^Ball, by: knet.Player_Id, px, py: f32) {
    gd.print(fmt.tprintf("CLB_SPIKE by=%d tick=%d", u64(by), ksim.lane_now(&g.lane)))
}

@(gd_hook)
ball_tick_then :: proc(g: ^Claimball, self: ^Ball, by: knet.Player_Id, scored: u8) {
    if scored == 0 {
        return
    }

    if scored == 1 {
        self.score.l += 1
    } else {
        self.score.r += 1
    }

    gd.print(fmt.tprintf("CLB_GOAL team=%d l=%d r=%d", scored, self.score.l, self.score.r))

    if self.score.l >= g.goals_to || self.score.r >= g.goals_to {
        self.score.won = scored
    }
}

// Game-owned state; the generated finalizer releases the standard Kit stack afterward.
claimball_finalize :: proc(self: ^Claimball) {
    delete(self.bot)
}
