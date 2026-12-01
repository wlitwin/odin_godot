package replay_godot_shell

// The session shell: the lobby around a Replay game's session. It reads the
// game's launch settings, keeps the player profile (identity and display
// name), runs invite parties, keeps the browser save slot, and drives the
// lobby controls that present them. The game keeps its World, its Session or
// Room, its own controls, and every gameplay decision.
//
//     SHELL :: shellgd.Config{env = "RSL", name = "slopball", content = game.CONTENT, port = 49570}
//     Shell :: shellgd.Shell(game.World, game.Control, game.Action, game.Event, game.SEATS)
//
//     // _ready, once the lobby is in the tree:
//     shellgd.open(&self.shell, SHELL, game.model(), self.owner, self.status)
//
//     // _process; `ready` is the game's own "a run is open" flag:
//     if launch, ok := shellgd.frame(&self.shell, self.session, self.ready); ok {
//         start_run(self, launch)
//     }
//
//     // after the game updates its own lobby controls:
//     shellgd.status(&self.shell, self.session, &self.room, self.ready)
//
// See README.md for the scene layout, the launch settings and the stored files.

import "core:fmt"
import "core:strconv"
import "core:strings"
import gd "godot:godot"
import "godot:gdext"
import net "godot:replay/net"
import rgd "godot:replay/godot"
import storagegd "godot:replay/godot/storage"

// Config holds a game's fixed shell facts. Declare it once as a constant and
// pass it to open and to setting/setting_int.
Config :: struct {
    // Launch-setting prefix. With env = "RSL" the setting `room_service` is
    // the RSL_ROOM_SERVICE environment variable, else the `--room_service`
    // command-line argument, else `?room_service=` in the page URL on web.
    env:     string,
    // Storage name. With name = "slopball" the profile, party credentials and
    // saves use the names listed in README.md.
    name:    string,
    content: u64, // the game's content identity, shared with its Model
    port:    int, // gameplay port when the `port` setting is unset
    player:  string, // display name before the player chooses one ("" = "Player")
    slot:    string, // browser save slot when the `save_slot` setting is unset ("" = "save")
}

// Launch asks the game to open a run. frame and enter return one; the game
// passes it to its own procedure that builds Session_Options and opens the
// Session or Room.
Launch :: struct {
    role:   rgd.Session_Role,
    manual: bool, // chosen from the lobby rather than a launch setting
    resume: bool, // resume the saved run instead of starting a new one
    party:  bool, // granted by the invite party: open a Room with room_options
}

// The lobby's four entry buttons, in the order of the Buttons row.
Entry :: enum u8 {
    Solo,
    Host,
    Join,
    Watch,
}

// The lobby controls the shell drives, found under the owner node at the
// paths listed in README.md.
Controls :: struct {
    status:                                        gd.Label,
    notice, chat_notice, save_notice:              gd.Label,
    saved_label, recovery:                         gd.Label,
    name, address, save_path, code:                gd.Line_Edit,
    port:                                          gd.Spin_Box,
    entries:                                       [Entry]gd.Button,
    resume:                                        [2]gd.Button, // Solo, Host
    watch, rejoin, copy:                           gd.Base_Button,
    save, leave, copy_invite, handoff:             gd.Button,
    address_row, saved_row, resume_row, party_row: gd.Canvas_Item,
}

Shell :: struct($S, $C, $A, $E: typeid, $N: int) {
    config:                               Config,
    model:                                net.Model(S, C, A, E, N),
    ui:                                   Controls,
    opened:                               bool,
    pending:                              Launch,
    has_pending:                          bool,

    // The player profile. token is the identity a direct session uses.
    token:                                net.Token,
    name:                                 storagegd.Name_Profile,
    identity:                             storagegd.Browser_Identity,
    persist, identity_ready, name_loaded: bool,

    // The invite party, present when the `room_service` setting is set.
    party:                                rgd.Party,
    party_enabled, party_launched:        bool,
    party_role:                           rgd.Session_Role,
    store:                                Party_Store,
    tls:                                  gd.Tls_Options,
    publication_seen:                     u64,

    // The browser save slot (web builds only).
    slot:                                 rgd.Browser_Checkpoint(S, C, A, E, N),
    receipt_seen:                         u64,
    slot_loading:                         bool,

    // The latest completed save of the current run: a browser slot write, a
    // party publication, or a file save the game records here itself.
    saved_tick, saved_hash:               u64,
}

// setting reads the launch setting `name` (lowercase, "room_service") through
// the config's prefix: <ENV>_<NAME>, then `--<name>`, then `?<name>=` on web.
// "" counts as unset. Temp-allocated.
setting :: proc(config: Config, name: string, fallback := "") -> string {
    key: cstring

    if config.env != "" {
        key = fmt.ctprintf("%s_%s", config.env, strings.to_upper(name, context.temp_allocator))
    }

    return gd.launch_param(key, name, fallback)
}

// setting_int reads a launch setting as an integer: `fallback` when unset and
// -1 when set to something that is not an integer, so a range check on a
// count, port or interval rejects it.
setting_int :: proc(config: Config, name: string, fallback: int) -> int {
    text := setting(config, name)

    if text == "" {
        return fallback
    }

    value, ok := strconv.parse_int(text)
    return ok ? value : -1
}

// open finds the lobby controls under `owner`, fills the name, address, port
// and save fields, opens the profile and, when the `room_service` setting is
// set, the invite party. `status` is the game's status line.
//
// `persist = false` keeps the identity and name in memory only; the `token`
// setting and `persist=0` do the same. `role` is the role to launch when the
// `role` setting is unset ("" shows the lobby). A launch role waits for the
// profile and, for `resume=1` on web, for the save slot read; frame returns
// it then.
//
// Returns false, after reporting the missing paths, when the scene lacks a
// required control. Party and profile problems appear in the lobby notice and
// do not fail open.
open :: proc(
    s: ^Shell($S, $C, $A, $E, $N),
    config: Config,
    model: net.Model(S, C, A, E, N),
    owner: gd.Node,
    status: gd.Label,
    persist := true,
    role := "",
) -> bool {
    if s.opened {
        return false
    }

    s.config, s.model = config, model

    if !controls_find(&s.ui, owner, status) {
        return false
    }

    s.opened = true
    u := &s.ui
    gd.connect_to(u.rejoin, "pressed", owner, "on_rejoin_party")
    gd.connect_to(u.copy, "pressed", owner, "on_copy_party")
    gd.connect_to(u.copy_invite, "pressed", owner, "on_copy_party")
    gd.connect_to(u.handoff, "pressed", owner, "handoff")

    when gd.IS_WEB {
        path := setting(config, "save_slot", config.slot != "" ? config.slot : "save")
    } else {
        path := setting(config, "save", fmt.tprintf("user://%s.replay", config.name))
    }

    gd.set_string(u.save_path, "text", fmt.ctprintf("%s", path))
    gd.set_string(u.address, "text", fmt.ctprintf("%s", setting(config, "address", "127.0.0.1")))
    gd.range_set_value(u.port, f64(setting_int(config, "port", config.port)))
    profile_open(s, persist)
    party_open(s)

    if launch_role, ok := role_parse(setting(config, "role", role)); ok {
        s.pending = {
            role   = launch_role,
            resume = setting_int(config, "resume", 0) == 1,
        }
        s.has_pending = true
    }

    return true
}

// close releases the party, its credential store, the save slot and the
// profile. Close the game's Room first: the Room borrows the party.
close :: proc(s: ^Shell($S, $C, $A, $E, $N)) {
    rgd.party_close(&s.party)
    party_store_close(&s.store)
    unref(s.tls)
    rgd.browser_checkpoint_close(&s.slot)
    storagegd.browser_identity_close(&s.identity)
    storagegd.name_profile_close(&s.name)
    s^ = {}
}

// frame advances the profile, the browser save slot and the party once per
// frame. It returns a Launch when the launch role is ready to open or when
// the party granted a run; the game opens it unless a run is already open.
frame :: proc(s: ^Shell($S, $C, $A, $E, $N), session: ^rgd.Session(S, C, A, E, N), running: bool) -> (Launch, bool) {
    if !s.opened {
        return {}, false
    }

    profile_frame(s, running)
    slot_frame(s, session, running)

    if s.party_enabled {
        rgd.party_frame(&s.party)
    }

    if s.has_pending && profile_available(s) && !slot_busy(s, s.pending.resume) {
        s.has_pending = false
        return s.pending, true
    }

    return party_launch(s, running)
}

// status updates the party, save and recovery controls after the game has
// updated its own lobby controls this frame; it overrides their visibility
// where a party or a browser save slot changes the lobby.
status :: proc(
    s: ^Shell($S, $C, $A, $E, $N),
    session: ^rgd.Session(S, C, A, E, N),
    room: ^rgd.Room(S, C, A, E, N),
    running: bool,
) {
    if !s.opened {
        return
    }

    recovery_status(s, room)
    party_status(s, room, running)
    slot_status(s, session, room, running)
}

// enter answers a press of a lobby entry button. With a party service, Host
// creates a party and Join and Watch join one with the pasted invite (Watch,
// or the party's Watch toggle, as an observer); the run opens later, when
// frame returns the party's Launch. Without one, enter returns a Launch for a
// direct session in the button's role.
enter :: proc(s: ^Shell($S, $C, $A, $E, $N), which: Entry, running: bool) -> (Launch, bool) {
    if which != .Solo && s.party_enabled {
        party_begin(s, which == .Host ? .Create : .Join, which == .Watch, running)
        return {}, false
    }

    switch which {
    case .Solo:
        return {role = .Solo}, true
    case .Host:
        return {role = .Host, manual = true}, true
    case .Join:
        return {role = .Client, manual = true}, true
    case .Watch:
        return {role = .Observer, manual = true}, true
    }

    return {}, false
}

// launch_allowed reports whether `launch` may open a run now and explains in
// the lobby notice when the profile is not ready or, on web, when a direct
// multiplayer launch has no party service. A direct launch never opens while
// a party attempt is active.
launch_allowed :: proc(s: ^Shell($S, $C, $A, $E, $N), launch: Launch) -> bool {
    if !s.opened || (s.party.active && !launch.party) {
        return false
    }

    if !profile_available(s) {
        notice(
            s,
            s.name.failed ? "Could not load your saved name. Existing data was kept." : "Loading the player profile…",
        )
        return false
    }

    when gd.IS_WEB {
        if !launch.party && launch.role != .Solo {
            notice(s, "Browser multiplayer uses a configured party service.")
            return false
        }
    }

    return true
}

// leave records that the player is leaving the run and clears its save
// record. It returns false, with a save notice, while a browser save is still
// writing; the run stays open then.
leave :: proc(s: ^Shell($S, $C, $A, $E, $N)) -> bool {
    when gd.IS_WEB {
        if s.slot.phase == .Writing {
            gd.set_string(s.ui.save_notice, "text", "Saving… wait before leaving.")
            return false
        }
    }

    s.saved_tick, s.saved_hash = 0, 0
    return true
}

// focused reports whether one of the shell's text fields has keyboard focus,
// so the game ignores gameplay keys while the player types.
focused :: proc(s: ^Shell($S, $C, $A, $E, $N)) -> bool {
    if !s.opened {
        return false
    }

    u := &s.ui
    return(
        (s.party_enabled && bool(gd.control_has_focus(u.code, false))) ||
        bool(gd.control_has_focus(u.save_path, false)) ||
        bool(gd.control_has_focus(u.name, false)) ||
        bool(gd.control_has_focus(u.address, false)) ||
        bool(gd.control_has_focus(gd.spin_box_get_line_edit(u.port), false)) \
    )
}

// role_parse reads a launch role: solo, host, server, client or observer.
role_parse :: proc(text: string) -> (rgd.Session_Role, bool) {
    switch text {
    case "solo":
        return .Solo, true
    case "host":
        return .Host, true
    case "server":
        return .Server, true
    case "client":
        return .Client, true
    case "observer":
        return .Observer, true
    }

    return .Solo, false
}

// notice writes the lobby notice line.
@(private)
notice :: proc(s: ^Shell($S, $C, $A, $E, $N), text: string) {
    gd.set_string(s.ui.notice, "text", fmt.ctprintf("%s", text))
}

@(private)
storage_name :: proc(config: Config) -> string {
    return fmt.tprintf("replay-%s", config.name)
}

@(private)
unref :: proc(object: gd.Ref_Counted) {
    if object != nil && gd.ref_counted_unreference(object) {
        gdext.object_destroy(object)
    }
}

// controls_find resolves every control by its path under `owner` and reports
// all missing or mistyped paths together.
@(private)
controls_find :: proc(u: ^Controls, owner: gd.Node, status: gd.Label) -> bool {
    missing: [dynamic]string
    missing.allocator = context.temp_allocator

    find :: proc(owner: gd.Node, path: cstring, $T: typeid, missing: ^[dynamic]string) -> T {
        np := gd.new_node_path_cstring(path)
        defer gd.free_node_path(np)
        node := gd.node_get_node_or_null(owner, np)

        if node == nil {
            append(missing, string(path))
            return nil
        }

        value, ok := gd.cast_class(node, T)

        if !ok {
            append(missing, string(path))
        }

        return value
    }

    u.status = status
    u.notice = find(owner, "UI/Lobby/Column/Notice", gd.Label, &missing)
    u.chat_notice = find(owner, "UI/Chat/Column/Notice", gd.Label, &missing)
    u.save_notice = find(owner, "UI/SaveNotice", gd.Label, &missing)
    u.saved_label = find(owner, "UI/Lobby/Column/Saved/Label", gd.Label, &missing)
    u.recovery = find(owner, "UI/Recovery", gd.Label, &missing)
    u.name = find(owner, "UI/Lobby/Column/Name/Value", gd.Line_Edit, &missing)
    u.address = find(owner, "UI/Lobby/Column/Address/Value", gd.Line_Edit, &missing)
    u.save_path = find(owner, "UI/Lobby/Column/Saved/Path", gd.Line_Edit, &missing)
    u.code = find(owner, "UI/Lobby/Column/Party/Code", gd.Line_Edit, &missing)
    u.port = find(owner, "UI/Lobby/Column/Address/Port", gd.Spin_Box, &missing)
    u.entries[.Solo] = find(owner, "UI/Lobby/Column/Buttons/Solo", gd.Button, &missing)
    u.entries[.Host] = find(owner, "UI/Lobby/Column/Buttons/Host", gd.Button, &missing)
    u.entries[.Join] = find(owner, "UI/Lobby/Column/Buttons/Join", gd.Button, &missing)
    u.entries[.Watch] = find(owner, "UI/Lobby/Column/Buttons/Watch", gd.Button, &missing)
    u.resume[0] = find(owner, "UI/Lobby/Column/Resume/Solo", gd.Button, &missing)
    u.resume[1] = find(owner, "UI/Lobby/Column/Resume/Host", gd.Button, &missing)
    u.watch = find(owner, "UI/Lobby/Column/Party/Choices/Watch", gd.Base_Button, &missing)
    u.rejoin = find(owner, "UI/Lobby/Column/Party/Choices/Rejoin", gd.Base_Button, &missing)
    u.copy = find(owner, "UI/Lobby/Column/Party/Choices/Copy", gd.Base_Button, &missing)
    u.save = find(owner, "UI/Save", gd.Button, &missing)
    u.leave = find(owner, "UI/Leave", gd.Button, &missing)
    u.copy_invite = find(owner, "UI/CopyInvite", gd.Button, &missing)
    u.handoff = find(owner, "UI/Handoff", gd.Button, &missing)
    u.address_row = find(owner, "UI/Lobby/Column/Address", gd.Canvas_Item, &missing)
    u.saved_row = find(owner, "UI/Lobby/Column/Saved", gd.Canvas_Item, &missing)
    u.resume_row = find(owner, "UI/Lobby/Column/Resume", gd.Canvas_Item, &missing)
    u.party_row = find(owner, "UI/Lobby/Column/Party", gd.Canvas_Item, &missing)

    if status == nil {
        append(&missing, "status label")
    }

    if len(missing) == 0 {
        return true
    }

    message := gd.new_string_odin(
        fmt.tprintf(
            "Replay shell: missing or mistyped lobby controls: %s",
            strings.join(missing[:], ", ", context.temp_allocator),
        ),
    )
    defer gd.free_string(message)
    value := gd.variant_from_string(&message)
    defer gd.variant_destroy(&value)
    gd.gd_push_error(value)
    u^ = {}
    return false
}
