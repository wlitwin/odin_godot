package loot

// A complete gameplay model with no engine, the first example of the Replay tutorial.
// Two players contest one chest and fire short-lived projectiles. Every mutable
// gameplay value, including allocation and RNG, is inside World.
import r "godot:replay"

Kind :: enum u8 {
    Chest,
    Projectile,
}

Entity :: struct {
    kind:  Kind,
    x:     i32,
    items: u32,
    ttl:   u16,
}

Player :: struct {
    x:   i32,
    bag: u32,
}

World :: struct {
    players:  [2]Player,
    entities: r.Pool(Entity, 16),
    chest:    r.Handle(Entity),
    rng:      r.Rng,
}

Controls :: struct {
    move: i8,
    take: bool,
    fire: bool,
    seq:  u32,
}

// Fixed seat order defines conflict resolution for this example. A network
// driver must authenticate and assemble this batch; it is not a packet format.
Input :: struct {
    players: [2]Controls,
}

Event_Kind :: enum u8 {
    Item_Taken,
    Fired,
}

Event :: struct {
    kind:   Event_Kind,
    player: u8,
    x:      i32,
    amount: u32,
}

Timeline :: r.Timeline(World, Input, Event)

// One input sequence number can cause several effects in a tick. Event keys pack
// the sequence number above the effect slot, so each effect has its own identity.
Effect_Slot :: enum u64 {
    Take = 1,
    Fire = 2,
}

effect_key :: proc(seq: u32, slot: Effect_Slot) -> u64 {
    return u64(seq) << 8 | u64(slot)
}

initial :: proc() -> World {
    w := World {
        players = {{x = -1}, {x = 1}},
        rng     = r.rng_make(1337),
    }
    w.chest, _ = r.pool_insert(&w.entities, Entity{kind = .Chest, items = 5})
    return w
}

step :: proc(w: ^World, input: Input, ctx: ^r.Step(Event)) {
    // Stable slot order; spawning happens after the lifetime pass.
    cursor: r.Pool_Cursor

    for entity, id in r.pool_each(&w.entities, &cursor) {
        if entity.kind != .Projectile {
            continue
        }

        entity.ttl -= 1

        if entity.ttl == 0 {
            r.pool_remove(&w.entities, id)
        }
    }

    for control, i in input.players {
        p := &w.players[i]
        p.x += i32(clamp(control.move, -1, 1))

        if control.take {
            if chest, found := r.pool_get(&w.entities, w.chest); found && abs(p.x - chest.x) <= 2 {
                amount := chest.items
                p.bag += amount
                r.pool_remove(&w.entities, w.chest)
                r.emit(
                    ctx,
                    source = r.seat_source(r.Seat(i)),
                    key = effect_key(control.seq, .Take),
                    value = Event{.Item_Taken, u8(i), p.x, amount},
                )
            }
        }

        if control.fire {
            ttl := u16(2 + r.rng_next(&w.rng) % 3)

            if _, spawned := r.pool_insert(&w.entities, Entity{kind = .Projectile, x = p.x, ttl = ttl}); spawned {
                r.emit(
                    ctx,
                    source = r.seat_source(r.Seat(i)),
                    key = effect_key(control.seq, .Fire),
                    value = Event{.Fired, u8(i), p.x, 1},
                )
            }
        }
    }
}
