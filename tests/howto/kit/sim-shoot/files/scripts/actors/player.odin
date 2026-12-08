//gd:extends Node2D
//gd:class Player
package hello_sim_entities

// hello_net's Player on the server-authority sim lane. What differs from the
// cooperative file is the promotion checklist (sim.md) in miniature:
//   step 2 — the lane: x/y are `predict,interp` instead of `owner` (the
//            server's simulation writes them, this window predicts its own,
//            and every window interpolates the others);
//   step 3 — the movement is a pure fixed-rate step, @(gd_tick):
//            (predicted fields, input) -> predicted fields;
//   step 4 — what the frame loop read off the devices is the Player_Input
//            struct (sampled and validated in hello.odin's @(gd_sample)).
// Everything else is the same as in hello_net: the player_born hook that colors
// the square, the scene, and `position`, which makes the node show x/y every
// frame.

import gd "godot:godot"
import knet "godot:kit/net"

@(gd_input)
Player_Input :: struct {
    move: [2]i8 `gd:"range=-1:1"`,
    fire: u8 `gd:"range=0:1"`, // 1 while the fire key is held
}

Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    count:  gd.Label `gd:"onready=Hits"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"predict,interp,position"`,
    // The way this square last moved, and the ticks until it may fire again.
    // Both decide what a tick does, so both are simulated state.
    facing: [2]i8 `gd:"predict"`,
    reload: u8 `gd:"predict"`,
    pid:    u8 `gd:"replicate"`, // delta lane, as in hello_net
    hits:   u8 `gd:"replicate"`, // how often this square has been hit; the server counts
}

STEP :: f32(160.0 / 60.0) // px per tick at the lane's 60 Hz
RELOAD_TICKS :: 30 // half a second between shots

// The simulation step. It runs on the authority to decide the real position,
// on the owning window as prediction, and again during every resimulation, so
// it must be pure: it reads the fields and the input and writes only the
// fields. Kit reconciles mispredictions and smooths the correction with no code
// here, and the node shows the smoothed result.
//
// A tick cannot refuse anything. It reports that a shot left this tick, and
// the server decides what the shot hit in player_tick_then.
@(gd_tick)
player_tick :: proc(self: ^Player, input: Player_Input) -> (fired: bool) {
    self.x = clamp(self.x + f32(input.move[0]) * STEP, 8, 632)
    self.y = clamp(self.y + f32(input.move[1]) * STEP, 8, 352)

    if input.move != {} {
        self.facing = input.move
    }

    if self.reload > 0 {
        self.reload -= 1
    }

    if input.fire != 0 && self.reload == 0 && self.facing != {} {
        self.reload = RELOAD_TICKS
        fired = true
    }

    return
}
