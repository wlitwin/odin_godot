package replay_net

// An authoritative snapshot can advance while its input acknowledgement
// stays unchanged (e.g. a held control). Its tick is separate from the
// client's monotonically increasing command sequence. Keep only outstanding
// commands and rebuild the local projection against the current boundary.
// Like network_step, the callback must never play sounds or mutate the scene.
Client_Projection :: struct($State, $Control: typeid, $Capacity: int) {
    state:        State,
    pending:      [Capacity]struct {
        sequence: u64,
        control:  Control,
    },
    first, count: int,
    acknowledged, newest: u64,
}

// The caller validates snapshot identity and ordering before applying a
// sample. Reset the projection at admission and discontinuities such as
// losing possession. The same player may continue numbering past a reset.
projection_reset :: proc(p: ^Client_Projection($S, $C, $N), state: S, acknowledged: u64) {
    #assert(N > 0)
    p.state = state
    p.first, p.count = 0, 0
    p.acknowledged, p.newest = acknowledged, acknowledged
}

// Only a successful live step can start a presentation effect. Full history
// applies backpressure instead of silently overwriting an unconfirmed input.
projection_step :: proc(
    p: ^Client_Projection($S, $C, $N),
    sequence: u64,
    control: C,
    step: proc(state: ^S, control: C, boundary: ^$B),
    boundary: ^B,
) -> Error {
    #assert(N > 0)

    if sequence <= p.newest {
        return .Invalid_Input
    }

    if p.count == N {
        return .Capacity
    }

    p.pending[(p.first + p.count) % N] = {sequence, control}
    p.count += 1
    p.newest = sequence
    step(&p.state, control, boundary)
    return .None
}

// Acknowledgements can skip unsimulated inputs during a stall. A later
// authoritative observation at the same ack replaces the whole base.
projection_reconcile :: proc(
    p: ^Client_Projection($S, $C, $N),
    state: S,
    acknowledged: u64,
    step: proc(state: ^S, control: C, boundary: ^$B),
    boundary: ^B,
) -> Error {
    #assert(N > 0)

    if acknowledged < p.acknowledged {
        return .Invalid_Frame
    }

    for p.count > 0 && p.pending[p.first].sequence <= acknowledged {
        p.first = (p.first + 1) % N
        p.count -= 1
    }

    p.acknowledged = acknowledged
    p.newest = max(p.newest, acknowledged)
    p.state = state

    for j in 0 ..< p.count {
        step(&p.state, p.pending[(p.first + j) % N].control, boundary)
    }

    return .None
}
