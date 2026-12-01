package kit_boot_test

// Engine-free checks for the default session flow's decisions: which seats get
// an avatar, which spawn point each seat takes, when a start handler may run,
// and which joins are late joins. The
// roster rows are written straight into a hosted Session, the way its join
// handling would leave them.

import "core:testing"
import kboot "godot:kit/boot"
import knet "godot:kit/net"
import ksess "godot:kit/session"

// A hosted session whose roster holds, besides the host's own seat: players 7
// and 5 (connected), spectator 3, dedicated seat 2, and player 4 (away).
default_flow_roster :: proc(s: ^ksess.Session, b: ^kboot.Boot) {
    boot_census_make(s, b)
    s.players[7] = ksess.Player {
        id        = 7,
        connected = true,
    }
    s.players[5] = ksess.Player {
        id        = 5,
        connected = true,
    }
    s.players[3] = ksess.Player {
        id        = 3,
        connected = true,
        spectator = true,
    }
    s.players[2] = ksess.Player {
        id        = 2,
        connected = true,
        dedicated = true,
    }
    s.players[4] = ksess.Player {
        id = 4,
    }
}

@(test)
player_seats_are_connected_players_in_order :: proc(t: ^testing.T) {
    s: ksess.Session
    b: kboot.Boot
    default_flow_roster(&s, &b)
    defer boot_census_destroy(&s, &b)

    seats := kboot.boot_player_seats(&b)
    testing.expect_value(t, len(seats), 3)

    if len(seats) == 3 {
        testing.expect_value(t, seats[0], s.me)
        testing.expect_value(t, seats[1], knet.Player_Id(5))
        testing.expect_value(t, seats[2], knet.Player_Id(7))
    }
}

@(test)
spawn_points_follow_seat_order_and_wrap :: proc(t: ^testing.T) {
    s: ksess.Session
    b: kboot.Boot
    default_flow_roster(&s, &b)
    defer boot_census_destroy(&s, &b)

    // The player seats are the host's own (s.me, the lowest), 5 and 7.
    testing.expect_value(t, kboot.boot_spawn_index(&b, s.me, 4), 0)
    testing.expect_value(t, kboot.boot_spawn_index(&b, 5, 4), 1)
    testing.expect_value(t, kboot.boot_spawn_index(&b, 7, 4), 2)
    testing.expect_value(t, kboot.boot_spawn_index(&b, 7, 2), 0) // more players than points
    testing.expect_value(t, kboot.boot_spawn_index(&b, 9, 4), 3) // after every seat before it
    testing.expect_value(t, kboot.boot_spawn_index(&b, 5, 0), -1) // no spawn points
}

@(test)
start_runs_once_on_the_authority :: proc(t: ^testing.T) {
    s: ksess.Session
    b: kboot.Boot
    testing.expect(t, !kboot.boot_can_start(&b)) // no session attached

    default_flow_roster(&s, &b)
    defer boot_census_destroy(&s, &b)
    testing.expect(t, kboot.boot_can_start(&b))

    ksess.session_start_replicating(&s)
    testing.expect(t, !kboot.boot_can_start(&b))
}

@(test)
late_joiners_are_new_players_after_the_start :: proc(t: ^testing.T) {
    s: ksess.Session
    b: kboot.Boot
    default_flow_roster(&s, &b)
    defer boot_census_destroy(&s, &b)

    // Before the start, the start handler spawns everyone instead.
    testing.expect(t, !kboot.boot_late_joiner(&b, 5, false))

    ksess.session_start_replicating(&s)
    testing.expect(t, kboot.boot_late_joiner(&b, 5, false))
    testing.expect(t, !kboot.boot_late_joiner(&b, 5, true)) // reclaiming a seat keeps its avatar
    testing.expect(t, !kboot.boot_late_joiner(&b, 3, false)) // spectator
    testing.expect(t, !kboot.boot_late_joiner(&b, 2, false)) // dedicated seat
    testing.expect(t, !kboot.boot_late_joiner(&b, 4, false)) // not connected
    testing.expect(t, !kboot.boot_late_joiner(&b, 99, false)) // unknown
}

@(test)
needs_avatar_only_for_player_seats_without_one :: proc(t: ^testing.T) {
    s: ksess.Session
    b: kboot.Boot
    default_flow_roster(&s, &b)
    defer boot_census_destroy(&s, &b)

    testing.expect(t, kboot.boot_needs_avatar(&b, PROBE_TYPE, 5))
    testing.expect(t, !kboot.boot_needs_avatar(&b, PROBE_TYPE, 3))
    testing.expect(t, !kboot.boot_needs_avatar(&b, PROBE_TYPE, 2))
    testing.expect(t, !kboot.boot_needs_avatar(&b, PROBE_TYPE, 4))

    body := Probe {
        value = 5,
    }
    boot_census_insert(&s, &b, 21, &body, 5)
    testing.expect(t, !kboot.boot_needs_avatar(&b, PROBE_TYPE, 5)) // already has one
    testing.expect(t, kboot.boot_needs_avatar(&b, PROBE_TYPE, 7))
    testing.expect(t, kboot.boot_needs_avatar(&b, PROBE_TYPE + 1, 5)) // none of that type yet
}
