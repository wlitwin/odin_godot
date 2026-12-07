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
MUZZLE_SLACK :: f32(48) // how far a window's own square may be from where the host has it, in pixels

// A request to fire a beam from (ox, oy) in the direction (dx, dy). The
// window sends where its square stood when the key was pressed: the host's
// copy of that square is a moment behind. The host refuses while the square
// is reloading, and refuses a start point the square cannot have reached.
@(gd_command)
player_zap :: proc(self: ^Player, ox, oy, dx, dy: f32) -> bool {
    if self.reload > 0 || (dx == 0 && dy == 0) {
        return false
    }

    if abs(ox - self.x) > MUZZLE_SLACK || abs(oy - self.y) > MUZZLE_SLACK {
        return false
    }

    self.reload = RELOAD_TICKS
    return true
}
