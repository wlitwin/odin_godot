package replay_godot_shell

import "core:fmt"
import gd "godot:godot"
import "godot:launch"
import lb "godot:replay/lobby"
import net "godot:replay/net"
import storagegd "godot:replay/godot/storage"

// The player profile: the identity token and the display name. Both are local
// preferences, stored apart from the World and the party credentials. On
// native builds the identity is a file and the name sits beside it; on web
// both are browser records. An explicit `token` setting, `persist=0` or
// open's `persist = false` keeps them in memory only.

// profile_available reports whether the identity and the saved name have
// loaded without error, so a run may open.
profile_available :: proc(s: ^Shell($S, $C, $A, $E, $N)) -> bool {
    return s.identity_ready && s.name_loaded && !s.name.failed
}

// profile_connect stores the display name the player is about to use and
// returns the identity token for a direct session. On failure it explains in
// the lobby notice and returns false.
profile_connect :: proc(s: ^Shell($S, $C, $A, $E, $N), name: lb.Name) -> (net.Token, bool) {
    if s.name.failed {
        notice(s, "Could not read or write your saved name. Check the profile file before joining.")
        return {}, false
    }

    token := s.token

    when !gd.IS_WEB {
        if s.persist {
            value, err := storagegd.session_profile(profile_path(s.config))

            if err != .None {
                notice(s, fmt.tprintf("Could not read or write your player identity: %v", err))
                return {}, false
            }

            token = value
        }
    }

    if !storagegd.name_profile_set(&s.name, name) {
        return {}, false
    }

    storagegd.name_profile_frame(&s.name)

    if s.name.failed {
        notice(s, "Could not save your name. Check the profile file before joining.")
        return {}, false
    }

    s.token = token
    return token, true
}

// profile_hash returns the identity token's hash as 64 lowercase hex digits.
// Browser save keys include it, so each identity has its own slots.
profile_hash :: proc(s: ^Shell($S, $C, $A, $E, $N)) -> gd.String {
    return gd.new_string_odin(profile_hex(s))
}

@(private)
profile_hex :: proc(s: ^Shell($S, $C, $A, $E, $N)) -> string {
    hash := net.token_hash(s.token)
    hex := "0123456789abcdef"
    text := make([]u8, 64, context.temp_allocator)

    for b, i in hash {
        text[i * 2], text[i * 2 + 1] = hex[b >> 4], hex[b & 15]
    }

    return string(text)
}

@(private)
profile_path :: proc(config: Config) -> string {
    return launch.setting(config.env, "profile", fmt.tprintf("user://replay_%s_identity", config.name))
}

@(private)
profile_open :: proc(s: ^Shell($S, $C, $A, $E, $N), persist: bool) {
    player := s.config.player != "" ? s.config.player : "Player"
    initial, _ := lb.name(player)
    s.persist =
        persist && launch.setting(s.config.env, "token") == "" && launch.setting_int(s.config.env, "persist", 1) != 0
    s.token = storagegd.session_token(launch.setting(s.config.env, "token"))

    when gd.IS_WEB {
        if s.persist {
            storagegd.browser_identity_open(&s.identity, storage_name(s.config))
        } else {
            s.identity_ready = storagegd.browser_identity_valid(s.token)
        }
    } else {
        s.identity_ready = true
    }

    if !storagegd.name_profile_open(
        &s.name,
        fmt.tprintf("%s.name", profile_path(s.config)),
        storage_name(s.config),
        s.persist,
        initial,
    ) {
        notice(s, "Could not read your saved name. Check the profile file before joining.")
    }

    s.name_loaded = s.name.phase != .Reading
    profile_show_name(s)
}

// profile_frame completes the browser identity and name reads. Native reads
// finish inside profile_open.
@(private)
profile_frame :: proc(s: ^Shell($S, $C, $A, $E, $N), running: bool) {
    when gd.IS_WEB {
        if !s.identity_ready && s.identity.phase != .Closed {
            storagegd.browser_identity_frame(&s.identity)

            if token, ok := storagegd.browser_identity_token(&s.identity); ok {
                s.token = token
                s.identity_ready = true
            }
        }

        storagegd.name_profile_frame(&s.name)

        if !s.name_loaded && s.name.phase != .Reading {
            s.name_loaded = true
            profile_show_name(s)
        }

        if s.name.failed || s.identity.phase == .Failed {
            if running {
                gd.set_text(s.ui.chat_notice, "Could not save or load the browser profile.")
            } else {
                notice(s, "Could not save or load the browser profile. Existing data was kept.")
            }
        }
    }
}

// profile_show_name puts the saved name, or a valid `name` setting, in the
// name field.
@(private)
profile_show_name :: proc(s: ^Shell($S, $C, $A, $E, $N)) {
    value := s.name.value

    if override := launch.setting(s.config.env, "name"); override != "" {
        if name, ok := lb.name(override); ok {
            value = name
        }
    }

    gd.set_text(s.ui.name, lb.text(&value))
}
