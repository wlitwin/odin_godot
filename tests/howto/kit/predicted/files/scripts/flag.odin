//gd:extends Node2D
//gd:class Flag
package hello_net

import gd "godot:godot"
import knet "godot:kit/net"

// A flag the first player to ask for it holds.
Flag :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"replicate,position"`,
    holder: u8 `gd:"replicate"`, // the number of the player who holds it; 0 while it is free
}

// "The flag is mine." Predicted: the asking window runs this rule itself at
// the key press and shows the result at once, while the request travels to
// the host. The host runs the same rule on its own values. If it refuses,
// the asking window gets the host's values back.
//
// A predicted rule may read and change only its own entity and the values
// passed to it, because that is all that can be put back.
@(gd_command = knet.ACTION_ANY_SEAT_PREDICTED)
flag_claim :: proc(self: ^Flag, by: knet.Player_Id) -> bool {
    if self.holder != 0 {
        return false
    }

    self.holder = u8(by)
    return true
}

// Runs on every window when the holder changes, including a change this
// window predicted and a change back when the host refused it.
@(gd_hook)
flag_holder_edge :: proc(self: ^Flag, old, new: u8) {
    flag_show(self)
}

@(gd_hook)
flag_born :: proc(game: ^HelloNet, self: ^Flag, id: knet.Net_Id, owner: knet.Player_Id) {
    flag_show(self)
}

flag_show :: proc(self: ^Flag) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, self.holder == 0 ? gd.Color{1, 1, 1, 1} : hues[int(self.holder) % 4])
}
