//gd:extends Node2D
//gd:class Player
package hello_net_entities

// ONE PLAYER'S SQUARE. The struct is the whole netcode: x/y are
// owner-streamed (this peer writes its own; every other screen interpolates
// them), and the host replicates pid on the reliable delta lane. `position`
// makes the node show x/y every frame, so there is no procedure to write.

import gd "godot:godot"
import knet "godot:kit/net"

Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    count:  gd.Label `gd:"onready=Hits"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
    pid:    u8 `gd:"replicate"`, // the seat this square belongs to (its color)
    hits:   u8 `gd:"replicate"`, // how often this square has been hit; the host counts
    // Not replicated: host ticks until this square may fire again.
    reload: int,
}

RELOAD_TICKS :: 8 // at 20 network ticks a second: five shots in two seconds

// A request to fire in a direction. The player who owns the square may ask.
// The host refuses while the square is reloading; the direction travels with
// the request.
@(gd_command)
player_fire :: proc(self: ^Player, dx, dy: f32) -> bool {
    if self.reload > 0 || (dx == 0 && dy == 0) {
        return false
    }

    self.reload = RELOAD_TICKS
    return true
}
