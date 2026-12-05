package play

// play/telegraph is a wind-up that lands: the "get out of the circle" pattern. The
// host starts a countdown that every screen can watch grow (a warning ring, a
// charging beam, a shockwave shadow). When it expires the payload lands: on the host
// as simulation and on every peer as an eruption cue, all driven by the same
// replicated ticks.
//
//   Mob :: struct { ... tele: play.Telegraph, ... }
//
// Like play.Health, a telegraph composes no command: it is driven by the host (an AI
// wind-up, a trap arming) and is never a client request, so nothing is added to the
// command table. What it provides is state. `left` and `wind` both replicate, so
// every peer computes the exact growth fraction even when the wind-up length
// varies (an enraged boss winding up in half the time). If presentation hardcoded
// the nominal wind-up, that ring would look half-grown from the start; replicating
// the denominator avoids this.
//
// The landing is the game's generated edge hook on `left`. Declare it on the
// embedding entity and ask telegraph_landed whether this change is the landing (it
// handles cancellation; the first value a late joiner sees sets the baseline
// without calling the hook, so there is no phantom landing):
//
//   mob_tele_left_edge :: proc(g: ^Game, self: ^Mob, old, new: u16) {
//       if play.telegraph_landed(&self.tele, old, new) { erupt(g, self) }
//   }
//
// The game keeps the geometry and the payload. A ring, a line or a cone, and what the
// landing does (an area attack, a projectile barrage, a door slamming), belong to
// the game; the block owns only the clock, its broadcast and the landing test.
// Holding the boss still while it winds up is your brain's policy around
// telegraph_active.

Telegraph :: struct {
    left: u16 `gd:"replicate"`, // ticks until it lands (0 = idle); every screen's countdown
    wind: u16 `gd:"replicate"`, // the full wind-up this telegraph started with (the denominator of frac)
}

// telegraph_start runs on the host and begins a wind-up of `wind` ticks. Every screen
// sees it grow from zero (frac uses this start's own wind, so a shortened wind-up
// still reads 0 to 1).
telegraph_start :: proc(t: ^Telegraph, wind: u16) {
    t.wind = wind
    t.left = wind
}

// telegraph_tick runs on the host once per network tick while active and counts down.
// It returns true exactly on the landing tick; run the payload (the area attack, the
// barrage) there. It does nothing when idle.
telegraph_tick :: proc(t: ^Telegraph) -> (landed: bool) {
    if t.left == 0 {
        return false
    }

    t.left -= 1
    return t.left == 0
}

// telegraph_cancel runs on the host and aborts a wind-up (the boss died, the trap was
// disarmed). It also zeroes `wind`, which keeps telegraph_landed false on every peer:
// a cancel must never look like a landing.
telegraph_cancel :: proc(t: ^Telegraph) {
    t.left = 0
    t.wind = 0
}

// telegraph_active and telegraph_frac are the presentation reads: whether it is
// winding up, and how far (0 at the start, 1 as it lands). Drive the ring's scale
// from frac and its visibility from active.
telegraph_active :: proc "contextless" (t: ^Telegraph) -> bool {
    return t.left > 0
}

telegraph_frac :: proc "contextless" (t: ^Telegraph) -> f32 {
    return t.wind > 0 ? 1 - f32(t.left) / f32(t.wind) : 0
}

// telegraph_landed is the landing test for the game's `<entity>_tele_left_edge` hook:
// did this network change land the wind-up? Cancellation is handled here:
// telegraph_cancel zeroes `wind` in the same host mutation, so the change that drops
// `left` to 0 arrives with `wind` already 0 and returns false, while a real landing
// arrives with the wind still set. The first value a peer sees sets the baseline
// without calling the hook, so a late joiner who never saw the wind-up gets no
// phantom eruption.
telegraph_landed :: proc "contextless" (t: ^Telegraph, old_left, new_left: u16) -> bool {
    return old_left > 0 && new_left == 0 && t.wind > 0
}
