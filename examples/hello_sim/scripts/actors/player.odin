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
// Everything else carries over unchanged: typed birth, the paint, the scene,
// and `position`, which makes the node show x/y every frame.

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

// The simulation — runs on the authority for truth, on the owner as
// prediction, and inside every resim. Pure by contract: fields + input in,
// fields out. Mispredictions reconcile and glide without a line here, and the
// node shows the smoothed result.
@(gd_tick)
player_tick :: proc(self: ^Player, input: Player_Input) {
    self.x = clamp(self.x + f32(input.move[0]) * STEP, 8, 632)
    self.y = clamp(self.y + f32(input.move[1]) * STEP, 8, 352)
}
