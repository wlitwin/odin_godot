package replay_scrapyard

import gd "godot:godot"
import net "godot:replay/net"
import r "godot:replay"
import rgd "godot:replay/godot"
import v "godot:replay/view"
import game "../shared/game"
import display "../shared/presentation"
import views "views"
import inputgd "godot:replay/godot/input"
import scenegd "godot:replay/godot/scene"

Turret_Bridge :: struct {
    pool: scenegd.View_Pool2(game.Turret, display.Turret_View, ^views.ScrapTurretView),
    binding: scenegd.Script_View(display.Turret_View, views.ScrapTurretView),
    scope: v.Scope_Tracker(Combat_View_Key),
}

turret_bridge_init :: proc(self: ^ReplayScrapyard) -> bool {
    bridge := &self.turret_bridge
    bridge.binding = views.scrap_turret_view_replay_binding()
    return scenegd.view_pool_load(
        &bridge.pool,
        self.world_node,
        "res://entities/turret.tscn",
        game.MAX_TURRETS,
        scenegd.script_view_binding(&bridge.binding),
    )
}

turret_bridge_close :: proc(self: ^ReplayScrapyard) {
    scenegd.view_pool_destroy(&self.turret_bridge.pool)
    self.turret_bridge = {}
}

turret_bridge_paint :: proc(self: ^ReplayScrapyard, world: game.World) {
    bridge := &self.turret_bridge
    scope_info, scope_ready := rgd.session_presentation(self.session)

    if !scope_ready {
        return
    }

    epoch := scope_info.epoch
    reset := scope_info.reset
    scope, error := v.scope_update(
        &bridge.scope,
        {epoch, reset, world.clock},
        Combat_View_Key{world.run, world.floor},
        true,
    )

    if error != .None {
        fail(self, "turret view scope")
        return
    }

    batch := display.turrets(world)

    if scenegd.view_pool_present(&bridge.pool, scope, batch.items[:batch.count]) != .None {
        report := scenegd.view_pool_problem(&bridge.pool)
        content_report(&report)
        fail(self, "turret view")
    }
}

turret_intent_capture :: proc(self: ^ReplayScrapyard, world: ^game.World, seat: r.Seat) -> bool {
    if self.turret_intent.captured {
        return false
    }

    handle, mounted := game.turret_for(world, seat)

    if !mounted {
        handle, mounted = game.turret_nearest(world, seat)

        if !mounted {
            return false
        }

        return net.intent_capture(&self.turret_intent, game.Action{kind = .Turret_Mount, turret = handle}) == .None
    }

    return net.intent_capture(&self.turret_intent, game.Action{kind = .Turret_Dismount, turret = handle}) == .None
}

turret_intent_submit :: proc(self: ^ReplayScrapyard) {
    if self.room.ready {
        inputgd.room_intent(&self.room, &self.turret_intent)
    } else {
        inputgd.session_intent(self.session, &self.turret_intent)
    }
}

@(gd_method)
replay_scrapyard_dev_turret_use :: proc(self: ^ReplayScrapyard) -> bool {
    if !self.development {
        return false
    }

    frame, ok := rgd.session_state(self.session)
    seat := rgd.session_seat(self.session)

    if !ok || seat == r.NO_SEAT {
        return false
    }

    return turret_intent_capture(self, &frame.state, seat)
}

// `player` and the "operator" result are player numbers: 1 ..= SEATS, 0 for none.
@(gd_method)
replay_scrapyard_turret_probe :: proc(self: ^ReplayScrapyard, key: string, player: gd.Int) -> gd.Int {
    frame, ok := rgd.session_authority_state(self.session)

    if !ok {
        return -1
    }

    switch key {
    case "count":
        return gd.Int(frame.state.turrets.count)
    case "views":
        return gd.Int(scenegd.view_pool_stats(&self.turret_bridge.pool).count)
    case "pending":
        return gd.Int(self.turret_intent.pending_count)
    case "refused":
        return gd.Int(self.turret_intent.refused)
    case "mounted":
        if player < 1 || player > game.SEATS {
            return -1
        }

        return gd.Int(game.turret_operator(&frame.state, r.Seat(player - 1)))
    }

    cursor: r.Pool_Cursor

    for t, id in r.pool_each(frame.state.turrets, &cursor) {
        switch key {
        case "ammo":
            return gd.Int(t.ammo)
        case "operator":
            return gd.Int(r.seat_number(t.operator.seat))
        case "generation":
            return gd.Int(id.generation)
        case "x":
            return gd.Int(t.position[0])
        case "y":
            return gd.Int(t.position[1])
        }
    }

    return 0
}
