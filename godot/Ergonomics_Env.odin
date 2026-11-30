package godot

// Ergonomic environment-variable readers — hand-written and owned here
// (binding regeneration only rewrites *.gen.odin).
//
// Every multiplayer game grows these for its test harness (ports, names,
// tokens, latency injection). `string_to_utf8_chars` reports the FULL length
// even when it exceeds the destination buffer, so slicing a fixed buffer by
// that length is a bounds-check crash on a long value. These readers measure
// first and then copy the whole value (gd_string_to_odin).

import "core:strconv"

// The environment variable's value, `fallback` when unset/empty. The result
// is allocated from `allocator` (temp by default — copy it if you keep it)
// and is never truncated.
env_string :: proc(name: cstring, fallback := "", allocator := context.temp_allocator) -> string {
    key := new_string_cstring(name)
    defer free_string(key)
    env := os_get_environment(singleton_os(), key)
    defer free_string(env)
    v := gd_string_to_odin(env, allocator)
    return v == "" ? fallback : v
}

// The environment variable parsed as an int, `fallback` when unset/unparsable.
env_int :: proc(name: cstring, fallback := 0) -> int {
    if v, ok := strconv.parse_int(env_string(name, "")); ok {
        return v
    }

    return fallback
}
