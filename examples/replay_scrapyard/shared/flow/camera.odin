package scrapyard_flow

import r "godot:replay"
import game "../game"

Camera_Target :: struct {
    seat: r.Seat,
    generation: u32,
}

NO_CAMERA_TARGET :: Camera_Target {
    seat = r.NO_SEAT,
}

// Keep a living connected teammate until it becomes ineligible. Identity
// includes generation, so a reused seat never silently retains an old body.
camera_target :: proc(w: ^game.World, me: r.Seat, previous: Camera_Target) -> Camera_Target {
    if me == r.NO_SEAT || !w.players[me].in_yard {
        return NO_CAMERA_TARGET
    }

    local := w.players[me]
    home := Camera_Target{me, local.generation}

    if local.hp > 0 {
        return home
    }

    if previous.seat != r.NO_SEAT && previous.seat != me {
        p := w.players[previous.seat]

        if p.generation == previous.generation && p.connected && p.in_yard && p.hp > 0 {
            return previous
        }
    }

    for p, i in w.players {
        if r.Seat(i) != me && p.connected && p.in_yard && p.hp > 0 {
            return {r.Seat(i), p.generation}
        }
    }

    return home
}
