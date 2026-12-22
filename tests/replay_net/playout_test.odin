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
