#+build !freestanding
package kit_box3d

import "core:fmt"
import "core:os"

// A desktop run writes its telemetry lines to standard output, where the
// checks read them, and its evidence files (frame signatures and frame parts
// for the comparison tools) to disk. output_web.odin has the web build's
// version of these procedures.

// Writes `text`, one or more whole lines that each end in a line break.
telemetry_write :: proc(text: string) {
    fmt.print(text)
}

evidence_write :: proc(path: string, bytes: []byte) -> bool {
    return os.write_entire_file(path, bytes) == nil
}

evidence_make_directories :: proc(path: string) -> bool {
    return os.make_directory_all(path) == nil
}

evidence_make_directory :: proc(path: string) -> bool {
    return os.make_directory(path) == nil
}
