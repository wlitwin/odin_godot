//gd:extends Node2D
//gd:class ReplayScrapyard
package replay_scrapyard

import "core:fmt"
import gd "godot:godot"
import "godot:launch"
import rt "godot:runtime"
import dg "godot:replay/telemetry"
import r "godot:replay"
import net "godot:replay/net"
import v "godot:replay/view"
import rgd "godot:replay/godot"
import game "../shared/game"
import views "views"
import display "../shared/presentation"
import debuggd "godot:replay/godot/debug"
import scenegd "godot:replay/godot/scene"

// The prefix of this game's launch settings: RSY_PORT, else --port, else
// ?port= on web (see godot:launch).
SCRAP_ENV :: "RSY"

// This game's Godot-facing Replay instantiations.
Session :: rgd.Session(game.World, game.Control, game.Action, game.Event, game.SEATS)
Room :: rgd.Room(game.World, game.Control, game.Action, game.Event, game.SEATS)

ReplayScrapyard :: struct {
    owner: gd.Node2d,
    online: Scrap_Online,
    world_node: gd.Node2d `gd:"onready=World"`,
    arena_node: gd.Node2d,
    gate: Gate_Art,
    camera: gd.Camera2d `gd:"onready=Camera"`,
    camera_follow: Camera_Follow,
    follow_label: gd.Label `gd:"onready=UI/Following"`,
    social: Scrap_Social,
    diagnostics: dg.Diagnostics,
    chat_scene: gd.Packed_Scene `gd:"export"`, // the chat box, adopted under UI as UI/Chat
    ping_root: gd.Node2d,
    status: gd.Label `gd:"onready=UI/Status"`,
    profile_status: gd.Label `gd:"onready=UI/ProfileStatus"`,
    menu_veil: gd.Color_Rect `gd:"onready=UI/MenuVeil"`,
    menu_input_guard: bool,
    menu_panel: gd.Panel_Container `gd:"onready=UI/Menu"`,
    tally_panel: gd.Panel_Container `gd:"onready=UI/Tally"`,
    tally_cells: [game.SEATS][8]gd.Label,
    hud: ^ReplayScrapyardHud `gd:"onready=UI/CombatHUD"`,
    transitions: ^ReplayScrapyardTransitions `gd:"onready=UI/Transitions"`,
    notice_label: gd.Label `gd:"onready=UI/Notice"`,
    spray_preview: gd.Texture_Rect `gd:"onready=UI/Menu/Scroll/Column/SprayPreview"`,
    menu_open, tally_open: bool,
    notice_until: u64,
    ability_label: gd.Label `gd:"onready=UI/Abilities"`,
    shop: gd.Nine_Patch_Rect `gd:"onready=UI/Shop"`,
    shop_wallet: gd.Label `gd:"onready=UI/Shop/Wallet"`,
    shop_hint: gd.Label `gd:"onready=UI/Shop/CardHint"`,
    shop_cards: [9]gd.Button `gd:"onready=UI/Shop/Card%d"`,
    lobby: gd.Control `gd:"onready=UI/Lobby"`,
    name_edit: gd.Line_Edit `gd:"onready=UI/Lobby/Scroll/Layout/Name"`,
    muster: Muster,
    picked_label: gd.Label `gd:"onready=UI/Lobby/Scroll/Layout/Picked"`,
    menu_resume: gd.Button `gd:"onready=UI/Menu/Scroll/Column/Resume"`,
    menu_save: gd.Button `gd:"onready=UI/Menu/Scroll/Column/Save"`,
    menu_spray: gd.Button `gd:"onready=UI/Menu/Scroll/Column/Spray"`,
    menu_copy_party: gd.Button `gd:"onready=UI/Menu/Scroll/Column/CopyParty"`,
    menu_quit: gd.Button `gd:"onready=UI/Menu/Scroll/Column/Quit"`,
    volume_down: gd.Button `gd:"onready=UI/Menu/Scroll/Column/Volume/Down"`,
    volume_value: gd.Label `gd:"onready=UI/Menu/Scroll/Column/Volume/Value"`,
    volume_up: gd.Button `gd:"onready=UI/Menu/Scroll/Column/Volume/Up"`,
    shake_button: gd.Button `gd:"onready=UI/Menu/Scroll/Column/Shake"`,
    fullscreen_button: gd.Button `gd:"onready=UI/Menu/Scroll/Column/Fullscreen"`,
    settings_status: gd.Label `gd:"onready=UI/Menu/Scroll/Column/SettingsStatus"`,
    lobby_title: gd.Label `gd:"onready=UI/Lobby/Scroll/Layout/Title"`,
    doors_row: gd.H_Flow_Container `gd:"onready=UI/Lobby/Scroll/Layout/Doors"`,
    door_host: gd.Button `gd:"onready=UI/Lobby/Scroll/Layout/Doors/Host"`,
    door_resume: gd.Button `gd:"onready=UI/Lobby/Scroll/Layout/Doors/Resume"`,
    door_join: gd.Button `gd:"onready=UI/Lobby/Scroll/Layout/Doors/Join"`,
    door_rejoin: gd.Button `gd:"onready=UI/Lobby/Scroll/Layout/Doors/Rejoin"`,
    party_row: gd.V_Box_Container `gd:"onready=UI/Lobby/Scroll/Layout/Party"`,
    party_code: gd.Line_Edit `gd:"onready=UI/Lobby/Scroll/Layout/Party/Code"`,
    party_notice: gd.Label `gd:"onready=UI/Lobby/Scroll/Layout/Party/Notice"`,
    party_copy_invite: gd.Button `gd:"onready=UI/Lobby/Scroll/Layout/Party/CopyInvite"`,
    roster_row: gd.V_Box_Container `gd:"onready=UI/Lobby/Scroll/Layout/Roster"`,
    lobby_spray: gd.Button `gd:"onready=UI/Lobby/Scroll/Layout/Spray"`,
    lobby_note: gd.Label `gd:"onready=UI/Lobby/Scroll/Layout/Note"`,
    session: ^Session,
    standalone: Session,
    room: Room,
    local_profile: Local_Profile,
    recovery_probe: Recovery_Probe,
    assets: rgd.Session_Assets,
    spray_local: Spray_Local,
    spray_dependencies: Spray_Dependencies,
    assets_paused: bool,
    spray_rigs: [game.SEATS]Spray_Rig,
    spray_dialog: gd.File_Dialog,
    saved_run: Saved_Run,
    bench: Bench,
    audio: Audio,
    feedback: Feedback,
    screen_fx: Screen_Fx,
    vignette: gd.Texture_Rect `gd:"onready=ScreenFx/Vignette"`,
    floor_veil: gd.Color_Rect `gd:"onready=ScreenFx/FloorVeil"`,
    settings: Settings,
    resume_requested: bool,
    pending_open: bool,
    pending_role: rgd.Session_Role,
    textures: Textures,
    rigs: [game.SEATS]^views.ScrapRunnerView,
    runner_bindings: [game.SEATS]scenegd.Script_Binding(display.Runner_View, views.ScrapRunnerView),
    combat_bridge: Combat_Bridge,
    turret_bridge: Turret_Bridge,
    turret_intent: game.Action_Intent,
    shot_rigs: [game.MAX_SHOTS]gd.Line2d,
    shell_rigs: [game.MAX_SHOTS]gd.Mesh_Instance2d,
    flash_rigs: [game.MAX_FLASHES]gd.Line2d,
    flame_rigs: [2][game.MAX_FLASHES]Flame_Rig,
    arc_rigs: [game.MAX_FLASHES]gd.Mesh_Instance2d,
    lob_rigs: [2][game.MAX_LOBS]Glob_Rig,
    spit_rigs: [game.MAX_SHOTS]Glob_Rig,
    zone_rigs: [game.MAX_ZONES]gd.Mesh_Instance2d,
    disc_rigs: [2][game.MAX_FLASHES]gd.Mesh_Instance2d,
    bot_scene: game.World,
    choices: game.Profile,
    buttons: r.Buttons,
    selected, declared, ready, manual, dash_next, arena_built: bool,
    failing: bool,
    dash_intent: game.Action_Intent,
    declare_sequence, ready_sequence: u64,
    ready_wanted, ready_retry: bool,
    manual_move, manual_aim: [2]f32,
    manual_fire, auto_combat, auto_gate, manual_revive: bool,
    development, auto_walk: bool,
    recording: debuggd.Debug_Recording,
    walk_target: [2]f32,
    development_sequence: u64,
    development_result, development_reason: gd.Int,
    shot_effects, shot_cancels: u32,
    render_cursor: rgd.Render_Cursor,
    built_key: u32,
    dash_effects, dash_cancels: u32,
}

replay_scrapyard_ready :: proc(self: ^ReplayScrapyard) {
    self.development = launch.setting_int(SCRAP_ENV, "dev", 0) == 1
    self.session = &self.standalone
    connect_lobby_controls(self)
    name := gd.new_string(launch.setting(SCRAP_ENV, "name", "runner"))
    gd.line_edit_set_text(self.name_edit, name)
    gd.free_string(name)

    if !initialize_scene_components(self) {
        return
    }

    self.ready = true
    screen_ready(self)
    flow_ready(self)
    muster_ready(self)

    if !audio_ready(self) {
        fail(self, "audio resources")
        return
    }

    settings_ready(self)
    online_ready(self)
    gd.connect_to(self.door_resume, "pressed", self.owner, "on_resume")
    gd.connect_to(self.lobby_spray, "pressed", self.owner, "on_spray_pick")
    self.resume_requested = launch.setting_int(SCRAP_ENV, "resume", 0) == 1

    // The `role` launch setting (RSY_ROLE, --role or ?role=) opens the yard
    // in that role; unset shows the lobby.
    if role, ok := rgd.session_role(launch.role(SCRAP_ENV)); ok {
        open(self, role)
    }

    if self.failing {
        return
    }

    gd.print(fmt.tprintf("RSY_PROTOCOL content=%x protocol=%d", game.CONTENT, net.PROTOCOL_VERSION))
    gd.print("REPLAY_SCRAPYARD_READY")
}

// Input is captured before advancing the session. Corrections and event changes
// are consumed before painting the resulting predicted/authoritative frames.
replay_scrapyard_process :: proc(self: ^ReplayScrapyard, dt: f64) {
    bench_started := self.bench.active ? gd.time_get_ticks_usec(gd.singleton_time()) : u64(0)

    defer if bench_started != 0 {
        bench_note(&self.bench, .Frame, gd.time_get_ticks_usec(gd.singleton_time()) - bench_started)
    }

    defer finish_frame(self, dt)

    typing := poll_frame_ui(self)

    if !self.ready || (!self.session.ready && !self.room.ready) {
        return
    }

    poll_frame_services(self, typing)
    control := sample_gameplay_input(self, typing)

    if !advance_gameplay_session(self, dt, control) {
        return
    }

    dispatch_session_changes(self)
    present_session_frame(self, dt)
}

fail :: proc(self: ^ReplayScrapyard, message: string) {
    if self.failing {
        return
    }

    self.failing = true
    self.ready = false
    gd.node_set_process(self.owner, false)
    gd.print(fmt.tprintf("REPLAY_SCRAPYARD_FAIL %s", message))
    scene := gd.load_scene("res://failure_exit.tscn")
    defer gd.release_ref(scene)
    exit := gd.instantiate(scene)
    gd.set_int(exit, "target_id", i64(gd.object_get_instance_id(self.owner)))
    gd.add_child_deferred(gd.scene_tree_get_root(gd.get_tree(self.owner)), exit)
}

replay_scrapyard_exit_tree :: proc(self: ^ReplayScrapyard) {
    debuggd.debug_recording_destroy(&self.recording)
    combat_bridge_close(self)
    turret_bridge_close(self)
    runner_scenes_close(self)
    feedback_close(self)
    dg.destroy(&self.diagnostics)
    social_close(self)
    audio_close(self)
    settings_close(self)
    delete(self.bench.samples)
    browser_run_close(&self.saved_run)
    spray_close(self)

    if self.room.ready {
        rgd.room_close(&self.room)
    } else {
        rgd.session_close(self.session)
    }

    online_close(self)
    profile_close(&self.local_profile)
    textures_destroy(&self.textures)
}
