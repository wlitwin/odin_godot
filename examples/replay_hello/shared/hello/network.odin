package hello_game

import r "godot:replay"
import net "godot:replay/net"
import p "godot:replay/play"

Action :: struct {
    fire: bool,
}

// This game's networked Replay instantiations.
Model :: net.Model(World, Controls, Action, Event, 2)
Server :: net.Server(World, Controls, Action, Event, 2)
Client :: net.Client(World, Controls, Action, Event, 2)
Net_Event :: net.Net_Event(Event)

network_model :: proc() -> Model {
    return {
        step = network_step,
        action = network_action,
        control_valid = network_controls_valid,
        action_valid = network_action_valid,
        state_valid = network_state_valid,
        hold = network_hold,
    }
}

network_step :: proc(w: ^World, controls: [2]Controls, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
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

    step(w, Input{players = controls}, ctx)
}

network_action :: proc(w: ^World, seat: r.Seat, action: Action, ctx: ^r.Step(Event)) -> bool {
    actor, exists := r.pool_get(&w.actors, w.players[seat])

    if !exists || !action.fire || !p.cooldown_ready(&w.fire[seat]) {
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
    p.cooldown_arm(&w.fire[seat], 12)
    r.emit(ctx, source = r.seat_source(seat), key = SHOT_KEY, value = Event{position, u8(seat)})
    return true
}

network_controls_valid :: proc(control: Controls) -> bool {
    return control.move[0] >= -1 && control.move[0] <= 1 && control.move[1] >= -1 && control.move[1] <= 1
}

network_action_valid :: proc(action: Action) -> bool {
    return action.fire
}

network_hold :: proc(control: Controls) -> Controls {
    return control
}

network_state_valid :: proc(w: World) -> bool {
    count := u32(0)

    cursor: r.Pool_Cursor

    for actor, id in r.pool_each(w.actors, &cursor) {
        count += 1

        if actor.owner >= 2 || id.generation == 0 {
            return false
        }

        if actor.kind == .Projectile && (actor.life == 0 || actor.life > 60) {
            return false
        }
    }

    if count != w.actors.count {
        return false
    }

    for id, i in w.players {
        if id.generation == 0 {
            continue
        }

        world := w
        actor, ok := r.pool_get(&world.actors, id)

        if !ok || actor.kind != .Player || actor.owner != u8(i) {
            return false
        }
    }

    return true
}
