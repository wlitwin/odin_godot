package replay_cavecrawl

import "core:strings"
import "core:strconv"
import gd "godot:godot"

cave_param :: proc(key: string, fallback: string = "") -> string {
    query := strings.to_lower(key[len("REPLAY_CAVE_"):], context.temp_allocator)
    return gd.launch_param(key, query, fallback)
}

cave_int :: proc(key: string, fallback: int) -> int {
    text := cave_param(key, "")

    if text == "" {
        return fallback
    }

    value, ok := strconv.parse_int(text)
    return ok ? value : -1
}
