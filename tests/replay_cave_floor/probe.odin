package replay_cavecrawl
import gd "godot:godot"
import r "godot:replay"

// Test-only reads of retained frames; no state edits or alternate simulation.
// `player` counts players from 1.
@(gd_method)
replay_cave_floor_value :: proc(self: ^ReplayCave, tick: gd.Int, key: string, player: gd.Int) -> gd.Int {
    if !self.session.ready || !self.session.authority || tick < 0 || player < 1 || player > 4 {
        return -1
    }

    frame, ok := r.read(&self.session.server.timeline, u64(tick))

    if !ok {
        return -1
    }

    w := &frame.state
    p := &w.players[player - 1]

    switch key {
    case "depth":
        return gd.Int(w.depth)
    case "run":
        return gd.Int(w.lobby.run)
    case "hp":
        return gd.Int(p.hp)
    case "stamina":
        return gd.Int(p.stamina)
    case "rock":
        return gd.Int(p.rock_cd)
    case "heal":
        return gd.Int(p.heal_cd)
    case "chill":
        return gd.Int(p.chill)
    case "kills":
        return gd.Int(p.kills)
    case "damage":
        return gd.Int(p.damage)
    case "bag":
        return gd.Int(p.bag[0].count)
    }

    return -1
}
