package kit_combat

// trail is an authority-side record of where something was a moment ago, indexed by
// tick. It is for state the session does not stream: a recall ability rewinding its
// owner, a death recap pointing backward, a host-only value with no wire presence.
// For lag-compensated hitscan against streamed bodies, use ksess.session_rewound
// instead: the session keeps every streamed body's history itself (other clients'
// inbound streams and the host's own shipped ones) and winds them back by the round
// trip plus the interpolation delay for the duration of the judgement. A per-tick
// trail_note record that a game writes by hand does the same job less well.
//
//   Mob_Brain :: struct { hist: kcombat.Trail(30), ... }  // 30 ticks of history
//   kcombat.trail_note(&m.brain.hist, tick, m.x, m.y)     // top of the host tick
//   if at, ok := kcombat.trail_read(&m.brain.hist, tick - rewind) { ... }
//
// This local history belongs to kit/combat alongside lag compensation. Each slot
// stores the tick that wrote it, so a slot that was never written or has been
// overwritten reads ok=false instead of a sentinel value; a target younger than the
// window is tested live by the caller's choice, not by accident. It is pure and off
// the wire: history is derived state and must never replicate.

Trail :: struct($N: int) {
    at:   [N][2]f32,
    tick: [N]u64, // which tick wrote each slot (0 = never — tick 0 predates any note)
}

// trail_note records the value; the owner of the data calls it once per tick.
trail_note :: proc "contextless" (t: ^Trail($N), tick: u64, x, y: f32) {
    i := int(tick % u64(N))
    t.at[i] = {x, y}
    t.tick[i] = tick
}

// trail_read returns the value at `tick`, if the record still holds it. ok=false
// for a tick that was never written or has already been overwritten by the ring.
trail_read :: proc "contextless" (t: ^Trail($N), tick: u64) -> (at: [2]f32, ok: bool) {
    i := int(tick % u64(N))
    return t.at[i], t.tick[i] == tick && tick != 0
}
