package kit_boot

// kit/boot assembles the setup that every Kit game would otherwise repeat:
// ready() builds the same lobby, chat, scoreboard, stage, world and wire stack,
// and process() opens with the same pump, tick and drain sequence plus the same
// handful of event reactions, before any game code runs. This package does
// exactly that and nothing specific to a game: every widget stays a public
// field (restyle, reposition, or ignore them), every session event is passed
// on so the game can react to whichever it cares about, and verbs remain
// entirely yours. The default session flow (default_flow.odin) supplies a
// standard Start and per-player spawn that any game replaces by writing its own.
//
//     // ready(): the conventional Boot + Session + Comms fields generate this
//     my_game_net_attach(self, kboot.Options{
//         title    = "P U T T P U T T",
//         status   = "Host a course, or join one at localhost",
//         legend   = "click: putt · Tab scores · Enter chat",
//         msg_kind = MSG_SESSION,
//         latency_env = "GAME_LATENCY",
//     })
//
//     // or, with a `session: kboot.Settings` field, title, status, legend and
//     // the other designer settings live in the scene (settings.odin):
//     my_game_net_attach(self, kboot.Options{msg_kind = MSG_SESSION, latency_env = "GAME_LATENCY"})
//
//     // process(): network pump + event dispatch in one generated call
//     frame := my_game_net_pump(self, delta, now_s())
//     my_game_step(self, frame.ticks) // @(gd_step="authority"): host gate + edge pass
//
// The eight signal handlers land on the game's script class. scriptgen
// generates the four transport forwards for any class with a Boot field, and
// the default session flow (default_flow.odin) generates on_host, on_join,
// on_start and on_chat for a class with the standard stack; a game that
// writes one of them replaces just that one.
//
// Lifecycle: the generated `<game>_net_detach` tears down lane, comms, Boot,
// and Session in dependency order for a back-to-menu then reattach in one live
// process. The lower boot_detach owns only boot_attach's slice. See both procs.

import gd "godot:godot"
import "godot:gdext"
import kcomms "godot:kit/comms"
import kcfg "godot:kit/netcfg"
import kxfer "godot:kit/xfer"
import knet "godot:kit/net"
import netgd "godot:kit/netgd"
import ksave "godot:kit/save"
import ksess "godot:kit/session"
import ksim "godot:kit/sim"
import khud "godot:kit/hud"
import "godot:launch"
import gui "godot:ui"
import "core:fmt"
import "core:strings"

// The generated facade exposes the complete-stack profiles through kboot so a
// game needs no extra import. The implementation stays engine-free in
// kit/netcfg, where its value and validation contract are unit tested.
Network_Profile :: kcfg.Network_Profile
Network_Config :: kcfg.Network_Config
Network_Capabilities :: kcfg.Network_Capabilities
Network_Config_Error :: kcfg.Network_Config_Error
network_profile :: kcfg.network_profile
network_config_resolve :: kcfg.network_config_resolve
network_config_check :: kcfg.network_config_check
network_config_error :: kcfg.network_config_error
network_configure :: kcfg.network_configure

// The eight signal handlers, in one fixed order: host, join and start button
// presses, chat submit, then the four transport forwards. A zero Methods
// (the field simply not passed) resolves to STANDARD_METHODS, and only a game
// that names its handlers differently passes any. scriptgen generates the
// standard names a class leaves unwritten (the transport forwards, and the
// default session flow's four lobby handlers on a standard stack). "" in an
// explicit list skips that one signal on purpose.
Methods :: struct {
    host, join, start, chat: string,
    packet, peer_left, net_up, net_down: string,
}

STANDARD_METHODS :: Methods {
    host      = "on_host",
    join      = "on_join",
    start     = "on_start",
    chat      = "on_chat",
    packet    = "on_packet",
    peer_left = "on_peer_left",
    net_up    = "on_net_up",
    net_down  = "on_net_down",
}

// Where the boot stands, in coarse terms: the two booleans every game would
// otherwise keep and thread by hand (`running`, `started`).
//   .Menu       - no seat and none coming; the Host and Join buttons are showing
//   .Connecting - a join is in flight, no seat yet (a join code waiting on the
//                 signaling server counts, and so does a survivor's reconnect:
//                 the dial restarts the session as a client, which is connecting)
//   .Lobby      - seated (hosting counts), the world not yet on this screen
//   .Playing    - the world reached this peer (first spawn, state or resync)
// A failed or denied join and a kick fall back to .Menu; a plain host loss
// stays put: the seat survives the socket, and succession may seat it again.
Boot_Phase :: enum u8 {
    Menu,
    Connecting,
    Lobby,
    Playing,
}

// The game-facing remainder of one generated `<game>_net_pump`: declared
// session events have already reached their typed hooks, while chat markers
// and the co-op fixed-step count remain work for the game. Both slices are
// frame-temporary, like boot_pump's results; consume them this frame.
Net_Frame :: struct {
    marks: []kcomms.Ev_Marker,
    ticks: int,
}

// Where the boot stands, derived rather than tracked.
//
// If the phase were a stored field advanced only by boot's own open procedures
// and boot_pump's drain, then the documented direct path (netgd and ksess
// started by hand, boot_pump for everything after) would leave it at .Menu
// forever: a second lifecycle record disagreeing with the session's own, with
// nothing reading it until a Kit feature branched on it and misbehaved for every game
// that had not used those procedures. (There would be three records: the
// games' `running` and `started` booleans, boot's phase, and the session's
// ran, joined, is_host and replicating.)
//
// So every coarse answer is read off the session, which knows regardless of who
// started it, and the one fact nothing below boot knows (that the world reached
// this screen) is the single latch left (see Boot.world_seen). A game on the
// direct path gets a correct phase, and the open procedures write no lifecycle
// state at all.
boot_phase :: proc(b: ^Boot) -> Boot_Phase {
    s := b.ses

    if s == nil || !s.ran {
        // Pre-attach, post-detach, or nothing started yet. The one exception is
        // boot's own task: a join code waiting on the signaling server has no session to
        // report, because the signaling server answers first and boot_join proper runs after.
        return dialing_code(b) ? .Connecting : .Menu
    }

    if s.joined {
        // Seated. Hosting seats you outright (session_host_start), so this arm
        // is role-free, and the host's own first spawn sets the latch too.
        return b.world_seen ? .Playing : .Lobby
    }

    // Unseated, with the session's join clock armed, is a join in flight. A
    // refusal, a denial, and a kick all disarm it (join_waited = -1), which is
    // the fall-back-to-menu behavior, and a
    // never-started run reads -1 too, so the clock alone is the whole test.
    if !s.is_host && s.join_waited >= 0 {
        return .Connecting
    }

    return dialing_code(b) ? .Connecting : .Menu
}

@(private = "file")
dialing_code :: proc(b: ^Boot) -> bool {
    return b.rdv.active && !b.rdv.is_host
}

Options :: struct {
    title:          string, // the lobby's big title
    status:         string, // the first status line ("" = none)
    legend:         string, // bottom-right control hints ("" = no legend label)
    msg_kind:       u8, // the game's session sub-frame byte (netgd.wire_attach)
    // The game's launch-setting prefix ("QD"): boot_port, boot_name and boot_token
    // read QD_PORT, QD_NAME and QD_TOKEN (same-machine playtests pick distinct seats)
    // and the link simulation reads QD_LATENCY/_JITTER/_LOSS/_BURST/_BANDWIDTH
    // (launch.link). Each setting is also accepted as `--port`, `--name`,
    // `--token`, `--latency`, ... on the command line; the environment
    // variable wins (see boot_setting). "" = no launch settings, including the
    // default flow's `role`, `address`, `signaling` and `code`.
    env:            string,
    // The default session flow's connection defaults (default_flow.odin). A
    // launch setting of the same name wins over each. boot_attach copies the
    // strings it keeps, so a temporary string is fine here.
    port:           int, // the port hosting and joining use when `port` is unset (0 = DEFAULT_PORT)
    address:        string, // the host a join dials when `address` is unset ("" = DEFAULT_ADDRESS)
    signaling:      string, // the signaling server's URL when `signaling` is unset ("" = no join codes)
    role:           launch.Role, // the role boot_role answers, and the generated attach starts, when `role` is unset (.Lobby = the lobby)
    latency_env:    string, // env var for the simulated latency ("" = <ENV>_LATENCY; with no env either, link simulation is off)
    min_players:    int, // host's Start button appears at this count (default 2)
    // Hand a running game to another player when its host is lost, instead of
    // ending it (the Session group's Host Migration; see boot_migration_setting).
    host_migration: bool,
    spatial:        bool, // 3D game: stage/world become Node3D containers (default Node2D)
    keep_vsync:     bool, // opt OUT of the desktop playtest unthrottle (see unthrottle_desktop)
    max_fps:        int, // the unthrottle's cap (0 = 120): a laptop game that wants 60 says so
    // here instead of re-capping by hand right after boot_attach
    // Authored widget scenes (nil = the stock build): Boot adopts each one,
    // resolving the checked references on its OdinUIBindings child. The
    // requirements are described on each widget's *_adopt in godot:ui: the lobby needs
    // Title/Status/Players/Host/Join/Start; chat needs Lines/Input; the
    // scoreboard needs Grid. Anything else in a scene is the game's own.
    lobby_scene:    gd.Packed_Scene,
    chat_scene:     gd.Packed_Scene,
    score_scene:    gd.Packed_Scene,
    methods:        Methods, // zero = STANDARD_METHODS (on_host/on_join/…) — pass only to deviate
}

// Two windows on one laptop: every game gets playtested this way,
// so boot removes the frame limit by default. macOS paces an occluded window's present,
// and with vsync on the whole main loop blocks on it: the background instance
// simulates slowly, not just draws slowly (the two instances' session-tick
// counters drifted by about 90 ticks, 1.5 s of lost simulation, after a focus
// switch, and every screen synchronized to the timeline stuttered). Pace by
// timer instead: vsync off, fps capped so the loop never waits on the
// compositor and the laptop does not render at 1000 fps. Desktop windows only:
// headless has no vsync (and the cap would slow the end-to-end tests); the web display
// server is paced by the browser, and background tabs are the browser's own behavior.
// A shipping build that prefers tear-free rendering sets Options.keep_vsync.
@(private = "file")
unthrottle_desktop :: proc(max_fps: int) {
    // Development builds only. A shipped build must neither tear by default nor
    // cap a 240 Hz display at 120: the playtest unthrottle depends on the build,
    // not on whichever display server the player happens to use. -disable-assert
    // is the release setting that every Kit check already uses; past it the
    // engine's vsync default stands and keep_vsync has no effect.
    when ODIN_DISABLE_ASSERT {
        return
    }

    ds := gd.singleton_display_server()
    name := gd.display_server_get_name(ds)
    buf: [64]u8
    n := gdext.string_to_utf8_chars(cast(gdext.StringPtr)&name, cast(cstring)&buf[0], len(buf) - 1)

    if n <= 0 {
        return
    }

    s := string(buf[:n])

    if s == "headless" || s == "web" {
        return
    }

    gd.display_server_window_set_vsync_mode(ds, .Vsync_Disabled, 0)
    gd.engine_set_max_fps(gd.singleton_engine(), gd.Int(max_fps > 0 ? max_fps : 120))
}

@(private)
UI_Connection :: struct {
    emitter:  u64,
    callback: gd.Callable,
    owned:    bool,
}

@(private)
UI_SIGNAL_NAMES := [4]cstring{"pressed", "pressed", "pressed", "text_submitted"}

@(private)
boot_connect_ui :: proc(b: ^Boot, slot: int, emitter: gd.Object, target: gd.Node, method: string) {
    if method == "" {
        return
    }

    callback := gd.callable(target, method)
    signal := gd.sname(UI_SIGNAL_NAMES[slot])

    if gd.object_is_connected(emitter, signal, callback) || gd.object_connect(emitter, signal, callback, 0) != .Ok {
        gd.free_callable(callback)
        return
    }

    b.ui_signals[slot] = {u64(gd.object_get_instance_id(emitter)), callback, true}
}

@(private)
boot_disconnect_ui :: proc(b: ^Boot) {
    for &connection, index in b.ui_signals {
        if !connection.owned {
            continue
        }

        emitter := gdext.object_get_instance_from_id(connection.emitter)
        signal := gd.sname(UI_SIGNAL_NAMES[index])

        if emitter != nil && gd.object_is_connected(cast(gd.Object)emitter, signal, connection.callback) {
            gd.object_disconnect(cast(gd.Object)emitter, signal, connection.callback)
        }

        gd.free_callable(connection.callback)
        connection = {}
    }
}

// Drop a subtree from live paths immediately, then defer destruction so this
// remains safe inside gameplay/signal callbacks.
retire_nodes :: proc(nodes: ..gd.Node) {
    for node in nodes {
        if node == nil {
            continue
        }

        if parent := gd.node_get_parent(node); parent != nil {
            gd.node_remove_child(parent, node)
        }

        gd.node_queue_free(node)
    }
}

Boot :: struct {
    // every piece public: the game repositions/restyles/reads them freely
    ui:           gui.Lobby,
    chat:         gui.Chat,
    score:        gui.Score,
    legend:       gd.Label, // nil when Options.legend was ""
    wire:         netgd.Session_Wire,
    stage:        gd.Node, // scenery container (draws behind world)
    world:        gd.Node, // entity container
    fx_layer:     gd.Node, // CanvasLayer between the field and the widgets: screen fades,
    // vignettes and full-rect flashes (gui.overlay_attach), which would otherwise
    // need their overlays moved under the chat by hand
    ui_signals:   [4]UI_Connection,
    ui_layer:     gd.Node, // CanvasLayer all the widgets live on, above the field
    ses:          ^ksess.Session,
    comms:        ^kcomms.Comms,
    lane:         ^ksim.Lane, // nil = no sim lane (boot_lane installs one)
    min_players:  int,
    env:          string, // Options.env — the launch-setting prefix ("" = none); a boot-owned copy
    // The default session flow (default_flow.odin): Options.port, address,
    // signaling and role (the two strings are boot-owned copies), and the lobby
    // rule. With lobby_follows set, boot_pump hides the lobby when the phase
    // reaches .Playing and shows it again when the phase returns to .Menu; the
    // generated attach sets it for a game that uses any default handler, and
    // any game may set it after attach.
    default_port: int,
    default_address:   string,
    default_signaling: string,
    default_role:      launch.Role,
    lobby_follows:     bool,
    lobby_phase:       Boot_Phase, // the phase the lobby rule last acted on
    code_announced:    string, // the join code last posted to chat (boot-owned clone)

    // boot_entities' state (entities.odin): the generated kind table, the
    // game pointer the typed hooks receive, and the per-entity node ledger
    // that games would otherwise keep by hand.
    ent_kinds:         []Entity_Kind,
    album:          ^kxfer.Album, // boot_album: pumped per net tick, welcomed per join; nil = no album
    // The WebRTC room's surfaced state (boot_web_pulse): the assigned room
    // code (a boot-owned clone; "" until the signaling server replies) and the last
    // handshake state reported, so each change is reported once.
    web_room:       string,
    web_state_seen: gd.Webrtc_State,
    ent_game:       rawptr,
    ent_nodes:      map[knet.Net_Id]gd.Node,
    // The game's generated event dispatcher (`<game>_events` behind a rawptr
    // thunk), when the game handed it over (the generated `<game>_entities`
    // does). It lets boot deliver the authority's own Ev_Spawned at the send
    // (boot_born) instead of from the next pump's batch.
    ent_events:     Events_Proc,
    // It looks like a copy of the session's `types` map, and it is not, for two
    // reasons. (1) Lifetime: both despawn paths delete the session's row before
    // calling the factory free (session_despawn and the SES_DESPAWN handler, in
    // that order), so when boot_free_entity must resolve the kind to fire the
    // game's `_freed` hook, the session has already forgotten it. (2) Scope: a
    // predicted spawn (kit/sim, a fired projectile flying under a provisional
    // id) has no session registry entry at all until the authority's spawn
    // rekeys it, and this ledger is the only place that id is a known kind.
    // Deriving it would mean reordering kit/session's despawn contract and
    // finding a second home for provisional ids; keeping it costs one map entry
    // per live entity.
    ent_types:      map[knet.Net_Id]ksess.Entity_Type,
    ent_variants:   map[knet.Net_Id]ksess.Scene_Variant,
    // Per-kind linked indexes over ent_types. Without them, answering a
    // `<kind>_ids` or owner query would scan every entity, and hot loops would
    // then look each id up again. Heads and links make a kind walk proportional
    // to that kind and keep one canonical ledger for authoritative and
    // provisional ids. Links are sorted by Net_Id, which also makes cross-entity
    // simulation passes deterministic across peers instead of depending on map
    // iteration order.
    ent_heads:      map[ksess.Entity_Type]knet.Net_Id,
    ent_next:       map[knet.Net_Id]knet.Net_Id,
    ent_prev:       map[knet.Net_Id]knet.Net_Id,
    // A predicted entity changes from its local provisional id to the
    // authority's real id without changing identity. Keep that one local alias
    // so a typed ref retained at fire time continues resolving after the match.
    ent_alias:      map[knet.Net_Id]knet.Net_Id,

    // boot_migration's state (succession.odin): the rendezvous, the
    // generated hook table, and the flags that migrating games would otherwise
    // keep by hand (host gone, reconnect tries, kicked).
    succ:           netgd.Succession,
    succ_hooks:     Succ_Hooks,
    succ_game:      rawptr,
    succ_armed:     bool,
    succ_kicked:    bool, // a kicked player never reconnects to a successor
    succ_phase:     Succ_Phase, // the window record, with one owner
    succ_tries:     int, // the reconnect-attempt counter, for both web and native
    succ_next:      f64, // web: when the next join attempt may go (the successor's head start, then the retry gap)
    succ_room:      string, // web: the room being joined (owned; "" = no live web attempts)
    succ_pending:   knet.Player_Id, // a recorded succession, work deferred
    succ_has_pending: bool,
    succ_now:         f64, // boot_pump's clock, for the deferred reconnect
    succ_name:        string, // boot-owned clones (callers of the open procedures pass temporaries)
    succ_url:         string,

    // The one fact below boot that cannot be derived: the world reached this screen.
    // Everything else boot_phase reports is read off the session (see there);
    // this is the remainder, and it has exactly one owner: boot_pump, which
    // sets it in the drain when the first spawn, state or resync lands and clears
    // it at the top of any frame that finds no seat. boot_open_host clears it
    // too, for the one re-seat that never has an unseated frame (menu, then host
    // again inside a live process). Read boot_phase(b), never this.
    world_seen:       bool,
    // A host spawn born between pumps (boot_born) owes the latch above its
    // setting at the next pump, not at the send. The phase is a level that games
    // edge-detect across the pump ("boot_pump is the only place the phase
    // rises"); a mid-frame change would slip past that edge on the host.
    world_pending:    bool,
    // The run on this screen is over, with nothing to carry it on (see
    // boot_run_over, forward.odin). The pump that reads the ending event sets
    // this, and the next pump ends the run (boot_run_end): the game is still
    // reading the first pump's events until then, and they view session
    // storage.
    run_over:         bool,

    // How to set the simulation lane up again for another run, as the
    // generated attach handed it to boot_lane; nil for a lane wired by hand.
    lane_game:        rawptr,
    lane_rebuild:     Lane_Rebuild_Proc,
    lane_cfg:         ksim.Lane_Config,

    // The game's `gd:"backup"` fields (boot_backup_fields): boot_save writes
    // them into the save file and the resume procedures read them back.
    fields_game:      rawptr,
    fields_write:     Backup_Write_Proc,
    fields_read:      Backup_Read_Proc,

    // boot_host_coded and boot_join_code's state (the join-code rendezvous,
    // netgd/code.odin): pumped inside boot_pump. A host's generated code lands
    // in the lobby status (and boot_room_code), and a joiner's resolved endpoint
    // goes through boot_join automatically.
    rdv:       netgd.Code_Rendezvous,
    rdv_seen:  netgd.Code_State, // last state surfaced (each change shows in the status once)
    rdv_token: u64, // joiner's identity, held until the signaling server answers
    rdv_name:  string, // boot-owned clone (callers of the open procedures pass temporaries)
}

// Install the simulation lane (kit/sim); boot then drives all of it: boot_pump
// runs lane_frame and lane_present each frame and forwards ownership moves;
// the generated entity table's rows carry each class's Sim_Set, so the
// factory tracks and untracks entities on the lane automatically. After this
// call a simulation-lane game's remaining surface is its @(gd_tick) procs,
// their `_then` and `_fx` hooks, and lane_init's config.
//
//     ksim.lane_init(&self.lane, &self.ses, size_of(Runner_Input))
//     ksim.lane_set_sim(&self.lane, self, game_sample, nil)
//     kboot.boot_lane(&self.boot, &self.lane)
//
// `rebuild` is the same setup as a procedure Boot can call: lane_init with
// `cfg` and whatever the game sets on the lane after it. A lane does not
// reset with its session, so a client's lane that followed one host cannot
// follow the next; with `rebuild`, Boot destroys it and sets it up again when
// a run ends on this screen (see boot_run_over). The generated attach passes
// the generated `<game>_lane_init`. Without it such a run is left on screen.
boot_lane :: proc(
    b: ^Boot,
    lane: ^ksim.Lane,
    game: rawptr = nil,
    rebuild: Lane_Rebuild_Proc = nil,
    cfg := ksim.Lane_Config{},
) {
    b.lane_game, b.lane_rebuild, b.lane_cfg = game, rebuild, cfg
    boot_lane_install(b, lane)
}

// Sets a lane up from nothing: lane_init with `cfg`, then the game's own
// settings on it (see boot_lane).
Lane_Rebuild_Proc :: proc(game: rawptr, lane: ^ksim.Lane, ses: ^ksess.Session, cfg: ksim.Lane_Config)

@(private)
boot_lane_install :: proc(b: ^Boot, lane: ^ksim.Lane) {
    b.lane = lane
    // A removed predicted spawn (a refused or lost fire) frees its node through here.
    ksim.lane_set_spawn_free(lane, b, boot_free_predicted)
    ksim.lane_set_present_ready(lane, b, boot_present_ready)

    // The session's write guard must not flag a tick-scheduled verb's
    // speculative delta-lane writes, so entities with one in flight are exempt
    // (cmd_retire records the shadow as the entries settle).
    if b.ses != nil {
        ksess.session_set_guard_exempt(b.ses, lane, proc(user: rawptr, id: knet.Net_Id) -> bool {
            return ksim.lane_cmd_inflight(cast(^ksim.Lane)user, id)
        })
    }
}

// The ready() setup. Call once; installing your factory and hooks before or
// after is fine. This wires UI, comms and transport, and nothing session-run.
@(require_results)
boot_attach :: proc(b: ^Boot, node: gd.Node, ses: ^ksess.Session, comms: ^kcomms.Comms, opts: Options) -> bool {
    prepared, report := gui.prepare_scenes(opts.lobby_scene, opts.chat_scene, opts.score_scene)
    defer gui.prepared_destroy(&prepared)

    if report.count > 0 {
        // Ready must return on failure. Also stop later process, physics and input
        // callbacks from reaching an unpublished stack. Fix the scene and Play
        // again; failed startup does not install an in-process retry owner.
        gd.node_set_process_mode(node, .Process_Mode_Disabled)
        gui.report_binding_error(&report)
        gd.print("Kit UI setup failed: fix the scene bindings and run again.")
        return false
    }

    opts := opts

    if opts.methods == (Methods{}) {
        opts.methods = STANDARD_METHODS // the eight names every game uses anyway
    }

    b.ses = ses
    b.comms = comms
    b.min_players = opts.min_players > 0 ? opts.min_players : 2

    if !opts.keep_vsync {
        unthrottle_desktop(opts.max_fps)
    }

    // Every widget lives on a CanvasLayer: layers draw above world-space
    // CanvasItems no matter what z_index entities carry, so a full-screen
    // playfield can never cover the chat (a game's full-viewport grass at z>0
    // once drew over every Control).
    // The FX layer comes first (screen fades and vignettes sit above the field but
    // under every widget; layers stack in add order at the same layer index).
    fxl := gd.new_canvas_layer()
    gd.node_set_name(fxl, gd.new_string_name_cstring("BootFx", true))
    gd.add_child(node, fxl)
    b.fx_layer = fxl
    layer := gd.new_canvas_layer()
    gd.node_set_name(layer, gd.new_string_name_cstring("BootUi", true))
    gd.add_child(node, layer)
    b.ui_layer = layer

    attached: bool
    b.ui, b.chat, b.score, attached = gui.attach_scenes(&prepared, b.ui_layer, opts.title)

    if !attached {
        boot_detach(b)
        return false
    }

    if opts.status != "" {
        gui.lobby_set_status(&b.ui, opts.status)
    }

    boot_connect_ui(b, 0, b.ui.host_btn, node, opts.methods.host)

    boot_connect_ui(b, 1, b.ui.join_btn, node, opts.methods.join)

    boot_connect_ui(b, 2, b.ui.start_btn, node, opts.methods.start)

    kcomms.comms_init(comms, ses)

    gui.chat_show(&b.chat, false)

    boot_connect_ui(b, 3, b.chat.input, node, opts.methods.chat)

    // Node2D containers (not plain Nodes) so games can offset them together:
    // screen shake (kfx.Shake) nudges stage and world as one. Children are unaffected.
    // A spatial game gets Node3D containers instead: 3D children then inherit
    // a real 3D parent (and the same nudge-together approach works in meters).
    b.stage = opts.spatial ? gd.new_node3d() : gd.new_node2d()
    gd.node_set_name(b.stage, gd.new_string_name_cstring("Stage", true))
    gd.add_child(node, b.stage)
    b.world = opts.spatial ? gd.new_node3d() : gd.new_node2d()
    gd.node_set_name(b.world, gd.new_string_name_cstring("World", true))
    gd.add_child(node, b.world)

    b.env = strings.clone(opts.env)
    b.default_port = opts.port
    b.default_address = strings.clone(opts.address)
    b.default_signaling = strings.clone(opts.signaling)
    b.default_role = opts.role
    netgd.wire_attach(&b.wire, node, ses, opts.msg_kind)
    netgd.wire_listen(&b.wire, opts.methods.packet, opts.methods.peer_left, opts.methods.net_up, opts.methods.net_down)

    if opts.env != "" || opts.latency_env != "" {
        // The simulated link from the launch settings (launch.link): latency
        // (one-way ms) plus jitter (extra uniform ms, order-preserving), loss
        // (percent: streams drop, reliable pays a retransmit delay), burst
        // (mean lost-run length in packets, so losses cluster as they do on
        // Wi-Fi), and bandwidth (receive bytes/s; overflow queues and delay
        // grows); <ENV>_LATENCY or `--latency=120`, and so on
        // (Options.latency_env renames the latency variable). Kit does not
        // duplicate packets, so `duplicate` is reported and ignored. Each end
        // simulates its own receive, so give the two windows different values
        // for an asymmetric link.
        link := launch.link(opts.env, LINK_SETTINGS, "Kit", opts.latency_env)
        netgd.wire_set_latency(&b.wire, link.latency_ms, link.jitter_ms, link.loss_percent, link.burst, link.bandwidth)
    }

    if opts.legend != "" {
        b.legend = gd.new_label()
        gd.add_child(b.ui_layer, b.legend)
        gd.control_set_anchors_preset(cast(gd.Control)b.legend, .Preset_Bottom_Right, false)
        gd.control_set_v_grow_direction(cast(gd.Control)b.legend, .Grow_Direction_Begin)
        gd.control_set_h_grow_direction(cast(gd.Control)b.legend, .Grow_Direction_Begin)
        gd.control_set_offset(cast(gd.Control)b.legend, .Right, -8)
        gd.control_set_offset(cast(gd.Control)b.legend, .Bottom, -4)
        gd.set_text(b.legend, opts.legend)
        gd.canvas_item_set_visible(b.legend, false)
    }

    return true
}

// Boot's teardown: boot_attach's counterpart, for the flow that keeps the
// process alive across it: back to menu, then host or join again in the
// same run. boot_attach's slice is boot-owned, and without this teardown it
// would leak on every return (the widget tracking arrays, the wire's gauge and
// link simulation containers, the entity ledgers, the Options and succession
// clones) and duplicate on every re-host (a second ui_layer, stage and world
// would pile onto the first, with Godot auto-renaming the collisions).
// boot_detach frees exactly what boot_attach and the open procedures
// allocated, queue-frees the container nodes boot itself created (see the
// ownership rule below), and zeroes the Boot back to pre-attach; a fresh
// boot_attach then rebuilds everything. Idempotent: safe on an already-detached
// (zeroed) Boot, because every free below does nothing on a nil container.
//
// It is deliberately not wired to any scene-exit hook. The normal game calls its
// generated `<game>_net_detach`, which wraps this and destroys the sibling
// lane, comms and session too. A custom setup calls this only when it is separately
// honoring those values' destroy contracts.
//
// The ownership rule: boot lives as long as its node; below boot, whoever
// initializes something destroys it; node trees belong to the scene. boot created the container
// nodes (ui_layer, stage, world), so boot_detach queue-frees those, and the
// widgets, the legend, and the world's entities parented under them go down
// with the subtree with one free each. The ui *_destroy calls free only their
// Odin-side tracking arrays (the nodes belong to the container, that is, to boot);
// wire_detach frees the wire's own containers. Nothing is freed twice: no layer
// frees a node another layer created (queue-freeing world and an entity node
// under it is the one overlap, and Godot's deletion queue validates each id, so
// the parent-then-child pair is safe).
boot_detach :: proc(b: ^Boot) {
    boot_disconnect_ui(b)
    // Widgets: drop the Odin tracking arrays. The nodes are on ui_layer and are freed
    // with its subtree below; these calls never touch the tree (their own
    // contract, stated on each *_destroy).
    gui.lobby_destroy(&b.ui)
    gui.chat_destroy(&b.chat)
    gui.score_destroy(&b.score)
    // The transport binding's owned containers (gauge windows, link simulation queues) and
    // a live web signaling session, if one is up.
    netgd.wire_detach(&b.wire)
    // The join-code rendezvous socket, if one is open (does nothing when idle).
    netgd.code_close(&b.rdv)
    // The succession state's one owned clone (the generated web reservation).
    netgd.succession_destroy(&b.succ)
    // The entity ledgers: the documented back-to-lobby wipe queue-frees the
    // nodes and clears the maps, then the maps' backing storage is released before the zeroing
    // (clear keeps the allocation; a bare b^ = {} would leak it).
    boot_entities_clear(b)
    delete(b.ent_nodes)
    delete(b.ent_types)
    delete(b.ent_variants)
    delete(b.ent_heads)
    delete(b.ent_next)
    delete(b.ent_prev)
    delete(b.ent_alias)
    // The boot-owned string clones that the open procedures made (callers passed temporaries;
    // boot_succ_end may have already freed succ_room, and delete("") does nothing).
    delete(b.web_room)
    delete(b.succ_name)
    delete(b.succ_url)
    delete(b.succ_room)
    delete(b.rdv_name)
    delete(b.code_announced)
    // boot_attach's copies of the Options strings it keeps.
    delete(b.env)
    delete(b.default_address)
    delete(b.default_signaling)

    // Only Boot-owned subtrees are detached; external nodes/peers stay owned by
    // their installer. Deferring deletion must not leave stale named children.
    retire_nodes(b.ui_layer, b.fx_layer, b.stage, b.world)

    b^ = {} // back to pre-attach, including the ses, comms and lane pointers (a fresh
    // boot_attach supplies them again); ent_kinds belonged to the game and is never freed here.
}

// The whole network stack's symmetric teardown, used by the generated
// `<game>_net_detach`. Boot owns the lifecycle even though the values remain
// public sibling fields on the game struct: destroy riders before the Session
// they are registered on, let boot release its wire, UI and entity slice while its
// pointers are still live, then reset the Session run and registry. Its pre-start
// configuration and generated wiring survive for a fresh attach and start.
//
// The pointers are captured before boot_detach zeroes Boot. Every destroy is
// safe on nil or zero values, so this is idempotent and a detached game can attach afresh.
boot_net_detach :: proc(b: ^Boot) {
    lane := b.lane
    comms := b.comms
    ses := b.ses

    if lane != nil {
        if error := ksim.lane_destroy(lane); error != .Ok {
            gd.error("Kit Lane cleanup remains pending; retry stack teardown after the active operation completes.")
            return
        }
    }

    if comms != nil {
        kcomms.comms_destroy(comms)
    }

    boot_detach(b)

    if ses != nil {
        ksess.session_reset(ses)
    }
}

// Final ownership of the recognized standard fields, including initialization
// performed before attach or state retained after an explicit detach.
boot_net_destroy :: proc(b: ^Boot, ses: ^ksess.Session, comms: ^kcomms.Comms, lane: ^ksim.Lane = nil) {
    if lane != nil {
        if error := ksim.lane_destroy(lane); error != .Ok {
            gd.error("Kit Lane cleanup remains pending; retry stack teardown after the active operation completes.")
            return
        }
    }

    if comms != nil {
        kcomms.comms_destroy(comms)
    }

    boot_net_detach(b)

    if ses != nil {
        ksess.session_destroy(ses)
    }
}

// The frame preamble and the standard half of the event drain. It pumps the
// wire, ticks the session, walks every drained event through Kit's own
// forwarding table (forward.odin: one exhaustive switch, so no consequence
// Kit owes can go missing), and passes on every session event plus the
// comms markers, both temp-allocated, so the game's own switch sees everything.
boot_pump :: proc(b: ^Boot, delta: f64, now: f64) -> (events: []ksess.Event, marks: []kcomms.Ev_Marker, ticks: int) {
    if b.run_over {
        boot_run_end(b) // last frame's pump saw the run end; see Boot.run_over
    }

    boot_code_pulse(b) // the join-code rendezvous (does nothing unless a code open call was made)
    boot_web_pulse(b) // the WebRTC room's counterpart (does nothing unless the wire is WebRTC)
    // The transport's own control-side pump, before anything asks whether a session
    // exists: on WebRTC this is the handshake that brings one up. It is one nil
    // check on every other transport. (A browser game that opens its room
    // through a boot open procedure and misses this never connects.)
    netgd.transport_service(&b.wire)

    if !b.ses.ran {
        // No session yet, such as a joiner by code waiting on the signaling server. The pulse
        // above is the whole frame; its boot_join starts everything else.
        return
    }

    // The world cannot be on a screen that holds no seat, so the phase's one
    // latch resets itself as the run turns over: it is cleared here, ahead of the
    // pump that may deliver the welcome re-seating us this very frame.
    if !b.ses.joined {
        b.world_seen = false
        b.world_pending = false
    }

    netgd.wire_pump(&b.wire, now)
    b.succ_now = now
    boot_succ_pulse(b, now) // the web join-attempt pump (does nothing on native or when idle)
    ticks, _ = ksess.session_tick(b.ses, delta, now)

    if b.album != nil {
        for _ in 0 ..< ticks {
            kxfer.album_pump(b.album) // chunks go out on the net cadence, like everything else
        }
    }

    evs := make([dynamic]ksess.Event, context.temp_allocator)

    for {
        ev, ok := ksess.session_poll(b.ses)

        if !ok {
            break
        }

        boot_forward(b, ev) // Kit's table of its own event handling: one full switch, forward.odin
        append(&evs, ev)
    }

    if b.world_pending {
        // The authority's own spawns since the last pump were born at their
        // send (boot_born), so the world reached this screen then; the phase
        // reports it here, where it always has (see world_pending).
        b.world_seen = true
        b.world_pending = false
    }

    mks := make([dynamic]kcomms.Ev_Marker, context.temp_allocator)
    refresh_chat := false

    for {
        cev, cok := kcomms.comms_poll(b.comms)

        if !cok {
            break
        }

        switch e in cev {
        case kcomms.Ev_Line:
            refresh_chat = true
        case kcomms.Ev_Marker:
            append(&mks, e)
        }
    }

    if refresh_chat {
        boot_chat_refresh(b)
    }

    // The simulation lane's whole frame, when one is installed: predict and
    // simulate, then present (watched interpolation and the reconcile glide), after
    // the event drain so ownership moves land first, before the game's
    // _process sets nodes up from the fields.
    if b.lane != nil {
        ksim.lane_frame(b.lane, delta)
        // The authority's simulation ticks just changed delta-lane state, and
        // session_tick's own edge pass is already behind us, so without this
        // line a simulation game's `<field>_edge` hooks would see this frame's
        // changes only next frame. Co-op games do not have this problem: their
        // tick loop lives in the generated <snake>_step, which runs the pass right
        // after it. Lane-routed ticks had no equivalent, so the two lanes would
        // disagree about when an edge means "now".
        //
        // This runs before lane_present on purpose: present blends watched fields toward
        // their delayed view, and an edge is a statement about the authority's
        // state, not about smoothing. The pass is idempotent (diff, fire,
        // record), so a client, or a host whose ticks changed nothing, pays
        // one memcmp.
        ksess.session_run_edges(b.ses)
        ksim.lane_present(b.lane, delta)
    }

    if b.lobby_follows {
        boot_lobby_follow(b) // default_flow.odin
    }

    return evs[:], mks[:], ticks
}

// End the run on this screen and return to the menu, inside the live Boot.
// The lobby's status line is left alone: the event that ended the run set it,
// and the game's hook for that event may have replaced it since. When the run
// cannot be cleared yet, it stays as it is and the next pump tries again.
@(private = "file")
boot_run_end :: proc(b: ^Boot) {
    if boot_run_clear(b) {
        b.run_over = false
    }
}

// Take a run off this screen and leave the attached Boot at its menu. The
// world the run left is removed (each entity's `_freed` hook runs, then
// `_wiped` when migration is declared), the connection is released, and the
// session goes back to its state before the first start, so the lobby's Host
// and Join buttons open a fresh run. The lobby, the chat and its lines stay.
//
// A simulation lane's ticks, anchor and input history belong to the run that
// is over, so the lane is destroyed and set up again through the procedure
// the attach gave boot_lane. false when it cannot be destroyed right now (a
// world operation is in flight); nothing has changed then. A lane wired by
// hand has no such procedure: its entities are untracked and the rest of it
// is left to the game.
@(private = "file")
boot_run_clear :: proc(b: ^Boot) -> bool {
    rebuild := b.lane != nil && b.lane_rebuild != nil

    if rebuild {
        if ksim.lane_destroy(b.lane) != .Ok {
            return false
        }
    } else if b.lane != nil {
        for id in b.ent_types {
            ksim.lane_untrack(b.lane, id)
        }
    }

    boot_entities_wipe(b) // before the session's registry goes: the `_freed` hooks read it
    netgd.transport_close(&b.wire)
    boot_web_reset(b)
    ksess.session_reset(b.ses)
    b.world_seen = false
    b.world_pending = false

    if rebuild {
        b.lane_rebuild(b.lane_game, b.lane, b.ses, b.lane_cfg)
        boot_lane_install(b, b.lane)
    }

    gui.lobby_show_menu(&b.ui, true, false)
    gui.score_show(&b.score, false)
    boot_lobby_refresh(b)

    // The lobby rule acts on phase changes inside a run, and no run is left to
    // pump: show the lobby here, and record the phase so that the next run's
    // .Playing is seen as a change and hides it again.
    if b.lobby_follows {
        gd.canvas_item_set_visible(b.ui.root, true)
        b.lobby_phase = .Menu
    }

    return true
}

@(private) // forward.odin's table repaints through this on both roster changes
roster_changed :: proc(b: ^Boot) {
    roster := session_roster_view(b.ses, b.min_players)
    gui.lobby_refresh(&b.ui, roster)
    gui.score_refresh(&b.score, roster)

    if b.ses.is_host {
        // players_only: a dedicated server's own seat is not one of the
        // "%d players ready" (and does not count toward min_players).
        n := ksess.session_count(b.ses, connected_only = true, players_only = true)
        gui.lobby_set_status(&b.ui, fmt.tprintf("%d players ready", n))
        gui.lobby_show_menu(&b.ui, false, roster.can_start)
    }
}

// Launch settings: the per-instance options a playtest sets from outside the
// game. Each has a lowercase name and is read by boot_setting: with
// Options.env = "QD", `port` is the QD_PORT environment variable, else the
// `--port=4243` / `--port 4243` command-line argument, else `?port=` in the
// page URL on web (gd.launch_param holds that order). Same-machine playtests
// pick distinct seats this way, including the editor's Customize Run
// Instances dialog (one `-- --name=Ann` per instance); shipped builds use
// the defaults.

// The link conditions Kit's wire simulates (netgd.wire_set_latency). Kit does
// not duplicate packets.
LINK_SETTINGS :: launch.Link_Settings{.Latency, .Jitter, .Loss, .Burst, .Bandwidth}

// boot_setting reads the launch setting `name` (lowercase: "port", "address")
// through the boot's prefix with launch.setting: <ENV>_<NAME>, then
// `--<name>`, then `?<name>=` on web. `env_key` replaces the derived
// environment variable name. "" when unset, and always "" for a boot with
// neither Options.env nor `env_key`. Temp-allocated.
@(private)
boot_setting :: proc(b: ^Boot, name: string, env_key := "") -> string {
    return launch.setting(b.env, name, "", env_key)
}

// boot_setting parsed as an int (launch.setting_int): `def` when unset, and
// `def` with a warning when it is not an integer.
@(private)
boot_setting_int :: proc(b: ^Boot, name: string, def: int, env_key := "") -> int {
    return launch.setting_int(b.env, name, def, env_key)
}

// The identity trio. boot_port and boot_name answer the `port` and `name`
// settings, `def` when unset.
boot_port :: proc(b: ^Boot, def: int) -> int {
    return boot_setting_int(b, "port", def)
}

boot_name :: proc(b: ^Boot, def: string) -> string {
    n := boot_setting(b, "name")
    return n == "" ? def : n
}

// boot_token answers the `token` setting, hashed so a text value names a
// stable player, else the token persisted in user://<env>_token (ksave.token).
// The token is the player: the same token later (after a crash, a quit, a
// resumed save) reclaims the same identity; never regenerate it.
boot_token :: proc(b: ^Boot) -> u64 {
    if v := boot_setting(b, "token"); v != "" {
        return ksave.token_from_text(v)
    }

    lower := strings.to_lower(b.env, context.temp_allocator)
    return ksave.token({path = fmt.tprintf("user://%s_token", lower)})
}

// ---- the two open procedures, one per direction -----------------------------
//
// boot_open_host and boot_open_join, parameterized by transport. Every named
// open procedure below (boot_host, boot_join, the web pair, the code pair, the
// Steam pair a game writes for itself) is these two plus a status line: the
// setup shared by all of them (reconnect identity, succession config, phase,
// menu, chat, roster) is written once here, and a new transport gets all of
// it by filling a netgd.Transport record. Without the record, each transport
// would need its own set of open procedures, and each set could miss a
// different part of that setup.

// The generic host procedure. false = the transport refused; the session was
// not started and the caller reports the failure (each transport fails for its
// own reason: a taken port, an unreachable signaling server, a lobby that never came up).
// `token` is the host's own reconnect identity (session_host_start); the 0
// default resolves to boot_token, the machine's persisted identity, so a
// lost host can reclaim its seat from a resumed run without the game
// remembering to pass one (a token of 0 would silently forfeit exactly that).
boot_open_host :: proc(
    b: ^Boot,
    t: ^netgd.Transport,
    at: netgd.Endpoint,
    name: string,
    token: u64 = 0,
    dedicated := false,
) -> bool {
    token := token

    if token == 0 {
        token = boot_token(b)
    }

    // Close whatever the last open call left open (a stale web signaling socket, a
    // failed attempt's resources) so this one binds cleanly. Every
    // by-hand rejoin path would otherwise have to remember this (idempotent; ENet holds nothing).
    netgd.transport_close(&b.wire)
    boot_web_reset(b)

    if !netgd.transport_host(&b.wire, t, at, name, token, dedicated) {
        return false
    }

    // The rendezvous kind comes from the transport (it is the one that knows how
    // it addresses a peer), so it never has to be given twice, and a
    // transport that cannot migrate says .None once, in its own record.
    // Dedicated servers arm nothing: a lost server restarts, it does not
    // migrate.
    if !dedicated {
        boot_succ_config(b, t.rendezvous, at.port, at.addr, token, name)
    }

    // The one lifecycle write left in either open procedure, and the only one boot_pump
    // cannot make for itself: hosting seats you the instant session_host_start
    // returns, so a re-host inside a live process (menu, then Host again, with no
    // boot_detach between) never spends a frame unseated. Without this the
    // previous run's world would still read as "on this screen".
    b.world_seen = false
    b.world_pending = false
    gui.lobby_show_menu(&b.ui, false, false)
    boot_lobby_refresh(b)
    gui.chat_show(&b.chat, true)
    return true
}

// The generic join procedure. false = the transport refused outright; an
// unreachable host resolves later as Ev_Join_Failed. `spectate` takes a
// receive-only seat (see boot_spectate for what that means).
// (Argument order matches boot_open_host and the Transport record: name, then
// token, everywhere in this pair. The older named procedures keep the
// begin_join order, `token, name`, so their call sites did not change.)
boot_open_join :: proc(
    b: ^Boot,
    t: ^netgd.Transport,
    at: netgd.Endpoint,
    name: string,
    token: u64,
    spectate := false,
    status := "Joining...",
) -> bool {
    // Same cleanup as boot_open_host: the last open call's resources are released before this
    // one binds (a retry after a failed web join reuses the socket slot).
    netgd.transport_close(&b.wire)
    boot_web_reset(b)

    if !netgd.transport_join(&b.wire, t, at, name, token, spectate) {
        return false
    }

    boot_succ_config(b, t.rendezvous, at.port, at.addr, token, name)
    // No phase to write: session_client_start armed the join clock, which is
    // .Connecting, and the clock disarms itself into .Menu on a refusal, a denial, or a
    // kick. See boot_phase.
    gui.lobby_show_menu(&b.ui, false, false)
    gui.lobby_set_status(&b.ui, status)
    gui.chat_show(&b.chat, true)
    return true
}

// The Host button with its full setup: transport up, session started, menu
// hidden, status set, chat shown. false = port taken (status already says so).
boot_host :: proc(b: ^Boot, port: int, name: string, max_peers := 32, token: u64 = 0) -> bool {
    if !boot_open_host(b, &netgd.ENET, {port = port, max_peers = max_peers}, name, token) {
        gui.lobby_set_status(&b.ui, "Could not host (port taken?)")
        return false
    }

    gui.lobby_set_status(&b.ui, fmt.tprintf("Hosting on :%d — waiting for friends", port))
    return true
}

// The dedicated-server procedure: transport up as an always-on authority holding
// an infrastructure seat: no avatar to field (games skip `p.dedicated`
// seats when spawning), no roster or scoreboard row, not counted by player gates,
// and succession never arms (a lost server restarts; it does not migrate).
// Nobody presses Start on a server, so the game starts its world
// automatically, typically once session_count(players_only = true) reaches its threshold
// (see examples/slopball's `serve` role). Native only: a browser tab makes a
// poor always-on host. false = the port was taken.
boot_serve :: proc(b: ^Boot, port: int, name: string, max_peers := 32, token: u64 = 0) -> bool {
    // token 0 means boot_token inside the open procedure: a stable server identity, so a
    // restart is a resume.
    if !boot_open_host(b, &netgd.ENET, {port = port, max_peers = max_peers}, name, token, dedicated = true) {
        gui.lobby_set_status(&b.ui, "Could not host (port taken?)")
        return false
    }

    gui.lobby_set_status(&b.ui, fmt.tprintf("Serving on :%d", port))
    return true
}

// Writes and reads the game's `gd:"backup"` fields (see boot_backup_fields).
Backup_Write_Proc :: proc(game: rawptr, w: ^knet.Writer)
Backup_Read_Proc :: proc(game: rawptr, r: ^knet.Reader) -> bool

// Tell Boot how to write and read the state only the host keeps, so that it
// travels wherever the run does: boot_save writes it into the file and the
// resume procedures read it back, and with host migration it goes at the head
// of every backup and is read on the successor (succession.odin). The
// generated attach calls this with the generated `<class>_backup_write` and
// `_read` when the game class has `gd:"backup"` fields; a game with
// hand-written serialization passes its own pair.
boot_backup_fields :: proc(b: ^Boot, game: rawptr, write: Backup_Write_Proc, read: Backup_Read_Proc) {
    b.fields_game, b.fields_write, b.fields_read = game, write, read
    boot_succ_blob_install(b)
}

// The Save button: the host writes the whole run to `path` (ksave's file
// format: every entity, the roster and its identities, the scores) together
// with the game's `gd:"backup"` fields. `game_blob`, when given, is stored in
// place of those fields, for a game that serializes its own state; the resume
// procedures hand it back. false when this instance is not hosting a run, or
// the file could not be written. Load it with boot_resume.
boot_save :: proc(b: ^Boot, path: string, game_version: u16, game_blob: []u8 = nil) -> bool {
    if b.ses == nil || !b.ses.ran || !b.ses.is_host {
        return false
    }

    fields := knet.writer_make()
    defer knet.writer_destroy(&fields)
    blob := game_blob

    if blob == nil && b.fields_write != nil {
        b.fields_write(b.fields_game, &fields)
        blob = knet.writer_bytes(&fields)
    }

    file := knet.writer_make()
    defer knet.writer_destroy(&file)
    ksave.save_write(b.ses, &file, game_version, blob)
    return ksave.write_file(path, knet.writer_bytes(&file))
}

// What became of a request to host a saved run (boot_open_resume and the
// procedures built on it). Every result but .Ok leaves the menu as it was,
// and every one but .Busy puts the reason on the lobby's status line.
Resume_Result :: enum {
    Ok,
    Busy, // a run is open on this Boot already: resume from the menu
    No_File, // nothing is saved at the path
    Bad_Envelope, // not a save file this version of Kit reads
    Wrong_Version, // saved by another version of the game
    Corrupt, // the saved session does not parse
    Not_Hosted, // the transport refused, for example a taken port
}

// Host a saved run over `t`: the generic procedure behind boot_resume, as
// boot_open_host is behind boot_host. From the menu only. The file (written
// with ksave.save_write) is read and checked before anything opens, so a
// missing or incompatible file costs no socket. Then the transport opens as
// for any host, and the saved run is loaded into the session: the caller is
// its host under the identity that saved it, every entity is created again
// through the factory, and the other players' seats wait for them to rejoin
// with their tokens.
//
// The game's `gd:"backup"` fields are read back from the file as part of the
// load (boot_backup_fields). A game that gave boot_save bytes of its own gets
// them as the first return value, allocated with the temp allocator: read
// them at once. A save that turns out unusable after the transport opened is
// taken down again. The caller words .Not_Hosted for its transport, as it
// does for boot_open_host.
boot_open_resume :: proc(
    b: ^Boot,
    t: ^netgd.Transport,
    at: netgd.Endpoint,
    name: string,
    path: string,
    game_version: u16,
    token: u64 = 0,
) -> (
    game_blob: []u8,
    result: Resume_Result,
) {
    if boot_phase(b) != .Menu {
        return nil, .Busy
    }

    bytes, found := ksave.read_file(path, context.temp_allocator)

    if !found {
        gui.lobby_set_status(&b.ui, "There is no saved game")
        return nil, .No_File
    }

    r := knet.reader_make(bytes)
    header, readable := ksave.save_read_header(&r)

    if !readable || header.game_version != game_version {
        gui.lobby_set_status(&b.ui, "The saved game is from another version")
        return nil, readable ? .Wrong_Version : .Bad_Envelope
    }

    if !boot_open_host(b, t, at, name, token) {
        return nil, .Not_Hosted
    }

    // The open started an empty run; the saved one replaces it before any
    // frame has pumped it.
    if !ksave.save_restore(b.ses, name, &r, header) {
        b.run_over = !boot_run_clear(b)
        gui.lobby_set_status(&b.ui, "The saved game cannot be read")
        return nil, .Corrupt
    }

    // The game's `gd:"backup"` fields, when it declares any. Their bytes
    // carry a hash of the field list, so they fail to read only when those
    // fields changed without a new game_version: the same answer as a file
    // from another version, with the loaded run taken down again.
    if b.fields_read != nil {
        fields := knet.reader_make(header.game_blob)

        if !b.fields_read(b.fields_game, &fields) {
            b.run_over = !boot_run_clear(b)
            gui.lobby_set_status(&b.ui, "The saved game is from another version")
            return nil, .Wrong_Version
        }
    }

    boot_lobby_refresh(b)
    return header.game_blob, .Ok
}

// The Load button with its full setup: host the run saved at `path` on an
// ENet port, as boot_host hosts a new one. See boot_open_resume for what
// happens and what is returned; the status line says how it went.
boot_resume :: proc(
    b: ^Boot,
    path: string,
    game_version: u16,
    port: int,
    name: string,
    max_peers := 32,
    token: u64 = 0,
) -> (
    game_blob: []u8,
    result: Resume_Result,
) {
    game_blob, result = boot_open_resume(
        b,
        &netgd.ENET,
        {port = port, max_peers = max_peers},
        name,
        path,
        game_version,
        token,
    )

    #partial switch result {
    case .Ok:
        gui.lobby_set_status(&b.ui, fmt.tprintf("Hosting the saved game on :%d", port))
    case .Not_Hosted:
        gui.lobby_set_status(&b.ui, "Could not host (port taken?)")
    }

    return
}

// Register the game's album (kit/xfer: latest payload per (player, kind), for
// sprays and skins) so its two chores become Kit's: boot_pump pumps it once
// per net tick (chunks go out on the session's cadence) and every
// Ev_Player_Joined welcomes the newcomer with the kept payloads (otherwise a
// late joiner would not see the sprays others already set). Call it in ready(),
// after kxfer.album_init.
boot_album :: proc(b: ^Boot, a: ^kxfer.Album) {
    b.album = a
}

// The solo procedure: the same game, alone, as a full authority session over
// netgd.OFFLINE (an OfflineMultiplayerPeer seats you as host id 1; broadcasts
// reach nobody cleanly), through the same setup as every other open procedure
// (world_seen reset, lobby handled, phase readable), so solo play does not
// bypass it. The whole authoritative simulation runs exactly as it does with
// friends; succession never arms (.None: nobody to migrate to). token 0 means
// boot_token, like the other open procedures.
boot_single :: proc(b: ^Boot, name: string, token: u64 = 0) -> bool {
    if !boot_open_host(b, &netgd.OFFLINE, {}, name, token) {
        gui.lobby_set_status(&b.ui, "Could not start solo (no multiplayer node?)")
        return false
    }

    gui.lobby_set_status(&b.ui, "Solo — the same game, alone")
    return true
}

// The whole kick: the seat is revoked and the socket closed after the kicked
// message flushes. session_kick alone leaves the transport open, so a kicked
// client would stay connected to the wire without a seat. ban=true also shuts
// the token out for the rest of the run.
boot_kick :: proc(b: ^Boot, player: knet.Player_Id, ban := false) -> bool {
    seat, ok := ksess.session_kick(b.ses, player, ban)

    if ok {
        netgd.wire_drop(&b.wire, seat)
    }

    return ok
}

// The Join button. An unreachable host resolves later as Ev_Join_Failed.
boot_join :: proc(b: ^Boot, addr: string, port: int, token: u64, name: string, status := "Joining...") -> bool {
    if !boot_open_join(b, &netgd.ENET, {addr = addr, port = port}, name, token, status = status) {
        gui.lobby_set_status(&b.ui, "Could not start joining")
        return false
    }

    return true
}

// The watching procedure: join a run to see it, not to play it. The seat is
// receive-only after the join (the host refuses its commands, streams and
// inputs), bypasses max_players (a full room can be watched), never becomes
// the successor, and games give it no avatar (its rows read spectator on
// every roster; skipping `!p.spectator` seats in spawn loops is the game's part).
// It still reconnects to the successor on a migration, as a spectator of the
// resumed run.
boot_spectate :: proc(b: ^Boot, addr: string, port: int, token: u64, name: string, status := "Watching...") -> bool {
    if !boot_open_join(b, &netgd.ENET, {addr = addr, port = port}, name, token, spectate = true, status = status) {
        gui.lobby_set_status(&b.ui, "Could not start joining")
        return false
    }

    return true
}

// The Host button, WebRTC version: room opened on the signaling server, session started,
// menu hidden, status set (the code arrives asynchronously: boot_pump services the
// handshake, then read gd.webrtc_room_code), chat shown. A non-empty `room` reserves that
// code (host migration arranges the next room ahead of time; the signaling server honors a free
// valid code, else assigns one). false = the signaling socket refused.
boot_host_web :: proc(b: ^Boot, url: string, name: string, token: u64 = 0, room := "") -> bool {
    if !boot_open_host(b, &netgd.WEBRTC, {addr = url, room = room}, name, token) {
        gui.lobby_set_status(&b.ui, "Could not reach the signaling server")
        return false
    }

    gui.lobby_set_status(&b.ui, "Opening a room…")
    return true
}

// The Join button, WebRTC version. A dead room resolves later through
// gd.webrtc_session_state/.Failed (the signaling server answers no_room or full).
boot_join_web :: proc(b: ^Boot, url: string, room: string, token: u64, name: string) -> bool {
    status := fmt.tprintf("Joining room %s…", room)

    if !boot_open_join(b, &netgd.WEBRTC, {addr = url, room = room}, name, token, status = status) {
        gui.lobby_set_status(&b.ui, "Could not reach the signaling server")
        return false
    }

    return true
}

// The Host button, join-code version: a native ENet host (boot_host, with its
// full setup) that also registers the port with the signaling server for a
// copyable room code. It is the same signaling server the browser build uses (the production
// one serves /rtc; tests/webrtc/signal_server.mjs speaks it locally). The
// code arrives asynchronously (one signaling round trip): boot_pump puts it in the lobby
// status, and boot_room_code reads it any time. A dead signaling server falls back to plain
// hosting: the session stands either way, and false means the port was taken.
// A non-empty `room` reserves that code when free (host migration uses this).
boot_host_coded :: proc(
    b: ^Boot,
    url: string,
    port: int,
    name: string,
    max_peers := 32,
    token: u64 = 0,
    room := "",
) -> bool {
    if !boot_host(b, port, name, max_peers, token) {
        return false
    }

    boot_code_register(b, url, port, room)
    return true
}

// Register an open ENet host's port with the signaling server for a join
// code, and say so on the status line. The session stands either way.
@(private)
boot_code_register :: proc(b: ^Boot, url: string, port: int, room := "") {
    b.rdv_seen = .Idle

    if !netgd.code_host_open(&b.rdv, url, port, room) {
        gui.lobby_set_status(&b.ui, "Hosting — but the signaling server is unreachable (no code)")
        return
    }

    gui.lobby_set_status(&b.ui, fmt.tprintf("Hosting on :%d — minting a join code…", port))
}

// The Join button, join-code version: exchange a friend's code for the host's
// endpoint, then it is a normal ENet join. boot_pump polls the signaling server and
// continues through boot_join as soon as the signaling server answers (keep calling it;
// there is no session to pump until then, and it handles that). A bad code resolves
// later in the lobby status (no such room, full, signaling server gone) with the menu
// restored; an unreachable host after that as Ev_Join_Failed. false = the
// signaling socket refused outright.
boot_join_code :: proc(b: ^Boot, url: string, code: string, token: u64, name: string) -> bool {
    if !netgd.code_join_open(&b.rdv, url, code) {
        gui.lobby_set_status(&b.ui, "Could not reach the signaling server")
        return false
    }

    b.rdv_seen = .Idle
    b.rdv_token = token

    if b.rdv_name != "" {
        delete(b.rdv_name)
    }

    b.rdv_name = strings.clone(name)
    // A live joiner-side rendezvous is .Connecting (boot_phase reads it): the
    // signaling exchange first, then the join proper, and code_close ends both.
    gui.lobby_show_menu(&b.ui, false, false)
    gui.lobby_set_status(&b.ui, fmt.tprintf("Looking up %s…", code))
    gui.chat_show(&b.chat, true)
    return true
}

// The generated join code, "" until the signaling server answers (the lobby status shows
// it too; this is for games that draw it somewhere of their own). It answers
// for both coded cases: a native join code and a WebRTC room
// (boot_web_pulse keeps the latter current, so web games need not poll
// gd.webrtc_room_code themselves).
boot_room_code :: proc(b: ^Boot) -> string {
    if netgd.transport_of(&b.wire) == &netgd.WEBRTC {
        return b.web_room
    }

    return b.rdv.is_host ? netgd.code_room(&b.rdv) : ""
}

// The WebRTC room's rendezvous pump, the counterpart of boot_code_pulse (that
// one handles the native join code; this one the browser room). It surfaces what
// every web game would otherwise latch by hand in its own process():
//   * the assigned room code as soon as the signaling server replies: logged as
//     `BOOT_ROOM_CODE <code>` (test drivers scrape it), shown in the lobby
//     status before the world exists ("share it with the crew") or in chat mid-run (a
//     room created mid-run is a takeover's, and the lobby is long gone), and
//     readable via boot_room_code.
//   * the handshake's state changes before the world exists: "handshaking...", and .Failed
//     with the signaling server's reason and the menu buttons restored, which is
//     what the join-code failures get too.
// A new open call clears the last room's surfaced state (the code belonged to that
// run; a takeover's new room appears again through the pulse).
@(private = "file")
boot_web_reset :: proc(b: ^Boot) {
    delete(b.web_room)
    b.web_room = ""
    b.web_state_seen = .Idle
}

@(private = "file")
boot_web_pulse :: proc(b: ^Boot) {
    if netgd.transport_of(&b.wire) != &netgd.WEBRTC {
        return
    }

    node := b.wire.node

    if cast(rawptr)node == nil {
        return
    }

    if b.web_room == "" {
        if code := gd.webrtc_room_code(node); len(code) > 0 {
            b.web_room = strings.clone(code)
            gd.print(fmt.tprintf("BOOT_ROOM_CODE %s", code))

            if b.world_seen {
                if b.comms != nil && b.ses != nil && b.ses.is_host {
                    kcomms.comms_system(b.comms, fmt.tprintf("new room %s — share it to call the crew back", code))
                }
            } else {
                gui.lobby_set_status(&b.ui, fmt.tprintf("ROOM CODE  %s  — share it with the crew", code))
            }
        }
    }

    st := gd.webrtc_session_state(node)

    if st == b.web_state_seen || b.world_seen {
        b.web_state_seen = st
        return
    }

    b.web_state_seen = st

    #partial switch st {
    case .Handshaking:
        gui.lobby_set_status(&b.ui, "handshaking…")
    case .Failed:
        r := gd.webrtc_error_reason(node)
        why := "the signaling socket dropped"

        switch r {
        case "no_room":
            why = "no room has that code"
        case "full":
            why = "the room is full"
        case "":
            why = "connection failed"
        case:
            why = r
        }

        boot_back_to_menu(b, fmt.tprintf("Web room failed — %s", why))
    }
}

// The rendezvous pump: show state changes in the lobby, and complete a joiner's
// join. A host's socket stays open past .Ready: the signaling server brokers every
// later join through it (and each joiner's NAT hole-punch uses the same poll).
@(private = "file")
boot_code_pulse :: proc(b: ^Boot) {
    if !b.rdv.active {
        return
    }

    st := netgd.code_poll(&b.rdv, &b.wire)

    if st == b.rdv_seen {
        return
    }

    b.rdv_seen = st

    #partial switch st {
    case .Ready:
        if b.rdv.is_host {
            gui.lobby_set_status(&b.ui, fmt.tprintf("Join code %s — waiting for friends", netgd.code_room(&b.rdv)))
        } else {
            // The signaling server answered: a normal ENet join from here on.
            ip, port := netgd.code_endpoint(&b.rdv)
            boot_join(
                b,
                ip,
                port,
                b.rdv_token,
                b.rdv_name,
                fmt.tprintf("Code %s accepted — joining...", netgd.code_room(&b.rdv)),
            )
            netgd.code_close(&b.rdv)
        }
    case .Failed:
        if b.rdv.is_host {
            // The host stands regardless: friends can still join by address.
            gui.lobby_set_status(&b.ui, "Hosting — but the signaling server dropped (no code)")
        } else {
            why := "the signaling server dropped before answering"

            #partial switch b.rdv.err {
            case .No_Room:
                why = "no room has that code"
            case .Full:
                why = "the room is full"
            }

            gui.lobby_set_status(&b.ui, fmt.tprintf("Join code failed — %s", why))
            gui.lobby_show_menu(&b.ui, true, false) // back to the menu buttons
            // (no phase write: code_close below ends the rendezvous, and with
            // no session started that is .Menu; see boot_phase.)
        }

        netgd.code_close(&b.rdv)
    }
}

// The complete netgraph fill. Co-op games get link, traffic, malformed, policy,
// and rate telemetry; boot_lane adds the simulation lane's lead/gap/ack/rewind,
// replay cost, command pressure, snapshot mix, and AOI pressure automatically.
//
// The traffic string is temp-allocated (netgd.wire_traffic's default), so it
// only lives to the end of the frame: refresh the graph the same frame you
// call this (every caller does).
boot_net_stats :: proc(b: ^Boot) -> khud.Net_Stats {
    rates := netgd.wire_rates(&b.wire)
    ingress := ksess.session_authority_ingress_stats(b.ses)
    ng := khud.Net_Stats {
        rtt_ms          = session_ping_ms(b.ses),
        drops           = ksess.session_malformed(b.ses) + ingress.by_reason[int(knet.Action_Reject_Reason.Malformed)],
        packets_in      = rates.packets_in,
        packets_out     = rates.packets_out,
        bytes_in        = rates.bytes_in,
        bytes_out       = rates.bytes_out,
        policy_drops    = ingress.by_reason[int(knet.Action_Reject_Reason.Access)] + ingress.by_reason[int(knet.Action_Reject_Reason.Predicate)],
        guard_hits      = ksess.session_guard_hits(b.ses), // a client wrote a host-lane field (either replication model): shown beside drops
        traffic_dropped = ksess.session_traffic_dropped(b.ses),
        traffic         = netgd.wire_traffic(&b.wire),
    }

    if _, jit, loss, has := netgd.wire_link_quality(&b.wire, ksess.HOST_PEER); has {
        ng.jitter_ms = jit
        ng.loss_pct = loss
    }

    if b.lane != nil {
        lane := ksim.lane_net_stats(b.lane)
        ng.sim = true
        ng.lead = lane.lead
        ng.input_gaps = lane.input_gaps
        ng.ack_age = lane.ack_age
        ng.rewind_depth = lane.rewind_depth
        ng.resims = lane.resim_ticks
        ng.resim_seconds = lane.resim_seconds
        ng.recons = b.lane.stat_reconciles
        ng.command_queue = lane.command_queue
        ng.fact_drops = b.lane.stat_facts_dropped
        ng.snapshot_rows = lane.snapshot_rows
        ng.snapshot_full = lane.snapshot_full
        ng.snapshot_delta = lane.snapshot_delta
        ng.snapshot_suppressed = lane.snapshot_suppressed
        ng.snapshot_deferred = lane.snapshot_deferred
        ng.snapshot_aoi_culled = lane.aoi_culled
        ng.snapshot_bytes = lane.snapshot_bytes
        ng.input_drops = b.lane.stat_input_drops
        ng.input_rejected = b.lane.stat_input_rejected
        ng.ack_rejected = b.lane.stat_ack_rejected
        ng.cmd_capped = b.lane.stat_cmd_capped
        ng.cmd_rate = b.lane.stat_cmd_rate_dropped
        ng.cmd_rejected = b.lane.stat_cmd_rejected
        ng.rewind_clamped = b.lane.stat_rewind_clamped
        ng.echo_dropped = b.lane.stat_echo_dropped
    }

    return ng
}

// Chat's text_submitted, in one call: say the line, then reset the box and hand
// the keyboard back (gui.chat_submit).
boot_chat :: proc(b: ^Boot, text: gd.String) {
    kcomms.comms_say(b.comms, gui.chat_submit(&b.chat, text))
}

// The chat and scoreboard keys, once per frame (gui.chat_keys and
// gui.score_keys): the scoreboard shows, freshly painted, while `board_action`
// is held; `talk_action` puts the keyboard in the chat box outside the menu,
// unless the Enter that sent a line is still down; `esc_action` gives the
// keyboard back. Returns whether the keyboard was in the chat box at frame
// start: gate the game's own keys (movement, abilities, a menu's Escape) on
// it, as in `typing := kboot.boot_keys_frame(&b, "sy_talk", "sy_board", "sy_menu")`.
// "" skips a key (a game with no scoreboard passes no board action).
boot_keys_frame :: proc(b: ^Boot, talk_action := "", board_action := "", esc_action := "") -> (typing: bool) {
    typing = gui.chat_keys(&b.chat, talk_action, esc_action, boot_phase(b) != .Menu)

    if gui.score_keys(&b.score, board_action, !typing) {
        boot_score_refresh(b)
    }

    return
}
