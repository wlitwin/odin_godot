package godot

// Launch parameters — "how was this instance launched?", answered the same way on every
// platform. A networked game gets its role/signaling server/room told to it from OUTSIDE: an
// ENVIRONMENT VARIABLE (test harnesses and launch scripts), a COMMAND-LINE ARGUMENT
// (`godot --path game -- --role=host`, which is also how the editor's Debug > Customize
// Run Instances dialog gives each instance its own settings), or on web the page URL's
// query string (`?role=host&room=abc`, a link that a friend clicks to join).
//
//     role := gd.launch_param("COOP_ROLE", "role")   // COOP_ROLE, else --role, else ?role=
//     port := gd.launch_int("COOP_PORT", "port")     // the same lookup, parsed as an int
//     seat := gd.cmdline_string("seat")              // command line only
//     url  := gd.web_query("url")                    // web only ("" on native)
//
// Results are temp-allocated by default (copy what you keep), like gd.env_string.

import "godot:gdext"
import "core:strconv"
import "core:strings"

// IS_WEB — compiled-for-the-browser? (The same test every game spelled itself.)
IS_WEB :: ODIN_ARCH == .wasm32 || ODIN_ARCH == .wasm64p32

// launch_param answers one launch setting from the first source that sets it:
//
//   1. the environment variable `env_key`;
//   2. the command-line argument `--<query_key>=value` or `--<query_key> value`
//      (cmdline_string: arguments after `--` first, then the rest);
//   3. on web, `query_key` in the page URL's query string (web_query);
//   4. `fallback`.
//
// An empty value counts as unset. A `query_key` of "" skips steps 2 and 3. The names
// differ on purpose: environment variables are conventionally UPPER_SNAKE and
// project-prefixed (`COOP_ROLE`), arguments and query keys short and lower (`role`).
launch_param :: proc(
    env_key: string,
    query_key: string,
    fallback := "",
    allocator := context.temp_allocator,
) -> string {
    if v := env_string(env_key, "", allocator); v != "" {
        return v
    }

    if v := cmdline_string(query_key, "", allocator); v != "" {
        return v
    }

    if v := web_query(query_key, allocator); v != "" {
        return v
    }

    return fallback
}

// launch_int is launch_param parsed as an int, `fallback` when unset or
// unparsable (the same rule as env_int).
launch_int :: proc(env_key: string, query_key: string, fallback := 0) -> int {
    if v, ok := strconv.parse_int(launch_param(env_key, query_key)); ok {
        return v
    }

    return fallback
}

// cmdline_string reads the command-line argument `--<key>=value` or `--<key> value`,
// `fallback` when it is absent, empty, or `key` is "". Godot's user arguments (those
// after `--` or `++`, OS.get_cmdline_user_args) are searched first, then the arguments
// before the separator that the engine did not consume (OS.get_cmdline_args), so both
// `godot --path game -- --role=host` and `godot --path game --role=host` answer "host"
// for `role`. Within one list the last occurrence wins. Values are copied at full
// length and allocated from `allocator`.
cmdline_string :: proc(key: string, fallback := "", allocator := context.temp_allocator) -> string {
    if key == "" {
        return fallback
    }

    os := singleton_os()
    user_args := os_get_cmdline_user_args(os)
    defer free_packed_string_array(user_args)

    if v, ok := cmdline_find(cmdline_strings(&user_args), key); ok && v != "" {
        return strings.clone(v, allocator)
    }

    engine_args := os_get_cmdline_args(os)
    defer free_packed_string_array(engine_args)

    if v, ok := cmdline_find(cmdline_strings(&engine_args), key); ok && v != "" {
        return strings.clone(v, allocator)
    }

    return fallback
}

// cmdline_find looks `key` up in an argument list, accepting `--key=value` and
// `--key value`. In the second form the next argument is the value unless it starts
// with `--` (another option or a separator); the key is then present with an empty
// value. A key matches whole names only (`--port` does not match `--portal`). The last
// occurrence wins. `found` is false when the key is absent or "". The value is a slice
// of `args`; nothing is allocated.
cmdline_find :: proc(args: []string, key: string) -> (value: string, found: bool) {
    if key == "" {
        return
    }

    for i := 0; i < len(args); i += 1 {
        arg := args[i]

        if !strings.has_prefix(arg, "--") || !strings.has_prefix(arg[2:], key) {
            continue
        }

        rest := arg[2 + len(key):]

        if rest == "" {
            found = true
            value = ""

            if i + 1 < len(args) && !strings.has_prefix(args[i + 1], "--") {
                value = args[i + 1]
                i += 1
            }
        } else if rest[0] == '=' {
            found = true
            value = rest[1:]
        }
    }

    return
}

// cmdline_strings converts an engine argument list to Odin strings in the temp
// allocator, each at full length.
@(private = "file")
cmdline_strings :: proc(args: ^Packed_String_Array) -> []string {
    n := int(packed_string_array_size(args))
    out := make([]string, n, context.temp_allocator)

    for i in 0 ..< n {
        arg := packed_string_array_get(args, Int(i))
        out[i] = gd_string_to_odin(arg, context.temp_allocator)
        free_string(arg)
    }

    return out
}

// web_query reads one value from the page URL's query string — "" when absent, and ""
// always on native (compile-time: the JavaScriptBridge eval only exists in web builds).
// The value is percent-decoded (uri_decode).
web_query :: proc(key: string, allocator := context.temp_allocator) -> string {
    when IS_WEB {
        js := singleton_java_script_bridge()
        code := new_string_cstring("location.search || ''")
        defer free_string(code)
        v := java_script_bridge_eval(js, code, true)
        defer variant_destroy(&v)
        gs := variant_to_string(&v)
        defer free_string(gs)
        s := gd_string_to_odin(gs, context.temp_allocator)

        if len(s) > 0 && s[0] == '?' {
            s = s[1:]
        }

        start := 0

        for i := 0; i <= len(s); i += 1 {
            if i == len(s) || s[i] == '&' {
                kv := s[start:i]
                eq := -1

                for j in 0 ..< len(kv) {
                    if kv[j] == '=' {
                        eq = j
                        break
                    }
                }

                if eq > 0 && kv[:eq] == key {
                    return query_decode(kv[eq + 1:], allocator)
                }

                start = i + 1
            }
        }

        return ""
    } else {
        return ""
    }
}

// uri_decode percent-decodes `s` (enough for query values: %XX escapes; malformed
// escapes pass through verbatim). Allocated from `allocator`.
// Query form encoding treats raw '+' as space, while %2B remains a literal plus.
// URI paths continue using uri_decode's percent-only behavior.
query_decode :: proc(s: string, allocator := context.temp_allocator) -> string {
    return uri_decode(s, allocator, true)
}

uri_decode :: proc(s: string, allocator := context.temp_allocator, plus_as_space: bool = false) -> string {
    out := make([]u8, len(s), allocator)
    n := 0
    i := 0

    for i < len(s) {
        if s[i] == '%' && i + 2 < len(s) {
            hi := hex_val(s[i + 1])
            lo := hex_val(s[i + 2])

            if hi >= 0 && lo >= 0 {
                out[n] = u8(hi * 16 + lo)
                n += 1
                i += 3
                continue
            }
        }

        out[n] = plus_as_space && s[i] == '+' ? u8(' ') : s[i]
        n += 1
        i += 1
    }

    return string(out[:n])
}

@(private = "file")
hex_val :: proc "contextless" (c: u8) -> int {
    switch {
    case c >= '0' && c <= '9':
        return int(c - '0')
    case c >= 'a' && c <= 'f':
        return int(c - 'a' + 10)
    case c >= 'A' && c <= 'F':
        return int(c - 'A' + 10)
    }

    return -1
}

// gd_string_to_odin converts a Godot String to an Odin string of the FULL length
// (two-call pattern: measure, then fill), so environment values, arguments, and URL
// query strings of any size convert without a fixed cap. Allocated from `allocator`.
gd_string_to_odin :: proc(s: String, allocator := context.temp_allocator) -> string {
    s := s
    n := gdext.string_to_utf8_chars(cast(gdext.StringPtr)&s, nil, 0)

    if n <= 0 {
        return ""
    }

    buf := make([]u8, n, allocator)
    gdext.string_to_utf8_chars(cast(gdext.StringPtr)&s, cast(cstring)raw_data(buf), n)
    return string(buf)
}
