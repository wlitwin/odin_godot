package replay_net_test

import "core:testing"
import n "godot:replay/net"

@(test)
interest_budget_deadlines_and_reentry :: proc(t: ^testing.T) {
    tracker: n.Interest_Schedule(64)
    rules: [64]n.Interest
    last: [64]int

    for &rule in rules {
        rule = {
            mode         = .Deferred,
            max_interval = 4,
        }
    }

    for tick in 0 ..< 60 {
        sent, ok := n.interest_select(&tracker, u64(tick), rules, 16)
        testing.expect(t, ok)

        for delivered, i in sent {
            if tick == 0 {
                testing.expect(t, delivered)
            }

            testing.expect(t, tick - last[i] <= 4)

            if delivered {
                last[i] = tick
            }
        }
    }

    before := tracker
    _, stale := n.interest_select(&tracker, 57, rules, 0)
    testing.expect(t, !stale && tracker == before)
    rules[63].mode = .Immediate
    rules[3].generation += 1
    rules[2] = {}
    sent, _ := n.interest_select(&tracker, 60, rules, 0, 2)
    testing.expect(t, sent[63] && sent[3] && !sent[2])
    rules[63].mode = .Deferred
    rules[2] = rules[3]

    for tick in 61 ..= 64 {
        next, _ := n.interest_select(&tracker, u64(tick), rules, 0, 2)
        testing.expect(t, next[63] == (tick <= 62))

        if tick == 61 {
            testing.expect(t, next[2])
        }
    }

    late, _ := n.interest_select(&tracker, 68, rules, 0)
    testing.expect(t, late[63])
}

@(test)
interest_priority_accrues_independently :: proc(t: ^testing.T) {
    a, b: n.Interest_Schedule(3)
    rules := [3]n.Interest {
        {mode = .Deferred, weight = 2, max_interval = 20},
        {mode = .Deferred, weight = 1, max_interval = 20},
        {mode = .Immediate},
    }
    high, low := 0, 0

    for tick in 1 ..= 19 {
        result, ok := n.interest_select(&a, u64(tick), rules, 1)
        testing.expect(t, ok && result[2])

        if tick > 1 {
            testing.expect(t, result[0] != result[1])
            high += int(result[0])
            low += int(result[1])
        }
    }

    testing.expect(t, high > low && low > 0)
    start, ok := n.interest_select(&b, 1, rules, 0)
    testing.expect(t, ok && start[0] && start[1] && start[2])
}
