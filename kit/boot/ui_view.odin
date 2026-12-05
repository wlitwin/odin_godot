package kit_boot

// Kit's fill for the stock widgets' views (godot:ui, view.odin). The lobby,
// chat box and scoreboard draw plain values; these procedures read them off a
// Kit Session and Comms, and the boot_*_refresh trio repaints Boot's own
// widgets with them. Boot calls the trio on the session and chat events it
// drains; a game calls one when it shows a widget between events (the held
// scoreboard) or keeps its own ready flag (the ready indicator in the lobby).

import kcomms "godot:kit/comms"
import ksess "godot:kit/session"
import gui "godot:ui"
import "core:fmt"

// The session's roster as the lobby and scoreboard draw it: every seat but a
// dedicated server's, in Player_Id (join) order. The host marker follows the
// transport seat of the authority, not player id 1, because a resumed host
// returns under its previous id. Columns are the stat registry's, resolved by name.
// `ready` (the game's ready flag, see ksess.muster_tally) adds ready indicators
// and requires everyone to be ready for can_start; without it can_start means
// the host has at least `min_players` present players. Temp-allocated by default.
session_roster_view :: proc(
    s: ^ksess.Session,
    min_players := 2,
    ready: ksess.Ready_Proc = nil,
    allocator := context.temp_allocator,
) -> gui.Roster {
    roster := ksess.session_roster(s, allocator)
    host := ksess.session_host(s)
    names := ksess.session_stat_names(s)
    columns := make([]string, len(names), allocator)
    copy(columns, names)
    rows := make([dynamic]gui.Roster_Row, 0, len(roster), allocator)

    for p in roster {
        if p.dedicated {
            continue
        } // infrastructure, not a player: no row

        row := gui.Roster_Row {
            id       = int(p.id),
            name     = p.name,
            leader   = p.id == host,
            host     = p.id == host,
            local    = p.id == s.me,
            present  = p.connected,
            watching = p.spectator,
            ping_ms  = ksess.session_stat(s, p.id, ksess.STAT_PING),
            cells    = make([]string, len(names), allocator),
        }

        if ready != nil && p.connected && !p.spectator {
            row.ready = ready(s, p.id) ? .Ready : .Waiting
        }

        for name, i in names {
            if col, has := ksess.session_stat_find(s, name); has {
                row.cells[i] = fmt.aprintf("%d", ksess.session_stat(s, p.id, col), allocator = allocator)
            }
        }

        append(&rows, row)
    }

    can_start := false

    if ready != nil {
        can_start = ksess.muster_can_start(s, min_players, ready)
    } else {
        // players_only: a dedicated server's own seat is not a player and does
        // not count toward min_players.
        can_start = s.is_host && ksess.session_count(s, connected_only = true, players_only = true) >= min_players
    }

    return {rows = rows[:], columns = columns, can_start = can_start}
}

// The comms log as the chat box draws it, oldest first. Departed players stay
// in the roster, so their lines keep their names. Temp-allocated by default.
comms_chat_view :: proc(c: ^kcomms.Comms, allocator := context.temp_allocator) -> []gui.Chat_Line {
    log := kcomms.comms_lines(c)
    lines := make([]gui.Chat_Line, len(log), allocator)

    for line, i in log {
        lines[i] = {
            name   = kcomms.comms_line_name(c, line),
            text   = line.text,
            system = line.player == kcomms.SYSTEM_LINE,
        }
    }

    return lines
}

// The local player's ping in ms, read from the replicated stat column the
// session feeds automatically, so it answers on the host (from its own per-peer
// clock) and on every client (the host sends it) alike, with either replication
// model. Net_Stats.rtt_ms takes it; jitter is host-only (session_clock).
session_ping_ms :: proc(s: ^ksess.Session) -> f64 {
    return f64(ksess.session_stat(s, s.me, ksess.STAT_PING))
}

// Repaint Boot's lobby rows. `ready` adds the ready indicators (session_roster_view).
boot_lobby_refresh :: proc(b: ^Boot, ready: ksess.Ready_Proc = nil) {
    gui.lobby_refresh(&b.ui, session_roster_view(b.ses, b.min_players, ready))
}

// Repaint Boot's scoreboard — call before showing it outside boot_keys_frame.
boot_score_refresh :: proc(b: ^Boot) {
    gui.score_refresh(&b.score, session_roster_view(b.ses, b.min_players))
}

// Repaint Boot's chat box from its comms log.
boot_chat_refresh :: proc(b: ^Boot) {
    gui.chat_refresh(&b.chat, comms_chat_view(b.comms))
}
