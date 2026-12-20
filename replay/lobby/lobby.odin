package replay_lobby

import "core:unicode/utf8"
import "core:strings"
import r "godot:replay"

NAME_BYTES :: 48

Name :: struct {
    bytes:  [NAME_BYTES]u8,
    length: u8,
}

Phase :: enum u8 {
    Waiting,
    Playing,
}

Verb :: enum u8 {
    None,
    Profile,
    Ready,
    Start,
    Restart,
}

Command :: struct {
    verb:  Verb,
    name:  Name,
    ready: bool,
}

Result :: enum u8 {
    Rejected,
    Changed,
    Started,
    Restarted,
}

Lobby :: struct($N: int) {
    names:          [N]Name,
    present, ready: r.Seats,
    leader:         r.Seat, // the seat that starts the game; NO_SEAT when the lobby starts automatically
    automatic:      bool,
    phase:          Phase,
    run:            u32,
}

name :: proc(input: string) -> (Name, bool) {
    text := strings.trim_space(input)
    value: Name
    at := 0

    for at < len(text) {
        rune, size := utf8.decode_rune_in_string(text[at:])

        if size == 0 ||
           (rune == utf8.RUNE_ERROR && size == 1) ||
           rune < 32 ||
           (rune >= 127 && rune <= 159) ||
           rune == 0x2028 ||
           rune == 0x2029 {
            return {}, false
        }

        if at + size > NAME_BYTES {
            break
        }

        copy(value.bytes[at:at + size], transmute([]u8)text[at:at + size])
        at += size
    }

    value.length = u8(at)
    return value, at > 0
}

name_valid :: proc(value: Name, empty: bool = true) -> bool {
    if value.length > NAME_BYTES || (!empty && value.length == 0) {
        return false
    }

    for b, i in value.bytes {
        if i >= int(value.length) && b != 0 {
            return false
        }
    }

    if value.length == 0 {
        return true
    }

    bytes := value.bytes
    parsed, ok := name(string(bytes[:value.length]))
    return ok && parsed == value
}

text :: proc(value: ^Name) -> string {
    return string(value.bytes[:value.length])
}

// The default name of a seat, numbered from 1 for people: seat 0 is "Seat 1".
seat_name :: proc(seat: r.Seat) -> Name {
    assert(seat >= 0 && seat < r.MAX_SEATS)
    number := u8(r.seat_number(seat))
    result := Name {
        bytes = {0 = 'S', 1 = 'e', 2 = 'a', 3 = 't', 4 = ' '},
        length = 5,
    }

    if number >= 10 {
        result.bytes[result.length] = '0' + number / 10
        result.length += 1
    }

    result.bytes[result.length] = '0' + number % 10
    result.length += 1
    return result
}

initial :: proc($N: int, automatic: bool = false, playing: bool = false) -> Lobby(N) {
    #assert(N >= 1 && N <= r.MAX_SEATS)
    l := Lobby(N) {
        leader    = automatic ? r.NO_SEAT : 0,
        automatic = automatic,
        phase     = playing ? .Playing : .Waiting,
        run       = playing ? 1 : 0,
    }

    for &value, i in l.names {
        value = seat_name(r.Seat(i))
    }

    return l
}

valid :: proc(l: Lobby($N)) -> bool {
    if N < 1 || N > r.MAX_SEATS {
        return false
    }

    if l.present - r.seats_below(N) != {} ||
       l.ready - l.present != {} ||
       int(l.leader) >= N ||
       l.leader < r.NO_SEAT ||
       l.phase > .Playing ||
       l.automatic != (l.leader == r.NO_SEAT) {
        return false
    }

    for value in l.names {
        if !name_valid(value) {
            return false
        }
    }

    return true
}

reset_member :: proc(l: ^Lobby($N), seat: r.Seat) {
    assert(seat >= 0 && int(seat) < N)
    l.names[seat] = seat_name(seat)
    l.ready -= {seat}
}

// Apply a step's joins and leaves. A seat that joins starts not ready; when
// the leader leaves, the lowest present seat leads.
roster :: proc(l: ^Lobby($N), joins, leaves: r.Seats) {
    old := l.present
    l.present = (l.present - leaves + joins) & r.seats_below(N)
    l.ready &= l.present - (joins - old)

    if !l.automatic && l.present != {} && l.leader not_in l.present {
        for seat in l.present {
            l.leader = seat
            break
        }
    }
}

all_ready :: proc(l: ^Lobby($N)) -> bool {
    return l.present != {} && l.ready == l.present
}

command_valid :: proc(c: Command) -> bool {
    switch c.verb {
    case .Profile:
        return name_valid(c.name, false) && !c.ready
    case .Ready:
        return name_valid(c.name)
    case .Start, .Restart:
        return c.name == (Name{}) && !c.ready
    case .None:
        return false
    }

    return false
}

apply :: proc(l: ^Lobby($N), seat: r.Seat, command: Command, can_restart: bool = false) -> Result {
    if seat < 0 || int(seat) >= N || !command_valid(command) {
        return .Rejected
    }

    if seat not_in l.present {
        return .Rejected
    }

    switch command.verb {
    case .Profile:
        if l.names[seat] != command.name {
            l.names[seat] = command.name
            l.ready -= {seat}
        }

        return .Changed
    case .Ready:
        if l.phase != .Waiting {
            return .Rejected
        }

        if command.name.length != 0 {
            l.names[seat] = command.name
        }

        if !name_valid(l.names[seat], false) {
            return .Rejected
        }

        if command.ready {
            l.ready += {seat}
        } else {
            l.ready -= {seat}
        }

        return .Changed
    case .Start:
        if l.phase != .Waiting || seat != l.leader || !all_ready(l) || l.run == max(u32) {
            return .Rejected
        }

        l.phase = .Playing
        l.run += 1
        return .Started
    case .Restart:
        if l.phase != .Playing || seat != l.leader || !can_restart || l.run == max(u32) {
            return .Rejected
        }

        l.run += 1
        return .Restarted
    case .None:
        return .Rejected
    }

    return .Rejected
}

auto_start :: proc(l: ^Lobby($N)) -> bool {
    if !l.automatic || l.phase != .Waiting || !all_ready(l) || l.run == max(u32) {
        return false
    }

    l.phase = .Playing
    l.run += 1
    return true
}
