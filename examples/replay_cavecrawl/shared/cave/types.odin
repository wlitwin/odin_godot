//gd:replay_model
package cave

import r "godot:replay"
import view "godot:replay/view"
import play "godot:replay/play"
import net "godot:replay/net"
import lobby "godot:replay/lobby"

CONTENT :: u64(0x4341564552504c3a)
OWNER_MOTION :: false
SEATS :: 4
MAX_WAVES :: 8
HZ :: 20
REACH :: f32(40)
WALK_SPEED :: f32(120)
MAX_HP :: i32(100)
MAX_STAMINA :: i32(10)
ROCK_DAMAGE :: i32(35)
ROCK_SPEED :: f32(12)
ROCK_TTL :: u16(24)
BODY_RADIUS :: f32(14)
GEM :: play.Item_Id(1)
TORCH :: play.Item_Id(2)

Player :: struct {
    connected, initialized:       bool,
    position:                     [2]f32,
    bag:                          [6]play.Stack,
    hp:                           i32 `replay:"range=0:MAX_HP"`,
    stamina:                      i32 `replay:"range=0:MAX_STAMINA"`,
    rock_cd, heal_cd, chill:      u16,
    respawn_at:                   u64,
    kills, deaths, damage, slain: u32,
}

Dweller :: struct {
    position, home: [2]f32,
    hp:             i32 `replay:"range=1:70"`,
    bite_cd:        u16,
    mood:           u8,
}

Rock :: struct {
    position, velocity: [2]f32,
    left:               u16 `replay:"range=1:ROCK_TTL"`,
    shooter:            r.Seat,
}

Pickup :: struct {
    position: [2]f32,
    stack:    play.Stack,
}

Relic :: struct {
    position: [2]f32,
    carrier:  r.Seat, // NO_SEAT while the relic rests
    version:  u32,
}

Director :: struct {
    wave:                   u8,
    remaining:              u16,
    next_spawn, rest_until: u64,
    done:                   bool,
}

World :: struct {
    authority_known: bool,
    authority_seat:  r.Seat, // NO_SEAT for a dedicated authority or before the first observation
    players:         [SEATS]Player,
    chest:           [8]play.Stack,
    door_open:       bool,
    relic:           Relic,
    dwellers:        r.Pool(Dweller, 16),
    rocks:           r.Pool(Rock, 64),
    pickups:         r.Pool(Pickup, 48),
    director:        Director,
    depth:           u8 `replay:"range=1:2"`,
    won:             bool,
    dens_used:       u32,
    seed:            u32,
    clock:           u64,
    floors:          [2]Floor,
    lobby:           lobby.Lobby(SEATS),
}

Control :: struct {
    move: [2]i8 `replay:"range=-1:1"`,
}

Verb :: enum u8 {
    None,
    Take,
    Door,
    Drop,
    Grab,
    Throw,
    Heal,
    Revive,
    Carry,
    Set_Down,
    Lobby,
}

Action :: struct {
    verb:       Verb,
    index:      u16 `replay:"range=0:63"`,
    generation: u32,
    aim:        [2]f32 `replay:"range=-1:1"`,
    lobby:      lobby.Command,
}

Event_Kind :: enum u8 {
    None,
    Loot,
    Door,
    Thrown,
    Hit,
    Died,
    Revived,
    Respawned,
    Slain,
    Floor,
    Victory,
    Carry,
}

Event :: struct {
    contact:  view.Contact(2),
    kind:     Event_Kind,
    position: [2]f32,
    seat:     r.Seat, // NO_SEAT when no player caused or suffered it
    amount:   i32,
}

Floor :: struct {
    chest, door:   [2]f32,
    dens:          [2][2]f32,
    rift:          play.Aabb2,
    gems, torches: u16,
    waves, rests:  [MAX_WAVES]u16,
    wave_count:    u8,
}

FLOORS :: [2]Floor {
    {
        chest = {300, 180},
        door = {560, 180},
        dens = {{320, 40}, {320, 320}},
        rift = {min = {380, 60}, max = {430, 300}},
        gems = 3,
        torches = 2,
        waves = {0 = 2, 1 = 3},
        rests = {0 = 40, 1 = 40},
        wave_count = 2,
    },
    {
        chest = {200, 260},
        door = {90, 300},
        dens = {{500, 100}, {500, 300}},
        rift = {min = {280, 60}, max = {330, 300}},
        gems = 5,
        torches = 1,
        waves = {0 = 3, 1 = 4},
        rests = {0 = 100, 1 = 60},
        wave_count = 2,
    },
}

floor :: proc(depth: u8) -> Floor {
    floors := FLOORS
    return floors[clamp(int(depth) - 1, 0, 1)]
}

stack_limit :: proc(item: play.Item_Id) -> u16 {
    return item == GEM ? 99 : item == TORCH ? 5 : 0
}

world_floor :: proc(w: ^World) -> Floor {
    return w.floors[clamp(int(w.depth) - 1, 0, 1)]
}

initial :: proc(seed: u32 = 1337, floors: [2]Floor = FLOORS, staging: bool = false, dedicated: bool = false) -> World {
    w := World {
        authority_seat = r.NO_SEAT,
        depth          = 1,
        seed           = seed,
        floors         = floors,
        lobby          = lobby.initial(SEATS, automatic = dedicated, playing = !staging),
    }
    enter_floor(&w, .Initial)
    return w
}

// This game's other engine-free Replay instantiation. Model and Net_Event are
// generated beside the validators in replay_model.gen.odin; the Godot-facing
// ones are declared beside the main script in scripts/.
Checkpoint :: net.Checkpoint(World, Control, Action, SEATS)

model :: proc() -> Model {
    m := model_callbacks()
    m.authority = {
        id    = 1,
        apply = observe_authority,
    }
    return m
}

reset_player :: proc(w: ^World, seat: r.Seat, ctx: ^r.Step(Event)) {
    lobby.reset_member(&w.lobby, seat)
    player := &w.players[seat]
    spill(w, player)

    for stack in player.bag {
        if stack.item != 0 {
            r.abort(ctx)
            return
        }
    }

    // A fresh occupant is a different identity, unlike a reserved-seat rejoin.
    if w.relic.carrier == seat {
        w.relic.carrier = r.NO_SEAT
        w.relic.version += 1
    }

    player^ = {
        initialized = true,
        position    = {80 + f32(seat) * 22, 120},
        hp          = MAX_HP,
        stamina     = MAX_STAMINA,
    }
}

// A lobby command travels alone; every other verb names a gameplay action and
// carries no lobby command.
action_invariant :: proc(a: Action) -> bool {
    if a.verb == .Lobby {
        return a.index == 0 && a.generation == 0 && a.aim == ([2]f32{}) && lobby.command_valid(a.lobby)
    }

    return a.verb != .None && a.lobby == (lobby.Command{})
}

// The rules the field tags cannot state. The setup check runs first: the others
// index the floor table it validates.
world_invariant :: proc(w: World) -> bool {
    return setup_valid(w) && director_valid(w) && items_valid(w)
}

// The lobby's own rules, the authority observation and the floor definitions.
setup_valid :: proc(w: World) -> bool {
    if !lobby.valid(w.lobby) || (!w.authority_known && w.authority_seat != r.NO_SEAT) {
        return false
    }

    for def in w.floors {
        if !floor_valid(def) {
            return false
        }
    }

    return true
}

// The wave director follows the current floor's wave table.
director_valid :: proc(w: World) -> bool {
    def := w.floors[w.depth - 1]

    if w.director.wave > def.wave_count {
        return false
    }

    if w.director.wave == 0 {
        return w.director == (Director{}) && w.dwellers.count == 0
    }

    return w.director.remaining <= def.waves[w.director.wave - 1]
}

// Stacks hold known items within their limits, and every thrown rock has a
// shooter.
items_valid :: proc(w: World) -> bool {
    for player in w.players {
        for stack in player.bag {
            if !play.stack_valid(stack, stack_limit(stack.item)) {
                return false
            }
        }
    }

    for stack in w.chest {
        if stack.item != 0 && stack.item != GEM && stack.item != TORCH || !play.stack_valid(stack, 99) {
            return false
        }
    }

    rocks: r.Pool_Cursor

    for rock in r.pool_each(w.rocks, &rocks) {
        if rock.shooter == r.NO_SEAT {
            return false
        }
    }

    pickups: r.Pool_Cursor

    for pickup in r.pool_each(w.pickups, &pickups) {
        if !play.stack_valid(pickup.stack, stack_limit(pickup.stack.item)) {
            return false
        }
    }

    return true
}

// Definition values are captured with the world. Authored resources are decoded
// once before play; simulation never reads mutable Godot resources.
floor_valid :: proc(def: Floor) -> bool {
    if def.wave_count < 1 || def.wave_count > MAX_WAVES || def.gems > 99 || def.torches > 99 {
        return false
    }

    points := [4][2]f32{def.chest, def.door, def.dens[0], def.dens[1]}

    for point in points {
        if !definition_point_valid(point) {
            return false
        }
    }

    if !definition_point_valid(def.rift.min) ||
       !definition_point_valid(def.rift.max) ||
       def.rift.min[0] >= def.rift.max[0] ||
       def.rift.min[1] >= def.rift.max[1] {
        return false
    }

    for count, i in def.waves {
        if i >= int(def.wave_count) {
            if count != 0 || def.rests[i] != 0 {
                return false
            }
        } else if count > 255 {
            return false
        }
    }

    return true
}

definition_point_valid :: proc(point: [2]f32) -> bool {
    return(
        point[0] == point[0] &&
        point[1] == point[1] &&
        point[0] >= 0 &&
        point[0] <= 640 &&
        point[1] >= 0 &&
        point[1] <= 370 \
    )
}
