package sim

import r "godot:replay"
import net "godot:replay/net"
import shop "../shop"

World :: struct {
    stock:     shop.Stock,
    bags:      [2]shop.Bag,
    connected: r.Seats,
    buyers:    u8,
}

initial :: proc(solo: bool) -> World {
    w := World {
        stock = {remaining = 1, price = 1},
        buyers = solo ? 1 : 2,
    }

    for i in 0 ..< int(w.buyers) {
        w.bags[i].gems = 1
    }

    return w
}

model :: proc() -> net.Model(World, u8, bool, r.Seat, 2) {
    return {step = step, action = purchase, action_valid = proc(a: bool) -> bool {
            return a
        }, control_valid = proc(c: u8) -> bool {
            return c == 0
        }, hold = proc(c: u8) -> u8 {
            return c
        }, state_valid = valid}
}

step :: proc(w: ^World, _: [2]u8, joins, leaves: r.Seats, _: ^r.Step(r.Seat)) {
    w.connected += joins
    w.connected -= leaves
}

// Event key of a sale. The buying seat is the event source, and one accepted
// request sells at most one torch.
SALE_KEY :: 1

purchase :: proc(w: ^World, seat: r.Seat, use: bool, ctx: ^r.Step(r.Seat)) -> bool {
    if !use || seat not_in w.connected {
        return false
    }

    if !shop.buy(&w.stock, &w.bags[seat]) {
        return false
    }

    r.emit(ctx, source = r.seat_source(seat), key = SALE_KEY, value = seat)
    return true
}

valid :: proc(w: World) -> bool {
    if w.buyers < 1 || w.buyers > 2 || w.stock.price != 1 || w.connected - r.seats_below(int(w.buyers)) != {} {
        return false
    }

    total := int(w.stock.remaining)

    for bag, i in w.bags {
        if int(bag.torches) + int(bag.gems) != int(i < int(w.buyers)) {
            return false
        }

        total += int(bag.torches)
    }

    return total == 1
}
