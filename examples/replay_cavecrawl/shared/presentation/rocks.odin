package cave_presentation

import r "godot:replay"
import view "godot:replay/view"
import play "godot:replay/play"

// Reads either the base world or the owner profile's embedded world. Clip only
// the visual preview against currently visible bodies; never apply a hit here.
rock_position :: proc(w: ^$World, index: int, fraction, body_radius: f32) -> [2]f32 {
    if index < 0 || index >= len(w.rocks.alive) || !w.rocks.alive[index] {
        return {}
    }

    rock := w.rocks.values[index]
    stop := f32(1)
    to := rock.position + rock.velocity

    for player, i in w.players {
        if !player.connected || player.hp <= 0 || r.Seat(i) == rock.shooter {
            continue
        }

        if at, hit := play.segment_circle(rock.position, to, player.position, body_radius); hit {
            stop = min(stop, at)
        }
    }

    cursor: r.Pool_Cursor

    for dweller in r.pool_each(w.dwellers, &cursor) {
        if at, hit := play.segment_circle(rock.position, to, dweller.position, body_radius); hit {
            stop = min(stop, at)
        }
    }

    position, ok := view.linear_preview2(rock.position, rock.velocity, fraction, stop)
    return ok ? position : rock.position
}
