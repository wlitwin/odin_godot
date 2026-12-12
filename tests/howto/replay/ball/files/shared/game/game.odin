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

// The ball's place and speed are whole numbers of sixteenths of a pixel.
// Whole numbers add up to the same result on every machine, and sixteenths
// let the ball slow down a little at a time.
UNIT :: 16
WALL_LEFT :: 40 * UNIT
WALL_RIGHT :: 600 * UNIT
BALL_START :: 520 * UNIT
BALL_KICK :: 8 * UNIT // speed after a kick, each tick
BALL_DRAG :: 1 // speed lost each tick
BALL_REACH :: 20 // how near a player must be to kick, in pixels

Ball :: struct {
    at:    i32 `replay:"range=640:9600"`,
    speed: i32 `replay:"range=-128:128"`,
}

World :: struct {
    ball:      Ball,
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

Event :: struct {
    seat: r.Seat,
}

// Event key of a pickup. The taking seat is the event source, and one accepted
// action takes at most one coin.
PICKUP_KEY :: 1

initial :: proc(level: Level, pickup := DEFAULT_PICKUP) -> World {
    return {ball = {at = BALL_START}, positions = {220, 420}, coins = 1, pickup = pickup, level = level}
}

step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)
    }

    ball_step(w, inputs)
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
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat})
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

// Move the ball one tick: kicks, then the motion, the walls and the drag.
ball_step :: proc(w: ^World, inputs: [SEATS]Control) {
    ball := &w.ball

    // A player who walks into the ball kicks it the way they walk. Two players
    // who kick from both sides cancel out.
    kick: i32

    for seat in w.connected {
        offset := ball.at / UNIT - w.positions[seat]
        move := i32(inputs[seat].move)

        if move != 0 && abs(offset) <= BALL_REACH && offset * move >= 0 {
            kick += move
        }
    }

    if kick != 0 {
        ball.speed = kick * BALL_KICK
    }

    ball.at += ball.speed

    // A wall sends the ball back by as much as it went past.
    if ball.at > WALL_RIGHT {
        ball.at = 2 * WALL_RIGHT - ball.at
        ball.speed = -ball.speed
    } else if ball.at < WALL_LEFT {
        ball.at = 2 * WALL_LEFT - ball.at
        ball.speed = -ball.speed
    }

    // Drag takes the same speed away each tick until the ball rests.
    if ball.speed > 0 {
        ball.speed -= BALL_DRAG
    } else if ball.speed < 0 {
        ball.speed += BALL_DRAG
    }
}
