package play_sim

// play/sim/mover is momentum-based 2D movement, predicted: velocity approaches the
// target instead of snapping to it, and the whole flight is resimulated.
//
// Inertia makes remote movement easier to predict (see docs/kit/timelines.md). An
// avatar that cannot stop instantly diverges slowly from its held-input
// extrapolation, so a remote stop reads as slowing a beat late instead of a
// pull-back. Setting `accel = 1` collapses the approach to an exact snap
// (vx += (t - vx) * 1 is the same as vx = t) for games that want twitch movement.
//
// Intent comes through fields: the entity's own tick (which has the input) writes
// tx and ty, the velocity it wants, every tick, and the block tick integrates after
// it. Intent is recomputed from the inputs each tick, so replays regenerate it, and
// tx and ty are left untagged on purpose.
//
//   Kicker :: struct {
//       ...
//       run: psim.Mover, // x/y/vx/vy join the predict set through the embed
//   }
//
//   @(gd_tick = "contested")
//   kicker_tick :: proc(self: ^Kicker, input: Kicker_Input) {
//       dir := normalized({f32(input.move[0]), f32(input.move[1])})
//       self.run.tx = dir.x * RUN_SPEED
//       self.run.ty = dir.y * RUN_SPEED
//   }
//
// The configuration (accel, bounds) is not state: they are plain untagged fields,
// set at spawn on every peer (the census hook runs before the first tick) and never
// on the wire. Collision richer than a bounds clamp (pushouts, slides) stays in the
// game, inside its own tick or world pass.

Mover :: struct {
    x, y:                       f32 `gd:"predict,interp"`,
    vx, vy:                     f32 `gd:"predict"`,

    // Intent: the wielder's tick writes the velocity it wants, every tick.
    tx, ty:                     f32,

    // Configuration, not state: the same numbers on every peer, set at spawn.
    accel:                      f32, // approach per tick (1 = snap)
    min_x, min_y, max_x, max_y: f32, // position clamp
}

// mover_arm sets the configuration, once per peer at spawn (the census hook runs
// before the first tick). It does for the simulation lane what play.gun_equip and
// health_arm do for the network lane: one call names every configuration field, so a
// game cannot silently leave a bound at zero (a desync caused by different numbers on
// different peers: an omitted max_y clamps movement to the origin on the peer that
// forgot it). The configuration never rides the wire, so the same arguments must
// reach this call on every peer: pass constants, or values derived identically
// everywhere (such as the arena size).
mover_arm :: proc(m: ^Mover, accel: f32, min_x, min_y, max_x, max_y: f32) {
    m.accel = accel
    m.min_x = min_x
    m.min_y = min_y
    m.max_x = max_x
    m.max_y = max_y
}

// The block tick approaches the intent, integrates and clamps. It takes no input:
// the input already became tx and ty in the wielder's tick.
@(gd_tick)
mover_tick :: proc(m: ^Mover) {
    m.vx += (m.tx - m.vx) * m.accel
    m.vy += (m.ty - m.vy) * m.accel
    m.x = clamp(m.x + m.vx, m.min_x, m.max_x)
    m.y = clamp(m.y + m.vy, m.min_y, m.max_y)
}
