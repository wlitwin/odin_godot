//gd:extends Node2D
//gd:class ShopGame
package shop_game

import gd "godot:godot"
import boot "godot:kit/boot"
import com "godot:kit/comms"
import knet "godot:kit/net"
import ses "godot:kit/session"

ShopGame :: struct {
    owner:       gd.Node2d,
    session:     boot.Settings, // above the `boot` field, whose name hides the package below it
    boot:        boot.Boot,
    ses:         ses.Session,
    comms:       com.Comms,
    stand_scene: gd.Packed_Scene `gd:"entity=Stand:1"`,
    stand:       ^Stand,
    sound:       gd.Audio_Stream_Player `gd:"onready=Sound"`,
    plays:       int,
}

shop_game_ready :: proc(self: ^ShopGame) {
    // The title, port and minimum player count come from the Session group
    // saved in main.tscn. The default session flow reads SHOP_ROLE or
    // `--role` (solo, host or join) and SHOP_PORT or `--port`, then starts
    // that role.
    _ = shop_game_net_attach(self, boot.Options{msg_kind = 0, env = "SHOP"})
}

// The default session flow calls this on the authority when solo play or
// hosting starts: one torch for sale and a gem for each buyer.
@(gd_method)
shop_game_on_start :: proc(self: ^ShopGame) {
    if !boot.boot_can_start(&self.boot) {
        return
    }

    stand, id := stand_spawn(&self.boot)
    stand.stock = {
        remaining = 1,
        price     = 1,
    }
    stand.bags[0].gems = 1

    if boot.boot_role(&self.boot) != .Solo {
        stand.bags[1].gems = 1
    }

    boot.boot_spawn_send(&self.boot, id)
    ses.session_start_replicating(&self.ses)
}

shop_game_process :: proc(self: ^ShopGame, dt: f64) {
    if self.ses.ran {
        _ = shop_game_net_frame(self, dt, knet.now_s())
    }
}

@(gd_method)
shop_game_buy :: proc(self: ^ShopGame) {
    if self.stand != nil {
        _ = stand_buy_cmd(&self.boot, self.stand)
    }
}

@(gd_method)
shop_game_read :: proc(self: ^ShopGame, field: string, buyer: gd.Int) -> gd.Int {
    if self.stand == nil {
        return field == "ready" ? 0 : -1
    }

    switch field {
    case "ready":
        return 1
    case "seat":
        return gd.Int(self.ses.me)
    case "stock":
        return gd.Int(self.stand.stock.remaining)
    case "sounds":
        return gd.Int(self.plays)
    }

    if buyer < 1 || buyer > 2 {
        return -1
    }

    bag := self.stand.bags[buyer - 1]

    switch field {
    case "gems":
        return gd.Int(bag.gems)
    case "torches":
        return gd.Int(bag.torches)
    }

    return -1
}
