package views

import g "../graph"
import "../names"
import "core:mem"
import "core:slice"
import "core:strings"

// The format number written into `godot/class_table.gen.json`. A reader refuses a
// table whose number it does not know, so change it whenever the shape changes.
CLASS_TABLE_FORMAT :: 1

// One engine class in the class table: its handle name in the `godot` package
// (`Node2d`), its Godot class name (`Node2D`), and the handle name of its parent
// class ("" for Object, the root).
Table_Class :: struct {
    name:   string,
    godot:  string,
    parent: string,
}

// class_table lists every engine class, Object and RefCounted included, sorted by
// handle name so the table does not depend on the order of extension_api.json.
class_table :: proc(graph: ^g.Graph, allocator: mem.Allocator) -> []Table_Class {
    context.allocator = allocator

    classes := make([]Table_Class, len(graph.engine_classes))

    for class, idx in graph.engine_classes {
        parent := ""

        // extension_api.json gives Object no parent, and the graph resolves a missing
        // parent to Object, so Object would be its own parent.
        if base, is_class := class.inherits.(^g.Engine_Class); is_class && base.godot_name != class.godot_name {
            parent = names.clone_string(base.odin_name)
        }

        classes[idx] = Table_Class {
            name   = names.clone_string(class.odin_name),
            godot  = names.clone_string(class.godot_name),
            parent = parent,
        }
    }

    slice.sort_by(classes, proc(a, b: Table_Class) -> bool {
        return a.name < b.name
    })

    return classes
}

// class_table_json renders the table as JSON, one class per line. Every name must be
// an identifier, so no name needs escaping; `ok` is false when one is not.
class_table_json :: proc(classes: []Table_Class, allocator: mem.Allocator) -> (text: string, ok: bool) {
    b := strings.builder_make(allocator)

    strings.write_string(&b, "{\n    \"format\": ")
    strings.write_int(&b, CLASS_TABLE_FORMAT)
    strings.write_string(&b, ",\n    \"classes\": [\n")

    for class, idx in classes {
        if !table_identifier(class.name) ||
           !table_identifier(class.godot) ||
           (class.parent != "" && !table_identifier(class.parent)) {
            return "", false
        }

        strings.write_string(&b, "        {\"name\": \"")
        strings.write_string(&b, class.name)
        strings.write_string(&b, "\", \"godot\": \"")
        strings.write_string(&b, class.godot)
        strings.write_string(&b, "\", \"parent\": \"")
        strings.write_string(&b, class.parent)
        strings.write_string(&b, "\"}")

        if idx + 1 < len(classes) {
            strings.write_byte(&b, ',')
        }

        strings.write_byte(&b, '\n')
    }

    strings.write_string(&b, "    ]\n}\n")
    return strings.to_string(b), true
}

@(private = "file")
table_identifier :: proc(s: string) -> bool {
    if len(s) == 0 {
        return false
    }

    for i in 0 ..< len(s) {
        c := s[i]

        if c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') {
            continue
        }

        return false
    }

    return true
}
