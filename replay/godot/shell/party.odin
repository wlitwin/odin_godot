package replay_godot_shell

import "core:fmt"
import gd "godot:godot"
import auth "godot:replay/authority"
import lb "godot:replay/lobby"
import p "godot:replay/provision"
import rgd "godot:replay/godot"
import transportgd "godot:replay/godot/transport"

// The invite party. When the `room_service` setting names a party service,
// the Host button creates a party with a copyable invite, Join and Watch use a
// pasted invite, and Rejoin returns to the most recent party. Invited players
// are trusted peers, so any of them can host after a handoff or recovery. The
// granted run is a Room the game opens with room_options.

// room_options returns the Room options for a party Launch: the party's
// credentials, session token and successor policy from
// rgd.party_room_options, the session epoch taken from the room rather than
// discovered, and no checkpoint backups for an observer.
room_options :: proc(s: ^Shell($S, $C, $A, $E, $N), options: rgd.Session_Options) -> (rgd.Room_Options, bool) {
    room, ok := rgd.party_room_options(&s.party, options)

    if !ok {
        return {}, false
    }

    room.session.discover_epoch = false

    if options.role == .Observer {
        room.session.replication.accept_checkpoints = false
    }

    return room, true
}

// party_rejoin answers the Rejoin button: it retries a failed party recovery
// of the open Room, or else rejoins the most recent party.
party_rejoin :: proc(s: ^Shell($S, $C, $A, $E, $N), room: ^rgd.Room(S, C, A, E, N), running: bool) {
    if room.ready && room.restore.phase == .Failed && !room.session.ready {
        rgd.room_restore_retry(room)
        return
    }

    party_begin(s, .Rejoin, false, running)
}

// party_copy puts the party invite on the clipboard.
party_copy :: proc(s: ^Shell($S, $C, $A, $E, $N)) {
    if !s.party.invited {
        return
    }

    value := gd.new_string_odin(string(s.party.code[:]))
    defer gd.free_string(value)
    gd.display_server_clipboard_set(gd.singleton_display_server(), value)
}

// party_probe answers a test or tool query about the party, its saves and the
// profile; unknown keys answer 0.
party_probe :: proc(
    s: ^Shell($S, $C, $A, $E, $N),
    session: ^rgd.Session(S, C, A, E, N),
    room: ^rgd.Room(S, C, A, E, N),
    key: string,
) -> gd.Int {
    switch key {
    case "save_completed":
        return gd.Int(room.save.completed)
    case "save_revision":
        return gd.Int(room.save.publication.revision)
    case "save_tick":
        return gd.Int(room.save.publication.point.archive.tick)
    case "save_epoch":
        return gd.Int(room.save.publication.point.scope.epoch)
    case "save_error":
        return gd.Int(room.save.error)
    case "restore_error":
        return gd.Int(room.restore.error)
    case "restore_tick":
        return gd.Int(room.recovery.checkpoint_tick)
    case "restore_publication":
        return gd.Int(room.recovery.from_publication)
    case "profile_ready":
        return gd.Int(profile_available(s))
    case "profile_failed":
        return gd.Int(s.name.failed || s.identity.phase == .Failed)
    case "profile_saved":
        return gd.Int(!s.name.failed && !s.name.dirty && s.name.phase == .Ready)
    case "relay_revision":
        return gd.Int(s.party.relay.revision)
    case "active":
        return gd.Int(s.party.active)
    case "recent":
        return gd.Int(s.party.recent_loaded)
    case "failed":
        return gd.Int(s.party.failed)
    case "invited":
        return gd.Int(s.party.invited)
    case "incarnation":
        return gd.Int(room.options.identity.incarnation)
    case "member":
        return gd.Int(room.options.identity.member)
    case "separate":
        return gd.Int(session != nil && session.ready && session.token != s.token)
    case "observer":
        return gd.Int(session != nil && session.ready && !session.authority && session.client.spectator)
    case "backup":
        return gd.Int(room.options.session.replication.accept_checkpoints)
    }

    return 0
}

@(private)
party_error :: proc(s: ^Shell($S, $C, $A, $E, $N), message: string) {
    s.party.failed = true
    notice(s, message)
}

@(private)
party_open :: proc(s: ^Shell($S, $C, $A, $E, $N)) {
    config := s.config
    service := setting(config, "room_service")

    if service == "" {
        return
    }

    s.party_enabled = true
    local := setting_int(config, "room_local", 0) == 1
    port := setting_int(config, "port", config.port)
    endpoint, valid := auth.endpoint(setting(config, "room_address", "127.0.0.1"), u16(port))

    if !valid || port < 1 || port > 65535 || !p.service_url_valid(service, local) {
        party_error(s, "The party service or gameplay address is invalid.")
        return
    }

    storage, ok := party_store_open(s, local)
    ice, ice_error := transportgd.rtc_ice_settings(fmt.ctprintf("%s_ICE_JSON", config.env))

    if ice_error != .None {
        party_error(s, "The relay configuration is invalid.")
        return
    }

    party := rgd.Party_Config {
        service           = service,
        namespace         = fmt.tprintf("%s-rooms", storage_name(config)),
        content           = config.content,
        endpoint          = endpoint,
        storage           = storage,
        tls               = s.tls,
        local_development = local,
        invite_role       = .Trusted_Peer,
        invite_uses       = u8(N - 1),
        ice_json          = ice,
        relay_credentials = setting_int(config, "room_relay", 0) == 1,
    }
    interval := setting_int(config, "room_checkpoint_ms", 0)

    if interval < 0 {
        party_error(s, "The party save interval is invalid.")
        return
    }

    party.checkpoint_interval_ms = u64(interval)

    if !ok || !rgd.party_open(&s.party, party) {
        party_error(s, "Party credentials could not be opened. Existing data was kept.")
    }

    if !s.party.failed && !s.name.failed {
        notice(s, "Create a party or paste an invite to join.")
    }
}

@(private)
party_begin :: proc(s: ^Shell($S, $C, $A, $E, $N), action: rgd.Party_Action, observer: bool, running: bool) {
    if !s.party_enabled || !s.party.recent_loaded || s.party.active || running || !profile_available(s) {
        return
    }

    name := gd.line_edit_get_text(s.ui.name)
    defer gd.free_string(name)

    if _, ok := lb.name(gd.gd_string_to_odin(name)); !ok {
        notice(s, "Enter a display name.")
        return
    }

    ticket: p.Ticket

    if action == .Join {
        value := gd.line_edit_get_text(s.ui.code)
        defer gd.free_string(value)
        valid: bool
        ticket, valid = p.ticket_parse(gd.gd_string_to_odin(value))

        if !valid {
            notice(s, "Paste a complete party invite.")
            return
        }
    }

    if !rgd.party_begin(&s.party, action, ticket) {
        notice(s, rgd.party_message(&s.party))
        return
    }

    watching := observer || bool(gd.base_button_is_pressed(s.ui.watch))
    s.party_role = action == .Create ? .Host : watching ? .Observer : .Client
    s.party_launched = false
}

// party_launch returns the party's Launch once, when the party grants a run
// and no run is open.
@(private)
party_launch :: proc(s: ^Shell($S, $C, $A, $E, $N), running: bool) -> (Launch, bool) {
    if !s.party_enabled || !s.party.ready || s.party.failed || s.party_launched || running {
        return {}, false
    }

    if s.party.invited {
        gd.set_string(s.ui.code, "text", fmt.ctprintf("%s", string(s.party.code[:])))
    }

    s.party_launched = true
    s.publication_seen = 0
    return {role = s.party_role, manual = true, party = true}, true
}

@(private)
party_status :: proc(s: ^Shell($S, $C, $A, $E, $N), room: ^rgd.Room(S, C, A, E, N), running: bool) {
    u := &s.ui
    gd.canvas_item_set_visible(u.party_row, s.party_enabled)
    gd.canvas_item_set_visible(u.copy_invite, s.party_enabled && room.ready && s.party.invited)

    if !s.party_enabled {
        return
    }

    if !running {
        gd.set_string(u.status, "text", "Choose Solo, create a party or join with an invite.")
    }

    gd.canvas_item_set_visible(u.address_row, false)
    gd.canvas_item_set_visible(u.saved_row, false)
    gd.canvas_item_set_visible(u.resume_row, false)
    gd.canvas_item_set_visible(u.entries[.Watch], false)
    gd.set_string(u.entries[.Host], "text", "CREATE PARTY")
    gd.set_string(u.entries[.Join], "text", "JOIN PARTY")
    busy := running || s.party.active || !s.party.recent_loaded || !profile_available(s)

    for button in u.entries {
        gd.base_button_set_disabled(button, busy)
    }

    gd.line_edit_set_editable(u.code, !busy)
    gd.base_button_set_disabled(u.watch, busy)
    gd.base_button_set_disabled(u.rejoin, busy || s.party.recent_room == 0)
    gd.canvas_item_set_visible(u.copy, s.party.invited)

    if message := rgd.party_message(&s.party); message != "" {
        notice(s, message)
    }

    session := &room.session

    if room.ready && !session.ready {
        if message := rgd.room_restore_message(&room.restore); message != "" {
            notice(s, message)
        }

        if room.restore.phase == .Failed {
            gd.base_button_set_disabled(u.rejoin, false)
            gd.set_string(u.rejoin, "text", "Retry party recovery")
        }
    }

    if room.ready && session.ready {
        writing := room.save.phase == .Checking || room.save.phase == .Uploading
        gd.canvas_item_set_visible(u.save, session.authority)
        gd.base_button_set_disabled(u.save, !session.authority || session.fenced || writing)
        gd.canvas_item_set_visible(u.save_notice, true)

        if writing {
            gd.set_string(u.save_notice, "text", "Saving party progress…")
        } else if room.save.phase == .Failed || room.save.phase == .Interrupted {
            gd.set_string(u.save_notice, "text", "Party save status is uncertain. Try saving again.")
        } else if room.save.completed > s.publication_seen {
            s.publication_seen = room.save.completed
            s.saved_tick = room.save.publication.point.archive.tick
            gd.set_string(u.save_notice, "text", "Party progress saved.")
        }
    }
}

// recovery_status shows the host handoff button to the Room's authority and
// the Room's backup and recovery state under it.
@(private)
recovery_status :: proc(s: ^Shell($S, $C, $A, $E, $N), room: ^rgd.Room(S, C, A, E, N)) {
    u := &s.ui
    gd.canvas_item_set_visible(u.handoff, room.ready && room.session.ready && room.session.authority)
    gd.base_button_set_disabled(u.handoff, !room.ready || room.phase != .Hosting || room.options.successor_seat == 0)
    gd.canvas_item_set_visible(u.recovery, room.ready)

    if room.ready {
        status := rgd.room_backup_status(room)
        gd.set_string(u.recovery, "text", fmt.ctprintf("%s", rgd.room_recovery_message(room, status)))
    }
}
