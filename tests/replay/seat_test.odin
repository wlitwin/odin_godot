package replay_test

import "core:testing"
import r "godot:replay"

@(test)
seat_sets_use_the_bit_of_each_seat :: proc(t: ^testing.T) {
    // Bit i holds seat i, so a set and the u64 mask of the same seats share bits.
    testing.expect_value(t, transmute(u64)r.Seats{0, 2}, u64(0b101))
    testing.expect_value(t, transmute(r.Seats)u64(0b110), r.Seats{1, 2})
    testing.expect_value(t, size_of(r.Seats), 8)
    testing.expect_value(t, size_of(r.Seat), 1)

    visited: [dynamic]r.Seat
    defer delete(visited)

    for seat in (r.Seats{5, 0, 63}) {
        append(&visited, seat)
    }

    testing.expect_value(t, len(visited), 3)
    testing.expect_value(t, visited[0], r.Seat(0))
    testing.expect_value(t, visited[1], r.Seat(5))
    testing.expect_value(t, visited[2], r.Seat(63))

    // NO_SEAT is outside every set, and a seat indexes per-seat arrays.
    everyone := ~r.Seats{}
    testing.expect(t, r.NO_SEAT not_in everyone)
    bags := [2]u8{3, 4}
    seat := r.Seat(1)
    testing.expect_value(t, bags[seat], u8(4))
}

@(test)
seats_below_a_count :: proc(t: ^testing.T) {
    testing.expect_value(t, r.seats_below(0), r.Seats{})
    testing.expect_value(t, r.seats_below(-3), r.Seats{})
    testing.expect_value(t, r.seats_below(2), r.Seats{0, 1})
    testing.expect_value(t, card(r.seats_below(r.MAX_SEATS)), r.MAX_SEATS)
    testing.expect_value(t, r.seats_below(r.MAX_SEATS + 5), ~r.Seats{})
}

@(test)
seat_sets_convert_to_a_smaller_set_and_back :: proc(t: ^testing.T) {
    Players :: bit_set[r.Seat(0) ..< r.Seat(4);u8]
    Late :: bit_set[r.Seat(2) ..< r.Seat(5);u8]

    players := r.seats_as(Players, r.Seats{0, 3, 4, 40})
    testing.expect_value(t, players, Players{0, 3}) // seats 4 and 40 do not fit
    testing.expect_value(t, transmute(u8)players, u8(0b1001))
    testing.expect_value(t, r.seats_as(r.Seats, players), r.Seats{0, 3})

    // A set whose range does not start at seat 0 keeps its own bit offset.
    late := r.seats_as(Late, r.Seats{1, 2, 4})
    testing.expect_value(t, late, Late{2, 4})
    testing.expect_value(t, r.seats_as(r.Seats, late), r.Seats{2, 4})
    testing.expect_value(t, r.seats_as(Players, late), Players{2})
}

@(test)
a_seat_event_source_is_never_zero_and_no_seat_has_none :: proc(t: ^testing.T) {
    testing.expect_value(t, r.seat_source(0), u64(1))
    testing.expect_value(t, r.seat_source(r.MAX_SEATS - 1), u64(r.MAX_SEATS))
    testing.expect_value(t, r.seat_source(r.NO_SEAT), r.NOT_A_SOURCE)

    storage: [2]r.Occurrence(u8)
    ctx := r.Step(u8) {
        tick   = 1,
        epoch  = 1,
        events = storage[:],
    }
    testing.expect(t, r.emit(&ctx, r.seat_source(0), 1, 7))
    testing.expect(t, !r.emit(&ctx, r.seat_source(r.NO_SEAT), 1, 8))
    testing.expect_value(t, ctx.error, r.Error.Invalid_Event)
    testing.expect_value(t, ctx.count, 1)
    testing.expect_value(t, storage[0].id.source, u64(1))
}

@(test)
seat_numbers_count_from_one_for_people :: proc(t: ^testing.T) {
    testing.expect_value(t, r.seat_number(0), 1)
    testing.expect_value(t, r.seat_number(7), 8)
    testing.expect_value(t, r.seat_number(r.NO_SEAT), 0)
}
