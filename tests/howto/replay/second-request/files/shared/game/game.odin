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

// One request. Exactly one of the fields is set (action_invariant).
Action :: struct {
    take: bool, // take the coin from the board
    give: bool, // hand a coin from my bag to the other player
}

Event :: struct {
    seat: r.Seat,
}

// Event key of a pickup. The taking seat is the event source, and one accepted
// action takes at most one coin.
PICKUP_KEY :: 1

initial :: proc(level: Level, pickup := DEFAULT_PICKUP) -> World {
    return {positions = {220, 420}, coins = 1, pickup = pickup, level = level}
}

step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)
    }
}

action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if value.give {
        // The other of the two seats.
        other := r.Seat(1) - seat

        if seat not_in w.connected ||
           other not_in w.connected ||
           w.bags[seat] == 0 ||
           abs(w.positions[seat] - w.positions[other]) > w.pickup.reach {
            return false
        }

        w.bags[seat] -= 1
        w.bags[other] += 1
        return true
    }

    if !value.take ||
       seat not_in w.connected ||
       w.coins == 0 ||
       abs(w.positions[seat] - w.level.coin) > w.pickup.reach {
        return false
    }

    w.coins -= 1
    w.bags[seat] += 1
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat})
    return true
}

// An action is one request: the pickup or the hand-over, never both and
// never neither.
action_invariant :: proc(a: Action) -> bool {
    return a.take != a.give
}

// The one coin is either on the board or in one bag.
world_invariant :: proc(w: World) -> bool {
    total := u32(w.coins)

    for bag in w.bags {
        total += u32(bag)
    }

    return total == 1
}
