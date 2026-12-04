package replay_net

import "base:intrinsics"
import r "godot:replay"
import sc "godot:replay/schema"

// The seat this authority process plays, or NO_SEAT for a dedicated authority.
server_seat :: proc(s: ^Server($S, $C, $A, $E, $N)) -> r.Seat {
    return s.initialized ? seat_from_number(s.host_number) : r.NO_SEAT
}

// This client's seat, or NO_SEAT for a spectator or before the authority
// welcomed it.
client_seat :: proc(c: ^Client($S, $C, $A, $E, $N)) -> r.Seat {
    return c.initialized ? seat_from_number(c.seat_number) : r.NO_SEAT
}

// Packets, checkpoints and the runner's per-peer bookkeeping number seats from
// 1 and use 0 for none: a spectator, a dedicated authority, or an event without
// an owner. Model callbacks and public procedures take r.Seat, counted from 0,
// and these procedures convert between the two at that boundary.

@(private)
seat_from_number :: proc "contextless" (number: u16) -> r.Seat {
    return number == 0 || number > r.MAX_SEATS ? r.NO_SEAT : r.Seat(number - 1)
}

@(private)
seat_to_number :: proc "contextless" (seat: r.Seat) -> u16 {
    return seat < 0 ? 0 : u16(seat) + 1
}

// The recipient a peer with this seat number is.
@(private)
recipient_of :: proc "contextless" (number: u16, spectator: bool) -> Recipient {
    return {seat_from_number(number), spectator}
}

@(private)
event_to_wire :: proc "contextless" (event: r.Occurrence(Net_Event($E))) -> r.Occurrence(Wire_Event(E)) {
    value := event.value
    return {
        id = event.id,
        value = {
            kind = value.kind,
            value = value.value,
            seat = seat_to_number(value.seat),
            sequence = value.sequence,
            applied = value.applied,
            reason = value.reason,
        },
    }
}

// False when the seat number names no seat a Seats set can hold.
@(private)
event_from_wire :: proc "contextless" (event: r.Occurrence(Wire_Event($E))) -> (r.Occurrence(Net_Event(E)), bool) {
    value := event.value

    if value.seat > r.MAX_SEATS {
        return {}, false
    }

    return {
            id = event.id,
            value = {
                kind = value.kind,
                value = value.value,
                seat = seat_from_number(value.seat),
                sequence = value.sequence,
                applied = value.applied,
                reason = value.reason,
            },
        },
        true
}

// Encode an event with an occurrence schema built over Wire_Event.
@(private)
event_encode :: proc(schema: ^sc.Schema, event: r.Occurrence(Net_Event($E)), dst: []u8) -> sc.Report {
    return sc.encode(schema, event_to_wire(event), dst)
}

// Decode an event with an occurrence schema built over Wire_Event. dst changes
// only on success.
@(private)
event_decode :: proc(schema: ^sc.Schema, dst: ^r.Occurrence(Net_Event($E)), src: []u8) -> sc.Report {
    wire: r.Occurrence(Wire_Event(E))

    if report := sc.decode(schema, &wire, src); report.error != .None {
        return report
    }

    event, ok := event_from_wire(wire)

    if !ok {
        return {error = .Invalid_Value}
    }

    dst^ = event
    return {}
}

// event_encode for a Net_Event occurrence, sc.encode for any other event type.
@(private)
occurrence_encode :: proc(schema: ^sc.Schema, event: r.Occurrence($E), dst: []u8) -> sc.Report {
    when intrinsics.type_is_specialization_of(E, Net_Event) {
        return event_encode(schema, event, dst)
    } else {
        return sc.encode(schema, event, dst)
    }
}

// event_decode for a Net_Event occurrence, sc.decode for any other event type.
@(private)
occurrence_decode :: proc(schema: ^sc.Schema, dst: ^r.Occurrence($E), src: []u8) -> sc.Report {
    when intrinsics.type_is_specialization_of(E, Net_Event) {
        return event_decode(schema, dst, src)
    } else {
        return sc.decode(schema, dst, src)
    }
}
