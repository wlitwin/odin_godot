package play

import gd "godot:godot"

// play/marker holds helpers for world markers: a Godot node that is built once and
// then followed, filled or shown each frame (a warning ring, a revive bar, a downed
// beacon).
//
// These helpers use Godot nodes and are for presentation only. Unlike play/edge,
// play/pace, play/fsm and play/anim, which are pure and safe anywhere, call them
// only from a render path, never from a command or a host tick (which has no
// nodes). They keep the casts and string names of the gd API out of the call site.
// Building the node stays in your code because it is game-specific (which polygon,
// which colour), and the build-once check is simply `cast(rawptr)node == nil`.
//
// Handles are passed as gd.Node2d; a Polygon2d marker is cast once at the call
// (cast(gd.Node2d)v.ring), the same cast the raw gd calls need.

// show toggles a marker's visibility.
show :: proc(node: gd.Node2d, on: bool) {
    gd.canvas_item_set_visible(node, on)
}

// follow moves a marker to a position (local to its parent, or in world space for a
// top-level holder). Call it each frame to track a target.
follow :: proc(node: gd.Node2d, x, y: f32) {
    gd.node2d_set_position(node, {x, y})
}

// fill scales a bar's fill node along x to `pct` in [0, 1] and leaves the height at
// 1, as for a revive bar or health bar.
fill :: proc(node: gd.Node2d, pct: f32) {
    gd.node2d_set_scale(node, {pct, 1})
}

// depth sets a marker's draw order (z-index), hiding the Canvas_Item cast. Set once,
// at build.
depth :: proc(node: gd.Node2d, z: int) {
    gd.canvas_item_set_z_index(cast(gd.Canvas_Item)node, gd.Int(z))
}
