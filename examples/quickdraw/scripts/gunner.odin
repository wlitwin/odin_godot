//gd:extends Node2D
//gd:class Gunner
package quickdraw

// A gunner: one duelist, combining both replication models in one struct. Its
// gd:"predict" fields (position, velocity, aim, cooldowns) are simulated by the
// server from inputs in gunner_tick, predicted a few ticks ahead on the owner's
// screen and interpolated on the others. Its gd:"replicate" fields (hp, pid,
// gold) are host-written delta-lane state. gunner_process copies the fields to
// the node every frame; after lane_present they hold what this frame shows.

import "core:fmt"
import gd "godot:godot"
import knet "godot:kit/net"
import psim "godot:play/sim"

Gunner :: struct {
    owner:     gd.Node2d,
    skin:      gd.Polygon2d `gd:"onready=Skin"`,
    gun:       gd.Polygon2d `gd:"onready=Gun"`,
    beam:      gd.Polygon2d `gd:"onready=Beam"`,
    net_id:    knet.Net_Id,

    // Simulation lane: server-simulated, client-predicted, reconciled. The
    // trigger is here too: its cadence is a psim.Cool tagged `gd:"manual"`, so
    // gunner_tick runs the countdown itself (a dead gunner skips the call). It
    // is still predicted through the embedded block, so the revolver responds
    // to the click at once and replays exactly. Movement is written by hand
    // rather than with psim.Mover because the dash is a fixed-velocity burst,
    // not Mover's momentum toward a target velocity.
    x, y:      f32 `gd:"predict,interp"`,
    vx, vy:    f32 `gd:"predict"`,
    // interp=angle: a watched gunner's aim interpolates along the short arc
    // across ±π; a plain float interpolation would sweep the long way around.
    aim:       f32 `gd:"predict,interp=angle"`,
    dash_cd:   u16 `gd:"predict"`,
    fire:      psim.Cool `gd:"manual"`, // driven below — so a dead gunner freezes it by not ticking it
    lob:       psim.Cool `gd:"manual"`, // the slow projectile's cadence (predicted, like the trigger)

    // The delta lane, beside it (host-authoritative, never resimulated).
    hp:        i32 `gd:"replicate"`,
    pid:       u8 `gd:"replicate"`,
    gold:      u8 `gd:"replicate"`, // kill bounty — the shop's purse

    // The shop's effect: PREDICTED, so your boots answer the buy at your
    // next tick, not a round trip later. The buy itself is the verb below.
    gear:      u8 `gd:"predict"`,

    // Local scratch — never on the wire.
    mine:      bool, // set by the census hook: my avatar
    painted:   bool,
    flash_ttl: f64,
    beam_ttl:  f64,
    hp_frame:  u64, // AUTHORITY: the _process frame its last hp write happened on (the edge-ordering probe)
}

// The hurt flash, from the hp edge. The session's per-frame edge pass gives
// every screen the net change, including the host's own hits, with no role
// checks; a hit and a heal in the same frame cancel and never flash. The fade
// and the dead tint are applied continuously in gunner_process below.
//
// This is also the network test's edge-ordering check. A simulation game's
// authority writes hp from inside the simulation tick (adjudicate_shot from
// gunner_tick_then, run_respawns from the authority world pass), which runs
// inside lane_frame, after session_tick has already made its edge pass for the
// frame. Unless boot_pump runs the pass again, every hp edge on the host would
// arrive a whole frame after the tick that caused it. Co-op games are not
// affected: their tick loop is the generated <snake>_step, which runs the edge
// pass right after.
//
// The check has two parts: the authority stamps g.frame where it writes hp,
// and this procedure compares it with the current frame. lag=0 is correct
// (boot_pump calls ksess.session_run_edges between lane_frame and
// lane_present); without that call every line would print lag=1 and the test
// would fail. Clients are excluded on purpose: their hp arrives over the
// network, a different path with nothing to be early or late about.
@(gd_hook)
gunner_hp_edge :: proc(g: ^Quickdraw, self: ^Gunner, old, new: i32) {
    if new < old {
        self.flash_ttl = 0.25
    }

    if !g.ses.is_host || self.hp_frame == 0 {
        return // a client's wire-delivered edge, or a spawn-time baseline
    }

    lag := g.frame - self.hp_frame

    if lag == 0 {
        g.edge_same += 1
    } else {
        g.edge_late += 1
    }

    gd.print(fmt.tprintf("QD_EDGE hp=%d lag=%d same=%d late=%d", new, lag, g.edge_same, g.edge_late))
}

// Sampled once per predicted tick (quickdraw.odin's qd_sample); discovered by
// scriptgen from the tick proc's signature. Plain data, 12 bytes, sent
// redundantly in each input window: a player's whole upstream bandwidth.
@(gd_input)
Gunner_Input :: struct {
    sample_id:      u32, // opaque diagnostic correlation only; zero when capture is off
    move:           [2]i8 `gd:"range=-1:1"`,
    aim:            u16, // turn fraction (util.odin angle codecs)
    buttons:        u8 `gd:"mask=0x07"`,
    _wire_reserved: [3]u8, // explicit protocol byte; no compiler-owned tail padding
}

BTN_FIRE :: u8(1)
BTN_DASH :: u8(2)
BTN_LOB :: u8(4)

// The simulation-lane tick: (predicted fields, input) to predicted fields,
// plus returned payload values describing what happened this tick. The same
// proc runs authoritatively on the server, as a prediction on your screen, and
// again during resimulation. Generated code routes the payload with every role
// check: `gunner_tick_then` runs on the authority (the shot's consequence) and
// `gunner_tick_fx` presents it on every screen (both in quickdraw.odin). No
// clocks, no nodes, no PhysicsServer: walls and crates are util.odin arithmetic.
@(gd_tick)
gunner_tick :: proc(self: ^Gunner, input: Gunner_Input) -> (fired: bool, lobbed: bool, sample_id: u32) {
    // Reading delta-lane hp here is a known source of misprediction at death:
    // the client learns of the death about one transit late, predicts a step
    // the server refused, and reconciles it back, with smoothing hiding the
    // jump. The alternative, copying aliveness into a predicted field, would
    // be harder to follow than this direct dependency.
    if self.hp <= 0 {
        self.vx = 0
        self.vy = 0
        // The cooldowns are `gd:"manual"`, so a dead gunner never reaches the
        // cool_tick calls below and its cooldowns stay frozen while it is
        // dead, with no extra arithmetic to cancel an automatic countdown.
        return
    }

    self.aim = angle_of(input.aim)

    // The trigger: hold to fire at the revolver's cadence. psim.Cool's
    // countdown is predicted state, so it gates shots locally with no round
    // trip, and a replay derives the same shots from the same inputs.
    if input.buttons & BTN_FIRE != 0 && psim.ready(&self.fire, FIRE_CD) {
        fired = true
        sample_id = input.sample_id
    }

    // The lob uses the same predicted cadence, but its payload spawns a slow
    // projectile: a client-predicted entity that leaves the muzzle at once and
    // that the authority's real spawn takes over a round trip later
    // (gunner_tick_then and gunner_tick_fx in quickdraw.odin).
    if input.buttons & BTN_LOB != 0 && psim.ready(&self.lob, LOB_CD) {
        lobbed = true
    }

    // The boots from the shop are predicted state read by the predicted
    // simulation, so the speed changes on your own timeline when you buy.
    speed := self.gear == GEAR_BOOTS ? RUN_SPEED * 1.3 : RUN_SPEED

    dashing := self.dash_cd > DASH_CD - DASH_LEN

    if !dashing {
        dir := normalized({f32(input.move[0]), f32(input.move[1])})
        self.vx = dir.x * speed
        self.vy = dir.y * speed

        if input.buttons & BTN_DASH != 0 && self.dash_cd == 0 && (dir.x != 0 || dir.y != 0) {
            // The dash shows immediate response: your screen applies the burst
            // on this tick at any latency, locked to its starting direction.
            self.vx = dir.x * DASH_SPEED
            self.vy = dir.y * DASH_SPEED
            self.dash_cd = DASH_CD
        }
    }

    if self.dash_cd > 0 {
        self.dash_cd -= 1
    }

    self.x += self.vx
    self.y += self.vy
    self.x = clamp(self.x, ARENA_WALL + GUN_R, ARENA_W - ARENA_WALL - GUN_R)
    self.y = clamp(self.y, ARENA_WALL + GUN_R, ARENA_H - ARENA_WALL - GUN_R)

    for c in CRATES {
        crate_pushout(&self.x, &self.y, c)
    }

    // Count down the cooldowns. They are `manual`, so this replaces the
    // automatic call after the tick. A `ready()` above re-armed to the full
    // interval on this same tick, so the next shot still comes exactly
    // `interval` ticks later; the dead branch above returns before reaching
    // here, which freezes them.
    psim.cool_tick(&self.fire)
    psim.cool_tick(&self.lob)
    return
}

// The bounty shop: a command scheduled on the simulation tick. It does what an
// input bit cannot: it carries an argument (which item), can be refused (an
// empty purse says no), reads the delta lane (gold), and has a predicted
// effect (gear: your boots work from your next tick, about 15 ticks before the
// server's answer returns at 240 ms RTT). The generated
// `gunner_buy_cmd(&boot, gun, item)` schedules it; a rejection undoes the gold
// change and reconciliation removes the gear, smoothed like any misprediction.
GEAR_BOOTS :: u8(1)
BOOTS_PRICE :: u8(1)

@(gd_command = knet.ACTION_OWNER_PREDICTED)
gunner_buy :: proc(self: ^Gunner, item: u8) -> bool {
    if item != GEAR_BOOTS || self.gear == item {
        return false
    }

    if self.gold < BOOTS_PRICE {
        return false
    }

    self.gold -= BOOTS_PRICE
    self.gear = item
    return true
}

// The tracer, one proc for every screen: gunner_tick_fx (quickdraw.odin) calls
// it, for the shooter at the moment of firing and for watchers at their watch
// clock, so the beam leaves the barrel each screen is drawing.
gunner_beam :: proc(self: ^Gunner, a: f32) {
    length := shot_wall_limit(self.x, self.y, a)
    gd.node2d_set_rotation(cast(gd.Node2d)self.beam, gd.Float(a))
    gd.node2d_set_scale(cast(gd.Node2d)self.beam, {length / 100.0, 1})
    gd.canvas_item_set_visible(self.beam, true)
    self.beam_ttl = 0.09
}

gunner_process :: proc(self: ^Gunner, delta: f64) {
    if !self.painted && self.pid != 0 {
        self.painted = true
        gd.polygon2d_set_color(self.skin, peer_color(int(self.pid)))
    }

    // One line places every gunner: after lane_present the fields hold what
    // this frame should show (my avatar predicted and smoothed, the others
    // interpolated).
    gd.node2d_set_position(cast(gd.Node2d)self.owner, {self.x, self.y})
    gd.node2d_set_rotation(cast(gd.Node2d)self.gun, gd.Float(self.aim))

    if self.beam_ttl > 0 {
        self.beam_ttl -= delta

        if self.beam_ttl <= 0 {
            gd.canvas_item_set_visible(self.beam, false)
        }
    }

    // The hurt flash (set by gunner_hp_edge above) and the dead tint, on every
    // screen, with no messages.
    if self.flash_ttl > 0 {
        self.flash_ttl -= delta
        gd.polygon2d_set_color(self.skin, {1, 0.25, 0.2, 1})

        if self.flash_ttl <= 0 {
            self.painted = false // repaint the seat color next frame
        }
    } else if self.hp <= 0 {
        gd.polygon2d_set_color(self.skin, {0.35, 0.32, 0.3, 0.55})
        self.painted = false
    }
}
