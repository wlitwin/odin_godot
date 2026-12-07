//gd:extends Node2D
//gd:class Lamp
package hello_net

import gd "godot:godot"
import knet "godot:kit/net"

REACH :: f32(40) // how close a square must stand to switch the lamp, in pixels

// A lamp any player can switch. The host owns its state.
Lamp :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"replicate,position"`,
    lit:    bool `gd:"replicate"`,
}

// The rule. The host runs it for whoever asked; a client never runs it.
// `by` is the player who asked: the host fills it in from the connection the
// request came on, so a client cannot ask in another player's name.
// Returning false refuses the request and changes nothing.
@(gd_command = knet.ACTION_ANY_SEAT)
lamp_toggle :: proc(self: ^Lamp, game: ^HelloNet, by: knet.Player_Id) -> bool {
    player, found := player_owned_by(&game.boot, by)

    if !found || abs(player.x - self.x) > REACH || abs(player.y - self.y) > REACH {
        return false
    }

    self.lit = !self.lit
    return true
}

// Show the lamp's state: when it changes, and when the lamp first appears in
// a window.
@(gd_hook)
lamp_lit_edge :: proc(self: ^Lamp, old, new: bool) {
    lamp_show(self)
}

@(gd_hook)
lamp_born :: proc(game: ^HelloNet, self: ^Lamp, id: knet.Net_Id, owner: knet.Player_Id) {
    lamp_show(self)
}

lamp_show :: proc(self: ^Lamp) {
    gd.polygon2d_set_color(self.skin, self.lit ? gd.Color{1, 0.9, 0.4, 1} : gd.Color{0.3, 0.3, 0.3, 1})
}
