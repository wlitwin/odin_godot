//gd:replay_model
package hello_game

import r "godot:replay"
import play "godot:replay/play"

CAPACITY :: 32
SEATS :: 2
MAX_WALLS :: 8

Kind :: enum u8 {
    Player,
    Projectile,
}

Actor :: struct {
    body:  play.Body2,
    kind:  Kind,
    owner: u8 `replay:"range=0:1"`,
    life:  u32 `replay:"range=0:60"`,
}

// The arena as the scene lays it out: the script reads the Walls node's
// rectangles (walls.tscn) before the first tick. The values sit in the World
// because a step reads only the World, and they are its content identity, so
// two peers whose arenas differ refuse each other.
Level :: struct {
    walls:      [MAX_WALLS]play.Aabb2,
    wall_count: u8 `replay:"range=0:MAX_WALLS"`,
}

World :: struct {
    actors:  r.Pool(Actor, CAPACITY),
    players: [SEATS]r.Handle(Actor),
    fire:    [SEATS]play.Cooldown,
    shots:   u32,
    level:   Level `replay:"content"`,
}

Control :: struct {
    move: [2]i8 `replay:"range=-1:1"`,
    fire: bool,
}

Input :: struct {
    players: [SEATS]Control,
}

Event :: struct {
    position: [2]f32,
    player:   u8,
}

// Event key of a shot. Each player is its own event source and fires at most
// once per tick, so one key per source identifies the shot.
SHOT_KEY :: 1

Timeline :: r.Timeline(World, Input, Event)

initial :: proc(level: Level) -> World {
    w := World {
        level = level,
    }

    for i in 0 ..< 2 {
        w.players[i], _ = r.pool_insert(
            &w.actors,
            Actor{body = {position = {120 + f32(i) * 72, 180}, half_size = {8, 8}}, owner = u8(i)},
        )
    }

    return w
}

// One tick of the offline Timeline, which gives every seat's control at once.
timeline_step :: proc(w: ^World, input: Input, ctx: ^r.Step(Event)) {
    walls := w.level.walls[:w.level.wall_count]

    cursor: r.Pool_Cursor

    for actor, id in r.pool_each(&w.actors, &cursor) {
        if actor.kind != .Projectile {
            continue
        }

        actor.body.position[1] -= 4
        actor.life -= 1

        if actor.life == 0 {
            r.pool_remove(&w.actors, id)
        }
    }

    for control, i in input.players {
        actor, ok := r.pool_get(&w.actors, w.players[i])

        if !ok {
            continue
        }

        play.cooldown_tick(&w.fire[i])
        delta := [2]f32{f32(clamp(control.move[0], -1, 1)), f32(clamp(control.move[1], -1, 1))}

        if delta[0] != 0 && delta[1] != 0 {
            delta *= 0.70710678
        }

        play.move(&actor.body, delta * (160.0 / 60.0), walls)

        if control.fire && play.cooldown_ready(&w.fire[i]) {
            position := actor.body.position
            _, spawned := r.pool_insert(
                &w.actors,
                Actor{kind = .Projectile, owner = u8(i), life = 60, body = {position = position, half_size = {3, 6}}},
            )

            if spawned {
                w.shots += 1
                play.cooldown_arm(&w.fire[i], 12)
                r.emit(ctx, source = r.seat_source(r.Seat(i)), key = SHOT_KEY, value = Event{position, u8(i)})
            }
        }
    }
}
