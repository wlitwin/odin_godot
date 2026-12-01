//gd:extends Node2D
//gd:class Ball
package speedball

// The ball, a contested entity: @(gd_tick="contested") makes every peer predict
// it, so your dribbles and kicks take effect on your own screen at any latency.
// The server's result stays final: if a remote kicker reached it first, your
// prediction is corrected and smoothed, and every peer pays resimulation work.
// psim.Roller integrates the flight; this tick adds the kickoff freeze and the
// goal, whose reset is predicted too. ball_tick_then (speedball.odin) scores it.

import gd "godot:godot"
import knet "godot:kit/net"
import psim "godot:play/sim"

Ball :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    net_id: knet.Net_Id,

    // Simulation lane, contested: predicted on every screen. The motion comes
    // from the embedded psim.Roller; its configuration (friction, speed cap,
    // bounce, walls) is set at spawn.
    roll:   psim.Roller,
    hold:   u16 `gd:"predict"`, // kickoff freeze, itself predicted

    // Delta lane, written by the authority: the score as one field. l, r and
    // the match result change together on a goal, so keeping them in one
    // struct makes them change, send and fire their edge together:
    // ball_score_edge (speedball.odin) gets the whole old and new values and
    // fires once even when a goal changes two members. Replication compares
    // whole fields, so values that change together belong in one struct.
    score:  Score `gd:"replicate"`,

    // Local scratch.
    placed: bool,
}

// The scoreboard: one value, sent and compared as a whole through the tagged
// field above.
Score :: struct {
    l, r: u8,
    won:  u8, // 0 = playing; 1/2 = that team took the match
}

@(gd_tick = "contested")
ball_tick :: proc(self: ^Ball) -> (scored: u8) {
    if self.score.won != 0 || self.hold > 0 {
        // Frozen: zero the velocity so the roller leaves the ball in place.
        self.roll.vx = 0
        self.roll.vy = 0

        if self.hold > 0 {
            self.hold -= 1
        }

        return
    }

    // The goal: the roller clamps a crossing exactly onto the line (walls
    // bounce with restitution, so the ball does not come back at full
    // speed), so a ball at the line with its new y inside the mouth crossed
    // there on the last tick. Outside the mouth the bounce has already
    // turned it around, so there is no goal.
    in_mouth := self.roll.y > GOAL_TOP && self.roll.y < GOAL_BOT

    if in_mouth && self.roll.x <= GOAL_LINE_L {
        scored = 2 // the RIGHT team put it in the LEFT goal
    }

    if in_mouth && self.roll.x >= GOAL_LINE_R {
        scored = 1
    }

    if scored != 0 {
        // The reset is part of the simulation, so it is predicted: each
        // screen's simulation puts the ball back at center and starts the
        // freeze as soon as it sees the goal, while the authority's score
        // arrives as an ordinary delta-lane change.
        self.roll.x = PITCH_W / 2
        self.roll.y = PITCH_H / 2
        self.roll.vx = 0
        self.roll.vy = 0
        self.hold = KICKOFF_HOLD
    }

    return
}

// The spike: a command scheduled on the simulation tick, on a contested
// entity. Any kicker in reach slams the ball away from where they stand.
// Unlike the held kick in the world pass, it is discrete (one press), can be
// rejected (out of reach, or the ball is frozen; the predicate settles two
// spikes on the same tick by execution order), and relative, so the impulse
// lives in ball_spike_apply, which resimulation reruns with the recorded
// arguments against corrected state. The position arguments are the issuer's
// own view of their kicker (as in cavecrawl's door_toggle), and several spikes
// within one round trip queue behind each other. ACTION_ANY_SEAT_PREDICTED
// lets any player issue it: `contested` widens prediction to every peer but
// never widens who may issue commands, so without it only the ball's owner
// could spike (predict-world marks avatars contested too, and their commands
// must not open to opponents).
@(gd_command = knet.ACTION_ANY_SEAT_PREDICTED)
ball_spike :: proc(self: ^Ball, px, py: f32) -> bool {
    if self.score.won != 0 || self.hold > 0 {
        return false
    }

    dx := self.roll.x - px
    dy := self.roll.y - py

    if dx * dx + dy * dy > SPIKE_REACH * SPIKE_REACH {
        return false
    }

    return true
}

@(gd_half)
ball_spike_apply :: proc(self: ^Ball, px, py: f32) {
    dir := normalized({self.roll.x - px, self.roll.y - py})

    if dir.x == 0 && dir.y == 0 {
        dir = {1, 0} // dead-center spike: pick a fixed direction, the same on every peer
    }

    self.roll.vx += dir.x * SPIKE_POWER
    self.roll.vy += dir.y * SPIKE_POWER
}

ball_process :: proc(self: ^Ball, delta: f64) {
    if !self.placed {
        self.placed = true
        gd.polygon2d_set_color(self.skin, {0.95, 0.95, 0.9, 1})
    }

    gd.node2d_set_position(cast(gd.Node2d)self.owner, {self.roll.x, self.roll.y})
}
