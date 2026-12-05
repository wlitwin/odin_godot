package replay_godot_scene

import a "godot:authoring"
import gd "godot:godot"

// Checked extraction of level nodes laid out in the game's scene: a point is a
// Node2D (a Marker2D), a rectangle is a CollisionShape2D holding a
// RectangleShape2D (see godot:authoring's level.odin). The script reads them
// before the Session opens and copies the values into the World the shared
// game package builds, so that package stays free of the engine. Each read
// stops at the context's first problem and names the node in its report.
Level_Node :: a.Level_Node
level_name :: a.level_name
level_find :: a.level_find
level_contains :: a.level_contains

// One node's position, in its parent's coordinates.
bake_point :: proc(ctx: ^Bake_Context, node: gd.Node2d, path: string) -> Level_Node {
    if ctx.report.error != .None {
        return {}
    }

    value, report := a.level_point(node, path)

    if report.error != .None {
        ctx.report = authoring_report(report)
        return {}
    }

    return value
}

// The Node2D children of `group`, in scene-tree order, into `out`; returns how
// many there are. More children than `out` holds is a Capacity problem.
bake_points :: proc(ctx: ^Bake_Context, group: gd.Node2d, out: []Level_Node, path: string) -> int {
    if ctx.report.error != .None {
        return 0
    }

    count, report := a.level_points(group, out, path)

    if report.error != .None {
        ctx.report = authoring_report(report)
        return 0
    }

    return count
}

// The rectangles of `group`'s children, in scene-tree order, into `out`;
// returns how many there are. More children than `out` holds is a Capacity
// problem.
bake_rects :: proc(ctx: ^Bake_Context, group: gd.Node2d, out: []Level_Node, path: string) -> int {
    if ctx.report.error != .None {
        return 0
    }

    count, report := a.level_rects(group, out, path)

    if report.error != .None {
        ctx.report = authoring_report(report)
        return 0
    }

    return count
}
