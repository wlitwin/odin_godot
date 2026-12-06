package replay_godot_ui

// Replay's fill for the stock lobby, chat box and scoreboard views
// (godot:ui, view.odin). Those widgets draw plain values and import no
// netcode, so a Replay game uses them, authored scenes included, without
// importing Kit's session, chat or transport packages:
//
//     import gui "godot:ui"
//     import rui "godot:replay/godot/ui"
//
//     roster := rui.session_roster(self.session, rui.lobby_seating(&world.lobby), &self.diagnostics)
//     gui.lobby_refresh(&self.lobby, roster)
//     gui.chat_refresh(&self.chat, rui.chat_lines(&self.comms))
//
// Replay has no roster events, so games refresh from their frame. Every
// returned string and slice is a copy in `allocator` (temp by default).

import "core:fmt"
import "core:strings"
import gui "godot:ui"
import r "godot:replay"
import co "godot:replay/comms"
import lb "godot:replay/lobby"
import dg "godot:replay/telemetry"
import rgd "godot:replay/godot"

// Who sits where. Seat s is names[s].
Seating :: struct {
    names:    []lb.Name,
    present:  r.Seats, // seats connected now
    listed:   r.Seats, // departed seats that keep their row (present seats are always listed)
    ready:    r.Seats, // drawn as lamps when `ready_up` is set
    ready_up: bool, // the game is counting ready players
    leader:   r.Seat, // the seat that starts the game; NO_SEAT = none
}

// A replay/lobby value's seating: its present members, with ready lamps while
// it waits to start. A member that leaves is reset, so it has no away row.
lobby_seating :: proc(l: ^lb.Lobby($N)) -> Seating {
    return {
        names = l.names[:],
        present = l.present,
        ready = l.ready,
        ready_up = l.phase == .Waiting,
        leader = l.leader,
    }
}

// Would the lobby accept a Start command from `seat` now? The same rule as
// lb.apply's Start action; put it in Roster.can_start.
lobby_can_start :: proc(l: ^lb.Lobby($N), seat: r.Seat) -> bool {
    return l.phase == .Waiting && seat != r.NO_SEAT && seat == l.leader && lb.all_ready(l) && l.run != max(u32)
}

// The roster of `seating` in seat order, as seen from `local` (NO_SEAT = an
// observer). `host` is the authority's seat when a player runs it (NO_SEAT =
// none or unknown). `pings` adds the measured round trip of present seats.
// Row ids are seat numbers counted from 1. Columns, cells and can_start are
// the game's to fill.
roster :: proc(
    seating: Seating,
    local: r.Seat,
    host: r.Seat = r.NO_SEAT,
    pings: ^dg.Diagnostics = nil,
    allocator := context.temp_allocator,
) -> gui.Roster {
    rows := make([dynamic]gui.Roster_Row, 0, len(seating.names), allocator)

    for &name, i in seating.names {
        seat := r.Seat(i)

        if seat not_in (seating.present + seating.listed) {
            continue
        }

        row := gui.Roster_Row {
            id      = r.seat_number(seat),
            name    = strings.clone(lb.text(&name), allocator),
            leader  = seat == seating.leader,
            host    = seat == host,
            local   = seat == local,
            present = seat in seating.present,
        }

        if seating.ready_up && row.present {
            row.ready = seat in seating.ready ? .Ready : .Waiting
        }

        if pings != nil && row.present {
            if ping := dg.read(pings, seat); ping.known {
                row.ping_ms = i64(ping.round_trip_ms)
            }
        }

        append(&rows, row)
    }

    return {rows = rows[:]}
}

// roster() seen from this session: its local seat, and the host flag on that
// seat when this peer is the authority.
session_roster :: proc(
    s: ^rgd.Session($S, $C, $A, $E, $N),
    seating: Seating,
    pings: ^dg.Diagnostics = nil,
    allocator := context.temp_allocator,
) -> gui.Roster {
    seat := rgd.session_seat(s)
    return roster(seating, seat, s.authority ? seat : r.NO_SEAT, pings, allocator)
}

// The comms history as the chat box draws it, oldest first. A named
// observer's speech reads "Name (observer)"; an unnamed speaker reads
// `unnamed`.
chat_lines :: proc(c: ^co.Comms, unnamed := "Observer", allocator := context.temp_allocator) -> []gui.Chat_Line {
    lines := make([]gui.Chat_Line, c.line_count, allocator)

    for &entry, i in c.lines[:c.line_count] {
        text := strings.clone(string(entry.value.text[:entry.value.length]), allocator)

        if entry.value.kind == .System {
            lines[i] = {
                text   = text,
                system = true,
            }
            continue
        }

        name := unnamed

        if entry.name.length > 0 {
            name = fmt.aprintf(
                "%s%s",
                lb.text(&entry.name),
                entry.seat == r.NO_SEAT ? " (observer)" : "",
                allocator = allocator,
            )
        }

        lines[i] = {
            name = name,
            text = text,
        }
    }

    return lines
}
