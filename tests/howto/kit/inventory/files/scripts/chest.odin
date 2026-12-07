//gd:extends Node2D
//gd:class Chest
package hello_net

import gd "godot:godot"
import kitems "godot:kit/items"
import knet "godot:kit/net"

REACH :: f32(40) // how close a square must stand to take from the chest, in pixels

// A chest with four slots that players take items from.
Chest :: struct {
    owner:  gd.Node2d,
    list:   gd.Label `gd:"onready=Contents"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"replicate,position"`,
    slots:  [4]kitems.Slot `gd:"replicate"`,
}

// "One item from this slot, please." The host runs the rule. The transfer
// moves the item into the asker's bag only if it fits there, so an item is
// never lost and never copied; when two players ask for the last item, the
// second finds the slot empty and is refused.
@(gd_command = knet.ACTION_ANY_SEAT)
chest_take :: proc(self: ^Chest, game: ^HelloNet, by: knet.Player_Id, slot: i32) -> bool {
    player, found := player_owned_by(&game.boot, by)

    if !found || slot < 0 || int(slot) >= len(self.slots) {
        return false
    }

    if abs(player.x - self.x) > REACH || abs(player.y - self.y) > REACH {
        return false
    }

    return kitems.transfer(&game.items, self.slots[:], int(slot), player.bag[:], 1) > 0
}

// Runs on every window when the chest's contents change, and when the chest
// first appears there.
@(gd_hook)
chest_slots_edge :: proc(game: ^HelloNet, self: ^Chest, old, new: [4]kitems.Slot) {
    gd.set_text(self.list, slots_text(game, self.slots[:]))
}

@(gd_hook)
chest_born :: proc(game: ^HelloNet, self: ^Chest, id: knet.Net_Id, owner: knet.Player_Id) {
    gd.set_text(self.list, slots_text(game, self.slots[:]))
}
