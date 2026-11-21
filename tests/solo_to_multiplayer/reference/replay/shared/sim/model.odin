package sim

import r "godot:replay"
import net "godot:replay/net"
import shop "../shop"

World :: struct {
    stock:             shop.Stock,
    bags:              [2]shop.Bag,
    connected, buyers: u8,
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

model :: proc() -> net.Model(World, u8, bool, u16, 2) {
    return {step = step, action = purchase, action_valid = proc(a: bool) -> bool {
            return a
        }, control_valid = proc(c: u8) -> bool {
            return c == 0
        }, hold = proc(c: u8) -> u8 {
            return c
        }, state_valid = valid}
}

step :: proc(w: ^World, _: [2]u8, joins, leaves: u64, _: ^r.Step(u16)) {
    w.connected = (w.connected | u8(joins)) & ~u8(leaves)
}

purchase :: proc(w: ^World, seat: u16, use: bool, ctx: ^r.Step(u16)) -> bool {
    if !use || seat < 1 || seat > u16(w.buyers) || w.connected & (1 << uint(seat - 1)) == 0 {
        return false
    }

    if !shop.buy(&w.stock, &w.bags[seat - 1]) {
        return false
    }

    r.emit(ctx, u64(seat), 1, seat)
    return true
}

valid :: proc(w: World) -> bool {
    if w.buyers < 1 || w.buyers > 2 || w.stock.price != 1 || w.connected >= (1 << uint(w.buyers)) {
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
