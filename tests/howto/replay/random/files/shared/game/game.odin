//gd:replay_model
package starter_game

import r "godot:replay"

SEATS :: 2
BAG_SIZE :: 9
SEED :: 2026 // the same seed gives the same draws in every game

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
    // The random generator. Its state is part of the World: it is sent to a
    // player who joins, and restored with everything else when ticks are
    // run again, so every machine draws the same numbers in the same order.
    rng:       r.Rng,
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
    return {positions = {220, 420}, coins = 1, pickup = pickup, level = level, rng = r.rng_make(SEED)}
}

step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)
    }
}

action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if !value.take ||
       seat not_in w.connected ||
       w.bags[seat] >= BAG_SIZE ||
       abs(w.positions[seat] - w.level.coin) > w.pickup.reach {
        return false
    }

    // The coin stays on the board, and each time it is taken it is worth
    // one, two or three: one draw, made after every check that can refuse.
    worth := 1 + u8(r.rng_next(&w.rng) % 3)
    w.bags[seat] = min(w.bags[seat] + worth, BAG_SIZE)
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat})
    return true
}

// An action is one request: the pickup.
action_invariant :: proc(a: Action) -> bool {
    return a.take
}

// The coin never leaves the board.
world_invariant :: proc(w: World) -> bool {
    return w.coins == 1
}
