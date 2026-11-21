//gd:extends Node2D
//gd:class Stand
package shop_game

import gd "godot:godot"
import knet "godot:kit/net"
import shop "../shared/shop"

Stand :: struct {
    owner:    gd.Node2d,
    net_id:   knet.Net_Id,
    revision: u32 `gd:"replicate"`,
    stock:    shop.Stock `gd:"replicate"`,
    bags:     [2]shop.Bag `gd:"replicate"`,
}

@(gd_command = knet.ACTION_ANY_SEAT, gd_interaction = "revision=revision,advance")
stand_buy :: proc(self: ^Stand, game: ^ShopGame, by: knet.Player_Id) -> bool {
    if by < 1 || by > len(self.bags) {
        return false
    }

    return shop.buy(&self.stock, &self.bags[int(by) - 1])
}

@(gd_half)
stand_stock_edge :: proc(game: ^ShopGame, self: ^Stand, old, current: shop.Stock) {
    if current.remaining < old.remaining {
        gd.audio_stream_player_play(game.sound, 0)
        game.plays += 1
    }
}

@(gd_half)
stand_born :: proc(game: ^ShopGame, self: ^Stand, id: knet.Net_Id, owner: knet.Player_Id) {
    game.stand = self
}

@(gd_half)
stand_freed :: proc(game: ^ShopGame, self: ^Stand, id: knet.Net_Id) {
    game.stand = nil
}
