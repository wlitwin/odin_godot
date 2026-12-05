package replay_godot

// The Inspector's Session group for a Replay game: the rows Kit games share
// (Role, Port and Address, from godot:launch), saved in the game's scene
// under the same property names, session_role, session_port and
// session_address. A Replay script usually names its Session `session`, so
// the settings field takes another name and the `prefix=` tag gives its
// properties Kit's names:
//
//     My_Game :: struct {
//         owner:    gd.Node2d,
//         settings: rgd.Settings `gd:"prefix=session"`, // the Session group
//         session:  Session,
//     }
//
//     // _ready
//     options, problem := rgd.settings_options(&self.settings, "MY")
//     if problem != "" { show(problem); return }
//     options = rgd.settings_link(options, "MY") // MY_LATENCY, MY_LOSS, ...
//     _ = rgd.session_open(&self.session, initial, model, options)

import gd "godot:godot"
import "godot:launch"
import "core:fmt"
import "core:math"
import "core:strconv"

Settings :: struct {
    using rows: launch.Settings,
}

// session_role is the Session role that plays a launch role: Join is a
// Client and Watch an Observer. .Lobby has none (ok = false): the game shows
// its lobby instead.
session_role :: proc(role: launch.Role) -> (Session_Role, bool) {
    switch role {
    case .Lobby:
        return .Solo, false
    case .Solo:
        return .Solo, true
    case .Host:
        return .Host, true
    case .Join:
        return .Client, true
    case .Watch:
        return .Observer, true
    case .Serve:
        return .Server, true
    }

    return .Solo, false
}

// settings_role is the launch role an instance starts in: the `role` launch
// setting under `env`, else `code` when it is not .Lobby, else the scene's
// Role (`s` may be nil). .Lobby means none is set: show the lobby. A launch
// setting that is not a role word, or a scene value outside the Inspector's
// choices, is a problem that names the value and where it came from; the role
// is then .Lobby. Temp-allocated.
settings_role :: proc(s: ^Settings, env: string, code := launch.Role.Lobby) -> (role: launch.Role, problem: string) {
    if text := launch.setting(env, "role"); text != "" {
        ok: bool

        if role, ok = launch.role_parse(text); !ok {
            problem = fmt.tprintf("role %q is not %s (%s)", text, launch.ROLE_CHOICES, launch.source(env, "role"))
        }

        return
    }

    if code != .Lobby {
        return code, ""
    }

    if s == nil {
        return .Lobby, ""
    }

    if s.role > max(launch.Role) {
        return .Lobby, fmt.tprintf("role %d is not one of the Inspector's choices (the Inspector's Role)", int(s.role))
    }

    return s.role, ""
}

// settings_options returns `options` with the Session group's role, port and
// address merged in, in the order Kit's settings_merge uses. Each value comes
// from the first of:
//
//   1. the launch setting of the same name under `env` (`<ENV>_ROLE` or
//      `--role`, `<ENV>_PORT` or `--port`, `<ENV>_ADDRESS` or `--address`);
//   2. `options` itself, when that field differs from SESSION_OPTIONS (a
//      value the code set);
//   3. the scene's Session group, when the row is set (not Lobby, 0 or "");
//      `s` may be nil;
//   4. SESSION_OPTIONS: the Solo role, its port and 127.0.0.1.
//
// The `signaling` launch setting (`<ENV>_SIGNALING` or `--signaling`), when
// set, replaces options.rtc.url: the signaling server's URL for a WebRTC
// session (backend .Rtc), the setting Kit's join codes use too.
//
// A role Lobby, port 0 or empty address means unset at every step, so a game
// with no lobby plays Solo until something chooses a role. `problem` is ""
// when every value is usable; otherwise it is one message that names the bad
// value and where it came from, such as `port "70000" is not a number from 1
// to 65535 (MY_PORT or --port)`, and the options must not be opened.
// The address and signaling strings are temp-allocated when they come from a
// setting or the scene.
settings_options :: proc(
    s: ^Settings,
    env: string,
    options := SESSION_OPTIONS,
) -> (
    out: Session_Options,
    problem: string,
) {
    out = options
    code_role := launch.Role.Lobby

    if options.role != SESSION_OPTIONS.role {
        code_role = launch_role_of(options.role)
    }

    role: launch.Role

    if role, problem = settings_role(s, env, code_role); problem != "" {
        return
    }

    if session, ok := session_role(role); ok {
        out.role = session
    } else {
        out.role = SESSION_OPTIONS.role
    }

    port, port_problem := settings_port(s, env, options.port)

    if port_problem != "" {
        return out, port_problem
    }

    out.port = port

    if text := launch.setting(env, "address"); text != "" {
        out.address = text
    } else if options.address != SESSION_OPTIONS.address && options.address != "" {
        out.address = options.address
    } else if s != nil && gd.string_length(&s.address) > 0 {
        out.address = gd.gd_string_to_odin(s.address)
    } else {
        out.address = SESSION_OPTIONS.address
    }

    if url := launch.setting(env, "signaling"); url != "" {
        out.rtc.url = url
    }

    return
}

// The link conditions Replay's link simulation applies (Session_Options'
// latency_ms, jitter_ms, loss_permyriad and duplicate_permyriad). Replay does
// not cluster losses or limit bandwidth.
LINK_SETTINGS :: launch.Link_Settings{.Latency, .Jitter, .Loss, .Duplicate}

// settings_link returns `options` with the link-simulation launch settings
// under `env` merged in (launch.link): `<ENV>_LATENCY` or `--latency` and
// `<ENV>_JITTER` or `--jitter` in milliseconds, `<ENV>_LOSS` or `--loss` and
// `<ENV>_DUPLICATE` or `--duplicate` in percent, decimals allowed. A setting
// that asks for a condition replaces the field; an unset one keeps the
// field's value. Loss and duplication become ten-thousandths: `--loss=5` is
// loss_permyriad 500 and `--loss=0.05` is 5. `burst` and `bandwidth`, which
// Kit reads, are reported with a warning and ignored.
settings_link :: proc(options: Session_Options, env: string) -> Session_Options {
    out := options
    link := launch.link(env, LINK_SETTINGS, "Replay")

    if .Latency in link.given {
        out.latency_ms = u32(min(link.latency_ms, int(max(i32))))
    }

    if .Jitter in link.given {
        out.jitter_ms = u32(min(link.jitter_ms, int(max(i32))))
    }

    if .Loss in link.given {
        out.loss_permyriad = u32(math.round(link.loss_percent * 100))
    }

    if .Duplicate in link.given {
        out.duplicate_permyriad = u32(math.round(link.duplicate_percent * 100))
    }

    return out
}

// The port merge: launch setting, code, scene, default. Every source must
// give a number from 1 to 65535.
@(private = "file")
settings_port :: proc(s: ^Settings, env: string, code: u16) -> (u16, string) {
    text := launch.setting(env, "port")
    from := launch.source(env, "port")

    switch {
    case text != "":
    case code != SESSION_OPTIONS.port && code != 0:
        return code, ""
    case s != nil && s.port != 0:
        text, from = fmt.tprint(s.port), "the Inspector's Port"
    case:
        return SESSION_OPTIONS.port, ""
    }

    if port, ok := strconv.parse_int(text); ok && port >= 1 && port <= 65535 {
        return u16(port), ""
    }

    return 0, fmt.tprintf("port %q is not a number from 1 to 65535 (%s)", text, from)
}

// The launch role a Session role plays.
@(private = "file")
launch_role_of :: proc(role: Session_Role) -> launch.Role {
    switch role {
    case .Solo:
        return .Solo
    case .Host:
        return .Host
    case .Client:
        return .Join
    case .Observer:
        return .Watch
    case .Server:
        return .Serve
    }

    return .Lobby
}
