package kit_boot

// The Inspector's Session group: the session settings a designer tunes, saved
// in the game's scene instead of written in code. A game opts in with one
// field on its script struct:
//
//     My_Game :: struct {
//         owner:   gd.Node2d,
//         ses:     ksess.Session,
//         comms:   kcomms.Comms,
//         boot:    kboot.Boot,
//         session: kboot.Settings, // the Inspector's Session group
//     }
//
// Selecting the game node in the editor then shows one collapsible Session
// group: the rows every framework shares (Role, Port, Address, from
// launch.Settings), then a row per field below (Title, Status, ..., and a
// Scenes subgroup). The scene file stores each row under the field's name
// plus the setting's, `session_role`, `session_title`, `session_min_players`
// and so on.
// With one direct Settings field, the generated `<game>_net_attach` merges
// the group into its Options and Network_Config (settings_merge); a game that
// writes its own attach calls settings_merge before network_configure and
// boot_attach.
//
// The wiring a programmer sets (Options.env, msg_kind, methods, spatial and
// latency_env) stays in code.

import gd "godot:godot"
import "godot:launch"
import "core:fmt"

Settings :: struct {
    // Role, Port and Address, the rows every framework shares. They open the
    // Session group. Port 0 means DEFAULT_PORT and an empty Address
    // DEFAULT_ADDRESS.
    using rows:     launch.Settings,
    // The lobby's title, its first status line ("" = none), and the control
    // hints shown at the bottom right ("" = no legend).
    title:          gd.String `gd:"export"`,
    status:         gd.String `gd:"export"`,
    legend:         gd.String `gd:"export"`,
    // The player count at which the host's Start button appears. At 1 the
    // host starts as soon as it hosts.
    min_players:    int `gd:"export,range=1:64,default=2"`,
    // Whether a running game is handed to another player when its host is
    // lost (Options.host_migration). Off, the other players return to the
    // lobby.
    host_migration: bool `gd:"export"`,
    // The signaling server's URL, which mints and resolves join codes, when
    // the `signaling` launch setting is unset ("" = no join codes).
    signaling:      gd.String `gd:"export"`,
    // The network profile and the session's network tick rate in ticks per
    // second (0 = the profile's). A Network_Config the code passes to the
    // attach replaces both.
    profile:        Network_Profile `gd:"export"`,
    tick_rate:      int `gd:"export,range=0:240"`,
    // The development build's frame cap (0 = 120) and whether it keeps vsync
    // instead (Options.max_fps and Options.keep_vsync).
    max_fps:        int `gd:"export,range=0:1000"`,
    keep_vsync:     bool `gd:"export"`,
    // Editor-authored scenes that replace the stock lobby, chat and scoreboard
    // (Options.lobby_scene and its neighbors); empty builds the stock widget.
    // Each slot holds a reference to the scene the engine assigned to it.
    lobby_scene:    gd.Packed_Scene `gd:"export,subgroup=Scenes"`,
    chat_scene:     gd.Packed_Scene `gd:"export"`,
    score_scene:    gd.Packed_Scene `gd:"export"`,
}

// settings_merge returns `opts` and `net_cfg` with the scene's Session group
// filled in, ready for network_configure and boot_attach. Precedence, highest
// first:
//
//   1. the launch setting of the same name (`role`, `port`, `address`,
//      `signaling`), which Boot reads when it uses the value, so it still wins;
//   2. a non-zero value from the code: a field of `opts`, or a `net_cfg` other
//      than the zero Network_Config;
//   3. the value saved in the scene;
//   4. the framework default the zero value stands for.
//
// Zero means unset on both sides, so code cannot force a count, a port or a
// flag back to zero (or false) once the scene sets it: `min_players = 0` or
// `keep_vsync = false` in `opts` reads as "use the scene's".
//
// The profile and the tick rate apply only to a zero `net_cfg`: the result is
// then network_profile of the scene's profile, with the scene's tick rate,
// when positive, as session.tick_hz. An explicit Network_Config replaces both.
//
// Strings: title, status, legend, address and signaling are copied out of the
// scene's gd.String values into the temp allocator, so they stay valid until
// the temp allocator is next freed. That outlasts the attach: boot_attach
// shows the lobby text at once and copies the strings it keeps (address and
// signaling). A caller that keeps the result longer copies what it keeps.
//
// Scenes: the lobby, chat and score scene handles in the result are borrowed
// from `s`. Each exported field holds the engine's reference to its scene,
// which keeps it alive while the game node lives. Do not release the handles,
// and do not store them into another instance's exported field.
//
// A role or profile outside the Inspector's choices (a hand-edited scene file)
// is reported with a warning and reads as the first choice.
settings_merge :: proc(s: ^Settings, opts: Options, net_cfg: Network_Config) -> (Options, Network_Config) {
    out := opts

    if out.title == "" {
        out.title = gd.gd_string_to_odin(s.title)
    }

    if out.status == "" {
        out.status = gd.gd_string_to_odin(s.status)
    }

    if out.legend == "" {
        out.legend = gd.gd_string_to_odin(s.legend)
    }

    if out.role == .Lobby {
        out.role = launch.scene_role(&s.rows)
    }

    if out.min_players == 0 {
        out.min_players = s.min_players
    }

    if !out.host_migration {
        out.host_migration = s.host_migration
    }

    if out.port == 0 {
        out.port = s.port
    }

    if out.address == "" {
        out.address = gd.gd_string_to_odin(s.address)
    }

    if out.signaling == "" {
        out.signaling = gd.gd_string_to_odin(s.signaling)
    }

    if out.max_fps == 0 {
        out.max_fps = s.max_fps
    }

    if !out.keep_vsync {
        out.keep_vsync = s.keep_vsync
    }

    if out.lobby_scene == nil {
        out.lobby_scene = s.lobby_scene
    }

    if out.chat_scene == nil {
        out.chat_scene = s.chat_scene
    }

    if out.score_scene == nil {
        out.score_scene = s.score_scene
    }

    cfg := net_cfg

    if cfg == (Network_Config{}) {
        cfg = network_profile(settings_scene_profile(s))

        if s.tick_rate > 0 {
            cfg.session.tick_hz = s.tick_rate
        }
    }

    return out, cfg
}

// The role an instance starts in, readable before attach: the `role` launch
// setting of the prefix `env` (Options.env), else the scene's role. A game
// that runs a different network profile as a dedicated authority chooses it
// with this before calling its attach (see examples/hello_sim). A role the
// code passes in Options.role is not consulted.
settings_role :: proc(s: ^Settings, env: string) -> launch.Role {
    if role := launch.role(env); role != .Lobby {
        return role
    }

    return launch.scene_role(&s.rows)
}

@(private = "file")
settings_scene_profile :: proc(s: ^Settings) -> Network_Profile {
    if s.profile <= max(Network_Profile) {
        return s.profile
    }

    gd.warn(
        fmt.tprintf("Session profile %d is not one of the Inspector's choices; using Friends Coop", int(s.profile)),
    )
    return .Friends_Coop
}
