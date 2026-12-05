#+build freestanding
package kit_authoring_demo

import "core:strings"
import gd "godot:godot"

// A web build sends its sample lines to the engine's output and has no file
// system to write evidence files to, so a run that asks for them is told that
// nothing could be written.

// Prints each line of `text` through the engine, which adds the line break.
telemetry_write :: proc(text: string) {
    text := strings.trim_suffix(text, "\n")

    for line in strings.split_lines_iterator(&text) {
        gd.print(line)
    }
}

// Reports each line of `text` as an engine error.
telemetry_write_error :: proc(text: string) {
    text := strings.trim_suffix(text, "\n")

    for line in strings.split_lines_iterator(&text) {
        gd.error(line)
    }
}

evidence_write :: proc(path: string, bytes: []byte) -> bool {
    return false
}

evidence_is_directory :: proc(path: string) -> bool {
    return false
}

evidence_make_directories :: proc(path: string) -> bool {
    return false
}
