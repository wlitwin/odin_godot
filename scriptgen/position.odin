package scriptgen

// The node's position, declared on the field that holds it, and the spawn
// points the default flow places avatars at.
//
// `position` rides a lane tag (`gd:"owner,wire=f16,position"`) on the
// declaration that holds the position: one vector field (`pos: [2]f32`,
// `gd.Vector2`, `[3]f32`, `gd.Vector3`) or the f32 axes declared together, in
// order (`x, y: f32`, `x, y, z: f32`). The field is the authority on every
// window; the node only shows it:
//
//   every frame   the generated `_process` applies the field to the node, after
//                 the script's own `<class>_process` (generated when the script
//                 writes none)
//   at birth      the game's generated event dispatch applies it before
//                 `<kind>_born`, so the first rendered frame is already in place
//
// Nothing reads the node's position back into the field. The option changes
// nothing on the wire: the field replicates exactly as its lane says.
//
// `onready=PATH,spawn_points` on a game field names the node whose Node2D (or
// Node3D) children are the spawn points. The generated `<game>_spawn_avatar`
// copies the seat's spawn point into the avatar's `position` field before
// `<kind>_seated` runs and before the spawn is sent (kboot.boot_spawn_point).

import "core:fmt"
import "core:strings"

// Record the declaration a lane tag marks `position` (parse time). Whether the
// node class carries a position of that size is checked once the whole script
// has parsed (check_position_link).
record_position_link :: proc(s: ^Script, tf: Tagged_Field) {
    // The declaration's names: inside an embed the walk passes them one at a
    // time, so the first name records the whole declaration.
    names := len(tf.group) > 0 ? tf.group : tf.names

    if tf.names[0] != names[0] {
        return
    }

    label := tagged_label(tf)

    if s.position.dims != 0 {
        error_at(
            tf.loc,
            "%s.%s: `position` is already declared on %s; one declaration holds the node's position, so remove `position` from this one",
            s.struct_name,
            label,
            join_path(s.position.paths[:1]),
        )
        return
    }

    t := strings.trim_space(tf.type_text)
    dims := 0
    vector := false

    switch t {
    case "[2]f32", "gd.Vector2":
        dims, vector = 2, true
    case "[3]f32", "gd.Vector3":
        dims, vector = 3, true
    case "f32":
        dims = len(names)
    case:
        error_at(
            tf.loc,
            "%s.%s: `position` needs f32 position data, and %q is not: write one vector field (`pos: [2]f32` or `gd.Vector2` for a Node2D, `pos: [3]f32` or `gd.Vector3` for a Node3D), or declare the f32 axes together (`x, y: f32`)",
            s.struct_name,
            label,
            tf.type_text,
        )
        return
    }

    if vector && len(names) != 1 {
        error_at(
            tf.loc,
            "%s.%s: `position` marks one field as the node's position, but this declaration binds %d vectors (%s). Declare the position field on its own line with `position`, and the others without it",
            s.struct_name,
            label,
            len(names),
            strings.join(names, ", ", context.temp_allocator),
        )
        return
    }

    if !vector && dims != 2 && dims != 3 {
        error_at(
            tf.loc,
            "%s.%s: `position` on f32 fields needs every axis in this one declaration, in order: `x, y: f32` for a Node2D or `x, y, z: f32` for a Node3D (this declaration binds %d). Or use one vector field (`pos: [2]f32`)",
            s.struct_name,
            label,
            dims,
        )
        return
    }

    paths := make([]string, len(names))

    for nm, i in names {
        paths[i] = join_path(extend_path(tf.path_base, nm))
    }

    s.position = Position_Link {
        dims   = dims,
        vector = vector,
        paths  = paths,
        loc    = tf.loc,
    }
}

// The node must carry the position the link writes: a Node2D (or a class
// derived from it) for two axes, a Node3D for three. A base the engine class
// index cannot place is not checked.
check_position_link :: proc(s: ^Script) {
    link := s.position

    if link.dims == 0 {
        return
    }

    want, other := "Node2d", "Node3d"

    if link.dims == 3 {
        want, other = other, want
    }

    covers, known := class_handle_covers(want, s.base)

    if !known || covers {
        return
    }

    label := join_path(link.paths[:1])

    if is_other, _ := class_handle_covers(other, s.base); is_other {
        error_at(
            link.loc,
            "%s.%s: `position` declares %d axes, but %s extends %s, whose position has %d. Declare %s with `position`",
            s.struct_name,
            label,
            link.dims,
            s.struct_name,
            s.base,
            5 - link.dims,
            link.dims == 2 ? "`x, y, z: f32` or one `[3]f32` field" : "`x, y: f32` or one `[2]f32` field",
        )
        return
    }

    error_at(
        link.loc,
        "%s.%s: `position` shows the field on the node's position, but %s extends %s, which has none. Extend Node2D or Node3D (or a class derived from one), or remove `position` and place the node yourself",
        s.struct_name,
        label,
        s.struct_name,
        s.base,
    )
}

// The statement that shows the linked position of `recv` (an expression of the
// script's pointer type) on its node.
position_apply :: proc(link: Position_Link, recv: string) -> string {
    class, handle := "node2d", "Node2d"

    if link.dims == 3 {
        class, handle = "node3d", "Node3d"
    }

    value := strings.builder_make(context.temp_allocator)

    if link.vector {
        fmt.sbprintf(&value, "%s.%s", recv, link.paths[0])
    } else {
        strings.write_byte(&value, '{')

        for p, i in link.paths {
            if i > 0 {
                strings.write_string(&value, ", ")
            }

            fmt.sbprintf(&value, "%s.%s", recv, p)
        }

        strings.write_byte(&value, '}')
    }

    return fmt.tprintf("gd.%s_set_position(cast(gd.%s)%s.owner, %s)", class, handle, recv, strings.to_string(value))
}

// The statement that stores the vector `src` into the linked position of `recv`.
position_assign :: proc(link: Position_Link, recv, src: string) -> string {
    if link.vector {
        return fmt.tprintf("%s.%s = %s", recv, link.paths[0], src)
    }

    axes := [3]string{"x", "y", "z"}
    lhs := strings.builder_make(context.temp_allocator)
    rhs := strings.builder_make(context.temp_allocator)

    for p, i in link.paths {
        if i > 0 {
            strings.write_string(&lhs, ", ")
            strings.write_string(&rhs, ", ")
        }

        fmt.sbprintf(&lhs, "%s.%s", recv, p)
        fmt.sbprintf(&rhs, "%s.%s", src, axes[i])
    }

    return fmt.tprintf("%s = %s", strings.to_string(lhs), strings.to_string(rhs))
}

// The linked position of an entity kind's script (dims 0 = none).
entity_position :: proc(e: Entity_Tag) -> Position_Link {
    return e.symbol != nil ? e.symbol.position : {}
}

// Whether the game's event dispatch has work at an entity kind's birth: its
// `<kind>_born` hook, or showing its linked position on the new node.
entity_born_arm :: proc(e: Entity_Tag) -> bool {
    return e.born != "" || entity_position(e).dims != 0
}

// Record an `onready=PATH,spawn_points` field (parse time). Whether the game
// has an avatar spawn to place, and whether the node type suits the avatar, is
// decided with the default flow (resolve_spawn_points).
record_spawn_points :: proc(s: ^Script, tf: Tagged_Field, path, type_text: string, is_array: bool) {
    label := tagged_label(tf)
    // The node to suggest: the path itself, or the parent of an array template
    // (`Spawns/P%d` -> `Spawns`).
    node := path

    if strings.contains(path, "%d") {
        node = "Spawns"

        if slash := strings.last_index_byte(path, '/'); slash > 0 {
            node = path[:slash]
        }
    }

    example := fmt.tprintf("`%s: gd.Node2d `gd:\"onready=%s,spawn_points\"``", tf.names[0], node)

    switch {
    case tf.ctx == .Nested:
        error_at(
            tf.loc,
            "%s.%s: `spawn_points` belongs on the game's own field, where the default session flow's avatar spawn reads it; inside an embedded struct nothing reads it. Move the field to %s itself",
            s.struct_name,
            label,
            s.struct_name,
        )
    case is_array || strings.has_prefix(type_text, "^") || !strings.has_prefix(type_text, "gd."):
        error_at(
            tf.loc,
            "%s.%s: `spawn_points` names one node whose children are the spawn points, so the field is that node's class handle, not %q. Write %s and place Marker2D children under the node",
            s.struct_name,
            label,
            tf.type_text,
            example,
        )
    case len(tf.names) != 1:
        error_at(
            tf.loc,
            "%s.%s: `spawn_points` names one node, but this declaration binds %d fields; declare the spawn point node on its own line",
            s.struct_name,
            label,
            len(tf.names),
        )
    case s.spawn_points.field != "":
        error_at(
            tf.loc,
            "%s.%s: %s.%s already holds the spawn points; put every spawn point under that one node and remove `spawn_points` here",
            s.struct_name,
            label,
            s.struct_name,
            s.spawn_points.field,
        )
    case:
        s.spawn_points = Spawn_Points {
            field  = tf.names[0],
            handle = type_text,
            path   = path,
            loc    = tf.loc,
        }
    }
}
