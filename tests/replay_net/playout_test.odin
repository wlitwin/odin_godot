package replay_net_test

import "core:testing"
import net "godot:replay/net"

@(test)
playout_tracks_arrival_gaps_without_rewinding :: proc(t: ^testing.T) {
    p: net.Playout
    for i in 1 ..= 30 {
        net.playout_observe(&p, u64(i), u64(i * 16667), 60, 1)
    }
    testing.expect(t, p.extra == 0)
    net.playout_observe(&p, 32, 533344, 60, 1)
    testing.expect(t, p.extra == 1)
    net.playout_observe(&p, 31, 533345, 60, 1)
    testing.expect(t, p.last_tick == 32 && p.extra == 1)
    net.playout_observe(&p, 33, 633344, 60, 1)
    testing.expect(t, p.extra == 1)
    for i in 34 ..= 200 {
        net.playout_observe(&p, u64(i), 633344 + u64(i - 33) * 16667, 60, 1)
    }
    testing.expect(t, p.extra == 0)
    testing.expect(t, net.playout_cursor(33,30,1,4,15) < 31)
    testing.expect(t, net.playout_cursor(33,30,1,3,15) == 31)
    testing.expect(t, net.playout_cursor(29,30,1,3,15) == 30)
    testing.expect(t, net.playout_cursor(90,30,1,4,15) == 86)
}

@(test)
delivery_tracks_slow_replies_without_extending_forever :: proc(t: ^testing.T) {
    d: net.Delivery
    for i in u64(1)..=30 {net.delivery_observe(&d, i+29, i)}
    testing.expect(t, net.delivery_budget(&d, 60, 26, 72) == 36)
    net.delivery_observe(&d, 100, 29)
    testing.expect(t, d.acknowledged == 30 && net.delivery_budget(&d, 200, 26, 72) == 72)
    for i in u64(60)..=300 {net.delivery_observe(&d, i+5, i)}
    testing.expect(t, net.delivery_budget(&d, 306, 26, 72) == 26)
    p: net.Playout
    for i in 1 ..= 50 {
        net.playout_observe(&p, u64(i*2), u64(i*33333), 60, 1, 2)
    }
    testing.expect(t, p.extra == 0)
    for i in 51 ..= 100 {
        net.playout_observe(&p, u64(i*2), u64(i*33333 + i%2*7400), 60, 1, 2)
    }
    testing.expect(t, p.extra > .15 && p.extra <= 1)
}
