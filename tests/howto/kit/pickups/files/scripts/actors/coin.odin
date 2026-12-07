//gd:extends Node2D
//gd:class Coin
package hello_net_entities

import gd "godot:godot"
import knet "godot:kit/net"

// A coin on the floor. The host spawns it, places it and removes it; every
// window shows it where the host put it.
Coin :: struct {
    owner:  gd.Node2d,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"replicate,position"`,
}
