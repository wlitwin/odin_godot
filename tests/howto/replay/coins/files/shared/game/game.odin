//gd:replay_model
package starter_game

// The rules of a small game: two players on a line, one coin that comes back
// three seconds after it is taken, and the first player with three coins
// wins. A player can also hand a coin to the other player.
//
// Nothing in this file touches Godot, the network or the clock. Replay runs
// these procedures on every machine, and runs them again with corrected
// inputs when a late message changes the past, so everything they depend on
// is in the World or in the inputs.

import r "godot:replay"

SEATS :: 2
REFILL_TICKS :: 180 // three seconds at 60 ticks a second
WIN_COINS :: 3

Pickup_Rules :: struct {
    reach: i32 `replay:"range=1:96"`,
}

DEFAULT_PICKUP :: Pickup_Rules {
    reach = 24,
}

// Where main.tscn places things, read once before the session opens
// (scripts/level.odin).
Level :: struct {
    coin: i32 `replay:"range=40:600"`, // the coin's x
}

// Everything the game remembers. Replay copies it, sends it and restores it.
// A `range` tag says which values a field may hold; the build writes the
// checks. `content` marks values that are fixed for a session and must be the
// same in every build that plays together.
World :: struct {
    positions: [SEATS]i32 `replay:"range=40:600"`,
    connected: r.Seats, // the seats that have a player right now
    coins:     u8 `replay:"range=0:1"`, // on the board
    bags:      [SEATS]u8 `replay:"range=0:3"`,
    refill:    u16 `replay:"range=0:180"`, // ticks until the coin is back; 0 while it is on the board
    winner:    r.Seat, // r.NO_SEAT until somebody has WIN_COINS
    pickup:    Pickup_Rules `replay:"content"`,
    level:     Level `replay:"content"`,
}

// What a player holds down. Sent every tick.
Control :: struct {
    move: i8 `replay:"range=-1:1"`,
}

// What a player asks for. Sent once. Exactly one field is set.
Action :: struct {
    take: bool, // take the coin from the board
    give: bool, // hand a coin from my bag to the other player
}

// Something that happened and should be shown: here, a pickup.
Event :: struct {
    seat: r.Seat,
}

// Tells pickups apart from other kinds of event.
PICKUP_KEY :: 1

initial :: proc(level: Level, pickup := DEFAULT_PICKUP) -> World {
    return {positions = {220, 420}, coins = 1, winner = r.NO_SEAT, pickup = pickup, level = level}
}

// Once per tick, for everyone at once. `joins` and `leaves` are the seats
// that came and went on this tick.
step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    // A player who leaves loses their coins; the coin on the board keeps
    // coming back, so the other player can still win.
    for seat in leaves {
        w.bags[seat] = 0
    }

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)
    }

    // A timer is a field that counts down. It reaches zero on the same tick
    // on every machine.
    if w.refill > 0 {
        w.refill -= 1

        if w.refill == 0 {
            w.coins = 1
        }
    }
}

// Once per request. Returning false refuses it and leaves the World as it
// was, so test everything before changing anything.
action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if seat not_in w.connected || w.winner != r.NO_SEAT {
        return false
    }

    if value.give {
        other := r.Seat(1) - seat // the other of the two seats

        if other not_in w.connected ||
           w.bags[seat] == 0 ||
           abs(w.positions[seat] - w.positions[other]) > w.pickup.reach {
            return false
        }

        w.bags[seat] -= 1
        coin_received(w, other)
        return true
    }

    if w.coins == 0 || abs(w.positions[seat] - w.level.coin) > w.pickup.reach {
        return false
    }

    w.coins = 0
    w.refill = REFILL_TICKS
    coin_received(w, seat)
    // For the view: a flash and a sound where the coin was.
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat})
    return true
}

// A coin lands in a bag, and may win the game.
coin_received :: proc(w: ^World, seat: r.Seat) {
    w.bags[seat] += 1

    if w.bags[seat] == WIN_COINS {
        w.winner = seat
    }
}

// Which requests make sense at all: one thing at a time.
action_invariant :: proc(a: Action) -> bool {
    return a.take != a.give
}

// What must always be true of a World, beyond the ranges: the coin is on the
// board exactly when no refill is counting down.
world_invariant :: proc(w: World) -> bool {
    return (w.coins == 1) == (w.refill == 0)
}
