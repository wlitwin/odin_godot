package starter_game

import r "godot:replay"
import net "godot:replay/net"
import schema "godot:replay/schema"

SEATS :: 2
CONTENT :: u64(0x52504c5354415254)

Pickup_Rules :: struct {
    reach: i32,
}

DEFAULT_PICKUP :: Pickup_Rules {
    reach = 24,
}

pickup_valid :: proc(rules: Pickup_Rules) -> bool {
    return rules.reach >= 1 && rules.reach <= 96
}

content :: proc(rules: Pickup_Rules) -> u64 {
    value := u32(rules.reach)
    bytes := [4]u8{u8(value), u8(value >> 8), u8(value >> 16), u8(value >> 24)}
    return schema.digest(bytes[:], CONTENT)
}

World :: struct {
    positions: [SEATS]i32,
    connected: r.Seats,
    coins:     u8,
    bags:      [SEATS]u8,
    pickup:    Pickup_Rules,
}

Control :: struct {
    move: i8,
}

Action :: struct {
    take: bool,
}

Event :: struct {
    seat: r.Seat,
}

// This game's Replay instantiations. The Godot-facing ones live in scripts/.
Model :: net.Model(World, Control, Action, Event, SEATS)
Net_Event :: net.Net_Event(Event)

// Event key of a pickup. The taking seat is the event source, and one accepted
// action takes at most one coin.
PICKUP_KEY :: 1

initial :: proc(pickup := DEFAULT_PICKUP) -> World {
    return {positions = {220, 420}, coins = 1, pickup = pickup}
}

model :: proc() -> Model {
    return {
        step = step,
        action = action,
        state_valid = state_valid,
        control_valid = control_valid,
        action_valid = action_valid,
        hold = hold,
    }
}

step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)
    }
}

action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if !value.take || seat not_in w.connected || w.coins == 0 || abs(w.positions[seat] - 320) > w.pickup.reach {
        return false
    }

    w.coins -= 1
    w.bags[seat] += 1
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat})
    return true
}

control_valid :: proc(c: Control) -> bool {
    return c.move >= -1 && c.move <= 1
}

action_valid :: proc(a: Action) -> bool {
    return a.take
}

hold :: proc(c: Control) -> Control {
    return c
}

state_valid :: proc(w: World) -> bool {
    if w.connected - r.seats_below(SEATS) != {} || w.coins > 1 || !pickup_valid(w.pickup) {
        return false
    }

    total := u32(w.coins)

    for p, i in w.positions {
        if p < 40 || p > 600 || w.bags[i] > 1 {
            return false
        }

        total += u32(w.bags[i])
    }

    return total == 1
}
