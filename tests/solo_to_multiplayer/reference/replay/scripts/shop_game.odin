//gd:extends Node2D
//gd:class ShopGame
package shop_game

import gd "godot:godot"
import r "godot:replay"
import net "godot:replay/net"
import rgd "godot:replay/godot"
import scene "godot:replay/godot/scene"
import sim "../shared/sim"

ShopGame :: struct {
    owner:        gd.Node2d,
    sound:        gd.Audio_Stream_Player `gd:"onready=Sound"`,
    session:      rgd.Session(sim.World, u8, bool, r.Seat, 2),
    sale:         scene.Audio_Route(net.Net_Event(r.Seat)),
    presentation: scene.Presentation(net.Net_Event(r.Seat), 1),
    drawn:        sim.World,
    seat:         r.Seat,
    ready:        bool,
}

shop_game_ready :: proc(self: ^ShopGame) {
    role := gd.launch_param("SHOP_ROLE", "role", "solo")
    options := rgd.SESSION_OPTIONS

    switch role {
    case "solo":
        options.role = .Solo
    case "host":
        options.role = .Host
    case "join":
        options.role = .Client
    case:
        return
    }

    port := gd.launch_int("SHOP_PORT", "port", 49512)

    if port < 1 || port > 65535 {
        gd.error("Invalid shop port")
        return
    }

    options.port = u16(port)
    options.network.content = 0x53484f505f303031

    if rgd.session_open(
           &self.session,
           r.Frame(sim.World){state = sim.initial(role == "solo")},
           sim.model(),
           options,
       ) !=
       .None {
        return
    }

    sound := gd.audio_stream_player_get_stream(self.sound)
    defer gd.release_ref(sound)

    if !scene.audio_route_bind(
        &self.sale,
        self.owner,
        options.network.epoch,
        {stream = sound, pitch = 1},
        proc(e: net.Net_Event(r.Seat)) -> bool {
            return e.kind == .Gameplay
        },
        .Confirmed,
    ) {
        rgd.session_close(&self.session)
        return
    }

    self.presentation = {
        epoch  = options.network.epoch,
        routes = {scene.presentation_route(&self.sale)},
    }
}

shop_game_process :: proc(self: ^ShopGame, dt: f64) {
    if !self.session.ready {
        return
    }

    if rgd.session_frame(&self.session, dt, 0) != .None ||
       !scene.presentation_frame(&self.presentation, &self.session, dt) {
        gd.error("Shop frame failed")
        return
    }

    self.ready = scene.present_values(
        &self.session,
        .Predicted,
        self,
        proc(g: ^ShopGame, seat: r.Seat, world: sim.World) {
            g.drawn, g.seat = world, seat
        },
    )
}

shop_game_finalize :: proc(self: ^ShopGame) {
    scene.audio_route_destroy(&self.sale)
    rgd.session_close(&self.session)
}

@(gd_method)
shop_game_buy :: proc(self: ^ShopGame) {
    if self.ready {
        rgd.session_issue(&self.session, true)
    }
}

@(gd_method)
shop_game_read :: proc(self: ^ShopGame, field: string, buyer: gd.Int) -> gd.Int {
    switch field {
    case "ready":
        return gd.Int(self.ready)
    case "seat":
        return gd.Int(r.seat_number(self.seat))
    case "stock":
        return gd.Int(self.drawn.stock.remaining)
    case "sounds":
        return gd.Int(self.sale.pool.played)
    }

    // The view counts buyers from 1, as people do: buyer 1 is seat 0.
    if buyer < 1 || buyer > 2 {
        return -1
    }

    bag := self.drawn.bags[buyer - 1]

    switch field {
    case "gems":
        return gd.Int(bag.gems)
    case "torches":
        return gd.Int(bag.torches)
    }

    return -1
}
