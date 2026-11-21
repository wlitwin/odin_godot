//gd:extends Node2D
//gd:class Chest
package cavecrawl_scripts

// A chest and the receiving bag change in the same reliable state batch.

import gd "godot:godot"
import kcombat "godot:kit/combat"
import kinter "godot:kit/interact"
import kitems "godot:kit/items"
import knet "godot:kit/net"

Chest :: struct {
    owner:       gd.Node2d,
    net_id:      knet.Net_Id,
    x, y:        f32 `gd:"replicate"`,
    revision:    u32 `gd:"replicate"`,
    torch_price: u16 `gd:"replicate"`,
    till:        u32 `gd:"replicate"`,
    slots:       [8]kitems.Slot `gd:"replicate"`,
}

chest_offer :: proc(self: ^Chest) -> (slot: i32, price: u16) {
    for stack, i in self.slots {
        if stack.count > 0 && stack.item != kitems.ITEM_NONE {
            return i32(i), stack.item == TORCH ? self.torch_price : 0
        }
    }

    return -1, 0
}

// All three uses sample the local actor through the same game-owned binding.
cave_use_origin :: proc(game: ^CaveLobby, by: knet.Player_Id) -> ([3]f32, bool) {
    actor, found := spelunker_owned_by(&game.boot, by)

    if !found {
        return {}, false
    }

    return {actor.x, actor.y, 0}, true
}

cave_interactor :: proc(game: ^CaveLobby, by: knet.Player_Id, origin, target: [3]f32) -> (^Spelunker, bool) {
    actor, found := spelunker_owned_by(&game.boot, by)

    if !found || actor.hp <= 0 {
        return nil, false
    }

    position := kcombat.leash(origin, {actor.x, actor.y, 0}, CAST_LEASH)
    return actor, kinter.in_range(position, target, REACH)
}

@(gd_command = knet.ACTION_ANY_SEAT, gd_interaction = "revision=revision,advance,origin=cave_use_origin")
chest_take :: proc(self: ^Chest, game: ^CaveLobby, by: knet.Player_Id, origin: [3]f32, slot: i32) -> bool {
    actor, near := cave_interactor(game, by, origin, {self.x, self.y, 0})

    if !near || slot < 0 || int(slot) >= len(self.slots) {
        return false
    }

    if self.slots[slot].item == TORCH && self.torch_price != 0 {
        return false
    }

    return kitems.transfer(&game.table, self.slots[:], int(slot), actor.bag[:], max(u16)) > 0
}

@(gd_command = knet.ACTION_ANY_SEAT, gd_interaction = "revision=revision,advance,origin=cave_use_origin")
chest_buy :: proc(self: ^Chest, game: ^CaveLobby, by: knet.Player_Id, origin: [3]f32, slot: i32) -> bool {
    buyer, near := cave_interactor(game, by, origin, {self.x, self.y, 0})
    price := self.torch_price

    if !near ||
       slot < 0 ||
       int(slot) >= len(self.slots) ||
       self.slots[slot].item != TORCH ||
       price == 0 ||
       self.till > max(u32) - u32(price) {
        return false
    }

    bag, stock := buyer.bag, self.slots

    if kitems.remove(bag[:], GEM, price) != price ||
       kitems.transfer(&game.table, stock[:], int(slot), bag[:], 1) != 1 {
        return false
    }

    buyer.bag, self.slots = bag, stock
    self.till += u32(price)
    return true
}

chest_process :: proc(self: ^Chest, delta: f64) {
    gd.node2d_set_position(self.owner, {self.x, self.y})
}
