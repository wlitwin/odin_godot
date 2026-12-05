#+build !freestanding
package replay_box3d

import "core:os"

// A desktop run writes its evidence files (frame signatures and frame parts
// for the comparison tools) to disk. output_web.odin has the web build's
// version.
evidence_write :: proc(path: string, bytes: []byte) -> bool {
    return os.write_entire_file(path, bytes) == nil
}
