//gd:replay_model
package starter_game

import r "godot:replay"

SEATS :: 2
BULLETS :: 8 // how many bullets can fly at once
BULLET_SPEED :: 9 // pixels a bullet moves in one tick
RELOAD_TICKS :: 30 // half a second between a player's shots
HIT_REACH :: 12 // a bullet hits a player this close to it; more than half BULLET_SPEED, so none slips past
MOST_HITS :: 9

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

// A bullet in flight.
Bullet :: struct {
    x:    i32 `replay:"range=40:600"`,
    way:  i8 `replay:"range=-1:1"`, // -1 flies left, 1 flies right
    from: r.Seat, // who fired it; it does not hit them
}

World :: struct {
    positions: [SEATS]i32 `replay:"range=40:600"`,
    facing:    [SEATS]i8 `replay:"range=-1:1"`, // the way each player last moved
    reload:    [SEATS]u8 `replay:"range=0:30"`, // ticks until each player may fire again
    hits:      [SEATS]u8 `replay:"range=0:9"`, // how often each player has been hit
    bullets:   r.Pool(Bullet, BULLETS),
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
    fire: bool, // fire a bullet the way I face
}

Event :: struct {
    seat: r.Seat,
}

// Event key of a pickup. The taking seat is the event source, and one accepted
// action takes at most one coin.
PICKUP_KEY :: 1

initial :: proc(level: Level, pickup := DEFAULT_PICKUP) -> World {
    // The two players start facing each other.
    return {positions = {220, 420}, facing = {1, -1}, coins = 1, pickup = pickup, level = level}
}

step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)

        if inputs[seat].move != 0 {
            w.facing[seat] = inputs[seat].move
        }

        if w.reload[seat] > 0 {
            w.reload[seat] -= 1
        }
    }

    // Move every bullet one step. A bullet that leaves the room or reaches a
    // player other than its shooter is removed; the player's hits go up.
    cursor: r.Pool_Cursor

    for bullet, id in r.pool_each(&w.bullets, &cursor) {
        next := bullet.x + i32(bullet.way) * BULLET_SPEED

        if next < 40 || next > 600 {
            r.pool_remove(&w.bullets, id)
            continue
        }

        bullet.x = next

        for seat in w.connected {
            if seat == bullet.from || abs(w.positions[seat] - next) > HIT_REACH {
                continue
            }

            w.hits[seat] = min(w.hits[seat] + 1, MOST_HITS)
            r.pool_remove(&w.bullets, id)
            break
        }
    }
}

action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if value.fire {
        if seat not_in w.connected || w.reload[seat] > 0 {
            return false
        }

        // A full pool refuses the shot, and then no reload time starts.
        bullet := Bullet {
            x    = w.positions[seat],
            way  = w.facing[seat],
            from = seat,
        }

        if _, fired := r.pool_insert(&w.bullets, bullet); !fired {
            return false
        }

        w.reload[seat] = RELOAD_TICKS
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

// An action is one request: the pickup or a shot, never both and never
// neither.
action_invariant :: proc(a: Action) -> bool {
    return a.take != a.fire
}

// The one coin is either on the board or in one bag.
world_invariant :: proc(w: World) -> bool {
    total := u32(w.coins)

    for bag in w.bags {
        total += u32(bag)
    }

    return total == 1
}
