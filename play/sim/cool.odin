package play_sim

// play/sim/cool is the predicted cooldown: the simulation-lane counterpart of
// play.Pace.
//
// It has the same three procedures (due, arm, ready) but uses the simulation's
// clock. play.Pace stores a deadline against a clock you pass in (host scratch,
// never on the wire). Cool stores the ticks left and counts them down inside the
// simulation: its block tick decrements on the server, on your predicting screen
// and in every replay, identically. Embed a field and the cadence answers the click
// at any latency, for example a revolver's fan, a kick's recovery or a dash's
// recharge:
//
//   Gunner :: struct {
//       ...
//       fire: psim.Cool, // fire.left joins the predict set through the embed
//   }
//
//   // in the entity's @(gd_tick):
//   if input.buttons & BTN_FIRE != 0 && psim.ready(&self.fire, FIRE_CD) {
//       fired = true
//   }
//
// The entity's own tick runs first and the block's decrement after it, so a `ready`
// at tick T re-arms to `interval` and the next shot lands at exactly T + interval.
// Choosing between the two: for pacing something only the host cares about, on a
// wall clock or the host tick, use play.Pace. For gating something the player feels,
// which must answer locally and replay exactly, use psim.Cool.
//
// play.Ability is the related block for the coop lane (its gate calls
// kcombat.cast_gate, the one shared implementation). Cool is a separate mechanism on
// purpose, as net/command and sim/command are: a resimulation decrements this
// countdown in replays, which the optimistic-revert model of the coop gate cannot
// express. Arm it from the same kcombat.Ability_Def row a coop game would use
// (def.cooldown in ticks), so the definition table stays the same across lanes.

Cool :: struct {
    left: u16 `gd:"predict"`, // ticks until due; the predicted countdown
}

// The block tick counts down and never goes below zero. It takes no input: intent
// (the arming) comes through the procedures that the wielder's tick calls.
@(gd_tick)
cool_tick :: proc(c: ^Cool) {
    if c.left > 0 {
        c.left -= 1
    }
}

// due reports whether the countdown has run out. It is cheap and pure, so it is
// safe inside a compound condition; pair it with `arm` when the interval depends on
// state you read after the check.
due :: proc(c: ^Cool) -> bool {
    return c.left == 0
}

// arm starts a countdown of `ticks` (a cooldown, a wind-up, a kickoff hold).
arm :: proc(c: ^Cool, ticks: u16) {
    c.left = ticks
}

// ready is the recurring-cooldown form: if due, it re-arms to `interval` and returns
// true (fire this tick); otherwise it returns false. As the last clause of a
// condition it re-arms only when everything before it held.
ready :: proc(c: ^Cool, interval: u16) -> bool {
    if c.left > 0 {
        return false
    }

    c.left = interval
    return true
}
