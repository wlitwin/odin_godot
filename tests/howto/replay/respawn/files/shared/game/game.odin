//gd:replay_model
package starter_game

import r "godot:replay"

SEATS :: 2
REFILL_TICKS :: 180 // a taken coin comes back after three seconds, at 60 ticks a second
BAG_SIZE :: 9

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
    bags:      [SEATS]u8 `replay:"range=0:9"`,
    // Ticks until the taken coin comes back; 0 while the coin is on the board.
    refill:    u16 `replay:"range=0:180"`,
    pickup:    Pickup_Rules `replay:"content"`,
    level:     Level `replay:"content"`,
}

Control :: struct {
    move: i8 `replay:"range=-1:1"`,
}

Action :: struct {
    take: bool,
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

    // Count the timer down. `step` runs once per tick on every machine that
    // simulates, so the coin comes back on the same tick everywhere.
    if w.refill > 0 {
        w.refill -= 1

        if w.refill == 0 {
            w.coins = 1
        }
    }
}

action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if !value.take ||
       seat not_in w.connected ||
       w.coins == 0 ||
       w.bags[seat] >= BAG_SIZE ||
       abs(w.positions[seat] - w.level.coin) > w.pickup.reach {
        return false
    }

    w.coins -= 1
    w.bags[seat] += 1
    w.refill = REFILL_TICKS
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat})
    return true
}

// An action is one request: the pickup.
action_invariant :: proc(a: Action) -> bool {
    return a.take
}

// The coin is on the board exactly when no refill is counting down.
world_invariant :: proc(w: World) -> bool {
    return (w.coins == 1) == (w.refill == 0)
}
