package authoring

import "core:fmt"
import "core:math"
import gd "godot:godot"

// Level nodes: places and areas a designer lays out in a 2D scene, read as plain
// values the simulation keeps. A group node's children are read in scene-tree
// order, so the scene stays the only place the level is written.
//
// - A point is any Node2D; a Marker2D is the usual choice, because the editor
//   draws it and it does nothing else at run time.
// - A rectangle is a CollisionShape2D holding a RectangleShape2D, the node a
//   Godot developer already uses for a wall or a trigger zone: the editor draws
//   it with resize handles. Make the group the body that owns the shapes (a
//   StaticBody2D for walls, an Area2D for zones), or give the group one
//   StaticBody2D or Area2D child per rectangle, each with one CollisionShape2D.
//   Put a visual (a Polygon2D or Sprite2D) under the shape so it moves with it.
//
// Values are in the coordinates of the parent of the node passed in: for a group
// directly under the scene's root, the coordinates the editor shows. A rectangle
// may be moved, resized, scaled and turned by quarter turns; any other rotation
// or a skew is refused, because the result must stay axis-aligned.

LEVEL_NAME_BYTES :: 32

// One level node as values. A point has min == max == position.
Level_Node :: struct {
    position:   [2]f32, // the node's position; a rectangle's center
    min, max:   [2]f32, // the rectangle's corners
    name:       [LEVEL_NAME_BYTES]u8, // the node's name, for telling nodes apart
    name_count: u8,
}

level_name :: proc(node: ^Level_Node) -> string {
    return string(node.name[:node.name_count])
}

// The node called `name`, the first one in scene-tree order.
level_find :: proc(nodes: []Level_Node, name: string) -> (Level_Node, bool) {
    for &node in nodes {
        if level_name(&node) == name {
            return node, true
        }
    }

    return {}, false
}

// Whether `point` lies inside the node's rectangle, edges included.
level_contains :: proc(node: Level_Node, point: [2]f32) -> bool {
    return point.x >= node.min.x && point.x <= node.max.x && point.y >= node.min.y && point.y <= node.max.y
}

// Reads one node's position, in its parent's coordinates. `path` names it in a
// report; it defaults to the node's name.
level_point :: proc(node: gd.Node2d, path := "") -> (Level_Node, Report) {
    label := path

    if node != nil && label == "" {
        label = node_label(node)
    }

    if node == nil {
        return {}, problem(.Missing, label, "the level node is missing from the scene")
    }

    result, report := level_named(node, label)

    if report.error != .None {
        return {}, report
    }

    xf, xf_report := local_transform(node, label)

    if xf_report.error != .None {
        return {}, xf_report
    }

    return level_at(result, xf.origin, xf.origin, xf.origin, label)
}

// Reads the Node2D children of `group` (Marker2D nodes, usually) into `out`, in
// scene-tree order, and returns how many there are. A child that is not a
// Node2D, or one more child than `out` holds, is refused by name.
level_points :: proc(group: gd.Node2d, out: []Level_Node, path := "") -> (int, Report) {
    return level_read(group, out, path, false)
}

// Reads the rectangles of `group`'s children into `out`, in scene-tree order,
// and returns how many there are. Each child is a CollisionShape2D holding a
// RectangleShape2D, or a StaticBody2D, Area2D or other CollisionObject2D with
// exactly one such CollisionShape2D child; anything else, or one more child
// than `out` holds, is refused by name.
level_rects :: proc(group: gd.Node2d, out: []Level_Node, path := "") -> (int, Report) {
    return level_read(group, out, path, true)
}

@(private = "file")
level_read :: proc(group: gd.Node2d, out: []Level_Node, path: string, rects: bool) -> (int, Report) {
    label := path

    if group != nil && label == "" {
        label = node_label(group)
    }

    if group == nil {
        return 0, problem(.Missing, label, "the level group is missing from the scene")
    }

    frame, report := local_transform(group, label)

    if report.error != .None {
        return 0, report
    }

    children := int(gd.node_get_child_count(group, false))
    count := 0

    for i in 0 ..< children {
        child := gd.node_get_child(group, gd.Int(i), false)
        child_path := fmt.tprintf("%s/%s", label, node_label(child))

        if count == len(out) {
            kind := rects ? "rectangles" : "points"
            return 0, problem(
                .Capacity,
                child_path,
                fmt.tprintf("%s holds more than %d %s; the game reads at most %d", label, len(out), kind, len(out)),
            )
        }

        node: Level_Node

        if rects {
            node, report = read_rect(frame, child, child_path)
        } else {
            node, report = read_point(frame, child, child_path)
        }

        if report.error != .None {
            return 0, report
        }

        out[count] = node
        count += 1
    }

    return count, {}
}

@(private = "file")
read_point :: proc(frame: gd.Transform2d, child: gd.Node, path: string) -> (Level_Node, Report) {
    if !is_class(child, "Node2D") {
        return {}, problem(.Invalid, path, "expected a Node2D (a Marker2D) for a level point")
    }

    node := cast(gd.Node2d)child

    result, report := level_named(node, path)

    if report.error != .None {
        return {}, report
    }

    xf: gd.Transform2d
    xf, report = local_transform(node, path)

    if report.error != .None {
        return {}, report
    }

    at := apply(frame, xf.origin)
    return level_at(result, at, at, at, path)
}

@(private = "file")
read_rect :: proc(frame: gd.Transform2d, child: gd.Node, path: string) -> (Level_Node, Report) {
    shape_node := cast(gd.Collision_Shape2d)child
    named, report := level_named(child, path)

    if report.error != .None {
        return {}, report
    }

    xf := frame

    if !is_class(child, "CollisionShape2D") {
        if !is_class(child, "CollisionObject2D") {
            return {}, problem(.Invalid, path, "expected a CollisionShape2D with a RectangleShape2D, or a StaticBody2D or Area2D holding one")
        }

        body := cast(gd.Collision_Object2d)child
        body_xf: gd.Transform2d
        body_xf, report = local_transform(body, path)

        if report.error != .None {
            return {}, report
        }

        xf = compose(xf, body_xf)
        shape_node, report = only_shape(body, path)

        if report.error != .None {
            return {}, report
        }
    }

    shape_xf: gd.Transform2d
    shape_xf, report = local_transform(shape_node, path)

    if report.error != .None {
        return {}, report
    }

    xf = compose(xf, shape_xf)
    shape := gd.collision_shape2d_get_shape(shape_node)
    defer gd.release_ref(shape)

    if !is_class(shape, "RectangleShape2D") {
        return {}, problem(.Invalid, path, "expected a RectangleShape2D in the CollisionShape2D's Shape")
    }

    half := gd.rectangle_shape2d_get_size(cast(gd.Rectangle_Shape2d)shape) / 2

    // A quarter turn keeps the rectangle axis-aligned; tolerate the rounding a
    // 90 degree rotation leaves in the basis.
    turned := abs(xf.x.x) <= 1e-5 * abs(xf.x.y) && abs(xf.y.y) <= 1e-5 * abs(xf.y.x)
    straight := abs(xf.x.y) <= 1e-5 * abs(xf.x.x) && abs(xf.y.x) <= 1e-5 * abs(xf.y.y)

    if !turned && !straight {
        return {}, problem(.Invalid, path, "a level rectangle must stay axis-aligned: rotate it only by quarter turns")
    }

    a := apply(xf, {-half.x, -half.y})
    b := apply(xf, {half.x, half.y})
    lowest, highest := [2]f32{min(a.x, b.x), min(a.y, b.y)}, [2]f32{max(a.x, b.x), max(a.y, b.y)}

    if !(highest.x > lowest.x && highest.y > lowest.y) {
        return {}, problem(.Invalid, path, "the rectangle needs a positive width and height")
    }

    return level_at(named, xf.origin, lowest, highest, path)
}

// The one CollisionShape2D child of a body that stands for a rectangle.
@(private = "file")
only_shape :: proc(body: gd.Node, path: string) -> (gd.Collision_Shape2d, Report) {
    found: gd.Collision_Shape2d

    for i in 0 ..< int(gd.node_get_child_count(body, false)) {
        child := gd.node_get_child(body, gd.Int(i), false)

        if !is_class(child, "CollisionShape2D") {
            continue
        }

        if found != nil {
            return nil, problem(
                .Invalid,
                path,
                "a body that stands for one rectangle holds exactly one CollisionShape2D",
            )
        }

        found = cast(gd.Collision_Shape2d)child
    }

    if found == nil {
        return nil, problem(.Invalid, path, "the body holds no CollisionShape2D")
    }

    return found, {}
}

// A Level_Node carrying `named`'s name with the given place, checked finite.
@(private = "file")
level_at :: proc(named: Level_Node, position, lowest, highest: [2]f32, path: string) -> (Level_Node, Report) {
    result := named
    result.position = position
    result.min = lowest
    result.max = highest

    for value in ([6]f32{position.x, position.y, result.min.x, result.min.y, result.max.x, result.max.y}) {
        if math.is_nan(value) || math.is_inf(value) {
            return {}, problem(.Invalid, path, "the level node's position must be finite")
        }
    }

    return result, {}
}

// A Level_Node holding only the node's name.
@(private = "file")
level_named :: proc(node: gd.Node, path: string) -> (Level_Node, Report) {
    text := node_label(node)
    result: Level_Node

    if len(text) > LEVEL_NAME_BYTES {
        return {}, problem(.Invalid, path, fmt.tprintf("a level node's name has at most %d bytes", LEVEL_NAME_BYTES))
    }

    result.name_count = u8(copy(result.name[:], text))
    return result, {}
}

// The node's transform relative to its parent. A top-level node ignores its
// parent, so its place in the group would not be what the editor shows.
@(private = "file")
local_transform :: proc(node: gd.Node2d, path: string) -> (gd.Transform2d, Report) {
    if gd.canvas_item_is_set_as_top_level(node) {
        return {}, problem(.Invalid, path, "a level node cannot be top-level")
    }

    return gd.canvas_item_get_transform(node), {}
}

@(private = "file")
is_class :: proc(object: gd.Object, class: cstring) -> bool {
    return object != nil && bool(gd.object_is_class(object, gd.sname(class)))
}

@(private = "file")
node_label :: proc(node: gd.Node) -> string {
    name := gd.node_get_name(node)
    defer gd.free_string_name(name)
    text := gd.new_string_string_name(name)
    defer gd.free_string(text)
    return gd.gd_string_to_odin(text, context.temp_allocator)
}

@(private = "file")
apply :: proc(xf: gd.Transform2d, point: [2]f32) -> [2]f32 {
    return xf.x * point.x + xf.y * point.y + xf.origin
}

@(private = "file")
compose :: proc(outer, inner: gd.Transform2d) -> gd.Transform2d {
    return {
        x = outer.x * inner.x.x + outer.y * inner.x.y,
        y = outer.x * inner.y.x + outer.y * inner.y.y,
        origin = apply(outer, inner.origin),
    }
}
