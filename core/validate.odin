#+build darwin, linux, windows
package core

import "godot:gdext"
import "godot:godot"

import "diag"
import source_info "editor_source"

import "base:runtime"
import "core:fmt"

// ----------------------------------------------------------------------------
// `_validate` — REAL Odin compiler diagnostics surfaced as editor squiggles.
//
// The editor calls `OdinLanguage._validate(script, path, ...)` as the user types
// (debounced). We type/parse-check the script's PACKAGE with the real `odin` compiler and
// return `{ valid: bool, errors: [ { line, column, message } ] }`. A broken script then
// shows a red squiggle + an Errors-panel entry instead of silently compiling to nothing.
//
// Why the whole package (not the single file): a `.odin` file is not a standalone compile
// unit — its package needs the sibling scripts, the scriptgen `*.gen.odin`, and the `godot`
// collection. So we type-check the package DIRECTORY.
//
// LIVE buffer overlay: `script` (args[0]) is the possibly-UNSAVED editor text. To validate
// what the user is typing we copy the package dir to a temp overlay, overwrite the edited
// file with `script`, run `odin check` there, and map errors back by file basename. The
// actual overlay+check+parse pipeline lives in the `diag` sub-package (so it is unit-
// testable headless — the `_validate` virtual itself is engine-dispatched and NOT callable
// from GDScript; see tests/validate/).
//
// Robustness: ANY failure returns `{ valid: true, errors: [] }` — a dev-experience feature
// must NEVER break the editor. v1 spawns one `odin check` per (debounced) validate call;
// an ols-backed incremental check is a later autocomplete-phase improvement.
// ----------------------------------------------------------------------------

// The odin_collection_root / resolve_odin_bin resolvers this file used to own now live in
// core/resolve.odin (shared with complete/lookup/reload/export_plugin).

// One-time guard so the "odin not found" warning isn't spammed on every keystroke.
@(private = "file")
warned_no_odin: bool

// validate_pump_main_thread — deliver ASYNC results to the editor's red-line UI.
//
// The editor only calls `_validate` when the TEXT CHANGES, but our diagnostics are computed
// on a background worker (core/diag/async.odin). A result that lands after the user's LAST
// edit would sit in the cache forever — the exact moment they stop typing and look for the
// squiggle is the moment nothing re-asks us. So when a fresh result lands, this pump (called
// once per editor frame from lv_frame) emits `text_changed` on the current script editor's
// underlying CodeEdit — a signal-only nudge (no text mutation, no undo step, no dirty
// marker: the editor's unsaved state keys off the text VERSION, which doesn't move). That
// restarts the editor's own validate debounce; the follow-up `_validate` cache-hits the
// fresh result and the red line + Errors panel light up. Converges: a cache hit never kicks
// a new worker, so poke -> revalidate -> (hit) -> no new fresh flag -> no loop.
@(private)
validate_pump_main_thread :: proc() {
    if !diag.take_fresh(&diag.g_validate) {
        return
    }

    ei := godot.singleton_editor_interface()

    if ei == nil {
        return
    }

    se := godot.editor_interface_get_script_editor(ei)

    if se == nil {
        return
    }

    current := godot.script_editor_get_current_editor(se)

    if current == nil {
        return // no script open — the cache still serves the next natural _validate
    }

    code_edit := godot.script_editor_base_get_base_editor(current)

    if code_edit == nil {
        return
    }

    godot.emit(cast(godot.Object)code_edit, "text_changed")
}

@(private = "file")
vd_set_int :: proc(d: ^godot.Dictionary, key: cstring, value: i64) {
    k := godot.new_string_cstring(key)
    kv := godot.variant_from_string(&k)
    iv := godot.Int(value)
    vv := godot.variant_from_int(&iv)
    godot.dictionary_set(d, kv, vv)
}

@(private = "file")
vd_set_str :: proc(d: ^godot.Dictionary, key: cstring, value: string) {
    k := godot.new_string_cstring(key)
    kv := godot.variant_from_string(&k)
    s := godot.new_string_odin(value)
    sv := godot.variant_from_string(&s)
    godot.dictionary_set(d, kv, sv)
}

@(private = "file")
vd_set_bool :: proc(d: ^godot.Dictionary, key: cstring, value: bool) {
    k := godot.new_string_cstring(key)
    kv := godot.variant_from_string(&k)
    b := value
    bv := godot.variant_from_bool(&b)
    godot.dictionary_set(d, kv, bv)
}

@(private = "file")
vd_set_arr :: proc(d: ^godot.Dictionary, key: cstring, value: ^godot.Array) {
    k := godot.new_string_cstring(key)
    kv := godot.variant_from_string(&k)
    av := godot.variant_from_array(value)
    godot.dictionary_set(d, kv, av)
}

// `_validate(script, path, validate_functions, validate_errors, validate_warnings,
//  validate_safe_lines) -> Dictionary`. args[0]=script(String), args[1]=path(String).
lv_validate :: proc "c" (instance: gdext.ExtensionClassInstancePtr, args: [^]gdext.TypePtr, ret: gdext.TypePtr) {
    context = gdext.godot_context()
    context.allocator = runtime.heap_allocator()

    result := godot.new_dictionary_default()
    errors := godot.new_array_default()

    script := (cast(^godot.String)args[0])^
    path := (cast(^godot.String)args[1])^

    source := string_to_odin(script)
    defer delete(source)

    // Globalize the (possibly res://) path to an absolute filesystem path.
    global := godot.project_settings_globalize_path(godot.singleton_project_settings(), path)
    abs_path := string_to_odin(global)
    defer delete(abs_path)

    n := 0
    if abs_path != "" {
        // Only parse the live buffer. Do not launch an external compiler
        // while the user is editing.
        ds := diag.parse_syntax(source, abs_path, context.allocator)

        defer {
            for d in ds {
                delete(d.message)
            }
            delete(ds)
        }

        source_path := string_to_odin(path)
        defer delete(source_path)

        diag.clamp_all(ds[:], source)

        for d in ds {
            ed := godot.new_dictionary_default()
            vd_set_int(&ed, "line", i64(d.line))
            vd_set_int(&ed, "column", i64(d.column))
            vd_set_str(&ed, "message", d.message)
            vd_set_str(&ed, "path", source_path)

            ev := godot.variant_from_dictionary(&ed)
            godot.array_push_back(&errors, ev)
            n += 1
        }
    }

    vd_set_bool(&result, "valid", n == 0)
    vd_set_arr(&result, "errors", &errors)
    // Godot consumes name:line entries for its method outline and navigation.
    // This uses the live source even when no external compiler is available.
    info := source_info.inspect(source, context.temp_allocator)
    functions := godot.new_packed_string_array()

    for fn in info.functions {
        name := source_info.outline_name(info, fn)
        entry := godot.new_string_odin(fmt.tprintf("%s:%d", name, fn.line))
        godot.packed_string_array_append(&functions, entry)
        godot.free_string(entry)
    }

    key := godot.new_string_cstring("functions")
    kv := godot.variant_from_string(&key)
    fv := godot.variant_from_packed_string_array(&functions)
    godot.dictionary_set(&result, kv, fv)
    godot.variant_destroy(&kv)
    godot.variant_destroy(&fv)
    godot.free_string(key)
    godot.free_packed_string_array(functions)
    (cast(^godot.Dictionary)ret)^ = result
}
