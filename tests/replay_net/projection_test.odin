package replay_net_test

import "core:testing"
import net "godot:replay/net"

projection_move :: proc(pos: ^int, movement: int, boundary: ^int) {
    pos^ = min(pos^ + movement, boundary^)
}

@(test)
snapshot_acknowledgement_is_distinct_from_authority_time :: proc(t: ^testing.T) {
    wall := 100
    p: net.Client_Projection(int, int, 2)
    net.projection_reset(&p, 1, 12)
    testing.expect_value(t, net.projection_step(&p, 13, 3, projection_move, &wall), net.Error.None)
    testing.expect_value(t, net.projection_step(&p, 14, 4, projection_move, &wall), net.Error.None)
    testing.expect_value(t, net.projection_step(&p, 15, 5, projection_move, &wall), net.Error.Capacity)
    testing.expect_value(t, p.state, 8)
    testing.expect_value(t, net.projection_reconcile(&p, 5, 13, projection_move, &wall), net.Error.None)
    testing.expect_value(t, p.state, 9)
    testing.expect_value(t, net.projection_step(&p, 15, 5, projection_move, &wall), net.Error.None)
    testing.expect_value(t, net.projection_reconcile(&p, 7, 13, projection_move, &wall), net.Error.None)
    testing.expect_value(t, p.state, 16)
    wall = 12
    testing.expect_value(t, net.projection_reconcile(&p, 7, 13, projection_move, &wall), net.Error.None)
    testing.expect_value(t, p.state, 12)
    testing.expect_value(t, net.projection_reconcile(&p, 0, 12, projection_move, &wall), net.Error.Invalid_Frame)
    testing.expect_value(t, net.projection_step(&p, 15, 5, projection_move, &wall), net.Error.Invalid_Input)
    testing.expect(t, p.state == 12 && p.count == 2)
    testing.expect_value(t, net.projection_reconcile(&p, 9, 17, projection_move, &wall), net.Error.None)
    testing.expect(t, p.count == 0 && p.state == 9)
    net.projection_reset(&p, 22, 0)
    testing.expect(t, p.newest == 0 && p.state == 22)
}
