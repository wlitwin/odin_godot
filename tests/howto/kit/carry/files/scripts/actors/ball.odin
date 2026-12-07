//gd:extends Node2D
//gd:class Ball
package hello_net_entities

import gd "godot:godot"
import knet "godot:kit/net"

// A ball one player carries at a time. Whoever owns it writes its position.
Ball :: struct {
    owner:  gd.Node2d,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
}
