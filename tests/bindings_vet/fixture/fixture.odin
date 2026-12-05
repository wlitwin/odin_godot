// The generic procedures of the bindings that a game calls, used from a package
// that is checked with Odin's strict vetting flags (see run.sh).
package bindings_vet_fixture

import gd "godot:godot"

label_shown :: proc(node: gd.Node) -> bool {
    label, ok := gd.cast_class(node, gd.Label)
    return ok && gd.canvas_item_is_visible(label)
}

title :: proc(root: gd.Node) -> gd.Label {
    return gd.get_node_as(root, "Title", gd.Label)
}

as_variant :: proc(node: gd.Node) -> gd.Variant {
    handle := node
    return gd.variant_from(&handle)
}
