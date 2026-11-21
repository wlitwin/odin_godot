//gd:extends Node2D
//gd:class ShopGame
package shop_game

import gd "godot:godot"
import shop "../shared/shop"

ShopGame :: struct {
    owner: gd.Node2d,
    stock: shop.Stock,
    bag:   shop.Bag,
    sound: gd.Audio_Stream_Player `gd:"onready=Sound"`,
    plays: int,
}

shop_game_ready :: proc(self: ^ShopGame) {
    self.stock = {
        remaining = 1,
        price     = 1,
    }
    self.bag = {
        gems = 1,
    }
}

@(gd_method)
shop_game_buy :: proc(self: ^ShopGame) {
    if shop.buy(&self.stock, &self.bag) {
        gd.audio_stream_player_play(self.sound, 0)
        self.plays += 1
    }
}

// Read-only observations for the shared HUD and acceptance driver.
@(gd_method)
shop_game_read :: proc(self: ^ShopGame, field: string, buyer: gd.Int) -> gd.Int {
    switch field {
    case "ready", "seat":
        return 1
    case "stock":
        return gd.Int(self.stock.remaining)
    case "sounds":
        return gd.Int(self.plays)
    case "gems":
        return buyer == 1 ? gd.Int(self.bag.gems) : 0
    case "torches":
        return buyer == 1 ? gd.Int(self.bag.torches) : 0
    }

    return -1
}
