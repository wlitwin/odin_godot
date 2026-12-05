#+build !freestanding
package kit_authoring_demo

import "core:fmt"
import "core:os"

// A desktop run writes its sample lines to standard output (and encoding
// errors to standard error), where the checks read them, and its evidence
// files (frame parts, the signature and the final frame's metadata) to disk.
// output_web.odin has the web build's version of these procedures.

// Writes `text`, one or more whole lines that each end in a line break.
telemetry_write :: proc(text: string) {
    fmt.print(text)
}

telemetry_write_error :: proc(text: string) {
    fmt.eprint(text)
}

evidence_write :: proc(path: string, bytes: []byte) -> bool {
    return os.write_entire_file(path, bytes) == nil
}

evidence_is_directory :: proc(path: string) -> bool {
    return os.is_dir(path)
}

evidence_make_directories :: proc(path: string) -> bool {
    return os.make_directory_all(path) == nil
}
