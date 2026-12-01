package kit_boot

// The session's lifecycle as Godot signals. A script with the standard stack
// opts in with one field:
//
//     My_Game :: struct {
//         owner:         gd.Node2d,
//         ses:           ksess.Session,
//         comms:         kcomms.Comms,
//         boot:          kboot.Boot,
//         using signals: kboot.Session_Signals, // the session's signals
//     }
//
// The node then registers the five signals below, so the editor's Node dock
// lists them for connecting, and any script, Odin or GDScript, can connect to
// them in code. Through `using` they keep their own names (`started`); a
// plain field named `net` would register `net_started` and so on.
//
// With one direct Session_Signals field, the generated `<game>_net_pump`
// calls boot_emit_signals once per frame, after the game's own session-event
// handlers (its `<game>_player_joined` and the like) have run for the frame's
// events. A game that calls boot_pump itself calls boot_emit_signals after
// its own event dispatch. Signals are only emitted from the pump, so nothing
// is emitted while the scene is still running its ready callbacks.

import gd "godot:godot"
import ksess "godot:kit/session"

Session_Signals :: struct {
    // This window took a seat; `me` is its player id.
    seated:         gd.Signal1(int) `gd:"args=me"`,
    // A player joined the session, or took back the seat they held before.
    player_joined:  gd.Signal1(int) `gd:"args=id"`,
    // A player's connection ended. Their seat stays in the roster.
    player_left:    gd.Signal1(int) `gd:"args=id"`,
    // The game began on this window: boot_phase reached .Playing.
    started:        gd.Signal0,
    // boot_phase changed: 0 Menu, 1 Connecting, 2 Lobby, 3 Playing. It is
    // read once per frame, so a phase passed through within one frame is not
    // reported: a host whose role starts the game at once goes from Menu
    // straight to Playing.
    phase_changed:  gd.Signal1(int) `gd:"args=phase"`,
    // The phase phase_changed last reported. It is kept here, not in Boot,
    // so a detach and a new attach still report the change they cause.
    phase_reported: Boot_Phase,
}

// Emit one frame's Session_Signals on `node`: seated, player_joined and
// player_left for `events` (the frame's session events, in order), then
// phase_changed when boot_phase differs from the phase last reported, and
// started when the new phase is .Playing.
boot_emit_signals :: proc(b: ^Boot, s: ^Session_Signals, node: gd.Node, events: []ksess.Event) {
    for ev in events {
        #partial switch e in ev {
        case ksess.Ev_Seated:
            emit_id(node, "seated", u64(e.me))
        case ksess.Ev_Player_Joined:
            emit_id(node, "player_joined", u64(e.id))
        case ksess.Ev_Player_Left:
            emit_id(node, "player_left", u64(e.id))
        }
    }

    phase := boot_phase(b)

    if phase == s.phase_reported {
        return
    }

    s.phase_reported = phase
    emit_id(node, "phase_changed", u64(phase))

    if phase == .Playing {
        gd.emit(cast(gd.Object)node, "started")
    }
}

@(private = "file")
emit_id :: proc(node: gd.Node, signal: string, value: u64) {
    v := i64(value)
    arg := gd.variant_from(&v)
    gd.emit_args(cast(gd.Object)node, signal, arg)
}
