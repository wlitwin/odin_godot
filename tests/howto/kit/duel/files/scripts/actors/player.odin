//gd:extends Node2D
//gd:class Player
package hello_net_entities

import gd "godot:godot"
import knet "godot:kit/net"

// One player's square.
//
//   owner      written by the player who owns the square, shown by everyone
//   replicate  written by the host, sent when it changes, never lost
//   no tag     kept by one machine for itself (here: the host)
Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    health: gd.Label `gd:"onready=Health"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`, // `position`: the node shows them
    pid:    u8 `gd:"replicate"`, // the player's number; picks the color
    hp:     i16 `gd:"replicate"`,
    deaths: u8 `gd:"replicate"`, // goes up at each respawn; the owner reacts to it
    reload: int, // host ticks until the next shot is allowed
    safe:   int, // host ticks without damage after a respawn
}

FULL_HP :: 100
RELOAD_TICKS :: 8 // 20 network ticks a second: a shot every 0.4 seconds

// The request to fire toward (dx, dy). Marked without a policy, so only the
// square's owner may send it. The host runs this rule; returning false
// refuses the shot.
@(gd_command)
player_fire :: proc(self: ^Player, dx, dy: f32) -> bool {
    if self.reload > 0 || (dx == 0 && dy == 0) {
        return false
    }

    self.reload = RELOAD_TICKS
    return true
}
