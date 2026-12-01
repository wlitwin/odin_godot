//gd:extends Node
//gd:class ReloadSlot
//gd:tool
package reload_owner
import gd "godot:godot"

// A class with no finalizer and no owned state, so a layout change migrates its live
// instances to the new layout.
ReloadSlot :: struct {
    owner:   gd.Node,
    kept:    gd.Resource `gd:"export"`,
    dropped: gd.Resource `gd:"export"`, // DROPPED_EXPORT
}

@(gd_method)
reload_slot_version :: proc(self: ^ReloadSlot) -> i64 {
    return 1
} // SLOT_VERSION
