package cave

import r "godot:replay"

// Match Kit's non-avatar orphan adoption: the previous host's carried prop
// moves to the successor, while every avatar keeps its returning identity.
observe_authority :: proc(w: ^World, authority: r.Seat, ctx: ^r.Step(Event)) {
    if w.authority_known &&
       w.authority_seat != authority &&
       w.authority_seat != r.NO_SEAT &&
       w.relic.carrier == w.authority_seat {
        if w.relic.version == max(u32) {
            r.abort(ctx)
            return
        }

        w.relic.carrier = authority
        w.relic.version += 1
        r.emit(ctx, 1000, 2, Event{kind = .Carry, position = w.relic.position, seat = authority})
    }

    w.authority_known, w.authority_seat = true, authority
}
