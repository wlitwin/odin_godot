//gd:extends Node2D
//gd:class Drone
package quickdraw

// A drone: the companion each duelist steers alongside their gunner, showing
// two input classes. On the same tick one player drives two entities from two
// input structs (Gunner_Input and Drone_Input), each sent as its own window in
// one upstream packet. The drone is predicted locally like the avatar, and
// resimulating one leaves the other untouched. It has no weapon; it shows a
// second input class working end to end in a real game.

import "core:fmt"
import gd "godot:godot"
import knet "godot:kit/net"

Drone :: struct {
    owner:   gd.Node2d,
    skin:    gd.Polygon2d `gd:"onready=Skin"`,
    net_id:  knet.Net_Id,

    // The predicted position: server-simulated from the drone's own input,
    // client-predicted and reconciled, like a gunner's.
    x, y:    f32 `gd:"predict,interp"`,

    // Delta lane: whose drone (sets its color; the test checks ownership).
    pid:     u8 `gd:"replicate"`,

    // Local scratch — never on the wire.
    mine:    bool, // set by the census hook: my drone
    painted: bool,
    home_x:  f32, // first-shown x, so the test can see the drone move under its own input
    moved:   bool,
}

// The SECOND input class — distinct from Gunner_Input (a different struct, a
// different width). Just a steer direction; the drone hovers where you point
// it, on its own window on the wire.
@(gd_input)
Drone_Input :: struct {
    steer: [2]i8 `gd:"range=-1:1"`,
}

// Pure predicted state driven by the drone's OWN input — never the gunner's.
// Self-integrating, so every peer's between-batch prediction is exact and a
// reconcile of the avatar can't perturb it.
@(gd_tick)
drone_tick :: proc(self: ^Drone, input: Drone_Input) {
    self.x += f32(input.steer[0]) * DRONE_SPEED
    self.y += f32(input.steer[1]) * DRONE_SPEED
    self.x = clamp(self.x, ARENA_WALL, ARENA_W - ARENA_WALL)
    self.y = clamp(self.y, ARENA_WALL, ARENA_H - ARENA_WALL)
}

drone_process :: proc(self: ^Drone, delta: f64) {
    if !self.painted && self.pid != 0 {
        self.painted = true
        self.home_x = self.x
        gd.polygon2d_set_color(self.skin, peer_color(int(self.pid)))
    }

    gd.node2d_set_position(cast(gd.Node2d)self.owner, {self.x, self.y})

    // For the test: my drone has visibly moved on my own screen, predicted
    // from the second input class with no round trip. Prints once.
    if self.mine && !self.moved && self.painted && abs(self.x - self.home_x) > 30 {
        self.moved = true
        gd.print(fmt.tprintf("QD_DRONE_LOCAL x=%.1f dx=%.1f", self.x, self.x - self.home_x))
    }
}
