package play

// play/edge reacts once to a change instead of on every frame, for state that the
// network layer cannot see.
//
// A replicated field does not need this: declare the generated `<field>_edge`
// hook (kit/net) and the session's per-frame pass hands you the network change.
// The first value a peer sees and a full resynchronization set the baseline
// without calling the hook, so there is no shadow copy to keep. This helper is for
// everything else that changes:
//
//   - Derived values: a boolean computed from a replicated array (for example
//     "is this mob slimed?" computed from its effects), a distance bucket, or a
//     rank. The field changes, but the derivation is yours.
//   - Local state: a persistence profile, a host brain's scratch data, or render
//     bookkeeping that never crosses the wire.
//
// Pass `see` the current value; it returns the previous value and whether it
// changed, and stores the current value in place. The caller compares previous and
// current for the transition it cares about (rose, fell to zero, a delta).
//
//   Rising edge:    p, moved := play.see(&e, v);  moved && v          // just became true / nonzero
//   Fell to zero:   p, _     := play.see(&e, v);  p > 0 && v == 0     // finished / expired this frame
//   Delta:          p, moved := play.see(&e, v);  if moved { d := p - v }
//
// For values derived from replicated fields, the same rule as the kit's hooks
// applies: a snapshot catch-up (late join, interest re-entry) sets the source
// fields all at once, so reset the stored value with `sync` on Ev_Resynced. The
// resulting jump in the derived value is not gameplay. (Purely local state does
// not need this.)
Edge :: struct($T: typeid) {
    seen: T,
}

// see updates the shadow to `cur` and reports the value it replaced plus whether
// it differs. Call it once per frame with your current value.
see :: proc(e: ^Edge($T), cur: T) -> (prev: T, changed: bool) {
    prev = e.seen
    e.seen = cur
    return prev, prev != cur
}

// sync sets the stored value to `cur` without reporting a change. Call it before
// the per-frame pass after a resynchronization, so a snapshot catch-up is not
// mistaken for a real transition. It is the same as writing e.seen directly and is
// named to show intent at the call site.
sync :: proc(e: ^Edge($T), cur: T) {
    e.seen = cur
}
