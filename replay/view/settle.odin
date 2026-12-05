package replay_view

import r "godot:replay"

// Which owner refused settle_tick: the timeline (r.Error) or the journal
// (Error). nil on success.
Settle_Error :: union {
    r.Error,
    Error,
}

// Makes one tick of an offline game final as soon as it runs, since there is
// no network to wait for: hands the tick's events to the journal, confirms
// the tick on the timeline, and moves the journal's confirmed and watched
// time to it. Call it once per tick, in order, right after r.advance, then
// drain the journal. A networked game leaves confirmation to its authority
// instead. On Output_Full, drain the journal and call it again.
settle_tick :: proc(j: ^Journal($Event), t: ^r.Timeline($State, $Input, Event), tick: u64) -> Settle_Error {
    // Ask for the count first; the copy then fits exactly.
    count, error := r.copy_events(t, tick, nil)

    if error != .None && error != .Output_Too_Small {
        return error
    }

    events := make([]r.Occurrence(Event), count, context.temp_allocator)
    defer delete(events, context.temp_allocator)

    if _, error = r.copy_events(t, tick, events); error != .None {
        return error
    }

    if refused := sync_tick(j, tick, events); refused != .None {
        return refused
    }

    if error = r.confirm_through(t, tick); error != .None {
        return error
    }

    if refused := advance_time(j, tick, tick); refused != .None {
        return refused
    }

    return nil
}
