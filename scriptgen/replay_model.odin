package scriptgen

// ----------------------------------------------------------------------------
// Replay model generation.
//
// A package marked `//gd:replay_model` holds one Replay game's simulation: the
// types World, Control, Action and Event, the constant SEATS and the procedures
// step (or step_view) and action. scriptgen writes `replay_model.gen.odin` into
// that package with what follows from those declarations:
//
//   * Model, Net_Event, model_callbacks() and model();
//   * control_valid, action_valid and state_valid, from the field types, the
//     `replay:"range=a:b"` tags and the optional world_invariant,
//     control_invariant and action_invariant procedures;
//   * hold, the identity;
//   * content(world), a digest of the World fields tagged `replay:"content"`.
//
// A name the package defines itself is not generated; the file's header lists
// it. The generated file imports only engine-free `godot:replay` packages, so
// headless tools and tests can import the model package without Godot.
//
// The normal build reaches model packages through the module's imports of the
// project's shared tree (see shared.odin). `scriptgen -replay-model <dir>`
// writes one package alone, and with `-check` reports whether the file on disk
// matches the declarations.
// ----------------------------------------------------------------------------

import "core:fmt"
import "core:hash"
import "core:odin/ast"
import "core:odin/parser"
import "core:odin/tokenizer"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"

REPLAY_MODEL_GEN_NAME :: "replay_model.gen.odin"
REPLAY_MODEL_MARKER :: "//gd:replay_model"

// The model callbacks net.Model accepts, in the order the generated table names
// them. Each is filled when the package defines (or this file generates) the
// procedure of the same name.
@(private = "file")
REPLAY_CALLBACKS := [?]string {
    "step",
    "step_view",
    "action",
    "control_valid",
    "action_valid",
    "action_admit",
    "state_valid",
    "event_owner",
    "event_policy",
    "hold",
    "reset_player",
}

Replay_Source :: struct {
    path:    string,
    src:     string,
    file:    ^ast.File,
    imports: map[string]string, // import alias -> import path as written
}

Replay_Decl :: struct {
    name:   string,
    value:  ^ast.Expr,
    vd:     ^ast.Value_Decl,
    source: ^Replay_Source,
}

Replay_Package :: struct {
    dir:       string,
    name:      string,
    sources:   [dynamic]^Replay_Source,
    decls:     map[string]Replay_Decl,
    marked:    bool,
    marker:    Loc,
    readable:  bool,
    misplaced: bool, // a marker error was reported while loading
}

@(private = "file")
g_replay_packages: map[string]^Replay_Package

Replay_Kind :: enum {
    Int,
    Float,
    Bool,
    Enum,
    Bit_Set,
    Seat,
    Seats,
    Struct,
    Array,
    Pool,
    Unsupported,
}

Replay_Rules :: struct {
    range_lo, range_hi:   string, // as written: numbers or package constant names
    lo_number, hi_number: string, // their number values
    has_range:            bool,
    content:              bool,
    unchecked:            bool,
    // The schema's authority-only field: a client holds its own value there,
    // so the generated validators, which also run on clients, skip it.
    authority:            bool,
}

Replay_Field :: struct {
    name:  string,
    type:  ^Replay_Type,
    rules: Replay_Rules,
    loc:   Loc,
}

Replay_Type :: struct {
    kind:    Replay_Kind,
    text:    string, // the spelling, for messages and the layout text
    signed:  bool,
    bits:    int, // Int and Float width; Enum and Bit_Set backing width (0: none written)
    fields:  [dynamic]Replay_Field,
    elem:    ^Replay_Type,
    count:   string, // Array and Pool length, as written
    members: [dynamic]string, // Enum member names
    why:     string, // Unsupported: what the generator cannot check
}

@(private = "file")
Replay_Bound :: struct {
    expr:  ^ast.Expr,
    scope: Replay_Scope,
}

@(private = "file")
Replay_Scope :: struct {
    pkg:      ^Replay_Package,
    source:   ^Replay_Source,
    bindings: map[string]Replay_Bound,
}

// One model package's output: the text to write, or "" to remove a generated
// file that a package without the marker no longer owns.
Replay_Model_Output :: struct {
    dir:  string,
    path: string,
    text: string,
}

// ---- loading packages --------------------------------------------------------

@(private = "file")
replay_load_package :: proc(dir: string) -> ^Replay_Package {
    key := norm_path(dir)

    if pkg, ok := g_replay_packages[key]; ok {
        return pkg
    }

    pkg := new(Replay_Package)
    pkg.dir = strings.clone(key)
    pkg.decls = make(map[string]Replay_Decl)
    g_replay_packages[pkg.dir] = pkg

    dir_fh, oerr := os.open(dir)

    if oerr != nil {
        return pkg
    }

    files, rderr := os.read_dir(dir_fh, -1, context.allocator)
    os.close(dir_fh)

    if rderr != nil {
        return pkg
    }

    pkg.readable = true
    slice.sort_by(files, proc(a, b: os.File_Info) -> bool {
        return a.name < b.name
    })

    for fi in files {
        if fi.type == .Directory ||
           !strings.has_suffix(fi.name, ".odin") ||
           strings.has_suffix(fi.name, ".gen.odin") ||
           strings.has_suffix(fi.name, "_test.odin") {
            continue
        }

        bytes, rerr := os.read_entire_file_from_path(fi.fullpath, context.allocator)

        if rerr != nil {
            continue
        }

        source := new(Replay_Source)
        source.path = norm_path(fi.fullpath)
        source.src = string(bytes)
        source.imports = make(map[string]string)
        replay_scan_marker(pkg, source)

        file := new(ast.File)
        file.fullpath = fi.fullpath
        file.src = source.src
        p := parser.default_parser()
        p.err = replay_silent_diag
        p.warn = replay_silent_diag

        if !parser.parse_file(&p, file) {
            continue // `odin build` reports the syntax error itself
        }

        source.file = file

        if pkg.name == "" {
            pkg.name = file.pkg_name
        }

        for imp in file.imports {
            path := strings.trim(imp.fullpath, "\"")
            alias := imp.name.text

            if alias == "" {
                alias = path_base(path[strings.index_byte(path, ':') + 1:])
            }

            if alias != "_" && alias != "" {
                source.imports[alias] = path
            }
        }

        for stmt in file.decls {
            vd, ok := stmt.derived.(^ast.Value_Decl)

            if !ok || vd.is_mutable {
                continue
            }

            for name_expr, i in vd.names {
                ident, iok := name_expr.derived.(^ast.Ident)

                if !iok || ident.name == "_" || ident.name in pkg.decls {
                    continue
                }

                value: ^ast.Expr

                if i < len(vd.values) {
                    value = vd.values[i]
                }

                pkg.decls[ident.name] = {ident.name, value, vd, source}
            }
        }

        append(&pkg.sources, source)
    }

    return pkg
}

@(private = "file")
replay_silent_diag :: proc(pos: tokenizer.Pos, format: string, args: ..any) {}

// The marker sits among the file's leading comments, before `package`, like
// every other `//gd:` marker.
@(private = "file")
replay_scan_marker :: proc(pkg: ^Replay_Package, source: ^Replay_Source) {
    it := source.src
    line := 0
    before_package := true

    for l in strings.split_lines_iterator(&it) {
        line += 1
        t := strings.trim_space(l)

        if strings.has_prefix(t, "package ") {
            before_package = false
            continue
        }

        if t != REPLAY_MODEL_MARKER {
            continue
        }

        if !before_package {
            error_at(
                Loc{source.path, line},
                "%s must come before the package declaration, at the top of the file",
                REPLAY_MODEL_MARKER,
            )
            pkg.misplaced = true
            continue
        }

        if pkg.marked {
            error_at(
                Loc{source.path, line},
                "%s appears twice in the package %s (first at %s:%d); mark one file",
                REPLAY_MODEL_MARKER,
                pkg.dir,
                pkg.marker.path,
                pkg.marker.line,
            )
            pkg.misplaced = true
            continue
        }

        pkg.marked = true
        pkg.marker = Loc{source.path, line}
    }
}

// The directory an import path names: `godot:x` under the godot: collection
// root, a relative path beside the importing file. Other collections are not
// resolved.
@(private = "file")
replay_import_dir :: proc(source: ^Replay_Source, path: string) -> (string, bool) {
    if colon := strings.index_byte(path, ':'); colon >= 0 {
        if path[:colon] != "godot" || g_godot_root == "" {
            return "", false
        }

        return resolve_lexical(norm_path(g_godot_root), path[colon + 1:]), true
    }

    return resolve_lexical(dir_of(source.path), path), true
}

@(private = "file")
replay_root_package :: proc(dir: string) -> bool {
    return g_godot_root != "" && norm_path(dir) == resolve_lexical(norm_path(g_godot_root), "replay")
}

// ---- type resolution ---------------------------------------------------------

@(private = "file")
replay_unsupported :: proc(text, why: string) -> ^Replay_Type {
    t := new(Replay_Type)
    t.kind = .Unsupported
    t.text = text
    t.why = why
    return t
}

@(private = "file")
replay_scalar :: proc(name: string) -> (^Replay_Type, bool) {
    t := new(Replay_Type)
    t.text = name

    switch name {
    case "i8", "i16", "i32", "i64", "i128", "i16le", "i32le", "i64le", "i128le", "i16be", "i32be", "i64be", "i128be":
        t.kind = .Int
        t.signed = true
        t.bits = replay_name_bits(name)
    case "u8",
         "u16",
         "u32",
         "u64",
         "u128",
         "byte",
         "u16le",
         "u32le",
         "u64le",
         "u128le",
         "u16be",
         "u32be",
         "u64be",
         "u128be":
        t.kind = .Int
        t.bits = name == "byte" ? 8 : replay_name_bits(name)
    case "rune":
        t.kind = .Int
        t.signed = true
        t.bits = 32
    case "int":
        t.kind = .Int
        t.signed = true
        t.bits = 32 // the narrowest target (wasm32) bounds the limits
    case "uint":
        t.kind = .Int
        t.bits = 32
    case "f16", "f32", "f64", "f16le", "f32le", "f64le", "f16be", "f32be", "f64be":
        t.kind = .Float
        t.bits = replay_name_bits(name)
    case "bool", "b8", "b16", "b32", "b64":
        t.kind = .Bool
        t.bits = name == "bool" ? 8 : replay_name_bits(name)
    case "uintptr":
        return replay_unsupported(name, "an address-sized integer has no fixed width"), true
    case "string", "cstring", "rawptr", "any", "typeid":
        return replay_unsupported(name, fmt.tprintf("a %s refers to memory outside the value", name)), true
    case "complex32", "complex64", "complex128", "quaternion64", "quaternion128", "quaternion256":
        return replay_unsupported(name, "complex and quaternion values have no range rules"), true
    case:
        free(t)
        return nil, false
    }

    return t, true
}

@(private = "file")
replay_name_bits :: proc(name: string) -> int {
    digits := strings.trim_right(strings.trim_left(name, "abcdefghijklmnopqrstuvwxyz"), "bel")
    value, _ := strconv.parse_int(digits)
    return value
}

@(private = "file")
replay_scope_text :: proc(scope: Replay_Scope, expr: ^ast.Expr) -> string {
    if expr == nil || scope.source == nil {
        return ""
    }

    return node_text(scope.source.src, expr)
}

// Resolve a type expression written in `scope`. `depth` bounds pathological
// alias chains; Odin itself refuses a value type that contains itself.
@(private = "file")
replay_resolve :: proc(scope: Replay_Scope, expr: ^ast.Expr, depth: int) -> ^Replay_Type {
    text := replay_scope_text(scope, expr)

    if expr == nil {
        return replay_unsupported("?", "the type is missing")
    }

    if depth > 48 {
        return replay_unsupported(text, "the type nests too deeply to follow")
    }

    #partial switch e in expr.derived {
    case ^ast.Paren_Expr:
        return replay_resolve(scope, e.expr, depth + 1)
    case ^ast.Helper_Type:
        return replay_resolve(scope, e.type, depth + 1)
    case ^ast.Distinct_Type:
        inner := replay_resolve(scope, e.type, depth + 1)

        if inner.kind == .Int || inner.kind == .Float || inner.kind == .Bool {
            copy := new(Replay_Type)
            copy^ = inner^
            copy.text = text
            return copy
        }

        return inner
    case ^ast.Ident:
        if bound, ok := scope.bindings[e.name]; ok {
            return replay_resolve(bound.scope, bound.expr, depth + 1)
        }

        if t, ok := replay_scalar(e.name); ok {
            return t
        }

        return replay_resolve_named(scope.pkg, e.name, text, nil, scope, depth)
    case ^ast.Poly_Type:
        if bound, ok := scope.bindings[e.type.name]; ok {
            return replay_resolve(bound.scope, bound.expr, depth + 1)
        }

        return replay_unsupported(text, "a polymorphic parameter without an argument")
    case ^ast.Selector_Expr:
        alias, aok := e.expr.derived.(^ast.Ident)

        if !aok {
            return replay_unsupported(text, "the type is not a package name and a type name")
        }

        pkg, ok := replay_selected_package(scope, alias.name)

        if !ok {
            return replay_unsupported(
                text,
                fmt.tprintf("the package %s is outside the godot: collection and the project", alias.name),
            )
        }

        return replay_resolve_named(pkg, e.field.name, text, nil, scope, depth)
    case ^ast.Call_Expr:
        target_pkg := scope.pkg
        name := ""

        #partial switch callee in e.expr.derived {
        case ^ast.Ident:
            name = callee.name
        case ^ast.Selector_Expr:
            alias, aok := callee.expr.derived.(^ast.Ident)

            if !aok {
                return replay_unsupported(text, "the type is not a package name and a type name")
            }

            pkg, ok := replay_selected_package(scope, alias.name)

            if !ok {
                return replay_unsupported(
                    text,
                    fmt.tprintf("the package %s is outside the godot: collection and the project", alias.name),
                )
            }

            target_pkg = pkg
            name = callee.field.name
        case:
            return replay_unsupported(text, "the type is a call the generator cannot follow")
        }

        args := e.args
        return replay_resolve_named(target_pkg, name, text, args, scope, depth)
    case ^ast.Array_Type:
        if e.len == nil {
            return replay_unsupported(text, "a slice refers to memory outside the value")
        }

        if _, is_question := e.len.derived.(^ast.Unary_Expr); is_question {
            return replay_unsupported(text, "an array of inferred length is not a field type")
        }

        t := new(Replay_Type)
        t.kind = .Array
        t.text = text
        t.count = replay_scope_text(scope, e.len)
        t.elem = replay_resolve(scope, e.elem, depth + 1)
        return t
    case ^ast.Struct_Type:
        return replay_resolve_struct(scope, e, text, depth)
    case ^ast.Enum_Type:
        t := new(Replay_Type)
        t.kind = .Enum
        t.text = text

        if e.base_type != nil {
            base := replay_resolve(scope, e.base_type, depth + 1)

            if base.kind == .Int {
                t.bits = base.bits
                t.signed = base.signed
            }
        }

        for field in e.fields {
            #partial switch f in field.derived {
            case ^ast.Ident:
                append(&t.members, f.name)
            case ^ast.Field_Value:
                if ident, ok := f.field.derived.(^ast.Ident); ok {
                    append(&t.members, fmt.tprintf("%s=%s", ident.name, replay_scope_text(scope, f.value)))
                }
            }
        }

        return t
    case ^ast.Bit_Set_Type:
        t := new(Replay_Type)
        t.kind = .Bit_Set
        t.text = text

        if e.underlying != nil {
            base := replay_resolve(scope, e.underlying, depth + 1)

            if base.kind == .Int {
                t.bits = base.bits
            }
        }

        return t
    case ^ast.Union_Type:
        return replay_unsupported(text, "a union's active variant has no range rules")
    case ^ast.Pointer_Type, ^ast.Multi_Pointer_Type:
        return replay_unsupported(text, "a pointer refers to memory outside the value")
    case ^ast.Dynamic_Array_Type:
        return replay_unsupported(text, "a dynamic array refers to memory outside the value")
    case ^ast.Map_Type:
        return replay_unsupported(text, "a map refers to memory outside the value")
    case ^ast.Proc_Type:
        return replay_unsupported(text, "a procedure value is not data")
    case ^ast.Matrix_Type:
        return replay_unsupported(text, "a matrix has no range rules")
    case ^ast.Bit_Field_Type:
        return replay_unsupported(text, "a bit_field has no range rules")
    case ^ast.Typeid_Type:
        return replay_unsupported(text, "a typeid is not data")
    }

    return replay_unsupported(text, "the generator cannot follow this type expression")
}

@(private = "file")
replay_selected_package :: proc(scope: Replay_Scope, alias: string) -> (^Replay_Package, bool) {
    if scope.source == nil {
        return nil, false
    }

    path, ok := scope.source.imports[alias]

    if !ok {
        return nil, false
    }

    dir, dok := replay_import_dir(scope.source, path)

    if !dok {
        return nil, false
    }

    return replay_load_package(dir), true
}

// A named type, optionally instantiated with `args` (written in `caller`). The
// Replay library's own seat and pool types are recognized by name.
@(private = "file")
replay_resolve_named :: proc(
    pkg: ^Replay_Package,
    name, text: string,
    args: []^ast.Expr,
    caller: Replay_Scope,
    depth: int,
) -> ^Replay_Type {
    if replay_root_package(pkg.dir) {
        switch name {
        case "Seat":
            t := new(Replay_Type)
            t.kind = .Seat
            t.text = text
            t.bits = 8
            t.signed = true
            return t
        case "Seats":
            t := new(Replay_Type)
            t.kind = .Seats
            t.text = text
            t.bits = 64
            return t
        case "Pool":
            if len(args) != 2 {
                return replay_unsupported(text, "r.Pool takes an element type and a capacity")
            }

            t := new(Replay_Type)
            t.kind = .Pool
            t.text = text
            t.elem = replay_resolve(caller, args[0], depth + 1)
            t.count = replay_scope_text(caller, args[1])
            return t
        }
    }

    if !pkg.readable {
        return replay_unsupported(text, fmt.tprintf("the package directory %s cannot be read", pkg.dir))
    }

    decl, ok := pkg.decls[name]

    if !ok || decl.value == nil {
        return replay_unsupported(text, fmt.tprintf("no type named %s is declared in %s", name, pkg.dir))
    }

    scope := Replay_Scope {
        pkg    = pkg,
        source = decl.source,
    }

    st, is_struct := decl.value.derived.(^ast.Struct_Type)

    if is_struct && st.poly_params != nil && len(st.poly_params.list) > 0 {
        if args == nil {
            return replay_unsupported(text, fmt.tprintf("%s takes parameters", name))
        }

        scope.bindings = make(map[string]Replay_Bound)
        index := 0

        for param in st.poly_params.list {
            for param_name in param.names {
                ident := replay_param_ident(param_name)

                if ident == "" || index >= len(args) {
                    index += 1
                    continue
                }

                arg := args[index]

                if fv, fok := arg.derived.(^ast.Field_Value); fok {
                    arg = fv.value
                }

                scope.bindings[ident] = {arg, caller}
                index += 1
            }
        }

        if index != len(args) {
            return replay_unsupported(text, fmt.tprintf("%s takes %d parameters", name, index))
        }

        return replay_resolve_struct(scope, st, text, depth + 1)
    }

    if args != nil {
        return replay_unsupported(text, fmt.tprintf("%s takes no parameters", name))
    }

    // Messages and the layout name the type as the declaration spells it.
    resolved := replay_resolve(scope, decl.value, depth + 1)
    resolved.text = text
    return resolved
}

@(private = "file")
replay_param_ident :: proc(expr: ^ast.Expr) -> string {
    #partial switch e in expr.derived {
    case ^ast.Ident:
        return e.name
    case ^ast.Poly_Type:
        return e.type.name
    }

    return ""
}

@(private = "file")
replay_resolve_struct :: proc(scope: Replay_Scope, st: ^ast.Struct_Type, text: string, depth: int) -> ^Replay_Type {
    if st.is_raw_union {
        return replay_unsupported(text, "a #raw_union has no active member to check")
    }

    t := new(Replay_Type)
    t.kind = .Struct
    t.text = text

    if st.fields == nil {
        return t
    }

    for field in st.fields.list {
        field_type := replay_resolve(scope, field.type, depth + 1)
        tag := field.tag.text
        loc := Loc{scope.source != nil ? scope.source.path : "", field.pos.line}

        for name_expr in field.names {
            ident, ok := name_expr.derived.(^ast.Ident)

            if !ok {
                continue
            }

            rules := replay_parse_rules(tag, field_type, ident.name, loc, scope.pkg)
            append(&t.fields, Replay_Field{ident.name, field_type, rules, loc})
        }
    }

    return t
}

// ---- field tags --------------------------------------------------------------

// The value of the `replay` key in a field tag such as `replay:"range=0:9"`.
replay_tag_value :: proc(tag_text: string) -> (string, bool) {
    t := strings.trim(tag_text, "`")
    key := "replay:\""

    for at := 0; at < len(t); {
        i := strings.index(t[at:], key)

        if i < 0 {
            return "", false
        }

        start := at + i
        at = start + len(key)

        if start != 0 && t[start - 1] != ' ' && t[start - 1] != '\t' {
            continue
        }

        rest := t[at:]
        j := strings.index_byte(rest, '"')

        if j < 0 {
            return "", false
        }

        return rest[:j], true
    }

    return "", false
}

// The scalar a range rule applies to: the field itself, or the elements of its
// (nested) fixed arrays.
@(private = "file")
replay_range_leaf :: proc(t: ^Replay_Type) -> ^Replay_Type {
    leaf := t

    for leaf.kind == .Array {
        leaf = leaf.elem
    }

    return leaf
}

@(private = "file")
replay_parse_rules :: proc(
    tag: string,
    t: ^Replay_Type,
    field: string,
    loc: Loc,
    pkg: ^Replay_Package,
) -> Replay_Rules {
    rules: Replay_Rules
    value, has := replay_tag_value(tag)

    if !has {
        return rules
    }

    for raw in strings.split(value, ",", context.temp_allocator) {
        option := strings.trim_space(raw)

        switch {
        case option == "":
            continue
        case option == "content":
            rules.content = true
        case option == "unchecked":
            rules.unchecked = true
        case option == "authority":
            rules.authority = true
        case strings.has_prefix(option, "range="):
            if rules.has_range {
                error_at(loc, "%s: `replay:\"range=…\"` appears twice", field)
                continue
            }

            if replay_parse_range(&rules, option[len("range="):], t, field, loc, pkg) {
                rules.has_range = true
            }
        case:
            error_at(
                loc,
                "%s: unknown replay tag option %q; the options are range=min:max, content, unchecked and authority",
                field,
                option,
            )
        }
    }

    if rules.unchecked && rules.has_range {
        error_at(loc, "%s: `unchecked` and `range=` contradict each other; keep one", field)
    }

    if rules.authority && rules.has_range {
        error_at(
            loc,
            "%s: an `authority` field is not checked, because a client holds its own value there; state its rule in world_invariant so that it accepts the client's value",
            field,
        )
    }

    return rules
}

// A range bound: a number, or the name of a package constant whose value is a
// number (`MAX_HP :: 100`, `MAX_HP :: i32(100)`), optionally negated
// (`-MAX_SPEED`). Returns the number's text.
@(private = "file")
replay_bound_number :: proc(text: string, pkg: ^Replay_Package) -> (string, bool) {
    if text == "" {
        return "", false
    }

    if text[0] == '-' && is_odin_ident(text[1:]) {
        number, ok := replay_bound_number(text[1:], pkg)

        if !ok {
            return "", false
        }

        if number[0] == '-' {
            return number[1:], true
        }

        return strings.concatenate({"-", number}), true
    }

    if is_odin_ident(text) {
        if pkg == nil {
            return "", false
        }

        decl, ok := pkg.decls[text]

        if !ok || decl.value == nil || decl.vd.is_mutable {
            return "", false
        }

        expr := decl.value

        // `T(value)`: a typed constant.
        if call, is_call := expr.derived.(^ast.Call_Expr); is_call && len(call.args) == 1 {
            expr = call.args[0]
        }

        return replay_bound_number(node_text(decl.source.src, expr), nil)
    }

    if _, ok := strconv.parse_i128(text); ok {
        return text, true
    }

    if _, ok := strconv.parse_f64(text); ok {
        return text, true
    }

    return "", false
}

@(private = "file")
replay_parse_range :: proc(
    rules: ^Replay_Rules,
    text: string,
    t: ^Replay_Type,
    field: string,
    loc: Loc,
    pkg: ^Replay_Package,
) -> bool {
    leaf := replay_range_leaf(t)

    if leaf.kind != .Int && leaf.kind != .Float {
        what := replay_kind_words(leaf)
        error_at(
            loc,
            "%s: `range=` applies to integer and float fields and fixed arrays of them, not to %s (%s)",
            field,
            what,
            t.text,
        )
        return false
    }

    colon := strings.index_byte(text, ':')

    if colon <= 0 || colon == len(text) - 1 {
        error_at(loc, "%s: `range=` wants min:max, for example `replay:\"range=-1:1\"` (got %q)", field, text)
        return false
    }

    lo := strings.trim_space(text[:colon])
    hi := strings.trim_space(text[colon + 1:])
    lo_text, lok := replay_bound_number(lo, pkg)
    hi_text, hok := replay_bound_number(hi, pkg)

    if !lok || !hok {
        error_at(
            loc,
            "%s: `range=` bounds are numbers or the names of package constants with a number value, optionally negated as in `-MAX_SPEED` (got %q)",
            field,
            text,
        )
        return false
    }

    rules.range_lo, rules.range_hi = lo, hi
    rules.lo_number, rules.hi_number = lo_text, hi_text

    if leaf.kind == .Float {
        lo_value, _ := strconv.parse_f64(lo_text)
        hi_value, _ := strconv.parse_f64(hi_text)

        if lo_value > hi_value {
            error_at(loc, "%s: `range=%s` has its minimum above its maximum", field, text)
            return false
        }

        limit := leaf.bits == 16 ? 65504.0 : leaf.bits == 32 ? 3.4028234663852886e38 : 1.7976931348623157e308

        if lo_value < -limit || hi_value > limit {
            error_at(loc, "%s: `range=%s` is outside the limits of %s", field, text, leaf.text)
            return false
        }

        return true
    }

    lo_value, lint := strconv.parse_i128(lo_text)
    hi_value, hint := strconv.parse_i128(hi_text)

    if !lint || !hint {
        error_at(loc, "%s: `range=` on an integer field needs two integers (got %q)", field, text)
        return false
    }

    if lo_value > hi_value {
        error_at(loc, "%s: `range=%s` has its minimum above its maximum", field, text)
        return false
    }

    type_lo, type_hi := replay_int_limits(leaf)

    if lo_value < type_lo || hi_value > type_hi {
        error_at(
            loc,
            "%s: `range=%s` is outside the limits of %s (%v to %v)",
            field,
            text,
            leaf.text,
            type_lo,
            type_hi,
        )
        return false
    }

    return true
}

@(private = "file")
replay_int_limits :: proc(t: ^Replay_Type) -> (lo, hi: i128) {
    bits := t.bits >= 128 ? 127 : t.bits

    if t.signed {
        return -(i128(1) << uint(bits - 1)), (i128(1) << uint(bits - 1)) - 1
    }

    if t.bits >= 128 {
        return 0, max(i128)
    }

    return 0, (i128(1) << uint(bits)) - 1
}

@(private = "file")
replay_kind_words :: proc(t: ^Replay_Type) -> string {
    switch t.kind {
    case .Int:
        return "an integer"
    case .Float:
        return "a float"
    case .Bool:
        return "a bool"
    case .Enum:
        return "an enum, which is checked for declared members"
    case .Bit_Set:
        return "a bit_set"
    case .Seat:
        return "an r.Seat, which is checked against SEATS"
    case .Seats:
        return "an r.Seats set, which is checked against SEATS"
    case .Struct:
        return "a struct, whose own fields carry rules"
    case .Array:
        return "an array"
    case .Pool:
        return "an r.Pool, whose element type's fields carry rules"
    case .Unsupported:
        return "a type the generator cannot check"
    }

    return "this type"
}

// ---- the model package -------------------------------------------------------

@(private = "file")
Replay_Root :: struct {
    type_name, validator: string,
    t:                    ^Replay_Type,
}

@(private = "file")
Replay_Invariant :: struct {
    name:   string,
    target: string, // World, Control or Action
    loc:    Loc,
}

@(private = "file")
Replay_Model :: struct {
    pkg:        ^Replay_Package,
    world:      ^Replay_Type,
    control:    ^Replay_Type,
    action:     ^Replay_Type,
    invariants: [dynamic]Replay_Invariant,
    generated:  [dynamic]string,
    kept:       [dynamic]string,
    uses_r:     bool,
    uses_enum:  bool,
    uses_bits:  bool,
}

@(private = "file")
replay_defines :: proc(m: ^Replay_Model, name: string) -> bool {
    return name in m.pkg.decls
}

@(private = "file")
replay_decl_loc :: proc(decl: Replay_Decl) -> Loc {
    return Loc{decl.source.path, decl.vd.pos.line}
}

// Is the declaration a procedure (a literal, or a procedure group)?
@(private = "file")
replay_is_proc :: proc(decl: Replay_Decl) -> bool {
    if decl.value == nil {
        return false
    }

    #partial switch _ in decl.value.derived {
    case ^ast.Proc_Lit, ^ast.Proc_Group:
        return true
    }

    return false
}

// The optional invariant hooks, by their fixed names: each is ANDed after the
// field checks of the validator for its type.
@(private = "file")
REPLAY_HOOKS := [3]Replay_Invariant {
    {name = "world_invariant", target = "World"},
    {name = "control_invariant", target = "Control"},
    {name = "action_invariant", target = "Action"},
}

@(private = "file")
replay_collect_invariants :: proc(m: ^Replay_Model) {
    for hook in REPLAY_HOOKS {
        decl, defined := m.pkg.decls[hook.name]

        if !defined {
            continue
        }

        loc := replay_decl_loc(decl)
        param, result := "", ""

        if decl.value != nil {
            if lit, ok := decl.value.derived.(^ast.Proc_Lit); ok && lit.type != nil {
                params := lit.type.params
                results := lit.type.results

                if params != nil && len(params.list) == 1 && len(params.list[0].names) <= 1 {
                    param = node_text(decl.source.src, params.list[0].type)
                }

                if results != nil && len(results.list) == 1 && len(results.list[0].names) <= 1 {
                    result = node_text(decl.source.src, results.list[0].type)
                }
            }
        }

        if param != hook.target || result != "bool" {
            error_at(
                loc,
                "%s must be a procedure taking one %s and returning bool, for example `%s :: proc(value: %s) -> bool`; the generated validator calls it after the field checks",
                hook.name,
                hook.target,
                hook.name,
                hook.target,
            )
            continue
        }

        append(&m.invariants, Replay_Invariant{hook.name, hook.target, loc})
    }
}

// Every field the validators reach, with the root name for messages. Reports
// unsupported types that carry no `unchecked` tag and `content` tags that are
// not on a World field.
@(private = "file")
replay_audit :: proc(t: ^Replay_Type, path: string, is_world_root: bool, top_loc: Loc, depth: int) {
    if depth > 48 {
        return
    }

    #partial switch t.kind {
    case .Unsupported:
        error_at(
            top_loc,
            "%s: the generated validator cannot check %s: %s. Tag the field `replay:\"unchecked\"` and state its rule in world_invariant, control_invariant or action_invariant if it needs one",
            path,
            t.text,
            t.why,
        )
    case .Array, .Pool:
        replay_audit(t.elem, fmt.tprintf("%s[…]", path), false, top_loc, depth + 1)
    case .Struct:
        for field in t.fields {
            loc := field.loc.path != "" ? field.loc : top_loc

            if field.rules.content && !is_world_root {
                error_at(
                    loc,
                    "%s.%s: `replay:\"content\"` belongs on a field of World, whose value is hashed for content identity",
                    path,
                    field.name,
                )
            }

            if field.rules.unchecked || field.rules.authority {
                continue
            }

            replay_audit(field.type, fmt.tprintf("%s.%s", path, field.name), false, loc, depth + 1)
        }
    }
}

// Does a value of this type need any generated check?
@(private = "file")
replay_needs_check :: proc(t: ^Replay_Type, rules: Replay_Rules, depth: int) -> bool {
    if depth > 48 || rules.unchecked || rules.authority {
        return false
    }

    switch t.kind {
    case .Int, .Float:
        return rules.has_range
    case .Bool, .Unsupported:
        return false
    case .Enum, .Bit_Set, .Seat, .Seats, .Pool:
        return true
    case .Array:
        return replay_needs_check(t.elem, rules, depth + 1)
    case .Struct:
        for field in t.fields {
            if replay_needs_check(field.type, field.rules, depth + 1) {
                return true
            }
        }
    }

    return false
}

// ---- emission ----------------------------------------------------------------

@(private = "file")
Replay_Stmt :: struct {
    head: string, // `if …` or `for …`; empty for a simple statement
    line: string, // a simple statement
    body: [dynamic]Replay_Stmt,
}

@(private = "file")
replay_fail :: proc(cond: string) -> Replay_Stmt {
    s := Replay_Stmt {
        head = fmt.tprintf("if %s", cond),
    }
    append(&s.body, Replay_Stmt{line = "return false"})
    return s
}

@(private = "file")
replay_loop_name :: proc(depth: int) -> string {
    return depth == 0 ? "item" : fmt.tprintf("item%d", depth + 1)
}

// The checks for one value at `access`.
@(private = "file")
replay_emit_checks :: proc(
    m: ^Replay_Model,
    out: ^[dynamic]Replay_Stmt,
    t: ^Replay_Type,
    rules: Replay_Rules,
    access: string,
    loops: int,
    depth: int,
) {
    if depth > 48 || rules.unchecked || rules.authority {
        return
    }

    switch t.kind {
    case .Int:
        if !rules.has_range {
            return
        }

        type_lo, type_hi := replay_int_limits(t)
        lo_value, _ := strconv.parse_i128(rules.lo_number)
        hi_value, _ := strconv.parse_i128(rules.hi_number)
        parts := make([dynamic]string, context.temp_allocator)

        if lo_value > type_lo {
            append(&parts, fmt.tprintf("%s < %s", access, rules.range_lo))
        }

        if hi_value < type_hi {
            append(&parts, fmt.tprintf("%s > %s", access, rules.range_hi))
        }

        if len(parts) > 0 {
            append(out, replay_fail(strings.join(parts[:], " || ", context.temp_allocator)))
        }
    case .Float:
        if rules.has_range {
            append(
                out,
                replay_fail(fmt.tprintf("!(%s >= %s && %s <= %s)", access, rules.range_lo, access, rules.range_hi)),
            )
        }
    case .Bool, .Unsupported:
    case .Enum:
        m.uses_enum = true
        append(out, replay_fail(fmt.tprintf("!enum_member(%s)", access)))
    case .Bit_Set:
        m.uses_bits = true
        append(out, replay_fail(fmt.tprintf("!bits_known(%s)", access)))
    case .Seat:
        m.uses_r = true
        append(
            out,
            replay_fail(fmt.tprintf("%s != r.NO_SEAT && (%s < 0 || int(%s) >= SEATS)", access, access, access)),
        )
    case .Seats:
        m.uses_r = true
        append(out, replay_fail(fmt.tprintf("%s - r.seats_below(SEATS) != {{}}", access)))
    case .Array:
        if !replay_needs_check(t.elem, rules, depth + 1) {
            return
        }

        name := replay_loop_name(loops)
        loop := Replay_Stmt {
            head = fmt.tprintf("for %s in %s", name, access),
        }
        replay_emit_checks(m, &loop.body, t.elem, rules, name, loops + 1, depth + 1)
        append(out, loop)
    case .Pool:
        m.uses_r = true
        append(out, replay_fail(fmt.tprintf("!r.pool_valid(%s)", access)))

        if !replay_needs_check(t.elem, {}, depth + 1) {
            return
        }

        name := replay_loop_name(loops)
        slot := loops == 0 ? "slot" : fmt.tprintf("slot%d", loops + 1)
        loop := Replay_Stmt {
            head = fmt.tprintf("for %s, %s in %s.values", name, slot, access),
        }
        skip := Replay_Stmt {
            head = fmt.tprintf("if !%s.alive[%s]", access, slot),
        }
        append(&skip.body, Replay_Stmt{line = "continue"})
        append(&loop.body, skip)
        replay_emit_checks(m, &loop.body, t.elem, {}, name, loops + 1, depth + 1)
        append(out, loop)
    case .Struct:
        for field in t.fields {
            replay_emit_checks(
                m,
                out,
                field.type,
                field.rules,
                fmt.tprintf("%s.%s", access, field.name),
                loops,
                depth + 1,
            )
        }
    }
}

@(private = "file")
replay_render :: proc(b: ^strings.Builder, stmts: []Replay_Stmt, indent: int) {
    for s, i in stmts {
        block := s.head != ""

        if i > 0 && (block || stmts[i - 1].head != "") {
            strings.write_byte(b, '\n')
        }

        for _ in 0 ..< indent {
            strings.write_string(b, "    ")
        }

        if !block {
            strings.write_string(b, s.line)
            strings.write_byte(b, '\n')
            continue
        }

        strings.write_string(b, s.head)
        strings.write_string(b, " {\n")
        replay_render(b, s.body[:], indent + 1)

        for _ in 0 ..< indent {
            strings.write_string(b, "    ")
        }

        strings.write_string(b, "}\n")
    }
}

@(private = "file")
replay_emit_validator :: proc(
    m: ^Replay_Model,
    b: ^strings.Builder,
    name, type_name: string,
    t: ^Replay_Type,
    comment: string,
) {
    stmts := make([dynamic]Replay_Stmt, context.temp_allocator)
    replay_emit_checks(m, &stmts, t, {}, "value", 0, 0)

    last := "return true"

    for inv in m.invariants {
        if inv.target == type_name {
            last = fmt.tprintf("return %s(value)", inv.name)
        }
    }

    append(&stmts, Replay_Stmt{line = last})
    fmt.sbprintf(b, "\n%s%s :: proc(value: %s) -> bool {{\n", comment, name, type_name)
    replay_render(b, stmts[:], 1)
    strings.write_string(b, "}\n")
}

// ---- content identity --------------------------------------------------------

// The canonical text of a type's layout: field names, scalar kinds and widths,
// enum members and array lengths as written. It seeds the content digest.
@(private = "file")
replay_layout :: proc(b: ^strings.Builder, t: ^Replay_Type, depth: int) {
    if depth > 48 {
        strings.write_string(b, "…")
        return
    }

    switch t.kind {
    case .Int:
        fmt.sbprintf(b, "%s%d", t.signed ? "i" : "u", t.bits)
    case .Float:
        fmt.sbprintf(b, "f%d", t.bits)
    case .Bool:
        fmt.sbprintf(b, "b%d", t.bits)
    case .Enum:
        fmt.sbprintf(b, "enum%d{{", t.bits)

        for member, i in t.members {
            if i > 0 {
                strings.write_byte(b, ',')
            }

            strings.write_string(b, member)
        }

        strings.write_byte(b, '}')
    case .Bit_Set:
        fmt.sbprintf(b, "bits%d(%s)", t.bits, t.text)
    case .Seat:
        strings.write_string(b, "seat")
    case .Seats:
        strings.write_string(b, "seats")
    case .Array:
        fmt.sbprintf(b, "[%s]", t.count)
        replay_layout(b, t.elem, depth + 1)
    case .Pool:
        fmt.sbprintf(b, "pool[%s]", t.count)
        replay_layout(b, t.elem, depth + 1)
    case .Struct:
        strings.write_byte(b, '{')

        for field, i in t.fields {
            if i > 0 {
                strings.write_byte(b, ',')
            }

            strings.write_string(b, field.name)
            strings.write_byte(b, ':')
            replay_layout(b, field.type, depth + 1)
        }

        strings.write_byte(b, '}')
    case .Unsupported:
        fmt.sbprintf(b, "?(%s)", t.text)
    }
}

// Append the encoder for one content value. Returns false (after reporting)
// when the value has no fixed byte encoding.
@(private = "file")
replay_emit_content :: proc(
    out: ^[dynamic]Replay_Stmt,
    t: ^Replay_Type,
    access, path: string,
    loc: Loc,
    loops, depth: int,
) -> bool {
    if depth > 48 {
        return false
    }

    put :: proc(out: ^[dynamic]Replay_Stmt, value: string, bytes: int) {
        append(out, Replay_Stmt{line = fmt.tprintf("content_put(bytes[:], &at, %s, %d)", value, bytes)})
    }

    switch t.kind {
    case .Int:
        if t.bits > 64 {
            break
        }

        put(out, fmt.tprintf("u64(%s)", access), t.bits / 8)
        return true
    case .Float:
        switch t.bits {
        case 16:
            put(out, fmt.tprintf("u64(transmute(u16)%s)", access), 2)
        case 32:
            put(out, fmt.tprintf("u64(transmute(u32)%s)", access), 4)
        case:
            put(out, fmt.tprintf("transmute(u64)%s", access), 8)
        }

        return true
    case .Bool:
        put(out, fmt.tprintf("u64(%s)", access), t.bits / 8)
        return true
    case .Enum:
        if t.bits == 0 {
            error_at(
                loc,
                "%s: content identity encodes enums at their backing width; give %s an explicit backing type such as `enum u8`",
                path,
                t.text,
            )
            return false
        }

        put(out, fmt.tprintf("u64(%s)", access), t.bits / 8)
        return true
    case .Seat:
        put(out, fmt.tprintf("u64(%s)", access), 1)
        return true
    case .Seats, .Bit_Set:
        if t.bits == 0 || t.bits > 64 {
            error_at(
                loc,
                "%s: content identity encodes a bit_set at its backing width; give %s an explicit backing integer of at most 64 bits",
                path,
                t.text,
            )
            return false
        }

        put(out, fmt.tprintf("u64(transmute(u%d)%s)", t.bits, access), t.bits / 8)
        return true
    case .Array:
        name := replay_loop_name(loops)
        loop := Replay_Stmt {
            head = fmt.tprintf("for %s in %s", name, access),
        }

        if !replay_emit_content(&loop.body, t.elem, name, fmt.tprintf("%s[…]", path), loc, loops + 1, depth + 1) {
            return false
        }

        append(out, loop)
        return true
    case .Struct:
        for field in t.fields {
            field_path := fmt.tprintf("%s.%s", path, field.name)

            if !replay_emit_content(
                out,
                field.type,
                fmt.tprintf("%s.%s", access, field.name),
                field_path,
                field.loc.path != "" ? field.loc : loc,
                loops,
                depth + 1,
            ) {
                return false
            }
        }

        return true
    case .Pool, .Unsupported:
    }

    error_at(
        loc,
        "%s: content identity needs a fixed byte encoding, which %s does not have; tag plain rule values (integers, floats, bools, enums, bit_sets, arrays and structs of them)",
        path,
        t.text,
    )
    return false
}

// ---- the generated file ------------------------------------------------------

// Build the generated file for one marked package. Reports every problem with
// its file and line; returns ok = false when anything was reported.
replay_model_text :: proc(dir: string) -> (text: string, ok: bool) {
    errors_before := had_error
    had_error = false
    defer had_error = had_error || errors_before

    pkg := replay_load_package(dir)

    if pkg.misplaced {
        return "", false
    }

    if !pkg.marked {
        return "", true
    }

    m := Replay_Model {
        pkg = pkg,
    }

    scope := Replay_Scope {
        pkg = pkg,
    }

    // The model names.
    required := [?]string{"World", "Control", "Action", "Event", "SEATS"}

    for name in required {
        if !replay_defines(&m, name) {
            error_at(
                pkg.marker,
                "the %s package %s declares no %s; a Replay model package declares World, Control, Action, Event, SEATS, step (or step_view) and action",
                REPLAY_MODEL_MARKER,
                pkg.name,
                name,
            )
        }
    }

    if !replay_defines(&m, "step") && !replay_defines(&m, "step_view") {
        error_at(
            pkg.marker,
            "the %s package %s declares neither step nor step_view; the model needs one of them",
            REPLAY_MODEL_MARKER,
            pkg.name,
        )
    }

    if had_error {
        return "", false
    }

    world_decl := pkg.decls["World"]
    scope.source = world_decl.source
    m.world = replay_resolve_named(pkg, "World", "World", nil, scope, 0)
    m.control = replay_resolve_named(pkg, "Control", "Control", nil, scope, 0)
    m.action = replay_resolve_named(pkg, "Action", "Action", nil, scope, 0)

    roots := [3]Replay_Root {
        {"World", "state_valid", m.world},
        {"Control", "control_valid", m.control},
        {"Action", "action_valid", m.action},
    }

    for root in roots {
        decl := pkg.decls[root.type_name]
        replay_audit(root.t, root.type_name, root.type_name == "World", replay_decl_loc(decl), 0)
    }

    replay_collect_invariants(&m)

    // Which names this file generates and which the package keeps.
    generate := make(map[string]bool, context.temp_allocator)
    candidates := [?]string {
        "Model",
        "Net_Event",
        "model_callbacks",
        "model",
        "control_valid",
        "action_valid",
        "state_valid",
        "hold",
        "content",
    }
    content_fields := make([dynamic]Replay_Field, context.temp_allocator)

    if m.world.kind == .Struct {
        for field in m.world.fields {
            if field.rules.content {
                append(&content_fields, field)
            }
        }
    }

    for name in candidates {
        if name == "content" && len(content_fields) == 0 {
            if replay_defines(&m, name) {
                append(&m.kept, name)
            }

            continue
        }

        if replay_defines(&m, name) {
            append(&m.kept, name)
        } else {
            generate[name] = true
            append(&m.generated, name)
        }
    }

    // A rule the package would lose because it writes the validator itself.
    for pair in roots {
        if generate[pair.validator] {
            continue
        }

        decl := pkg.decls[pair.validator]

        for inv in m.invariants {
            if inv.target == pair.type_name {
                error_at(
                    inv.loc,
                    "%s checks %s, but the package writes %s itself (%s:%d), so it would never run; call it from %s or delete %s to generate it",
                    inv.name,
                    pair.type_name,
                    pair.validator,
                    decl.source.path,
                    decl.vd.pos.line,
                    pair.validator,
                    pair.validator,
                )
            }
        }

        replay_report_unused_ranges(pair.t, pair.type_name, pair.validator, decl, 0)
    }

    if had_error {
        return "", false
    }

    // Emission.
    body := strings.builder_make()
    uses_net := generate["Model"] || generate["Net_Event"]
    uses_schema := generate["content"]

    if generate["Model"] {
        strings.write_string(&body, "\nModel :: net.Model(World, Control, Action, Event, SEATS)\n")
    }

    if generate["Net_Event"] {
        if !generate["Model"] {
            strings.write_byte(&body, '\n')
        }

        strings.write_string(&body, "Net_Event :: net.Net_Event(Event)\n")
    }

    if generate["model_callbacks"] {
        strings.write_string(&body, "\n// The model with every callback the package defines, before any policy\n")
        strings.write_string(&body, "// setting. A package that writes its own model() starts from this table.\n")
        strings.write_string(&body, "model_callbacks :: proc() -> Model {\n    return {\n")

        for callback in REPLAY_CALLBACKS {
            if replay_defines(&m, callback) || generate[callback] {
                fmt.sbprintf(&body, "        %s = %s,\n", callback, callback)
            }
        }

        strings.write_string(&body, "    }\n}\n")
    }

    if generate["model"] {
        strings.write_string(&body, "\nmodel :: proc() -> Model {\n    return model_callbacks()\n}\n")
    }

    if generate["control_valid"] {
        replay_emit_validator(&m, &body, "control_valid", "Control", m.control, "")
    }

    if generate["action_valid"] {
        replay_emit_validator(&m, &body, "action_valid", "Action", m.action, "")
    }

    if generate["state_valid"] {
        replay_emit_validator(&m, &body, "state_valid", "World", m.world, "")
    }

    if generate["hold"] {
        strings.write_string(&body, "\n// A missing control repeats the last one received.\n")
        strings.write_string(&body, "hold :: proc(value: Control) -> Control {\n    return value\n}\n")
    }

    if generate["content"] {
        seed_text := strings.builder_make(context.temp_allocator)
        fmt.sbprintf(&seed_text, "odin_godot replay content 1\x00%s\x00", pkg.name)
        replay_layout(&seed_text, m.world, 0)
        names := make([dynamic]string, context.temp_allocator)
        sizes := make([dynamic]string, context.temp_allocator)
        stmts := make([dynamic]Replay_Stmt, context.temp_allocator)

        for field in content_fields {
            fmt.sbprintf(&seed_text, "\x00%s:", field.name)
            replay_layout(&seed_text, field.type, 0)
            append(&names, field.name)
            append(&sizes, fmt.tprintf("size_of(world.%s)", field.name))
            replay_emit_content(
                &stmts,
                field.type,
                fmt.tprintf("world.%s", field.name),
                fmt.tprintf("World.%s", field.name),
                field.loc,
                0,
                0,
            )
        }

        seed := hash.fnv64a(transmute([]byte)strings.to_string(seed_text))
        append(&stmts, Replay_Stmt{line = fmt.tprintf("return schema.digest(bytes[:at], 0x%016x)", seed)})
        fmt.sbprintf(
            &body,
            "\n// Content identity: a digest of the World fields tagged replay:\"content\" (%s).\n",
            strings.join(names[:], ", ", context.temp_allocator),
        )
        strings.write_string(&body, "// Each field is encoded depth-first in declaration order: integers, enums and\n")
        strings.write_string(&body, "// bit_sets little-endian at their declared width, floats as their IEEE bits,\n")
        strings.write_string(&body, "// bools as one byte and arrays element by element. The seed is a hash of the\n")
        strings.write_string(&body, "// package name and the World and content layouts.\n")
        fmt.sbprintf(
            &body,
            "content :: proc(world: World) -> u64 {{\n    bytes: [%s]u8\n    at := 0\n",
            strings.join(sizes[:], " + ", context.temp_allocator),
        )
        replay_render(&body, stmts[:], 1)
        strings.write_string(&body, "}\n")
    }

    if had_error {
        return "", false
    }

    if m.uses_enum {
        strings.write_string(&body, "\n@(private = \"file\")\nenum_member :: proc(value: $T) -> bool {\n")
        strings.write_string(
            &body,
            "    for member in T {\n        if value == member {\n            return true\n        }\n    }\n\n",
        )
        strings.write_string(&body, "    return false\n}\n")
    }

    if m.uses_bits {
        strings.write_string(&body, "\n@(private = \"file\")\nbits_known :: proc(value: $T) -> bool {\n")
        strings.write_string(&body, "    return value - ~T{} == {}\n}\n")
    }

    if generate["content"] {
        strings.write_string(
            &body,
            "\n@(private = \"file\")\ncontent_put :: proc(bytes: []u8, at: ^int, value: u64, width: int) {\n",
        )
        strings.write_string(
            &body,
            "    for i in 0 ..< width {\n        bytes[at^ + i] = u8(value >> uint(8 * i))\n    }\n\n",
        )
        strings.write_string(&body, "    at^ += width\n}\n")
    }

    // The header and the imports the body needs.
    out := strings.builder_make()
    fmt.sbprintf(&out, "// Code generated by scriptgen from the Replay model package %s. DO NOT EDIT.\n", pkg.name)
    strings.write_string(&out, "//\n")
    strings.write_string(&out, "// The script build rewrites this file from the package's declarations: World,\n")
    strings.write_string(&out, "// Control, Action, Event, SEATS, the procedures it defines (including\n")
    strings.write_string(&out, "// world_invariant, control_invariant and action_invariant) and its replay:\"…\"\n")
    strings.write_string(&out, "// field tags. `scriptgen -replay-model <package directory>` rewrites it alone.\n")
    strings.write_string(&out, "//\n")
    replay_write_names(&out, "// Generated here: ", m.generated[:])
    replay_write_names(&out, "// Written in the package and kept: ", m.kept[:])
    fmt.sbprintf(&out, "package %s\n", pkg.name)

    imports := make([dynamic]string, context.temp_allocator)

    if m.uses_r {
        append(&imports, "import r \"godot:replay\"")
    }

    if uses_net {
        append(&imports, "import net \"godot:replay/net\"")
    }

    if uses_schema {
        append(&imports, "import schema \"godot:replay/schema\"")
    }

    if len(imports) > 0 {
        strings.write_byte(&out, '\n')

        for line in imports {
            strings.write_string(&out, line)
            strings.write_byte(&out, '\n')
        }
    }

    aliases := [?]string{"r", "net", "schema"}

    for alias in aliases {
        if alias in pkg.decls {
            for line in imports {
                if strings.contains(line, fmt.tprintf("import %s ", alias)) {
                    decl := pkg.decls[alias]
                    error_at(
                        replay_decl_loc(decl),
                        "the package declares %s, the name the generated file imports a Replay package under; rename the declaration",
                        alias,
                    )
                }
            }
        }
    }

    strings.write_string(&out, strings.to_string(body))
    return strings.to_string(out), !had_error
}

@(private = "file")
replay_write_names :: proc(b: ^strings.Builder, lead: string, names: []string) {
    words := len(names) == 0 ? "none" : strings.join(names, ", ", context.temp_allocator)
    line := strings.concatenate({lead, words, "."}, context.temp_allocator)

    // Wrap at 80 columns, continuing with the comment marker.
    current := strings.builder_make(context.temp_allocator)

    for word, i in strings.split(line, " ", context.temp_allocator) {
        if i > 0 && strings.builder_len(current) + 1 + len(word) > 80 {
            strings.write_string(b, strings.to_string(current))
            strings.write_byte(b, '\n')
            strings.builder_reset(&current)
            strings.write_string(&current, "//")
        }

        if i > 0 {
            strings.write_byte(&current, ' ')
        }

        strings.write_string(&current, word)
    }

    strings.write_string(b, strings.to_string(current))
    strings.write_byte(b, '\n')
}

// A range tag the package's own validator would not apply.
@(private = "file")
replay_report_unused_ranges :: proc(t: ^Replay_Type, path, validator: string, decl: Replay_Decl, depth: int) {
    if depth > 48 {
        return
    }

    #partial switch t.kind {
    case .Array, .Pool:
        replay_report_unused_ranges(t.elem, path, validator, decl, depth + 1)
    case .Struct:
        for field in t.fields {
            field_path := fmt.tprintf("%s.%s", path, field.name)

            if field.rules.has_range {
                error_at(
                    field.loc,
                    "%s has `replay:\"range=%s:%s\"`, but the package writes %s itself (%s:%d), which ignores the tag; delete %s to generate it or remove the tag",
                    field_path,
                    field.rules.range_lo,
                    field.rules.range_hi,
                    validator,
                    decl.source.path,
                    decl.vd.pos.line,
                    validator,
                )
            }

            replay_report_unused_ranges(field.type, field_path, validator, decl, depth + 1)
        }
    }
}

// ---- writing -----------------------------------------------------------------

// The output for one package directory: the generated text when the package is
// marked, otherwise "" (a generated file left from an earlier marker goes).
replay_model_output :: proc(dir: string) -> (Replay_Model_Output, bool) {
    text, ok := replay_model_text(dir)
    path := strings.concatenate({norm_path(dir), "/", REPLAY_MODEL_GEN_NAME})
    return {dir = norm_path(dir), path = path, text = text}, ok
}

// Write an output when it differs from the file on disk; remove a file that is
// no longer generated. Returns false when the disk cannot be updated.
replay_model_write :: proc(out: Replay_Model_Output) -> bool {
    existing, rerr := os.read_entire_file_from_path(out.path, context.temp_allocator)
    present := rerr == nil

    if out.text == "" {
        if present {
            if err := os.remove(out.path); err != nil {
                errorf("cannot remove the stale %s", out.path)
                return false
            }

            fmt.printfln("scriptgen: removed %s (the package has no %s marker)", out.path, REPLAY_MODEL_MARKER)
        }

        return true
    }

    if present && string(existing) == out.text {
        return true
    }

    staged := fmt.tprintf("%s.%d.tmp", out.path, os.get_pid())

    if err := os.write_entire_file(staged, transmute([]byte)out.text); err != nil {
        errorf("cannot write %s", staged)
        return false
    }

    if err := os.rename(staged, out.path); err != nil {
        _ = os.remove(staged)
        errorf("cannot replace %s", out.path)
        return false
    }

    fmt.printfln("scriptgen: wrote %s (Replay model)", out.path)
    return true
}

// Is the file on disk what the declarations generate?
replay_model_current :: proc(out: Replay_Model_Output) -> bool {
    existing, rerr := os.read_entire_file_from_path(out.path, context.temp_allocator)

    if out.text == "" {
        return rerr != nil
    }

    return rerr == nil && string(existing) == out.text
}

// The model packages the module's shared imports reach, in a stable order.
replay_models_for_shared :: proc(dirs: map[string]bool) -> [dynamic]Replay_Model_Output {
    sorted := make([dynamic]string, context.temp_allocator)

    for dir in dirs {
        append(&sorted, dir)
    }

    slice.sort(sorted[:])
    outputs := make([dynamic]Replay_Model_Output)

    for dir in sorted {
        out, _ := replay_model_output(dir)
        append(&outputs, out)
    }

    return outputs
}

// `scriptgen -replay-model [-check] <dir>...`: generate (or check) packages
// directly, outside a module build.
replay_model_main :: proc(dirs: []string, check: bool) -> int {
    stale := 0

    for dir in dirs {
        absolute, aerr := os.get_absolute_path(dir, context.allocator)

        if aerr != nil {
            errorf("cannot resolve %q", dir)
            continue
        }

        pkg := replay_load_package(absolute)

        if !pkg.readable {
            errorf("%s is not a readable package directory", absolute)
            continue
        }

        if !pkg.marked {
            errorf("%s has no %s marker at the top of any file", absolute, REPLAY_MODEL_MARKER)
            continue
        }

        out, ok := replay_model_output(absolute)

        if !ok {
            continue
        }

        if check {
            if !replay_model_current(out) {
                fmt.eprintfln(
                    "scriptgen: error: %s is stale; regenerate it with the script build or `scriptgen -replay-model %s`",
                    out.path,
                    absolute,
                )
                stale += 1
            }

            continue
        }

        replay_model_write(out)
    }

    if had_error {
        return 1
    }

    return stale > 0 ? 1 : 0
}
