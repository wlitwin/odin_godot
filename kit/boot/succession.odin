package kit_boot

// boot_migration runs host migration for a game: the successor announcement,
// the successor takeover, and the survivors' reconnect attempts.
//
// Every game that migrates would otherwise write the same file: the successor
// announcement on Ev_Backup_Target, the `if successor == me` branch on
// Ev_Succession, the entity wipe, the transport raise, session_host_resume, the
// limited reconnect attempts with their retry signal, `succession_done` on the
// welcome, and the kicked flag. The rendezvous itself belongs to Kit
// (netgd.Succession); this driver handles the orchestration, and the parts
// that are specific to a game stay yours as @(gd_hook) procs, which scriptgen
// wires into the table by name:
//
//     my_game_backup    :: proc(self: ^G, w: ^knet.Writer)  // host: bytes beyond the backup fields
//     my_game_took_over :: proc(self: ^G, r: ^knet.Reader)  // successor: read those bytes, mend, report
//     my_game_wiped     :: proc(self: ^G)                   // every peer: non-entity pools
//     my_game_migrating :: proc(self: ^G, step: kboot.Migrate_Step, target: string, try: int)
//
//     // ready(), after boot_attach (it registers on the attached session):
//     kboot.boot_migration(&self.boot, self, my_game_succ_hooks)
//
// A game turns migration on with Options.host_migration (the Session group's
// Host Migration), which the generated attach hands to boot_migration_setting.
// Every hook is optional.
//
// What only the host knows travels without a hook: the game class's
// gd:"backup" fields (boot_backup_fields) are written at the head of every
// backup and read back on the successor before `_took_over` runs. `_backup`
// and `_took_over` are for a game that sends more than those fields, or that
// has something to mend once it holds them.
//
// The wipe is driven by the entity census: it fires the entity table's `_freed`
// hooks per live entity (the same code that fills the by-type maps empties
// them), then frees the nodes, then fires `_wiped` for the non-entity pools.
// Census hooks only do bookkeeping; never present anything from `_freed`.
//
// Ordering: boot_pump only records a succession; the work runs in
// boot_migrate_pending, which the generated `<snake>_events` calls after the
// game's event hooks, so `<game>_succession` can report on a world that still
// exists and `<game>_took_over` on the one that was just resumed.
//
// Arming follows the session's backup config (it names the targets); the
// hooks only supply bytes and messages. Without session backups, nothing here runs.

import gd "godot:godot"
import knet "godot:kit/net"
import netgd "godot:kit/netgd"
import ksess "godot:kit/session"
import "core:fmt"
import "core:strings"

// The state machine: one owner for the window of time after a host is lost.
// Boot holds the whole record (phase, reconnect tries, room code, next attempt
// time); netgd only provides stateless per-transport operations.
//
//   Idle ──Ev_Host_Left/Ev_Succession──▶ Host_Gone ──first dial──▶ Reconnecting
//     ▲                                      │  ▲                       │
//     └────────── Ev_Welcomed ◀──────────────┘  └───── give-up ◀────────┘
//
// A takeover goes from Host_Gone straight to Idle (the successor is the host).
// The kicked flag is independent: it is a permanent refusal that lasts across
// phases until the next open call sets the config again.
Succ_Phase :: enum u8 {
    Idle, // no window: the host is alive (or this peer is the host)
    Host_Gone, // the takeover and rejoin window is open; no reconnect attempts running
    Reconnecting, // reconnect attempts are live (native: dials follow each Ev_Succession refire; web: the join-attempt pump owns them)
}

// The generated thunk table: plain data, like Entity_Kind (state lives on
// Boot; generated code carries no globals that could differ between script dlls).
Succ_Hooks :: struct {
    backup:    proc(game: rawptr, w: ^knet.Writer), // nil = nothing beyond the backup fields
    took_over: proc(game: rawptr, r: ^knet.Reader), // nil = resume silently
    wiped:     proc(game: rawptr), // nil = no non-entity pools
    migrating: proc(game: rawptr, step: Migrate_Step, target: string, try: int), // nil = no messages
}

// Every step that host migration can reach: messages only, never actions (Kit
// has already acted; the hook reports it). The frozen world stays on screen for
// the manual steps: Kit never tears down a scene it cannot rebuild.
Migrate_Step :: enum u8 {
    Taking_Over, // successor: the announcement named this peer, so the takeover starts now (reported once,
    // even when a duplicated host-loss signal queues the succession twice in one batch)
    Reconnecting, // native: the rendezvous is being dialed (target = "addr:port")
    Joining_Room, // web: a join request went out to the reserved room (target = the code)
    No_Successor, // no usable successor info: the manual flow is all there is
    Reconnect_Failed, // the dial itself refused (ENet create or signaling socket)
    Gave_Up, // out of tries: the manual flow takes over
    No_Backup, // successor: designated but never sent a backup (the host was lost inside the refresh window)
    Raise_Failed, // successor: the transport refused (port taken, or the signaling server refused)
    Resume_Corrupt, // successor: the backup snapshot did not parse
}

// The generated attach's migration line: turn host migration on when the game
// asked for it (Options.host_migration, the Session group's Host Migration),
// with whatever hooks the game declares; a game needs none. Two mismatches
// are reported once, as warnings, because either would otherwise pass in
// silence: hooks declared in a game whose setting is off never run, and a
// game with a simulation lane cannot hand over, so the setting does nothing
// there.
boot_migration_setting :: proc(b: ^Boot, on: bool, game: rawptr, hooks: Succ_Hooks) {
    if !on {
        if hooks.backup != nil || hooks.took_over != nil || hooks.wiped != nil || hooks.migrating != nil {
            gd.warn(
                "This game declares host migration hooks, but Host Migration is off in its Session group (Options.host_migration): the hooks never run, and the game ends for the other players when its host leaves.",
            )
        }

        return
    }

    if b.lane != nil {
        gd.warn(
            "Host Migration is on, but a game with a simulation lane cannot hand a running game to another player. The setting is ignored.",
        )
        return
    }

    boot_migration(b, game, hooks)
}

// Set up host migration. Call once in ready, after boot_attach. `game` is
// the game's script struct, which the hooks receive; every hook may be nil.
// The generated attach calls this through boot_migration_setting; a game
// that writes its own attach calls it when it wants migration.
boot_migration :: proc(b: ^Boot, game: rawptr, hooks: Succ_Hooks) {
    assert(b.ses != nil, "boot_migration comes AFTER boot_attach — it registers on the attached session")
    assert(
        b.lane == nil,
        "host migration is coop-lane only for now: a sim lane's authority cannot migrate (the lane would need a rebuild + input epoch care)",
    )
    b.succ_game = game
    b.succ_hooks = hooks
    b.succ_armed = true
    boot_succ_blob_install(b)
}

// Give the session its blob callback once there is something to put in the
// blob. boot_migration and boot_backup_fields both end here, so the order in
// which a game's ready calls them does not matter.
@(private)
boot_succ_blob_install :: proc(b: ^Boot) {
    if b.ses != nil && b.succ_armed && (b.fields_write != nil || b.succ_hooks.backup != nil) {
        ksess.session_set_backup_blob(b.ses, b, boot_succ_blob)
    }
}

// The session's blob callback: the game's gd:"backup" fields, then whatever
// its `_backup` hook adds.
@(private = "file")
boot_succ_blob :: proc(user: rawptr, w: ^knet.Writer) {
    b := cast(^Boot)user

    if b.fields_write != nil {
        b.fields_write(b.fields_game, w)
    }

    if b.succ_hooks.backup != nil {
        b.succ_hooks.backup(b.succ_game, w)
    }
}

// ---- the migration cases of the Kit-side event table ------------------------
//
// These are the bodies that the exhaustive switch in forward.odin names. Each
// checks the armed flag itself, so the table reads as one line per event and a
// game that never called boot_migration has no migration to run.

// The host designated a new backup holder: announce the successor's address
// now (there is nothing to wipe), so survivors already hold it when the host
// goes away.
@(private)
boot_succ_announce :: proc(b: ^Boot, holder: knet.Player_Id) {
    if !b.succ_armed || !b.ses.is_host {
        return
    }

    _, _ = netgd.succession_announce(&b.succ, &b.wire, holder)
}

// The host is gone: open the takeover/rejoin window. Never demotes live
// reconnect attempts.
@(private)
boot_succ_lost :: proc(b: ^Boot) {
    if !b.succ_armed {
        return
    }

    if b.succ_phase == .Idle {
        b.succ_phase = .Host_Gone
    }
}

// A succession is only recorded here; the work waits for
// boot_migrate_pending, which the generated `<snake>_events` calls after the
// game's event hooks, so `<game>_succession` reports on a world that still exists.
@(private)
boot_succ_noted :: proc(b: ^Boot, successor: knet.Player_Id) {
    if !b.succ_armed || b.ses.is_host {
        return // a takeover queued a stale duplicate behind itself, so ignore it here too
    }

    if b.succ_phase == .Idle {
        b.succ_phase = .Host_Gone // a succession implies the loss (the batch order is not ours)
    }

    b.succ_pending = successor
    b.succ_has_pending = true
}

// Seated means the host exists by definition, so the window closes here
// (connection-lost signals arriving mid-rejoin must not reopen it against the
// live host).
@(private)
boot_succ_seated :: proc(b: ^Boot) {
    if !b.succ_armed {
        return
    }

    boot_succ_end(b)
}

// A kicked player never reconnects to a session that removed them: a
// permanent refusal that lasts across phases until the next open call sets the config again.
@(private)
boot_succ_kicked :: proc(b: ^Boot) {
    if !b.succ_armed {
        return
    }

    b.succ_kicked = true
}

// The window closes (a seat arrived, a takeover completed, or a give-up ended
// the attempts): back to Idle, counter zeroed, any live web room released.
@(private = "file")
boot_succ_end :: proc(b: ^Boot) {
    b.succ_phase = .Idle
    b.succ_tries = 0

    if b.succ_room != "" {
        delete(b.succ_room)
        b.succ_room = ""
    }
}

// The web join-attempt pump, one pulse per frame (does nothing on native or when
// idle). The retry policy lives here: netgd only dials, and this machine
// decides when. The successor needs a moment to open the reserved room and a
// browser cannot block, so each attempt closes the failed socket and dials
// again on the gap timer.
@(private)
boot_succ_pulse :: proc(b: ^Boot, now: f64) {
    if !b.succ_armed || b.succ_phase != .Reconnecting || b.succ_room == "" {
        return
    }

    if now < b.succ_next {
        return
    }

    if b.succ_tries >= netgd.SUCC_RECONNECT_TRIES {
        room := strings.clone(b.succ_room, context.temp_allocator)
        tries := b.succ_tries
        netgd.web_close(&b.wire) // release the half-open join attempt as we give up
        boot_succ_end(b)
        b.succ_phase = .Host_Gone // the window stays open for the human flow
        boot_succ_report(b, .Gave_Up, room, tries)
        return
    }

    b.succ_tries += 1
    b.succ_next = now + netgd.SUCC_RECONNECT_GAP
    rv := netgd.Rendezvous {
        kind = .Web_Room,
        code = b.succ_room,
    }

    if netgd.succession_dial(&b.succ, &b.wire, rv) {
        boot_succ_report(b, .Joining_Room, b.succ_room, b.succ_tries)
    }
    // A refused signaling socket just waits for the next gap; the timer tries again.
}

// The deferred work: the generated `<snake>_events` calls this after
// dispatching the frame's event hooks. It is the branch every migrating game
// would otherwise write by hand.
boot_migrate_pending :: proc(b: ^Boot) {
    if !b.succ_armed || !b.succ_has_pending {
        return
    }

    successor := b.succ_pending
    b.succ_has_pending = false

    if b.succ_kicked {
        return
    }

    if successor == b.ses.me {
        // The successor's report goes through the drain, not the raw event: a
        // duplicated host-loss signal queues Ev_Succession twice in one batch,
        // and the bare `_succession` event hook hears both, while this arm runs exactly once.
        boot_succ_report(b, .Taking_Over, "", 0)
        _ = boot_take_over(b)
    } else {
        boot_reconnect(b)
    }
}

// The successor: wipe, raise the promised transport, resume the run as its host,
// and hand the game its blob. Public: a manual Resume button drives the same
// sequence the automatic path does. False = already reported through `_migrating`
// (no backup, raise refused, or corrupt snapshot); the frozen world stays.
boot_take_over :: proc(b: ^Boot) -> bool {
    if !b.succ_armed || b.ses == nil || b.ses.is_host || b.succ_phase == .Idle {
        return false // no window: hosts do not take over, and neither does a live seat
    }

    blob, snapshot, ok := ksess.session_backup_parts(b.ses)

    if !ok {
        boot_succ_report(b, .No_Backup, "", 0)
        return false
    }

    me := b.ses.me
    boot_entities_wipe(b)

    if !netgd.succession_raise(&b.succ, &b.wire) {
        boot_succ_report(b, .Raise_Failed, "", 0)
        return false
    }

    if !ksess.session_host_resume(b.ses, me, b.succ.name, snapshot) {
        boot_succ_report(b, .Resume_Corrupt, "", 0)
        return false
    }

    boot_succ_end(b) // the successor is now the host: the window is over
    r := knet.reader_make(blob)

    // The blob starts with the game's gd:"backup" fields (boot_succ_blob).
    // They fail to read only from a damaged blob; this peer is the host by
    // now, so it carries on with the fields it has and says so.
    if b.fields_read != nil && !b.fields_read(b.fields_game, &r) {
        boot_succ_report(b, .Resume_Corrupt, "", 0)
        return true
    }

    if b.succ_hooks.took_over != nil {
        b.succ_hooks.took_over(b.succ_game, &r)
    }

    return true
}

// A survivor: decode the successor's address (none = no wipe: the frozen
// world stays, with a message, instead of being torn down), then wipe and go
// find the successor. Public: the manual rejoin button. Ev_Succession fires
// again on every failed native reconnect; the single tries counter turns that
// signal into a bounded number of reconnect attempts (web join attempts count
// against the same counter, via the pump).
boot_reconnect :: proc(b: ^Boot) {
    if !b.succ_armed || b.ses == nil || b.ses.is_host || b.succ_phase == .Idle {
        return
    }

    if b.succ_room != "" {
        return // the pump owns the live web attempts: a stale refire
    }

    // Decode and copy the successor's address before anything restarts the
    // session: the record's strings view successor_info, which a dial frees
    // (temporary storage: the `_migrating` hook fires this frame; the room
    // clone below is owned).
    _, sinfo := ksess.session_successor(b.ses)
    rv, named := netgd.succession_decode(sinfo)

    if !named {
        boot_succ_report(b, .No_Successor, "", 0)
        return
    }

    switch rv.kind {
    case .Native_Addr:
        if b.succ_tries >= netgd.SUCC_RECONNECT_TRIES {
            boot_succ_report(b, .Gave_Up, "", b.succ_tries)
            return
        }

        b.succ_tries += 1
        b.succ_phase = .Reconnecting
        target := fmt.tprintf("%s:%d", rv.addr, rv.port)
        rv.addr = strings.clone(rv.addr, context.temp_allocator)
        boot_entities_wipe(b)

        if netgd.succession_dial(&b.succ, &b.wire, rv) {
            boot_succ_report(b, .Reconnecting, target, b.succ_tries)
        } else {
            boot_succ_report(b, .Reconnect_Failed, target, b.succ_tries)
        }
    case .Web_Room:
        // Arm the join-attempt pump: own the room (every attempt restarts the
        // session, which frees the successor record under the view) and give
        // the successor a moment.
        b.succ_room = strings.clone(rv.code)
        b.succ_tries = 0
        b.succ_next = b.succ_now + netgd.SUCC_RECONNECT_HEADSTART
        b.succ_phase = .Reconnecting
        boot_entities_wipe(b)
        netgd.web_close(&b.wire) // close the dead run's socket; the pump dials again
        boot_succ_report(b, .Joining_Room, b.succ_room, 0)
    case .None:
        boot_succ_report(b, .No_Successor, "", 0)
    }
}

// The census-driven wipe: fire each live entity's `_freed` hook while the
// previous registry still resolves it (the by-type maps empty through the same
// code that filled them), free the nodes, then call `_wiped` for the non-entity
// pools. This is also the back-to-lobby wipe: boot_entities_clear with the
// game's bookkeeping carried along.
boot_entities_wipe :: proc(b: ^Boot) {
    if b.ses != nil {
        for id, type in b.ent_types {
            for &k in b.ent_kinds {
                if k.type != type || k.freed == nil {
                    continue
                }

                if e, ok := knet.registry_get(&b.ses.reg, id); ok {
                    k.freed(b.ent_game, e.entity, id)
                }

                break
            }
        }
    }

    boot_entities_clear(b)

    if b.succ_armed && b.succ_hooks.wiped != nil {
        b.succ_hooks.wiped(b.succ_game)
    }
}

@(private = "file")
boot_succ_report :: proc(b: ^Boot, step: Migrate_Step, target: string, try: int) {
    if b.succ_hooks.migrating != nil {
        b.succ_hooks.migrating(b.succ_game, step, target, try)
    }
}

// Succession config capture: the transport open procedures call this so
// migration knows the run's shape without any game config. The rendezvous kind
// names the form this run's successor announcement will carry (.Native_Addr
// for ENet, .Web_Room for WebRTC rooms; a Steam lobby kind is not available).
// The name is cloned: callers of the open procedures pass temporary strings.
boot_succ_config :: proc(b: ^Boot, kind: netgd.Rendezvous_Kind, port: int, url: string, token: u64, name: string) {
    b.succ.kind = kind
    b.succ.base_port = port
    b.succ.token = token

    if b.succ_name != "" {
        delete(b.succ_name)
    }

    b.succ_name = strings.clone(name)
    b.succ.name = b.succ_name

    if kind == .Web_Room {
        if b.succ_url != "" {
            delete(b.succ_url)
        }

        b.succ_url = strings.clone(url)
        b.succ.signal_url = b.succ_url
    }

    b.succ_kicked = false
    boot_succ_end(b)
}
