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
    boot:        boot.Boot,
    ses:         ses.Session,
    comms:       com.Comms,
    stand_scene: ^gd.Resource `gd:"entity=Stand:1"`,
    stand:       ^Stand,
    sound:       gd.Audio_Stream_Player `gd:"onready=Sound"`,
    plays:       int,
}

shop_game_ready :: proc(self: ^ShopGame) {
    if !shop_game_net_attach(self, boot.Options{title = "Last Torch", env = "SHOP", msg_kind = 0}) {
        return
    }

    role := gd.env_string("SHOP_ROLE", "solo")
    port := int(gd.env_int("SHOP_PORT", 49512))

    if port < 1 || port > 65535 {
        gd.error("SHOP_PORT must be in 1..65535")
        return
    }

    switch role {
    case "solo":
        if !boot.boot_single(&self.boot, "Buyer", 1) {
            return
        }
    case "host":
        if !boot.boot_host(&self.boot, port, "Host", 2, 1) {
            return
        }
    case "client":
        _ = boot.boot_join(&self.boot, "127.0.0.1", port, 2, "Guest")
    case:
        return
    }

    gd.set_bool(cast(gd.Object)self.boot.ui.root, "visible", false)

    if self.ses.is_host {
        stand, id := stand_spawn(&self.boot)
        stand.stock = {
            remaining = 1,
            price     = 1,
        }
        stand.bags[0].gems = 1

        if role != "solo" {
            stand.bags[1].gems = 1
        }

        boot.boot_spawn_send(&self.boot, id)
        ses.session_start_replicating(&self.ses)
    }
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
