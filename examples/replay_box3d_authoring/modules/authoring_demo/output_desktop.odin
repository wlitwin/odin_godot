#+build !freestanding
package replay_authoring_demo

import "core:os"

// A desktop run writes its evidence files (frame parts, the signature and the
// run's metadata) to disk. output_web.odin has the web build's version.
evidence_write :: proc(path: string, bytes: []byte) -> bool {
    return os.write_entire_file(path, bytes) == nil
}
