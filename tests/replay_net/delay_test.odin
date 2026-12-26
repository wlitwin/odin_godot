package replay_net_test

import "core:testing"
import "core:math"
import net "godot:replay/net"

@(test)
bounded_display_time_for_custom_streams :: proc(t: ^testing.T) {
    testing.expect_value(t, net.bounded_view_age(50, 45.375, 5, 1, 6), 4.625)
    testing.expect_value(t, net.bounded_view_age(50, 43.75, 5, 1, 6), 6.)
    testing.expect_value(t, net.bounded_view_age(50, 43, 5, 1, 6), 6.)
    testing.expect_value(t, net.bounded_view_age(50, 42.99, 5, 1, 6), 5.)
    testing.expect_value(t, net.bounded_view_age(50, 43.75, 4, 1, 6), 4.)
    testing.expect_value(t, net.bounded_view_age(50, 43.75, 5, 0, 6), 5.)

    for bad in ([6]f64{-1, 0, 50, 51, 42, math.nan_f64()}) {
        testing.expect_value(t, net.bounded_view_age(50, bad, 5, 1, 6), 5.)
    }

    testing.expect_value(t, net.bounded_view_age(50, 30, 20, 1, 6), 6.)
    testing.expect_value(t, net.bounded_view_age(2, -1, 5, 1, 6), 2.)
    testing.expect_value(t, net.bounded_view_age(50, 49, 0, 1, 6), 0.)
}
