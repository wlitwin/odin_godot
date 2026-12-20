package replay_net

// One schedule per independent snapshot baseline (a peer or an audience).
// Slots can represent any kind of entity. Absent entries forget their debt.
// Immediate entries bypass the budget, as do new lifetimes and deadlines.
Interest_Mode :: enum u8 {
    Absent,
    Deferred,
    Immediate,
}

Interest :: struct {
    mode:         Interest_Mode,
    generation:   u64,
    weight:       u16,
    max_interval: u16,
}

Interest_Schedule :: struct($N: int) {
    rows:    [N]struct {
        generation, last, protect_until, debt: u64,
        active: bool,
    },
    tick:    u64,
    started: bool,
}

// Select actual updates for this tick. The caller supplies the visibility
// predicate and must preserve lifecycle events separately. A false result
// is permission to defer detail, never an instruction to delete an object.
// The soft budget counts optional updates. An object's weight accrues on
// each unsent tick. Ties favor the higher weight, then age, then stable slot index.
interest_select :: proc(
    schedule: ^Interest_Schedule($N),
    tick: u64,
    input: [N]Interest,
    optional_budget: int,
    grace_ticks: u16 = 0,
) -> (
    send: [N]bool,
    ok: bool,
) {
    #assert(N > 0)

    if optional_budget < 0 || (schedule.started && tick <= schedule.tick) {
        return
    }

    schedule.tick, schedule.started = tick, true
    queue: [N]int
    count := 0

    for rule, i in input {
        row := &schedule.rows[i]

        if rule.mode == .Absent {
            row^ = {}
            continue
        }

        fresh := !row.active || rule.generation != row.generation

        if fresh {
            row^ = {
                active     = true,
                generation = rule.generation,
            }
        }

        if rule.mode == .Immediate {
            row.protect_until = tick + min(max(u64) - tick, u64(grace_ticks))
        }

        if fresh || rule.mode == .Immediate || tick <= row.protect_until || tick - row.last >= u64(rule.max_interval) {
            send[i] = true
            row.last, row.debt = tick, 0
            continue
        }

        row.debt += max(1, u64(rule.weight))
        queue[count] = i
        count += 1
    }

    // Keep the common, small-budget path allocation-free.
    for _ in 0 ..< min(count, optional_budget) {
        best := 0

        for i in 1 ..< count {
            a, b := &schedule.rows[queue[i]], &schedule.rows[queue[best]]
            aw, bw := input[queue[i]].weight, input[queue[best]].weight

            if a.debt > b.debt || a.debt == b.debt && (aw > bw || aw == bw && a.last < b.last) {
                best = i
            }
        }

        slot := queue[best]
        send[slot] = true
        schedule.rows[slot].last, schedule.rows[slot].debt = tick, 0
        count -= 1

        for i in best ..< count {
            queue[i] = queue[i + 1]
        }
    }

    return send, true
}
