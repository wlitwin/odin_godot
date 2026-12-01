//gd:extends Node2D
//gd:class Spelunker
package cavecrawl_scripts

// A player's avatar: a multiplayer entity is mostly tagged fields. x/y are
// owner-streamed (whoever owns this spelunker writes them; others see
// interpolated motion). The bag replicates to everyone, so friends can see
// what you carry, as do hp, stamina, cooldowns and status effects, which the
// host decays. The body is an authored scene (entities/spelunker.tscn, with a
// Glyph label and a Pyre death-burst emitter); `onready` wires its children.

import gd "godot:godot"
import kcombat "godot:kit/combat"
import kitems "godot:kit/items"

import knet "godot:kit/net"
import ksess "godot:kit/session"

Spelunker :: struct {
    owner:           gd.Node2d,
    glyph:           gd.Label `gd:"onready=Glyph"`,
    pyre:            gd.Cpu_Particles2d `gd:"onready=Pyre"`, // authored death burst
    net_id:          knet.Net_Id, // assigned by the session at spawn
    x, y:            f32 `gd:"owner,wire=f16"`, // half floats on the wire: cave
    // coordinates fit f16 to sub-pixel precision; the struct and every local copy
    // (comparison copies, prediction, stream buffers) stay full f32
    rescue_revision: u32 `gd:"replicate"`,
    bag:             [6]kitems.Slot `gd:"replicate"`,
    hp:              i32 `gd:"replicate,wire=spelunker_hp_codec"`, // 0..MAX_HP ships as ONE byte
    stamina:         i32 `gd:"replicate"`,
    cds:             [2]u16 `gd:"replicate"`, // ability cooldowns, host-decayed
    fx:              [2]kcombat.Effect `gd:"replicate"`, // status effects, host-decayed
    php:             kcombat.Predicted_Hp, // local only: impacts seen here before the real hp arrives
}

// The hp wire codec: an i32 whose whole gameplay range is 0..MAX_HP has no
// business spending four wire bytes. encode/decode are exact over that range,
// so nothing downstream (death edges, the hp==REVIVE_HP contract) can drift —
// pick codecs whose round trip is exact for every value the game produces.
spelunker_hp_codec :: knet.Wire_Codec {
    size = 1,
    encode = proc(wire, field: rawptr) {
        (^u8)(wire)^ = u8(clamp((^i32)(field)^, 0, 255))
    },
    decode = proc(field, wire: rawptr) {
        (^i32)(field)^ = i32((^u8)(wire)^)
    },
}

// Drop a bag slot at my feet: my bag empties on my screen this frame; the
// host's consequence below mints the Pickup entity everyone sees.
@(gd_command = knet.ACTION_OWNER_PREDICTED)
spelunker_drop :: proc(self: ^Spelunker, slot: i32) -> (ok: bool, dropped: kitems.Slot) {
    if self.hp <= 0 {
        return false, {}
    } // the dead drop everything on their own

    dropped = kitems.take(self.bag[:], int(slot), max(u16))
    return dropped.count > 0, dropped
}

// Host only: what left the bag becomes a Pickup on the floor.
@(gd_half)
spelunker_drop_then :: proc(game: ^CaveLobby, self: ^Spelunker, by: knet.Player_Id, slot: i32, dropped: kitems.Slot) {
    cave_mint_pickup(game, self, dropped)
}

// Throw a rock: the whole throw, with no role branches. The check (alive,
// cooldown, stamina) applies at once on the thrower's screen and is repeated
// identically on the host; the consequence below launches the authoritative
// rock from the leashed origin this command returns as its payload.
//
// The throw carries its origin (ox, oy) because a moving shooter's own screen
// knows where the rock left from: its position is owner-streamed, so the
// host's copy lags behind, and launching from that copy would make the
// authoritative rock fly a different line from the one the shooter saw hit.
// The origin is leashed against the host's copy, so normal latency offsets
// pass but teleports do not (on the thrower's own prediction ox,oy equals
// x,y, so the leash changes nothing).
@(gd_command = knet.ACTION_OWNER_PREDICTED)
spelunker_throw :: proc(self: ^Spelunker, dx: f32, dy: f32, ox: f32, oy: f32) -> (ok: bool, fx: f32, fy: f32) {
    if self.hp <= 0 {
        return false, 0, 0
    }

    if dx == 0 && dy == 0 {
        return false, 0, 0
    }

    if !kcombat.ability_try(self.cds[:], 0, ROCK_ABILITY, &self.stamina) {
        return false, 0, 0
    }

    from := kcombat.leash({ox, oy, 0}, {self.x, self.y, 0}, CAST_LEASH)
    return true, from.x, from.y
}

// Host only: the confirmed cast launches the one rock that hurts.
@(gd_half)
spelunker_throw_then :: proc(
    game: ^CaveLobby,
    self: ^Spelunker,
    by: knet.Player_Id,
    dx: f32,
    dy: f32,
    ox: f32,
    oy: f32,
    fx: f32,
    fy: f32,
) {
    cave_launch_rock(game, by, {fx, fy}, {dx, dy})
}

// A rescue may also pay the downed player. Stage both bags so a full
// destination or insufficient funds leaves both players exactly as they were.
@(gd_command = knet.ACTION_ANY_SEAT, gd_interaction = "revision=rescue_revision,origin=cave_use_origin")
spelunker_revive :: proc(self: ^Spelunker, game: ^CaveLobby, by: knet.Player_Id, origin: [3]f32) -> bool {
    rescuer, near := cave_interactor(game, by, origin, {self.x, self.y, 0})

    if !near || self.hp > 0 || game.level == nil {
        return false
    }

    price := game.level.revive_price

    if price > 0 {
        debit, credit := rescuer.bag, self.bag

        if kitems.remove(debit[:], GEM, price) != price || kitems.add(&game.table, credit[:], GEM, price) != price {
            return false
        }

        rescuer.bag, self.bag = debit, credit
    }

    self.hp = REVIVE_HP
    return true
}

// Bandage up: the second ability slot. It affects only this entity, so the
// command is the whole effect and needs no _then consequence: the same proc
// heals at once on the caster's screen and runs again authoritatively on the
// host.
@(gd_command = knet.ACTION_OWNER_PREDICTED)
spelunker_heal :: proc(self: ^Spelunker) -> bool {
    if self.hp <= 0 || self.hp >= MAX_HP {
        return false
    } // corpses and the hale need no bandage

    if !kcombat.ability_try(self.cds[:], 1, HEAL_ABILITY, &self.stamina) {
        return false
    }

    self.hp = min(self.hp + HEAL_AMOUNT, MAX_HP)
    return true
}

spelunker_process :: proc(self: ^Spelunker, delta: f64) {
    gd.node2d_set_position(self.owner, {self.x, self.y})
    // Everyone can see who's dead — the corpse glyph replicates with hp.
    gd.set_text(self.glyph, self.hp > 0 ? "\xE2\x9B\x8F" : "\xF0\x9F\x92\x80") // ⛏ / 💀
}

// The hp edge: death and return, one procedure for every screen. Going down
// plays the pyre everywhere (the corpse stays and carries its own particles)
// and stops the owner's movement. Coming back up is the owner's job, because
// position is owner-streamed and only I can move my avatar; the new value
// tells a bled-out respawn (full hp: a fresh body at the spawn point) from a
// revive where I fell. A late joiner who sees an old corpse gets the glyph
// but no fresh pyre burst, because initial values do not fire edges. (The
// host's own respawns fire this edge in the same frame because the generated
// cave_lobby_step runs session_run_edges right after the host tick, so the
// respawned body moves before the next network exchange.)
@(gd_half)
spelunker_hp_edge :: proc(g: ^CaveLobby, self: ^Spelunker, old, new: i32) {
    if new <= 0 && old > 0 {
        gd.cpu_particles2d_restart(self.pyre, false)

        if self == g.me_spel {
            g.walking = false
            gd.print("CAVE_DIED")
        }
    }

    if new > 0 && old <= 0 && self == g.me_spel {
        if new >= MAX_HP {
            // BLED OUT and back: a fresh body at the spawn point.
            self.x = SPAWN_X
            self.y = SPAWN_Y
            _ = spelunker_teleport(&g.boot, self) // out of the grave in one step, on every screen
            gd.print("CAVE_RESPAWNED")
        } else {
            // REVIVED where I fell — a friend got there before the clock.
            gd.print("CAVE_REVIVED")
        }
    }
}
