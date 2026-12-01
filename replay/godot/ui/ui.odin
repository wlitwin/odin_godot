package replay_godot_ui

// Replay's fill for the stock lobby, chat box and scoreboard views
// (godot:kit/ui, view.odin). Those widgets draw plain values and import no
// netcode, so a Replay game uses them, authored scenes included, without
// importing Kit's session, chat or transport packages:
//
//     import kui "godot:kit/ui"
//     import rui "godot:replay/godot/ui"
//
//     roster := rui.session_roster(self.session, rui.lobby_seats(&world.lobby), &self.diagnostics)
//     kui.lobby_refresh(&self.lobby, roster)
//     kui.chat_refresh(&self.chat, rui.chat_lines(&self.comms))
//
// Replay has no roster events, so games refresh from their frame. Every
// returned string and slice is a copy in `allocator` (temp by default).

import "core:fmt"
import "core:strings"
import kui "godot:kit/ui"
import co "godot:replay/comms"
import lb "godot:replay/lobby"
import dg "godot:replay/telemetry"
import rgd "godot:replay/godot"

// Who sits where. Seat s is names[s - 1] and bit s - 1 of each mask.
Seats :: struct {
    names:   []lb.Name,
    present: u64, // seats connected now
    listed:  u64, // departed seats that keep their row (present seats are always listed)
    ready:   u64, // ready bits, drawn as lamps when `muster` is set
    muster:  bool, // the game is counting ready players
    leader:  u16, // the seat that starts the game; 0 = none
}

// A replay/lobby value's seats: its present members, with ready lamps while
// it waits to start. A member that leaves is reset, so it has no away row.
lobby_seats :: proc(l: ^lb.Lobby($N)) -> Seats {
    return {names = l.names[:], present = l.present, ready = l.ready, muster = l.phase == .Waiting, leader = l.leader}
}

// Would the lobby accept a Start command from `seat` now? The same rule as
// lb.apply's Start verb; put it in Roster.can_start.
lobby_can_start :: proc(l: ^lb.Lobby($N), seat: u16) -> bool {
    return l.phase == .Waiting && seat != 0 && seat == l.leader && lb.all_ready(l) && l.run != max(u32)
}

// The roster of `seats` in seat order, as seen from `local` (0 = an observer).
// `host` is the authority's seat when a player runs it (0 = none or unknown).
// `pings` adds the measured round trip of present seats. Columns, cells and
// can_start are the game's to fill.
roster :: proc(
    seats: Seats,
    local: u16,
    host: u16 = 0,
    pings: ^dg.Diagnostics = nil,
    allocator := context.temp_allocator,
) -> kui.Roster {
    rows := make([dynamic]kui.Roster_Row, 0, len(seats.names), allocator)

    for &name, i in seats.names {
        seat := u16(i + 1)
        bit := u64(1) << uint(i)

        if (seats.present | seats.listed) & bit == 0 {
            continue
        }

        row := kui.Roster_Row {
            id      = int(seat),
            name    = strings.clone(lb.text(&name), allocator),
            leader  = seat == seats.leader,
            host    = host != 0 && seat == host,
            local   = local != 0 && seat == local,
            present = seats.present & bit != 0,
        }

        if seats.muster && row.present {
            row.ready = seats.ready & bit != 0 ? .Ready : .Waiting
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
    seats: Seats,
    pings: ^dg.Diagnostics = nil,
    allocator := context.temp_allocator,
) -> kui.Roster {
    seat := rgd.session_seat(s)
    return roster(seats, seat, s.authority ? seat : 0, pings, allocator)
}

// The comms history as the chat box draws it, oldest first. A named
// observer's speech reads "Name (observer)"; an unnamed speaker reads
// `unnamed`.
chat_lines :: proc(c: ^co.Comms, unnamed := "Observer", allocator := context.temp_allocator) -> []kui.Chat_Line {
    lines := make([]kui.Chat_Line, c.line_count, allocator)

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
                entry.seat == 0 ? " (observer)" : "",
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
