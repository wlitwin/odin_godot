package launch

// What Kit and Replay games share about starting an instance: the five launch
// roles and their words, the lookup of a launch setting, and the Session
// group's shared rows (role, port and address), which kit/boot's Settings and
// replay/godot's Settings both build on. Nothing here depends on a netcode
// model.
//
//     role := launch.role("MY")                  // MY_ROLE, --role or ?role=
//     bot := launch.setting("MY", "bot")         // MY_BOT, --bot or ?bot=
//     goals := launch.setting_int("MY", "goals", 3)

import gd "godot:godot"
import "core:fmt"
import "core:strconv"
import "core:strings"

// What the `role` launch setting, or the Session group's Role, asks an
// instance to do when it starts.
Role :: enum u8 {
    Lobby, // unset: wait for the lobby's buttons
    Solo, // `solo`: play alone, with no network
    Host, // `host`: host a game and play in it
    Join, // `join`: join a game as a player
    Watch, // `watch`: join a game as a spectator, with no avatar
    Serve, // `serve`: run a dedicated authority with no local player
}

// The word that names each role in a launch setting; "" for .Lobby.
@(rodata)
ROLE_WORDS := [Role]string {
    .Lobby = "",
    .Solo  = "solo",
    .Host  = "host",
    .Join  = "join",
    .Watch = "watch",
    .Serve = "serve",
}

// The role words as a message lists them.
ROLE_CHOICES :: "solo, host, join, watch or serve"

// role_parse reads a role word. "" reads as .Lobby; any other text that is
// not a role word returns ok = false.
role_parse :: proc(text: string) -> (role: Role, ok: bool) {
    for word, r in ROLE_WORDS {
        if word == text {
            return r, true
        }
    }

    return .Lobby, false
}

// role reads the `role` launch setting under the prefix `env`. An unknown
// word is reported with a warning and reads as .Lobby, like an unset one.
role :: proc(env: string) -> Role {
    text := setting(env, "role")
    r, ok := role_parse(text)

    if !ok {
        gd.warn(fmt.tprintf("Unknown role %q (%s): use %s", text, source(env, "role"), ROLE_CHOICES))
    }

    return r
}

// setting reads the launch setting `name` (lowercase, as in "port" or
// "room_service") under the prefix `env`: the environment variable
// <ENV>_<NAME>, else the command-line argument `--<name>`, else `?<name>=` in
// the page URL on web (gd.launch_param holds that order). `env_key` replaces
// the derived variable name. Returns `fallback` when the setting is unset or
// empty, and always when both `env` and `env_key` are "": a game without a
// prefix reads no launch settings. Temp-allocated.
setting :: proc(env: string, name: string, fallback := "", env_key := "") -> string {
    key := env_key

    if key == "" {
        if env == "" {
            return fallback
        }

        key = fmt.tprintf("%s_%s", env, strings.to_upper(name, context.temp_allocator))
    }

    return gd.launch_param(key, name, fallback)
}

// setting_int reads a launch setting as an integer: `fallback` when it is
// unset, and also when it is set to something that is not an integer, which
// is reported with a warning that names the value and where it came from.
setting_int :: proc(env: string, name: string, fallback: int, env_key := "") -> int {
    text := setting(env, name, "", env_key)

    if text == "" {
        return fallback
    }

    if value, ok := strconv.parse_int(text); ok {
        return value
    }

    gd.warn(
        fmt.tprintf("Launch setting %s %q is not an integer; using %d", source(env, name, env_key), text, fallback),
    )
    return fallback
}

// source names where the launch setting `name` comes from, for a message:
// "MY_PORT or --port". Temp-allocated.
source :: proc(env: string, name: string, env_key := "") -> string {
    key := env_key

    if key == "" && env != "" {
        key = fmt.tprintf("%s_%s", env, strings.to_upper(name, context.temp_allocator))
    }

    if key == "" {
        return fmt.tprintf("--%s", name)
    }

    return fmt.tprintf("%s or --%s", key, name)
}

// The rows of the Inspector's Session group that both frameworks share. A
// framework's own settings struct embeds this one with `using`, first, so the
// group opens with Role, Port and Address in Kit and in Replay games, and the
// scene stores them under the embedding field's prefix: session_role,
// session_port, session_address. Zero means unset: Lobby, port 0, empty
// address.
Settings :: struct {
    // What pressing Play does when the `role` launch setting is unset: show
    // the lobby (Lobby), or start in one of the five roles.
    role:    Role `gd:"export,group=Session"`,
    // Where hosting listens and a join dials when the `port` and `address`
    // launch settings are unset (0 and "" leave it to the framework).
    port:    int `gd:"export,range=0:65535"`,
    address: gd.String `gd:"export"`,
}

// scene_role is the Role saved in the scene. A value outside the Inspector's
// choices (a hand-edited scene file) is reported with a warning and reads as
// .Lobby.
scene_role :: proc(s: ^Settings) -> Role {
    if s.role <= max(Role) {
        return s.role
    }

    gd.warn(fmt.tprintf("Session role %d is not one of the Inspector's choices; showing the lobby", int(s.role)))
    return .Lobby
}
