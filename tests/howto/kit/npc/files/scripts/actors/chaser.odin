//gd:extends Node2D
//gd:class Chaser
package hello_net_entities

import gd "godot:godot"
import knet "godot:kit/net"

// A creature that walks toward the nearest square. The host owns it and moves
// it; `owner` fields are streamed to the other windows, which show the
// movement smoothly.
Chaser :: struct {
    owner:  gd.Node2d,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
}
