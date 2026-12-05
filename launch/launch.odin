package launch

// What Kit and Replay games share about starting an instance: the five launch
// roles and their words, the lookup of a launch setting, the link-simulation
// settings, and the Session group's shared rows (role, port and address),
// which kit/boot's Settings and replay/godot's Settings both build on.
// Nothing here depends on a netcode model.
//
//     role := launch.role("MY")                  // MY_ROLE, --role or ?role=
//     bot := launch.setting("MY", "bot")         // MY_BOT, --bot or ?bot=
//     goals := launch.setting_int("MY", "goals", 3)
//     link := launch.link("MY", {.Latency, .Loss}, "My game") // MY_LATENCY, MY_LOSS, ...

import gd "godot:godot"
import "core:fmt"
import "core:math"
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

// One condition of the simulated link that a launch setting asks for. A
// framework simulates it on the packets an instance receives.
Link_Setting :: enum u8 {
    Latency, // `latency`: one-way receive delay, in milliseconds
    Jitter, // `jitter`: extra random receive delay of up to this many milliseconds
    Loss, // `loss`: the percent of packets lost; decimals allowed (0.5)
    Duplicate, // `duplicate`: the percent of packets delivered twice; decimals allowed
    Burst, // `burst`: the mean number of packets lost in a row (1 = each loss on its own)
    Bandwidth, // `bandwidth`: the receive budget in bytes per second (0 = no limit)
}

Link_Settings :: bit_set[Link_Setting]

// The launch-setting name of each link condition.
@(rodata)
LINK_WORDS := [Link_Setting]string {
    .Latency   = "latency",
    .Jitter    = "jitter",
    .Loss      = "loss",
    .Duplicate = "duplicate",
    .Burst     = "burst",
    .Bandwidth = "bandwidth",
}

// The link the launch settings ask an instance to simulate. The zero value,
// with burst 1, asks for a clean link.
Link :: struct {
    latency_ms:        int,
    jitter_ms:         int,
    loss_percent:      f64,
    duplicate_percent: f64,
    burst:             int,
    bandwidth:         int, // bytes per second
    // The conditions whose setting changes the link: a value above 0, or a
    // burst above 1.
    given:             Link_Settings,
}

// link reads the link-simulation launch settings under the prefix `env`
// (<ENV>_LATENCY or --latency, and so on, as setting reads them). Latency,
// jitter, burst and bandwidth are whole numbers of 0 or more; loss and
// duplicate are percentages from 0 to 100 and may have decimals. A value that
// is none of these is reported with a warning that names it and where it came
// from, and reads as unset.
//
// `supported` names the conditions the caller's network layer simulates. A
// condition outside it that a setting asks for is left out of the result, and
// one warning, which begins with `framework` ("Kit", "Replay"), names every
// such setting. `latency_key` replaces the environment variable of `latency`
// (setting's env_key).
link :: proc(env: string, supported: Link_Settings, framework: string, latency_key := "") -> (out: Link) {
    out.burst = 1
    ignored: Link_Settings
    sources: [dynamic]string
    sources.allocator = context.temp_allocator

    for condition in Link_Setting {
        word := LINK_WORDS[condition]
        key := condition == .Latency ? latency_key : ""
        text := strings.trim_space(setting(env, word, "", key))

        if text == "" {
            continue
        }

        value, ok := link_value(condition, text)

        if !ok {
            gd.warn(
                fmt.tprintf(
                    "Launch setting %s %q is not %s; ignoring it",
                    source(env, word, key),
                    text,
                    LINK_RANGES[condition],
                ),
            )
            continue
        }

        // A burst of 1 keeps each loss on its own, as an unset burst does.
        if value <= (condition == .Burst ? 1 : 0) {
            continue
        }

        if condition not_in supported {
            ignored += {condition}
            append(&sources, source(env, word, key))
            continue
        }

        out.given += {condition}

        switch condition {
        case .Latency:
            out.latency_ms = int(value)
        case .Jitter:
            out.jitter_ms = int(value)
        case .Loss:
            out.loss_percent = value
        case .Duplicate:
            out.duplicate_percent = value
        case .Burst:
            out.burst = int(value)
        case .Bandwidth:
            out.bandwidth = int(value)
        }
    }

    if ignored != {} {
        words: [dynamic]string
        words.allocator = context.temp_allocator

        for condition in ignored {
            append(&words, LINK_WORDS[condition])
        }

        gd.warn(
            fmt.tprintf(
                "%s's link simulation has no %s; ignoring %s",
                framework,
                strings.join(words[:], " or ", context.temp_allocator),
                strings.join(sources[:], " and ", context.temp_allocator),
            ),
        )
    }

    return
}

// What each link setting accepts, as a warning names it.
@(private = "file", rodata)
LINK_RANGES := [Link_Setting]string {
    .Latency   = "a whole number of milliseconds",
    .Jitter    = "a whole number of milliseconds",
    .Loss      = "a percent from 0 to 100",
    .Duplicate = "a percent from 0 to 100",
    .Burst     = "a whole number of packets",
    .Bandwidth = "a whole number of bytes per second",
}

// The value of one link setting: a whole number of 0 or more, or a percent
// from 0 to 100 for loss and duplicate.
@(private = "file")
link_value :: proc(condition: Link_Setting, text: string) -> (f64, bool) {
    if condition == .Loss || condition == .Duplicate {
        percent, ok := strconv.parse_f64(text)

        if !ok || math.is_nan(percent) || percent < 0 || percent > 100 {
            return 0, false
        }

        return percent, true
    }

    whole, ok := strconv.parse_int(text, 10)

    if !ok || whole < 0 {
        return 0, false
    }

    return f64(whole), true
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
