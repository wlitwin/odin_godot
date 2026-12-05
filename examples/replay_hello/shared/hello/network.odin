package hello_game

import r "godot:replay"
import net "godot:replay/net"
import play "godot:replay/play"

Action :: struct {
    fire: bool,
}

// This game's other networked Replay instantiations. Model and Net_Event are
// generated beside the validators in replay_model.gen.odin.
Server :: net.Server(World, Control, Action, Event, SEATS)
Client :: net.Client(World, Control, Action, Event, SEATS)

step :: proc(w: ^World, controls: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    for seat in leaves {
        r.pool_remove(&w.actors, w.players[seat])
        w.players[seat] = {}
        w.fire[seat] = {}
    }

    for seat in joins {
        if _, exists := r.pool_get(&w.actors, w.players[seat]); !exists {
            w.players[seat], _ = r.pool_insert(
                &w.actors,
                Actor{body = {position = {120 + f32(seat) * 72, 180}, half_size = {8, 8}}, owner = u8(seat)},
            )
        }
    }

    timeline_step(w, Input{players = controls}, ctx)
}

action :: proc(w: ^World, seat: r.Seat, action: Action, ctx: ^r.Step(Event)) -> bool {
    actor, exists := r.pool_get(&w.actors, w.players[seat])

    if !exists || !action.fire || !play.cooldown_ready(&w.fire[seat]) {
        return false
    }

    position := actor.body.position
    _, spawned := r.pool_insert(
        &w.actors,
        Actor{kind = .Projectile, owner = u8(seat), life = 60, body = {position = position, half_size = {3, 6}}},
    )

    if !spawned {
        return false
    }

    w.shots += 1
    play.cooldown_arm(&w.fire[seat], 12)
    r.emit(ctx, source = r.seat_source(seat), key = SHOT_KEY, value = Event{position, u8(seat)})
    return true
}

// The only action is a shot.
action_invariant :: proc(a: Action) -> bool {
    return a.fire
}

// A live projectile has life left, and each player's handle names that
// player's own actor or nothing.
world_invariant :: proc(w: World) -> bool {
    cursor: r.Pool_Cursor

    for actor in r.pool_each(w.actors, &cursor) {
        if actor.kind == .Projectile && actor.life == 0 {
            return false
        }
    }

    world := w

    for id, i in w.players {
        if id.generation == 0 {
            continue
        }

        actor, ok := r.pool_get(&world.actors, id)

        if !ok || actor.kind != .Player || actor.owner != u8(i) {
            return false
        }
    }

    return true
}
