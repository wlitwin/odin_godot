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
}

Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"predict,interp,position"`,
    pid:    u8 `gd:"replicate"`, // delta lane, as in hello_net
}

STEP :: f32(160.0 / 60.0) // px per tick at the lane's 60 Hz

// The simulation step. It runs on the authority to decide the real position,
// on the owning window as prediction, and again during every resimulation, so
// it must be pure: it reads the fields and the input and writes only the
// fields. Kit reconciles mispredictions and smooths the correction with no code
// here, and the node shows the smoothed result.
@(gd_tick)
player_tick :: proc(self: ^Player, input: Player_Input) {
    self.x = clamp(self.x + f32(input.move[0]) * STEP, 8, 632)
    self.y = clamp(self.y + f32(input.move[1]) * STEP, 8, 352)
}
