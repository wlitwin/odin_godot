// The ENGINE CLASS INDEX — the one place scriptgen knows what a `gd.*` handle
// type IS to Godot, and which class descends from which.
//
// WHY IT EXISTS. `//gd:extends Node2D` and `owner: gd.Node2d` are two spellings
// of the same fact, and the compiler cannot cross-check them: Odin sees the
// handle type, never the class Godot instantiates. The pair that misbehaves is
// the one where the handle is NARROWER than the base: `//gd:extends Node` with
// `owner: gd.Node2d` type-checks (the owner field is a Node2d handle), registers
// a plain Node with the engine, and then every `gd.node2d_*` call in the script
// reaches through that handle into an object that is not a Node2D. It dies at
// the engine boundary, far from the tag that is wrong. The WIDER direction is
// legal and common — `//gd:extends CharacterBody2D` with `owner: gd.Node2d` is
// how half the examples are written, because the script only ever calls Node2D
// methods on it.
//
// So the rule is ancestry, not equality: the owner handle must BE the declared
// base or one of its ancestors.
//
// WHERE THE FACTS COME FROM. bindgen writes the class table
// `godot/class_table.gen.json` beside the generated bindings: every engine class
// with its handle name (`Node2d`), its Godot name (`Node2D`) and its parent's
// handle name (`Canvas_Item`; "" for Object). The Godot name comes from the
// engine's API dump, so no PascalCase round-trip algorithm is invented here —
// the acronym classes (JSON, GLTFDocument) don't round-trip.
//
// THE TABLE IS REQUIRED. The first lookup loads it from `-godot:<root>` (or
// ODIN_GODOT_ROOT). A missing root, an unreadable file, invalid JSON, an unknown
// format number or an inconsistent table stops scriptgen with a message naming
// the table; nothing is guessed in its place. A name the table doesn't list (a
// user's own global class, a builtin Variant type) is simply not a class, and
// the checks stay silent about it.
package scriptgen

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"

// The class table's place under the `godot:` collection root, and the table format
// this reader understands (bindgen's CLASS_TABLE_FORMAT).
CLASS_TABLE_PATH :: "/godot/class_table.gen.json"
CLASS_TABLE_FORMAT :: 1

@(private = "file")
Class_Table :: struct {
    format:  int,
    classes: []Class_Table_Row,
}

@(private = "file")
Class_Table_Row :: struct {
    name:   string, // handle name in the `godot` package
    godot:  string, // Godot class name
    parent: string, // parent's handle name, "" for the root
}

@(private = "file")
g_class_index_built: bool
@(private = "file")
g_class_parent: map[string]string // handle name -> parent's handle name ("" for Object)
@(private = "file")
g_class_godot: map[string]string // handle name -> Godot class name
@(private = "file")
g_class_by_norm: map[string]string // normalized Godot/Odin spelling -> handle name

// Fold a class name to the spelling-insensitive key that matches an Odin handle
// name against a Godot one: lowercase, underscores dropped. `Character_Body2d`
// and `CharacterBody2D` both fold to "characterbody2d"; `Json` and `JSON` both
// to "json". Loading the table checks that no two classes share a fold, so it is
// a mapping and not a guess.
@(private = "file")
class_norm :: proc(name: string) -> string {
    b := strings.builder_make(context.temp_allocator)

    for i in 0 ..< len(name) {
        c := name[i]

        if c == '_' {
            continue
        }

        if c >= 'A' && c <= 'Z' {
            c += 'a' - 'A'
        }

        strings.write_byte(&b, c)
    }

    return strings.to_string(b)
}

// Load and check the class table once. Every failure exits; see the header.
@(private = "file")
ensure_class_index :: proc() {
    if g_class_index_built {
        return
    }

    g_class_index_built = true

    if g_godot_root == "" {
        class_table_fail(
            CLASS_TABLE_PATH[1:],
            "no `godot:` collection root was given (pass -godot:<root> or set ODIN_GODOT_ROOT)",
        )
    }

    path := strings.concatenate({g_godot_root, CLASS_TABLE_PATH})
    data, rerr := os.read_entire_file(path, context.allocator)

    if rerr != nil {
        class_table_fail(path, fmt.tprintf("cannot read it (%s)", os.error_string(rerr)))
    }

    table: Class_Table

    if jerr := json.unmarshal(data, &table); jerr != nil {
        class_table_fail(path, fmt.tprintf("it is not valid JSON (%v)", jerr))
    }

    if table.format != CLASS_TABLE_FORMAT {
        class_table_fail(
            path,
            fmt.tprintf("its format is %d, and this scriptgen reads format %d", table.format, CLASS_TABLE_FORMAT),
        )
    }

    if len(table.classes) == 0 {
        class_table_fail(path, "it lists no classes")
    }

    for row in table.classes {
        if !ident_like(row.name) || !ident_like(row.godot) || (row.parent != "" && !ident_like(row.parent)) {
            class_table_fail(
                path,
                fmt.tprintf(
                    "the entry {{name: %q, godot: %q, parent: %q}} is missing a field or has one that is not a class name",
                    row.name,
                    row.godot,
                    row.parent,
                ),
            )
        }

        if row.name in g_class_parent {
            class_table_fail(path, fmt.tprintf("class %q is listed twice", row.name))
        }

        g_class_parent[row.name] = row.parent
        g_class_godot[row.name] = row.godot

        for spelling in ([]string{row.name, row.godot}) {
            key := strings.clone(class_norm(spelling))

            if other, taken := g_class_by_norm[key]; taken && other != row.name {
                class_table_fail(
                    path,
                    fmt.tprintf("classes %q and %q differ only in case or underscores", other, row.name),
                )
            }

            g_class_by_norm[key] = row.name
        }
    }

    // Every parent is listed, and exactly one class (Object) has none.
    roots := 0

    for name, parent in g_class_parent {
        if parent == "" {
            roots += 1
        } else if !(parent in g_class_parent) {
            class_table_fail(path, fmt.tprintf("class %q has the parent %q, which is not listed", name, parent))
        }
    }

    if roots != 1 {
        class_table_fail(path, fmt.tprintf("%d classes have no parent; exactly one (Object) must", roots))
    }

    // With every parent listed, a chain longer than the table is a cycle.
    for name in g_class_parent {
        steps := 0

        for cur := name; cur != ""; cur = g_class_parent[cur] {
            steps += 1

            if steps > len(g_class_parent) {
                class_table_fail(path, fmt.tprintf("the parent chain of class %q is a cycle", name))
            }
        }
    }
}

@(private = "file")
class_table_fail :: proc(path, reason: string) -> ! {
    fmt.eprintfln(
        "scriptgen: cannot use the engine class table %s: %s. The table is generated with the bindings (make -C bindgen generate) and ships in the godot/ directory of the odin_godot collection, which -godot:<root> must name.",
        path,
        reason,
    )
    os.exit(1)
}

@(private = "file")
ident_like :: proc(s: string) -> bool {
    if len(s) == 0 {
        return false
    }

    if !(s[0] >= 'A' && s[0] <= 'Z') {
        return false
    } // class names are PascalCase

    for i in 0 ..< len(s) {
        c := s[i]

        if c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') {
            continue
        }

        return false
    }

    return true
}

// The Godot spelling of an Odin handle name ("Node2D" for `Node2d`). "" when the
// name is not an engine class (a builtin Variant type, a user's own class).
godot_class_name :: proc(odin_name: string) -> string {
    ensure_class_index()

    if name, found := g_class_by_norm[class_norm(odin_name)]; found {
        return g_class_godot[name]
    }

    return ""
}

// Is `name`, as written after the `gd.` qualifier, the opaque struct of an engine
// class (`Node2d_Class` for the class Node2d)?
engine_class_struct :: proc(name: string) -> bool {
    if !strings.has_suffix(name, "_Class") {
        return false
    }

    ensure_class_index()
    _, found := g_class_parent[name[:len(name) - len("_Class")]]
    return found
}

// Is `handle` (an Odin class-handle name) the class `base` names, or one of its
// ancestors? `known` is false when the table lists `handle` or `base` as no class
// at all, which is the caller's cue to stay silent rather than accuse.
class_handle_covers :: proc(handle, base: string) -> (covers: bool, known: bool) {
    ensure_class_index()

    base_odin, found := g_class_by_norm[class_norm(base)]

    if !found {
        return false, false
    }

    handle_odin, is_class := g_class_by_norm[class_norm(handle)]

    if !is_class {
        return false, false
    }

    // The table was checked to be acyclic, so the walk ends at Object.
    for cur := base_odin; cur != ""; cur = g_class_parent[cur] {
        if cur == handle_odin {
            return true, true
        }
    }

    return false, true
}
