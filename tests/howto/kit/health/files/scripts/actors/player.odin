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
    health: gd.Label `gd:"onready=Health"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
    pid:    u8 `gd:"replicate"`, // the seat this square belongs to (its color)
    hp:     i16 `gd:"replicate"`, // the host is the only one who changes it
    deaths: u8 `gd:"replicate"`, // goes up by one each time the host respawns this square
    // Not replicated: host ticks during which this square takes no damage.
    safe:   int,
}
