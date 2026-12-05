//gd:replay_model
package duel

import "core:math"
import r "godot:replay"
import play "godot:replay/play"
import history "godot:replay/history"
import net "godot:replay/net"
import lobby "godot:replay/lobby"

CONTENT :: u64(0x52515549434b4434)
SEATS :: 4
HZ :: u32(60)
RUN_SPEED :: f32(2.2)
DASH_SPEED :: f32(7)
DASH_CD :: u16(45)
DASH_LEN :: u16(8)
FIRE_CD :: u16(18)
LOB_CD :: u16(48)
LOB_LIFE :: u16(70)
BODY_RADIUS :: f32(9)
FIRE :: u8(1)
DASH :: u8(2)
LOB :: u8(4)
CRATES :: [2]play.Aabb2{{{180, 70}, {230, 150}}, {{410, 70}, {460, 150}}}
SPAWNS :: [4][2]f32{{580, 60}, {60, 300}, {580, 300}, {60, 60}} // seat order; a dedicated server shifts them by one

Player :: struct {
    initialized, connected:    bool,
    position, velocity, drone: [2]f32,
    aim:                       u16,
    dash_cd:                   u16 `replay:"range=0:DASH_CD"`,
    fire_cd:                   u16 `replay:"range=0:FIRE_CD"`,
    lob_cd:                    u16 `replay:"range=0:LOB_CD"`,
    hp:                        i32 `replay:"range=0:3"`,
    gold:                      u8,
    boots:                     bool,
    respawn_at:                u64,
    kills, deaths, life:       u32,
}

Bullet :: struct {
    key:                u64,
    position, velocity: [2]f32,
    life:               u16 `replay:"range=1:LOB_LIFE"`,
    owner:              r.Seat,
}

World :: struct {
    names:                                           [SEATS]lobby.Name,
    started, manual_start:                           bool,
    players:                                         [SEATS]Player,
    bullets:                                         r.Pool(Bullet, 64),
    history:                                         history.History([SEATS]play.Hurtbox2, 32),
    clock:                                           u64,
    shots, hits, lobs, lands, buys, expired_queries: u32,
    rewind:                                          bool,
    spawn_offset:                                    u8 `replay:"range=0:1"`,
    starting_gold:                                   u8,
}

Control :: struct {
    sample_id:   u32, // opaque shot capture ID; unused by game rules
    move, drone: [2]i8 `replay:"range=-1:1"`,
    aim:         u16,
    buttons:     u8 `replay:"range=0:7"`, // FIRE, DASH and LOB
}

Action :: struct {
    item:  u8 `replay:"range=0:1"`,
    name:  lobby.Name,
    start: bool,
}

Event_Kind :: enum u8 {
    Shot,
    Hit,
    Killed,
    Respawned,
    Lobbed,
    Landed,
    Bought,
}

Event :: struct {
    kind:             Event_Kind,
    seat, target:     r.Seat, // the acting and the affected seat; NO_SEAT for none
    slot:             u8,
    position:         [2]f32,
    aim:              u16,
    key, judged_tick: u64,
    query:            net.View_Status,
}

initial :: proc(rewind: bool = true, dedicated: bool = false, gold: u8 = 0, manual_start: bool = false) -> World {
    return {
        rewind = rewind,
        spawn_offset = dedicated ? 1 : 0,
        starting_gold = gold,
        started = !manual_start,
        manual_start = manual_start,
    }
}

spawn :: proc(w: ^World, seat: r.Seat) -> [2]f32 {
    spots := SPAWNS
    return spots[(int(seat) + int(w.spawn_offset)) % len(spots)]
}

angle :: proc(value: u16) -> f32 {
    return f32(value) * (2 * math.PI / 65536)
}

aim :: proc(value: f32) -> u16 {
    turn := value / (2 * math.PI)
    turn -= math.floor(turn)
    return u16(turn * 65536)
}

direction :: proc(value: u16) -> [2]f32 {
    a := angle(value)
    return {math.cos(a), math.sin(a)}
}

normalize :: proc(v: [2]f32) -> [2]f32 {
    length := math.sqrt(v[0] * v[0] + v[1] * v[1])
    return length <= 0.00001 ? [2]f32{} : v / length
}

// This game's other engine-free Replay instantiation. Model and Net_Event are
// generated beside the validators in replay_model.gen.odin; the Godot-facing
// ones are declared beside the main script in scripts/.
Checkpoint :: net.Checkpoint(World, Control, Action, SEATS)

// A hit or a kill belongs to the player it struck; every other event to the
// acting seat.
event_owner :: proc(e: Event) -> r.Seat {
    return e.kind == .Hit || e.kind == .Killed ? e.target : e.seat
}

// The rules the field tags cannot state: names, the start flag, live players
// and the bullets in flight.
world_invariant :: proc(w: World) -> bool {
    if !w.manual_start && !w.started {
        return false
    }

    for name in w.names {
        if !lobby.name_valid(name) {
            return false
        }
    }

    for player in w.players {
        if player.initialized && player.life == 0 {
            return false
        }
    }

    cursor: r.Pool_Cursor

    for bullet in r.pool_each(w.bullets, &cursor) {
        if bullet.key == 0 || bullet.owner == r.NO_SEAT {
            return false
        }
    }

    return true
}

leader :: proc(w: ^World) -> r.Seat {
    for player, i in w.players {
        if player.connected {
            return r.Seat(i)
        }
    }

    return r.NO_SEAT
}

// An action does one thing: buys, names the player or starts the match.
action_invariant :: proc(a: Action) -> bool {
    return lobby.name_valid(a.name) && int(a.item == 1) + int(a.name.length > 0) + int(a.start) == 1
}
