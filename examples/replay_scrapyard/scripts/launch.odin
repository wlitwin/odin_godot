package replay_scrapyard

import "core:strings"
import "core:strconv"
import gd "godot:godot"

scrap_param :: proc(key: string, fallback: string = "") -> string {
    query := strings.to_lower(key[4:], context.temp_allocator)
    return gd.launch_param(key, query, fallback)
}

scrap_int :: proc(key: string, fallback: int) -> int {
    text := scrap_param(key, "")

    if text == "" {
        return fallback
    }

    value, ok := strconv.parse_int(text)
    return ok ? value : -1
}
