package replay

// The most seats a seat set can hold.
MAX_SEATS :: 64

// Capacity of the authoritative runner in this build. Keep the footprint
// and the negotiated schemas of the small-game build unchanged. A larger
// facts packet reserves one action verdict per seat, even at full load.
NET_SEATS :: #config(REPLAY_NET_SEATS, 8)
#assert(NET_SEATS >= 8 && NET_SEATS <= MAX_SEATS)
NET_PEERS :: max(16, NET_SEATS)

// A player's place in a session, counted from 0. A game's own seat count
// bounds it: with SEATS :: 2 the seats are 0 and 1. A Seat indexes per-seat
// arrays directly (`positions[seat]`).
Seat :: distinct i8

// No seat: an observer, a dedicated authority, or an event that belongs to no
// player.
NO_SEAT :: Seat(-1)

// A set of seats. Bit i holds seat i. `seat in set` tests one seat and
// `for seat in set` visits each member in ascending order.
Seats :: bit_set[Seat(0) ..< Seat(MAX_SEATS);u64]

// Seats 0 ..< count, for example every seat a game declares:
// `r.seats_below(SEATS)`.
seats_below :: proc "contextless" (count: int) -> Seats {
    if count <= 0 {
        return {}
    }

    if count >= MAX_SEATS {
        return ~Seats{}
    }

    return transmute(Seats)((u64(1) << uint(count)) - 1)
}

// Copy a set of seats into another set type, such as a game's smaller
// `bit_set[r.Seat(0) ..< r.Seat(SEATS); u8]`, or back into `r.Seats`. Seats the
// destination type cannot hold are dropped.
seats_as :: proc "contextless" ($T: typeid/bit_set[$E], set: $S/bit_set[$F]) -> (result: T) where E == Seat,
    F == Seat {
    holdable: T
    holdable = ~holdable

    for seat in set {
        if seat in holdable {
            result += {seat}
        }
    }

    return
}

// The number people use for a seat: seat 0 is player 1. NO_SEAT gives 0.
seat_number :: proc "contextless" (seat: Seat) -> int {
    return seat < 0 ? 0 : int(seat) + 1
}

// The event source for occurrences a seat causes: `r.emit(ctx, source =
// r.seat_source(seat), ...)`. It is seat + 1, never 0, because networked models
// reserve source 0 for the framework's action results. NO_SEAT, or any other
// value that is not a seat, gives NOT_A_SOURCE, which emit refuses: the tick
// fails with Invalid_Event.
seat_source :: proc "contextless" (seat: Seat) -> u64 {
    return seat < 0 ? NOT_A_SOURCE : u64(seat) + 1
}

// The event source seat_source gives for a value that is not a seat. emit
// refuses it, so no occurrence carries it.
NOT_A_SOURCE :: max(u64)
