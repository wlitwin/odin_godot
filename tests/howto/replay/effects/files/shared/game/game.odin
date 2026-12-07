//gd:replay_model
package starter_game

import r "godot:replay"

SEATS :: 2

Pickup_Rules :: struct {
    reach: i32 `replay:"range=1:96"`,
}

DEFAULT_PICKUP :: Pickup_Rules {
    reach = 24,
}

// Where main.tscn places things. The script reads the Coin node's position
// before the Session opens (scripts/level.odin), so the scene is the only place
// it is written.
Level :: struct {
    coin: i32 `replay:"range=40:600"`, // the coin's x
}

World :: struct {
    positions: [SEATS]i32 `replay:"range=40:600"`,
    connected: r.Seats,
    coins:     u8 `replay:"range=0:1"`,
    bags:      [SEATS]u8 `replay:"range=0:1"`,
    pickup:    Pickup_Rules `replay:"content"`,
    level:     Level `replay:"content"`,
}

Control :: struct {
    move: i8 `replay:"range=-1:1"`,
}

Action :: struct {
    take: bool,
}

// What an event reports. The script chooses what to show for each kind.
Event_Kind :: enum u8 {
    Pickup,
    Bump,
}

Event :: struct {
    seat: r.Seat,
    kind: Event_Kind,
}

// Event key of a pickup. The taking seat is the event source, and one accepted
// action takes at most one coin.
PICKUP_KEY :: 1
// Event key of a bump. A seat reaches a wall at most once in a tick.
BUMP_KEY :: 2
WALL_LEFT :: 40
WALL_RIGHT :: 600

initial :: proc(level: Level, pickup := DEFAULT_PICKUP) -> World {
    return {positions = {220, 420}, coins = 1, pickup = pickup, level = level}
}

step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    for seat in w.connected {
        before := w.positions[seat]
        after := clamp(before + i32(inputs[seat].move) * 3, WALL_LEFT, WALL_RIGHT)
        w.positions[seat] = after

        // Report the tick a player reaches a wall, not every tick they lean
        // on it: an event per tick would be sixty sounds a second.
        if after != before && (after == WALL_LEFT || after == WALL_RIGHT) {
            r.emit(ctx, source = r.seat_source(seat), key = BUMP_KEY, value = Event{seat, .Bump})
        }
    }
}

action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if !value.take ||
       seat not_in w.connected ||
       w.coins == 0 ||
       abs(w.positions[seat] - w.level.coin) > w.pickup.reach {
        return false
    }

    w.coins -= 1
    w.bags[seat] += 1
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat, .Pickup})
    return true
}

// An action is one request: the pickup.
action_invariant :: proc(a: Action) -> bool {
    return a.take
}

// The one coin is either on the board or in one bag.
world_invariant :: proc(w: World) -> bool {
    total := u32(w.coins)

    for bag in w.bags {
        total += u32(bag)
    }

    return total == 1
}
