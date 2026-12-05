package replay_godot_shell

// The session shell: the lobby around a Replay game's session. It adopts the
// game's lobby, chat and scoreboard scenes (godot:ui), reads the game's launch
// settings, keeps the player profile (identity and display name), runs invite
// parties, keeps the browser save slot, and drives the lobby controls that
// present them. The game keeps its World, its Session or Room, its own
// controls, and every gameplay decision.
//
//     SHELL :: shellgd.Config{env = "RSL", name = "slopball", title = "S L O P B A L L", content = game.CONTENT, port = 49570}
//     Shell :: shellgd.Shell(game.World, game.Control, game.Action, game.Event, game.SEATS)
//
//     // _ready:
//     shellgd.open(&self.shell, SHELL, game.model(), self.owner, self.status, {self.lobby_scene, self.chat_scene, self.score_scene})
//
//     // _process; `ready` is the game's own "a run is open" flag:
//     if launch, ok := shellgd.frame(&self.shell, self.session, self.ready); ok {
//         start_run(self, launch)
//     }
//
//     // after the game updates its own lobby controls:
//     shellgd.status(&self.shell, self.session, &self.room, self.ready, playing)
//
// See README.md for the scene layout, the launch settings and the stored files.

import "core:fmt"
import "core:strings"
import gd "godot:godot"
import "godot:gdext"
import "godot:launch"
import net "godot:replay/net"
import rgd "godot:replay/godot"
import inputgd "godot:replay/godot/input"
import storagegd "godot:replay/godot/storage"
import gui "godot:ui"

// Config holds a game's fixed shell facts. Declare it once as a constant and
// pass it to open.
Config :: struct {
    // Launch-setting prefix. With env = "RSL" the setting `room_service` is
    // the RSL_ROOM_SERVICE environment variable, else the `--room_service`
    // command-line argument, else `?room_service=` in the page URL on web
    // (launch.setting(SHELL.env, "room_service")).
    env:            string,
    // Storage name. With name = "slopball" the profile, party credentials and
    // saves use the names listed in README.md.
    name:           string,
    title:          string, // the lobby's title
    content:        u64, // the game's content identity, shared with its Model
    port:           int, // gameplay port when the `port` setting is unset
    player:         string, // display name before the player chooses one ("" = "Player")
    slot:           string, // browser save slot when the `save_slot` setting is unset ("" = "save")
    // The input actions that open chat and show the scoreboard while held.
    // open binds Enter and Tab to them when the project defines neither.
    chat_key:       string,
    score_key:      string,
    // Observers speak under their display names, so they may chat only once
    // the room has accepted the name.
    observer_names: bool,
}

// The authored lobby, chat and scoreboard scenes open adopts: the game's
// exported PackedScene fields. Each needs an OdinUIBindings child (godot:ui);
// the lobby binds its optional Name, Solo and Watch controls too.
Scenes :: struct {
    lobby, chat, score: gd.Packed_Scene,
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

// The lobby's four entry buttons, in the order of the Buttons row. open
// connects each to the owner's `on_entry` method with its Entry as argument.
Entry :: enum u8 {
    Solo,
    Host,
    Join,
    Watch,
}

// The lobby controls the shell drives. The entries, name and notice are the
// lobby widget's bindings; the rest are found under the owner node at the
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
    name_row, buttons_row:                         gd.Canvas_Item,
    address_row, saved_row, resume_row, party_row: gd.Canvas_Item,
}

Shell :: struct($S, $C, $A, $E: typeid, $N: int) {
    config:                               Config,
    model:                                net.Model(S, C, A, E, N),
    ui:                                   Controls,
    opened:                               bool,
    pending:                              Launch,
    has_pending:                          bool,

    // The lobby, chat box and scoreboard adopted from the game's scenes.
    lobby:                                gui.Lobby,
    chat:                                 gui.Chat,
    score:                                gui.Score,
    chat_serial:                          u64, // the comms history the chat box shows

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

// open adopts the lobby, chat and scoreboard scenes under the owner's `UI`
// layer, finds the other lobby controls under `owner`, connects the buttons
// to the owner's methods (README.md lists them), fills the name, address,
// port and save fields, opens the profile and, when the `room_service`
// setting is set, the invite party. `status` is the game's status line.
//
// `persist = false` keeps the identity and name in memory only; the `token`
// setting and `persist=0` do the same. The launch role is the `role` setting,
// else `role`, else the Session group's Role in `settings` (nil = none); .Lobby
// shows the lobby. The address and port fields take the `address` and `port`
// settings, else Config.port, else `settings`, else rgd.SESSION_OPTIONS
// (rgd.settings_options). A bad role or port is explained in the lobby
// notice. A launch role waits for the profile and, for `resume=1` on web, for
// the save slot read; frame returns it then.
//
// Returns false, after reporting the problem, when a scene's bindings are
// invalid or the scene lacks a required control. Party and profile problems
// appear in the lobby notice and do not fail open.
open :: proc(
    s: ^Shell($S, $C, $A, $E, $N),
    config: Config,
    model: net.Model(S, C, A, E, N),
    owner: gd.Node,
    status: gd.Label,
    scenes: Scenes,
    persist := true,
    role := launch.Role.Lobby,
    settings: ^rgd.Settings = nil,
) -> bool {
    if s.opened {
        return false
    }

    s.config, s.model = config, model

    if !widgets_open(s, owner, scenes) {
        return false
    }

    if !controls_find(&s.ui, &s.lobby, owner, status) {
        widgets_close(s)
        return false
    }

    s.opened = true
    u := &s.ui

    for button, entry in u.entries {
        gd.connect_to_bound(button, "pressed", owner, "on_entry", i64(entry))
    }

    gd.connect_to(s.lobby.start_btn, "pressed", owner, "on_start")
    gd.connect_to(u.leave, "pressed", owner, "on_leave")
    gd.connect_to(s.chat.input, "text_submitted", owner, "on_chat")
    gd.connect_to(u.save, "pressed", owner, "on_save")
    gd.connect_to(u.resume[0], "pressed", owner, "on_resume_solo")
    gd.connect_to(u.resume[1], "pressed", owner, "on_resume_host")
    gd.connect_to(u.rejoin, "pressed", owner, "on_rejoin_party")
    gd.connect_to(u.copy, "pressed", owner, "on_copy_party")
    gd.connect_to(u.copy_invite, "pressed", owner, "on_copy_party")
    gd.connect_to(u.handoff, "pressed", owner, "handoff")

    for binding in ([2]struct {
            action: string,
            key:    gd.Key,
        }{{config.chat_key, .Enter}, {config.score_key, .Tab}}) {
        if binding.action != "" && !gd.has_action(binding.action) {
            inputgd.bind_key(binding.action, binding.key)
        }
    }

    when gd.IS_WEB {
        path := launch.setting(config.env, "save_slot", config.slot != "" ? config.slot : "save")
    } else {
        path := launch.setting(config.env, "save", fmt.tprintf("user://%s.replay", config.name))
    }

    gd.set_text(u.save_path, path)
    code := rgd.SESSION_OPTIONS

    if config.port > 0 {
        code.port = u16(config.port)
    }

    options, problem := rgd.settings_options(settings, config.env, code)
    launch_role, role_problem := rgd.settings_role(settings, config.env, role)
    gd.set_text(u.address, options.address)
    gd.range_set_value(u.port, f64(options.port))
    profile_open(s, persist)
    party_open(s)

    if problem == "" {
        problem = role_problem
    }

    if problem != "" {
        notice(s, fmt.tprintf("Cannot launch: %s.", problem))
    } else if session_role, ok := rgd.session_role(launch_role); ok {
        s.pending = {
            role   = session_role,
            resume = launch.setting_int(config.env, "resume", 0) == 1,
        }
        s.has_pending = true
    }

    return true
}

// close releases the party, its credential store, the save slot, the profile
// and the widgets' tracking arrays (their nodes belong to the scene). Close
// the game's Room first: the Room borrows the party.
close :: proc(s: ^Shell($S, $C, $A, $E, $N)) {
    rgd.party_close(&s.party)
    party_store_close(&s.store)
    unref(s.tls)
    rgd.browser_checkpoint_close(&s.slot)
    storagegd.browser_identity_close(&s.identity)
    storagegd.name_profile_close(&s.name)
    widgets_close(s)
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

// status updates the lobby, party, save and recovery controls after the game
// has updated its own lobby controls this frame (lobby_status, then the party
// and browser-save overrides). `playing` hides the lobby; `can_enter = false`
// keeps the entry and resume buttons disabled while the game is not ready to
// open a run.
status :: proc(
    s: ^Shell($S, $C, $A, $E, $N),
    session: ^rgd.Session(S, C, A, E, N),
    room: ^rgd.Room(S, C, A, E, N),
    running: bool,
    playing := false,
    can_enter := true,
) {
    if !s.opened {
        return
    }

    lobby_status(s, session, room, running, playing, can_enter)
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

// launch_allowed reports whether `run` may open now and explains in
// the lobby notice when the profile is not ready or, on web, when a direct
// multiplayer launch has no party service. A direct launch never opens while
// a party attempt is active.
launch_allowed :: proc(s: ^Shell($S, $C, $A, $E, $N), run: Launch) -> bool {
    if !s.opened || (s.party.active && !run.party) {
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
        if !run.party && run.role != .Solo {
            notice(s, "Browser multiplayer uses a configured party service.")
            return false
        }
    }

    return true
}

// launch_options returns `options` with the launch settings that shape a
// run's connection: the simulated link (`latency` and `jitter` in
// milliseconds, `loss` and `duplicate` in percent; rgd.settings_link) and,
// for a WebRTC session, the signaling server's URL (`signaling`, into
// options.rtc.url). Kit games read the same settings under the same names.
// A party Room takes its signaling server from `room_service` instead.
launch_options :: proc(s: ^Shell($S, $C, $A, $E, $N), options: rgd.Session_Options) -> rgd.Session_Options {
    out := rgd.settings_link(options, s.config.env)

    if url := launch.setting(s.config.env, "signaling"); url != "" {
        out.rtc.url = url
    }

    return out
}

// leave records that the player is leaving the run, clears its save record
// and returns the chat box and scoreboard to their lobby state. It returns
// false, with a save notice, while a browser save is still writing; the run
// stays open then.
leave :: proc(s: ^Shell($S, $C, $A, $E, $N)) -> bool {
    when gd.IS_WEB {
        if s.slot.phase == .Writing {
            gd.set_text(s.ui.save_notice, "Saving… wait before leaving.")
            return false
        }
    }

    s.saved_tick, s.saved_hash = 0, 0
    widgets_leave(s)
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

// notice writes the lobby notice line: the lobby widget's status binding.
notice :: proc(s: ^Shell($S, $C, $A, $E, $N), text: string) {
    gd.set_text(s.ui.notice, text)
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

// controls_find takes the entries, the name field and the notice from the
// lobby widget's bindings, resolves every other control by its path under
// `owner`, and reports all missing or mistyped controls together.
@(private)
controls_find :: proc(u: ^Controls, lobby: ^gui.Lobby, owner: gd.Node, status: gd.Label) -> bool {
    missing: [dynamic]string
    missing.allocator = context.temp_allocator

    find :: proc(owner: gd.Node, path: string, $T: typeid, missing: ^[dynamic]string) -> T {
        np := gd.new_node_path_odin(path)
        defer gd.free_node_path(np)
        node := gd.node_get_node_or_null(owner, np)

        if node == nil {
            append(missing, path)
            return nil
        }

        value, ok := gd.cast_class(node, T)

        if !ok {
            append(missing, path)
        }

        return value
    }

    bound :: proc(control: $T, binding: string, missing: ^[dynamic]string) -> T {
        if cast(rawptr)control == nil {
            append(missing, fmt.tprintf("the lobby's %s binding", binding))
        }

        return control
    }

    u.status = status
    u.notice = lobby.status
    u.name = bound(lobby.name_edit, "Name", &missing)
    u.entries[.Solo] = bound(lobby.solo_btn, "Solo", &missing)
    u.entries[.Host] = lobby.host_btn
    u.entries[.Join] = lobby.join_btn
    u.entries[.Watch] = bound(lobby.watch_btn, "Watch", &missing)
    u.chat_notice = find(owner, "UI/Chat/Column/Notice", gd.Label, &missing)
    u.save_notice = find(owner, "UI/SaveNotice", gd.Label, &missing)
    u.saved_label = find(owner, "UI/Lobby/Column/Saved/Label", gd.Label, &missing)
    u.recovery = find(owner, "UI/Recovery", gd.Label, &missing)
    u.address = find(owner, "UI/Lobby/Column/Address/Value", gd.Line_Edit, &missing)
    u.save_path = find(owner, "UI/Lobby/Column/Saved/Path", gd.Line_Edit, &missing)
    u.code = find(owner, "UI/Lobby/Column/Party/Code", gd.Line_Edit, &missing)
    u.port = find(owner, "UI/Lobby/Column/Address/Port", gd.Spin_Box, &missing)
    u.resume[0] = find(owner, "UI/Lobby/Column/Resume/Solo", gd.Button, &missing)
    u.resume[1] = find(owner, "UI/Lobby/Column/Resume/Host", gd.Button, &missing)
    u.watch = find(owner, "UI/Lobby/Column/Party/Choices/Watch", gd.Base_Button, &missing)
    u.rejoin = find(owner, "UI/Lobby/Column/Party/Choices/Rejoin", gd.Base_Button, &missing)
    u.copy = find(owner, "UI/Lobby/Column/Party/Choices/Copy", gd.Base_Button, &missing)
    u.save = find(owner, "UI/Save", gd.Button, &missing)
    u.leave = find(owner, "UI/Leave", gd.Button, &missing)
    u.copy_invite = find(owner, "UI/CopyInvite", gd.Button, &missing)
    u.handoff = find(owner, "UI/Handoff", gd.Button, &missing)
    u.name_row = find(owner, "UI/Lobby/Column/Name", gd.Canvas_Item, &missing)
    u.buttons_row = find(owner, "UI/Lobby/Column/Buttons", gd.Canvas_Item, &missing)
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

    gd.error(
        fmt.tprintf(
            "Replay shell: missing or mistyped lobby controls: %s",
            strings.join(missing[:], ", ", context.temp_allocator),
        ),
    )
    u^ = {}
    return false
}
