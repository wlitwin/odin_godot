package play

// play/pace is a deadline that you re-arm: "is it time yet? then schedule the next."
//
// A host tick loop repeats one shape often: a stored moment (`next`), a check that
// the clock has reached it, and a re-arm to now plus an interval. A gun's fire
// cadence, an enemy's bite, spit and slam cooldowns, a boss's add-spawn timer and a
// one-shot "reset the run in 2.5 seconds" all use the same three lines. Pace(T)
// names them. Deadlines(K, T) is the same thing keyed by a small enum, for an
// entity that paces several things at once.
//
// Pace is generic over the clock. T is whatever your clock counts:
//   * a network tick number (u64) for host simulation deadlines (bite, slam, adds);
//   * monotonic seconds (f64) for wall-clock deadlines (the fire pacer).
// The value is host scratch: it lives in a brain or a host struct and never on the
// wire (the same rule as play/edge).
//
// Two idioms, pick per site:
//
//   split  (interval known only AFTER the check, or the re-arm happens elsewhere):
//     if !play.due(&p, now) { return }
//     ...compute the cooldown from live state...
//     play.arm(&p, now + cooldown)
//
//   combined (the simple recurring cooldown — check and re-arm in one):
//     if play.ready(&p, now, interval) { ...act... }
//
// Re-arming sets the deadline to `now + interval`, not `next += interval`: after a
// stall the timer resumes from now instead of firing a burst to catch up. A
// gameplay cooldown wants that (no machine-gun fire after a hitch). A fixed-rate
// scheduler would want the accumulating form, which would be a different helper.
Pace :: struct($T: typeid) {
    next: T,
}

// Deadlines is Pace keyed by a small enum `K`: one bundle of re-armable deadlines
// instead of a Pace field per timer, for an entity that paces several things at once
// (a boss's slam and adds, a gun's fire, reload and jam-clear). It is an enumerated
// array of Pace, so the same due, arm and ready procedures apply to a keyed slot,
// and Odin resolves the `.Key` selector from the array's type:
//
//   Boss_Clock :: enum u8 { Slam, Adds }
//   clocks: play.Deadlines(Boss_Clock, u64)
//   if play.due(&clocks.at[.Slam], tick) { play.arm(&clocks.at[.Slam], tick + cd) }
//   if play.ready(&clocks.at[.Adds], tick, ADD_CD) { spawn_adds() }
//
// Host scratch, off the wire like Pace. (The wrapper is a named type that is easy to
// find; a raw `[Boss_Clock]play.Pace(u64)` behaves identically if you prefer no
// wrapper.)
Deadlines :: struct($K: typeid, $T: typeid) {
    at: [K]Pace(T),
}

// due reports whether the clock has reached the armed deadline. It is cheap and
// pure, so it is safe inside a compound condition (`play.due(&p, tick) && in_range`).
// It does not re-arm, so pair it with `arm` when the interval depends on state read
// afterward.
due :: proc(p: ^Pace($T), now: T) -> bool {
    return now >= p.next
}

// arm sets the next deadline to the absolute moment `at` (for example now + cooldown,
// or a spawn wind-up like tick + 90). It is the re-arm half of the split idiom.
arm :: proc(p: ^Pace($T), at: T) {
    p.next = at
}

// ready is the recurring-cooldown form: if the deadline has passed, it re-arms to
// now + interval and returns true (act this frame); otherwise it returns false and
// leaves the deadline alone. It short-circuits inside a condition: for example,
// `in_range && play.ready(&p, tick, cd)` re-arms only when in range and due.
ready :: proc(p: ^Pace($T), now, interval: T) -> bool {
    if now < p.next {
        return false
    }

    p.next = now + interval
    return true
}
