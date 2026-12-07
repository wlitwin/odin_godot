package kit_boot

// The table of session events that Kit itself handles. Every event variant is
// named in one switch.
//
// The game-facing half of session-event delivery is complete by construction:
// scriptgen's SESSION_EVENTS table generates the dispatch and its role checks,
// so a game cannot half-wire a reaction it declared. Kit's own half is the
// set of forwards that exist so that no game has to remember them (the
// lane's ownership move in boot_pump, the lane's player drop, the succession
// state machine in succession.odin). If these were separate `#partial switch`
// statements, each listing only the variants its author thought about, a new
// session event with a lane or succession consequence would compile cleanly
// with its forward missing, and the symptom would appear later (for example,
// the host keeping a departed seat's input buffers every tick).
//
// So the enumeration is one switch, and it is not `#partial`, which means
// every variant must be named or the package does not build. Variants with no
// Kit-side consequence are named too, with an empty body and the one word that
// says why it is empty. That word is the review, and it makes this a decision
// table instead of a list of empty cases. Adding an Event variant fails to
// compile until somebody has decided what it does, the same mechanism
// SES_KIND_COUNT and the wire revision registration use.
//
// This is Kit's table only. Every event still passes out of boot_pump
// untouched for the game's own generated dispatch; nothing here consumes an
// event on a game's behalf, and nothing here is a place to put game logic.

import ksess "godot:kit/session"
import kxfer "godot:kit/xfer"
import ksim "godot:kit/sim"
import gui "godot:ui"

@(private)
boot_forward :: proc(b: ^Boot, ev: ksess.Event) {
    switch e in ev {

    // ---- seats -------------------------------------------------------------

    case ksess.Ev_Seated:
    // Every role's "I hold a seat now". The game's `_seated` hook is the
    // place for per-seat setup; boot's own seat-time work waits for the
    // client's Ev_Welcomed below (the host never had a welcome to wait for).

    case ksess.Ev_Welcomed:
        boot_succ_seated(b) // seated means a host exists: any reconnect window closes
        // The roster arrived with the welcome: paint it now, not at the next change.
        boot_lobby_refresh(b)
        boot_score_refresh(b)
        gui.lobby_set_status(&b.ui, "Seated — waiting for the host to start")

    case ksess.Ev_Player_Joined:
        roster_changed(b)

        if b.album != nil && b.ses != nil && b.ses.is_host {
            // The album's join-time catch-up: every kept payload is replayed to the
            // newcomer, addressed and paced, so a registered album reaches
            // its late joiners.
            kxfer.album_welcome(b.album, e.id)
        }

    case ksess.Ev_Player_Left:
        // The lane hears departures the same way it hears ownership moves, so
        // no game has to remember it: without the drop, the host would keep
        // the departed seat's input buffers every tick and their entities
        // would coast on held inputs.
        if b.lane != nil {
            ksim.lane_drop_player(b.lane, e.id)
        }

        roster_changed(b)

    case ksess.Ev_Host_Left:
        if boot_run_over(b) && !b.succ_armed && b.ses.joined {
            // No migration is declared, so nothing can carry this run on.
            // Leaving it on screen would show a world that never moves again,
            // with the lobby hidden: end it instead (Boot.run_over). The line
            // says what this window knows: a host that closed its game and a
            // host that became unreachable look the same from here.
            gui.lobby_set_status(&b.ui, "Lost the connection to the host")
            b.run_over = true
            break
        }

        boot_succ_lost(b) // the takeover and rejoin window opens
        gui.lobby_set_status(&b.ui, "The host left — round over")
    // The phase deliberately stays put: the seat outlives the socket, and
    // succession may seat it again; the welcome moves the phase, not the loss.

    case ksess.Ev_Join_Failed:
        boot_back_to_menu(b, "Could not reach the host")

    case ksess.Ev_Join_Denied:
        // The host said no deliberately, so say which reason. (Setting only a phase
        // value would leave the lobby frozen on "Joining..." with the menu
        // buttons still hidden, for every refusal reason.)
        boot_back_to_menu(b, deny_message(e.reason))

    case ksess.Ev_Kicked:
        boot_succ_kicked(b) // a kicked player never reconnects to a successor
        boot_back_to_menu(b, "Removed from the room")

        if boot_run_over(b) {
            // The seat is gone for good, so the world it showed goes too: a
            // later Host or Join from this lobby starts from an empty screen.
            b.run_over = true
        }

    // ---- migration ----------------------------------------------------------

    case ksess.Ev_Backup_Target:
        boot_succ_announce(b, e.player) // host: announce this successor's address

    case ksess.Ev_Succession:
        boot_succ_noted(b, e.successor) // only recorded here; the work waits for the event hooks

    case ksess.Ev_Backup_Received:
    // Storage. The session already holds the blob (opaque until a resume
    // parses it); nothing on this side of the wire acts on its arrival.

    // ---- the world reaching this screen -------------------------------------

    case ksess.Ev_Spawned, ksess.Ev_Resynced, ksess.Ev_State_Applied:
        // The one fact boot_phase cannot read off the session: the world is on
        // this screen. Every role lands here (a raw host's own first spawn
        // too), which is what lets the direct path (netgd and ksess without boot)
        // report a correct phase without boot's open procedures ever being used. (A
        // boot host with the generated dispatcher hears its own spawns at the
        // send instead (boot_born, entities.odin) and sets this flag via
        // world_pending in the same pump; only its Ev_Spawned skips this arm.)
        b.world_seen = true

    case ksess.Ev_Despawned:
    // Factory. The removal already ran through boot_free_entity (node
    // freed, ledger cleared, lane_untrack forwarded there) before this
    // event was queued. A second forward here would be a double free.

    case ksess.Ev_Owner_Changed:
        // The lane must always hear ownership moves (predicted to watched, whose
        // inputs drive it, whom rewinds spare); it is forwarded here so no game
        // has to remember it.
        if b.lane != nil {
            ksim.lane_set_owner(b.lane, e.id, e.owner)
        }

    case ksess.Ev_Entity_Changed:
    // Game-facing. Optional per-entity change notice (Session_Config
    // .change_events) for games that drive presentation from it; Kit
    // sets up nothing per entity.

    case ksess.Ev_Blob_Changed:
    // Game-facing. The blob's meaning belongs entirely to the game.

    // ---- stats, profiles, commands ------------------------------------------

    case ksess.Ev_Stats_Updated:
        boot_score_refresh(b)

    case ksess.Ev_Profile_Changed:
    // Game-facing. No Kit widget reads profile rows: the stock scoreboard
    // shows the stat table (Ev_Stats_Updated, above) and the roster shows
    // names. A Kit widget that adds a profile column would add its repaint
    // here.

    case ksess.Ev_Command_Executed:
    // Authority notice. The command already ran inside the session; this
    // is the host's report of it, for scoreboards and logs.

    case ksess.Ev_Command_Confirmed, ksess.Ev_Command_Rejected:
    // Simulation wire. The lane learns every verdict on its own channel
    // (lane_handle, then cmd_settle, which re-runs the surviving chain and
    // removes a refused fire's predicted spawn). Forwarding the session's
    // copy would settle each verdict twice.

    case nil:
    // A polled event is never nil: session_poll hands back what the queue
    // was appended, and nothing appends the zero value. It is named because the
    // switch is exhaustive, which is the point of this file.
    }
}

// Whether Boot ends a run that cannot continue on this screen: the host was
// lost with no migration declared, or the host removed this player. It does
// so for a game on the default session flow, whose lobby follows the phase
// and so comes back with the reason, and it leaves a game that runs its own
// flow to decide for itself in `<game>_host_left` and `<game>_kicked`.
//
// A simulation lane has to be set up again for the next run, so a game with
// one needs the rebuild procedure the generated attach gives boot_lane. A
// lane with a physics world attached is left alone: the attachment is not
// part of that setup. Such a game ends the run with `<game>_net_detach`
// followed by `<game>_net_attach`.
@(private)
boot_run_over :: proc(b: ^Boot) -> bool {
    if !b.lobby_follows || b.ses == nil || b.ses.is_host {
        return false
    }

    return b.lane == nil || (b.lane_rebuild != nil && ksim.lane_world_status(b.lane) == .Unsupported)
}

// The three ways a seat ends before it began: a refusal, a denial, a kick.
// Each must put the menu back with a status line. If only a phase value were set, the
// player would see a lobby stuck on "Joining..." with the menu buttons still
// hidden. The join-code path does the same when it fails (boot_code_pulse's
// .Failed arm); this applies it to the other three.
@(private)
boot_back_to_menu :: proc(b: ^Boot, status: string) {
    gui.lobby_set_status(&b.ui, status)
    gui.lobby_show_menu(&b.ui, true, false)
}

// Deny_Reason in a sentence. The switch is exhaustive (not `#partial`), for the same
// reason the table above is: a new reason must be given a sentence, not
// silently shown as another one.
@(private = "file")
deny_message :: proc(reason: ksess.Deny_Reason) -> string {
    switch reason {
    case .Full:
        return "The room is full"
    case .Locked:
        return "The host locked the room"
    case .Banned:
        return "You are not welcome in this room"
    case .Version:
        return "Different build — the host refused the version"
    }

    return "The host said no"
}
