package replay_testing_test

import lab "godot:replay/testing"
import tr "godot:replay/transport"
import "core:testing"

@(test)
both_directions :: proc(t: ^testing.T) {
    link: lab.Loopback
    defer lab.loopback_close(&link)
    testing.expect(t, lab.loopback_open(&link, 1234, 64, 256))
    testing.expect(t, !lab.loopback_open(&link, 1234))
    testing.expect(t, lab.loopback_faults(&link, 50, 0, 0, 0, 0))
    data := [3]u8{4, 2, 9}
    dst: [256]u8
    for server in ([2]bool{true, false}) {
        testing.expect(t, lab.loopback_send(&link, server, .Unreliable, data[:]) == .Sent)
        testing.expect(t, lab.loopback_receive(&link, !server, dst[:]).state != .Received)
    }
    testing.expect(t, tr.memory_advance(&link.memory, 50))
    for server in ([2]bool{true, false}) {
        rx := lab.loopback_receive(&link, server, dst[:])
        testing.expect(t, rx.state == .Received && rx.count == 3 && dst[2] == 9)
    }
    lab.loopback_close(&link)
    testing.expect(t, lab.loopback_send(&link, false, .Reliable, data[:]) == .Disconnected)
}
