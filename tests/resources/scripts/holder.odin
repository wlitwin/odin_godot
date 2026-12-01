//gd:extends Node
//gd:class Holder
package resources_scripts

// ----------------------------------------------------------------------------
// Holder — a NODE script with a RESOURCE-TYPED @export slot. In the Inspector this is a
// resource picker filtered (by hint_string) to `ItemData`; a custom ItemData `.tres` can
// be dropped into it. The slot stores the assigned Resource Object; the GDScript driver
// reads it back and calls a method off it to prove the custom resource survives being
// assigned through a typed @export.
// ----------------------------------------------------------------------------

import gd "godot:godot"
import rt "godot:runtime"

Holder :: struct {
    owner: gd.Node,
    data:  ^gd.Resource `gd:"export,resource=ItemData"`,
}

// lend stores this holder's resource in another holder's field by plain assignment, the
// way one script configures another before adding it to the tree.
@(gd_method)
holder_lend :: proc(self: ^Holder, to: gd.Node) {
    other := rt.script_of(to, Holder)

    if other != nil {
        other.data = self.data
    }
}
