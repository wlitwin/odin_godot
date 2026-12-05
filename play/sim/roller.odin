package play_sim

// play/sim/roller is a rolling body that several players contest (see
// docs/kit/timelines.md). A ball (a crate, a puck) integrates its own flight, so
// every peer's prediction between batches is good: friction, a hard speed ceiling
// and walls that absorb energy are all inside the simulation, where every screen
// clamps identically.
//
//   Ball :: struct {
//       ...
//       roll: psim.Roller, // x/y/vx/vy join the predict set through the embed
//   }
//
// The entity's own tick runs before the block's, which divides the work naturally:
// the entity reads the last tick's settled pose (a Roller crossing lands exactly on
// the clamped wall for one tick, so comparing against the bound detects it), decides
// consequences (goals, resets, freezes) and writes velocity when it must (a freeze
// writes 0, and the block then integrates nothing). Impulses (kicks, spikes,
// contact nudges) stay in the game: world passes and commands write vx and vy
// directly.
//
// The configuration is not state: it is plain untagged fields, set at spawn on every
// peer (the census hook runs before the first tick) and never on the wire.

import "core:math"

Roller :: struct {
    x, y:                       f32 `gd:"predict,interp"`,
    vx, vy:                     f32 `gd:"predict"`,

    // Configuration, not state: the same numbers on every peer, set at spawn.
    friction:                   f32, // velocity retained per tick (the body integrates its own flight)
    max_speed:                  f32, // hard per-tick ceiling (clamped in the tick, identically on every peer)
    bounce:                     f32, // wall restitution; walls absorb energy, so a
    // kicked ball does not bounce back at full
    // speed into the foot that kicked it
    min_x, min_y, max_x, max_y: f32, // the walls
}

// roller_arm sets the configuration, once per peer at spawn (the census hook runs
// before the first tick). One call names every configuration field, so a game cannot
// silently leave friction, the ceiling or a wall at zero. Different numbers on
// different peers are the desync a contested body punishes hardest (a ball with
// friction 0 on one screen never slows, and every batch reconciles). The
// configuration never rides the wire: the same arguments must reach this call on
// every peer.
roller_arm :: proc(r: ^Roller, friction, max_speed, bounce: f32, min_x, min_y, max_x, max_y: f32) {
    r.friction = friction
    r.max_speed = max_speed
    r.bounce = bounce
    r.min_x = min_x
    r.min_y = min_y
    r.max_x = max_x
    r.max_y = max_y
}

// The block tick applies friction, the speed cap, integration and wall bounce. It
// takes no input and simulates itself: nobody drives a rolling body, they apply an
// impulse and the simulation does the rest.
@(gd_tick)
roller_tick :: proc(r: ^Roller) {
    r.vx *= r.friction
    r.vy *= r.friction
    sp2 := r.vx * r.vx + r.vy * r.vy

    if sp2 > r.max_speed * r.max_speed {
        s := r.max_speed / math.sqrt(sp2)
        r.vx *= s
        r.vy *= s
    }

    r.x += r.vx
    r.y += r.vy

    if r.x <= r.min_x {
        r.x = r.min_x
        r.vx = -r.vx * r.bounce
    }

    if r.x >= r.max_x {
        r.x = r.max_x
        r.vx = -r.vx * r.bounce
    }

    if r.y <= r.min_y {
        r.y = r.min_y
        r.vy = -r.vy * r.bounce
    }

    if r.y >= r.max_y {
        r.y = r.max_y
        r.vy = -r.vy * r.bounce
    }
}
