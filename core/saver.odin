#+build darwin, linux, windows
package core

import "godot:gdext"
import "godot:godot"
import "core:fmt"
import "core:os"
import "core:strings"

// ----------------------------------------------------------------------------
// OdinResourceFormatSaver — lets the editor SAVE a `.odin` script (Ctrl+S, and the
// Create-Script wizard). Extends `ResourceFormatSaver`.
//
// Without a saver, ResourceSaver.save() has no handler for our `.odin` script resource
// and returns ERR_FILE_UNRECOGNIZED — i.e. "failed to save script to the filesystem".
// We write the script's current source text to disk: read it via Script.get_source_code()
// (which routes to OdinScript._get_source_code — always a valid String, even for a
// freshly-created/empty script), globalize the res:// path to an OS path, and write it.
// Scoped to `.odin` via _get_recognized_extensions, so it is only chosen for our scripts.
//
// Mirrors miniml_godot's MMLSaver. The loader (core/loader.odin) handles READ; this is WRITE.
// ----------------------------------------------------------------------------

@(private = "file")
odin_saver_class_name: godot.String_Name

@(private = "file")
saver_virtuals: [dynamic]Virtual_Entry

@(private = "file")
odin_saver_object: gdext.ObjectPtr

OdinResourceFormatSaver :: struct {
    object: gdext.ObjectPtr,
}

@(private = "file")
odin_saver_binding_callbacks := gdext.InstanceBindingCallbacks {
    create    = nil,
    free      = nil,
    reference = nil,
}

@(private = "file")
saver_create_instance :: proc "c" (class_user_data: rawptr) -> gdext.ObjectPtr {
    context = gdext.godot_context()
    object := gdext.classdb_construct_object(godot.resource_format_saver_name_ref())
    self := new(OdinResourceFormatSaver)
    self.object = object
    gdext.object_set_instance(object, &odin_saver_class_name, self)
    gdext.object_set_instance_binding(object, gdext.library, self, &odin_saver_binding_callbacks)
    return object
}

@(private = "file")
saver_free_instance :: proc "c" (class_user_data: rawptr, instance: gdext.ExtensionClassInstancePtr) {
    context = gdext.godot_context()

    if instance == nil {
        return
    }

    free(cast(^OdinResourceFormatSaver)instance)
}

@(private = "file")
saver_get_virtual_call_data :: proc "c" (class_user_data: rawptr, name: gdext.StringNamePtr) -> rawptr {
    context = gdext.godot_context()
    return lookup_virtual(saver_virtuals[:], name)
}

// ---- virtuals ----

// True iff `resource` is actually an OdinScript. The extension scoping is NOT enough on its
// own: if the user saves a *scene* (or any resource) to a `.odin` path, ResourceSaver still
// consults us, and saving a non-Script here means calling Script.get_source_code() on a
// non-Script object — which crashes the editor. is_class is a plain Object method, safe to
// call on any resource.
@(private = "file")
resource_is_odin_script :: proc(resource: gdext.ObjectPtr) -> bool {
    if resource == nil {
        return false
    }

    name := godot.new_string_name_cstring("OdinScript", true)
    return bool(godot.object_is_class(cast(godot.Object)resource, name))
}

// `_recognize(resource) -> bool`: only ACTUAL Odin scripts. Returning false for e.g. a scene
// saved to a `.odin` path makes that save fail gracefully instead of crashing in sv_save.
@(private = "file")
sv_recognize :: proc "c" (instance: gdext.ExtensionClassInstancePtr, args: [^]gdext.TypePtr, ret: gdext.TypePtr) {
    context = gdext.godot_context()
    resource := (cast(^gdext.ObjectPtr)args[0])^
    ret_bool(ret, resource_is_odin_script(resource))
}

@(private = "file")
sv_recognize_path :: proc "c" (instance: gdext.ExtensionClassInstancePtr, args: [^]gdext.TypePtr, ret: gdext.TypePtr) {
    context = gdext.godot_context()
    path := (cast(^godot.String)args[1])^
    odin_path := string_to_odin(path)
    defer delete(odin_path)
    ret_bool(ret, strings.has_suffix(odin_path, ".odin"))
}

// `_get_recognized_extensions(resource) -> PackedStringArray`: MUST be scoped to the
// resource. ResourceSaver::get_recognized_extensions does NOT gate on _recognize — it
// concatenates every saver's list, and the editor builds the Save Scene dialog's filters
// AND its default filename from it (front saver first). Returning ["odin"] unconditionally
// put "*.odin" first in that dialog for a PackedScene, defaulting new scenes to
// "node_2d.odin" — which no saver accepts, so the editor errored with "Requested file
// format unknown: odin". The engine's own savers are resource-scoped the same way
// (ResourceFormatSaverText: "tscn" for PackedScene, else "tres").
@(private = "file")
sv_get_recognized_extensions :: proc "c" (
    instance: gdext.ExtensionClassInstancePtr,
    args: [^]gdext.TypePtr,
    ret: gdext.TypePtr,
) {
    context = gdext.godot_context()
    resource := (cast(^gdext.ObjectPtr)args[0])^

    if resource_is_odin_script(resource) {
        ret_psa(ret, make_psa("odin"))
    } else {
        ret_psa(ret, make_psa())
    }
}

// `_set_uid(path, uid) -> Error`: ERR_FILE_UNRECOGNIZED, for every path. This saver
// stores no UIDs: an `.odin` script's UID lives in the `.uid` file beside it, which
// the editor manages itself. ResourceSaver.set_uid asks each saver in turn without
// checking the path and stops at the first that answers OK, and this saver is
// registered first, so answering OK here would drop the UID updates the editor makes
// for scenes and resources (for example after a file is moved) before they reached
// the engine's own savers.
@(private = "file")
sv_set_uid :: proc "c" (instance: gdext.ExtensionClassInstancePtr, args: [^]gdext.TypePtr, ret: gdext.TypePtr) {
    ret_int(ret, i64(godot.Error.Err_File_Unrecognized))
}

// ---- editor sessions without a user ----
//
// When the editor's scene tree is torn down without the editor's own quit command
// (`--import`, `--quit`, `--quit-after`, a SceneTree.quit() from code), EditorNode's exit
// notification asks the script editor to save every open tab. Before saving, the script
// editor applies its on-save text settings (indentation converted to
// `text_editor/behavior/indent/type`, and trailing whitespace or final newlines trimmed
// when those are enabled). That marks untouched tabs unsaved, so every tab reopened from
// `.godot/editor/` would be written back. The editor's quit command skips this flush.
//
// During this flush the saver writes a script only when it holds a real change: if its
// source matches the file on disk once whitespace is ignored, the save reports success
// and leaves the file alone. A tab with any other difference holds unsaved edits and is
// saved through the normal path, so a headless editor writes it unformatted and an
// editor with windows formats it as on any other save.

// True while the editor tears its scene tree down: frames have run and the ScriptEditor
// has already left the tree. The frame check keeps saves from a `--editor --script`
// driver's `_initialize` working: that runs before the first frame, while the root is
// not in the tree yet.
@(private)
editor_tearing_down :: proc() -> bool {
    engine := godot.singleton_engine()

    if !bool(godot.engine_is_editor_hint(engine)) || godot.engine_get_process_frames(engine) == 0 {
        return false
    }

    ei := godot.singleton_editor_interface()

    if ei == nil {
        return false
    }

    se := godot.editor_interface_get_script_editor(ei)

    if se == nil {
        return false
    }

    return !bool(godot.node_is_inside_tree(cast(godot.Node)se))
}

@(private = "file")
is_whitespace_byte :: proc(c: u8) -> bool {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\v' || c == '\f'
}

// True when `a` and `b` hold the same sequence of non-whitespace bytes.
@(private = "file")
equal_ignoring_whitespace :: proc(a, b: string) -> bool {
    i, j := 0, 0

    for {
        for i < len(a) && is_whitespace_byte(a[i]) {
            i += 1
        }

        for j < len(b) && is_whitespace_byte(b[j]) {
            j += 1
        }

        if i == len(a) || j == len(b) {
            return i == len(a) && j == len(b)
        }

        if a[i] != b[j] {
            return false
        }

        i += 1
        j += 1
    }
}

// True when the file at `os_path` exists and differs from `source` only in whitespace.
@(private = "file")
disk_matches_ignoring_whitespace :: proc(os_path: string, source: string) -> bool {
    data, err := os.read_entire_file(os_path, context.temp_allocator)

    if err != nil {
        return false
    }

    return equal_ignoring_whitespace(string(data), source)
}

// True when Godot runs with the headless display server (`--headless`), so no window
// exists and nobody is at the editor. The DisplayServer singleton is registered at the
// end of engine setup, after extension initialization; before that this returns false.
@(private)
display_is_headless :: proc() -> bool {
    ds := godot.singleton_display_server()

    if ds == nil {
        return false
    }

    name := godot.display_server_get_name(ds)
    defer godot.free_string(name)
    return string_to_odin(name, context.temp_allocator) == "headless"
}

@(private = "file")
editor_main_loop_callbacks := gdext.ExtensionMainLoopCallbacks {
    startup_func = editor_main_loop_startup,
}

// Godot calls this once engine setup is complete and the editor's nodes exist, before the
// scene tree is entered. The ScriptEditor reads the external-editor setting when it
// enters the tree, and the saved tabs are reopened after that, so the override has to
// be in place by now.
@(private = "file")
editor_main_loop_startup :: proc "c" () {
    context = gdext.godot_context()
    headless_editor_use_builtin_script_editor()
}

// Called at `.Editor` initialization.
@(private)
editor_main_loop_register :: proc() {
    gdext.register_main_loop_callbacks(gdext.library, &editor_main_loop_callbacks)
}

// In a headless editor, open scripts in the built-in editor instead of launching the
// external one: restoring the saved tabs would otherwise start the external program once
// per tab, or, when it is enabled with no executable, log one error per tab. The value is
// set in memory as a project-level editor override with an equal initial value, so it is
// never written to project.godot, and a project that sets the override itself keeps it.
@(private = "file")
headless_editor_use_builtin_script_editor :: proc() {
    if !display_is_headless() {
        return
    }

    ps := godot.singleton_project_settings()
    key := godot.new_string_cstring("editor_overrides/text_editor/external/use_external_editor")
    defer godot.free_string(key)

    if bool(godot.project_settings_has_setting(ps, key)) {
        return
    }

    off := false
    value := godot.variant_from_bool(&off)
    godot.project_settings_set_setting(ps, key, value)
    godot.project_settings_set_initial_value(ps, key, value)
}

// `_save(resource, path, flags) -> Error`. Write the script's source to the globalized path.
@(private = "file")
sv_save :: proc "c" (instance: gdext.ExtensionClassInstancePtr, args: [^]gdext.TypePtr, ret: gdext.TypePtr) {
    context = gdext.godot_context()

    resource := (cast(^gdext.ObjectPtr)args[0])^
    path := (cast(^godot.String)args[1])^

    // Defensive: never call Script.get_source_code() on a non-Script (e.g. a scene the user
    // mistakenly saved to a `.odin` path) — that crashes. _recognize already rejects these, but
    // guard here too in case ResourceSaver reaches _save another way.
    if !resource_is_odin_script(resource) {
        ret_int(ret, i64(godot.Error.Err_File_Unrecognized))
        return
    }

    // Current source via Script.get_source_code() (routes to OdinScript._get_source_code).
    src := godot.script_get_source_code(cast(godot.Script)resource)
    odin_src := string_to_odin(src)
    defer delete(odin_src)

    // res:// -> OS path.
    global := godot.project_settings_globalize_path(godot.singleton_project_settings(), path)
    os_path := string_to_odin(global)
    defer delete(os_path)

    if os_path == "" {
        ret_int(ret, i64(godot.Error.Err_File_Unrecognized))
        return
    }

    // A generated file is written only by the scripts build. Its read-only tab still
    // changes when the script editor applies its on-save indentation and whitespace
    // settings; report those saves as done and leave the file alone. Anything else is
    // an edit that the next build would overwrite, so refuse it.
    if odin_script_is_generated(resource) {
        if disk_matches_ignoring_whitespace(os_path, odin_src) {
            ret_int(ret, i64(godot.Error.Ok))
            return
        }

        msg := godot.new_string_odin(
            fmt.tprintf(
                "odin_godot: %s is generated by the scripts build and is not saved; edit the authored script it comes from.",
                string_to_odin(path, context.temp_allocator),
            ),
        )
        godot.gd_push_error(godot.variant_from_string(&msg))
        ret_int(ret, i64(godot.Error.Err_File_No_Permission))
        return
    }

    // The editor's exit flush of a tab nobody edited (see "editor sessions without a
    // user" above): report success so the editor stays quiet, and leave the file as is.
    if editor_tearing_down() && disk_matches_ignoring_whitespace(os_path, odin_src) {
        ret_int(ret, i64(godot.Error.Ok))
        return
    }

    // TEMPLATE PACKAGE FIXUP: the Create-Script dialog builds its template
    // before a path exists, so a fresh script lands with `package scripts` —
    // and saved into a directory whose siblings declare another package, that
    // is a guaranteed build break one step later ("Different package name").
    // The SAVE is the first moment both the text and the destination are
    // known, so fix the line up here. Only the template's default is ever
    // rewritten; user-authored package names are never touched.
    fixed_src := template_package_fixup(os_path, odin_src)

    if raw_data(fixed_src) != raw_data(odin_src) {
        fs := godot.new_string_odin(fixed_src)
        godot.script_set_source_code(cast(godot.Script)resource, fs)
        format_sync_editor_buffer(path, fixed_src)
    }

    defer if raw_data(fixed_src) != raw_data(odin_src) {
        delete(fixed_src)
    }

    // Format on save (core/format.odin): odinfmt the text hitting disk, keep the resource
    // + the open editor buffer in sync. Falls back to the original bytes on any problem
    // (no odinfmt, mid-edit syntax errors) — saving must never fail because of formatting.
    final_src := format_for_save(cast(godot.Script)resource, path, os_path, fixed_src)

    defer if raw_data(final_src) != raw_data(fixed_src) {
        delete(final_src)
    }

    if werr := os.write_entire_file(os_path, transmute([]u8)final_src); werr != nil {
        ret_int(ret, i64(godot.Error.Err_File_Cant_Write))
        return
    }

    // Saving a script changed it — kick the background rebuild HERE so the change goes live
    // without a manual "Build Odin Scripts". We don't rely on the editor calling
    // OdinScript._reload after a save: a built-in-editor Ctrl+S doesn't trigger it reliably,
    // and when it does it can run BEFORE these bytes reach disk (so the sources look unchanged
    // and the build is skipped). Doing it right after the write guarantees the rebuild sees the
    // new content. reload_request is editor-gated + non-blocking, and hash-deduped if _reload
    // also fires.
    saved_path := string_to_odin(path, context.temp_allocator)
    reload_request(source_path = saved_path)

    ret_int(ret, i64(godot.Error.Ok))
}

// If `source` declares the template's default `package scripts` and a sibling
// `.odin` file next to `os_path` declares something else, return a copy with
// the package line rewritten; otherwise return `source` unchanged (callers
// compare raw_data to know). Reads at most one sibling: any package mismatch
// among siblings is already a build error the fixup cannot save anyone from.
@(private = "file")
template_package_fixup :: proc(os_path: string, source: string) -> string {
    NEEDLE :: "\npackage scripts\n"
    at := strings.index(source, NEEDLE)

    if at < 0 {
        if !strings.has_prefix(source, "package scripts\n") {
            return source
        }

        at = -1 // package line first (no leading marker comments)
    }

    dir := os_path

    if i := strings.last_index_byte(dir, '/'); i >= 0 {
        dir = dir[:i]
    }

    sibling_pkg := ""

    if fd, err := os.open(dir); err == nil {
        defer os.close(fd)

        if entries, rerr := os.read_dir(fd, -1, context.temp_allocator); rerr == nil {
            for e in entries {
                if !strings.has_suffix(e.name, ".odin") || strings.has_suffix(e.name, ".gen.odin") {
                    continue
                }

                if e.fullpath == os_path {
                    continue
                }

                data, rerr2 := os.read_entire_file(e.fullpath, context.temp_allocator)

                if rerr2 != nil {
                    continue
                }

                text := string(data)

                for line in strings.split_lines_iterator(&text) {
                    t := strings.trim_space(line)

                    if strings.has_prefix(t, "package ") {
                        sibling_pkg = strings.trim_space(t[len("package "):])
                        break
                    }
                }

                if sibling_pkg != "" {
                    break
                }
            }
        }
    }

    if sibling_pkg == "" || sibling_pkg == "scripts" {
        return source
    }

    b := strings.builder_make()

    if at < 0 {
        strings.write_string(&b, "package ")
        strings.write_string(&b, sibling_pkg)
        strings.write_string(&b, source[len("package scripts"):])
    } else {
        strings.write_string(&b, source[:at])
        strings.write_string(&b, "\npackage ")
        strings.write_string(&b, sibling_pkg)
        strings.write_string(&b, "\n")
        strings.write_string(&b, source[at + len(NEEDLE):])
    }

    return strings.to_string(b)
}

odin_saver_register :: proc() {
    gdext.string_name_new_with_latin1_chars(&odin_saver_class_name, "OdinResourceFormatSaver", true)

    saver_virtuals = make([dynamic]Virtual_Entry, 0, 16) // reserve: gdext allocator .Resize is broken

    add := proc(name: string, fn: gdext.ExtensionClassCallVirtual) {
        append(&saver_virtuals, Virtual_Entry{name = name, fn = fn})
    }

    add("_save", sv_save)
    add("_recognize", sv_recognize)
    add("_recognize_path", sv_recognize_path)
    add("_get_recognized_extensions", sv_get_recognized_extensions)
    add("_set_uid", sv_set_uid)

    class_info := gdext.ExtensionClassCreationInfo2 {
        is_virtual                  = false,
        is_abstract                 = false,
        is_exposed                  = true,
        create_instance_func        = saver_create_instance,
        free_instance_func          = saver_free_instance,
        get_virtual_call_data_func  = saver_get_virtual_call_data,
        call_virtual_with_data_func = call_virtual_with_data,
        class_userdata              = nil,
    }

    register_extension_class(&odin_saver_class_name, godot.resource_format_saver_name_ref(), &class_info)

    odin_saver_object = gdext.classdb_construct_object(&odin_saver_class_name)
    // Keep the construction reference; ResourceSaver owns another while registered.
    // Shutdown removes the registry reference first, then releases this one.
    godot.resource_saver_add_resource_format_saver(
        godot.singleton_resource_saver(),
        cast(godot.Resource_Format_Saver)odin_saver_object,
        true,
    )
}

odin_saver_unregister :: proc() {
    if odin_saver_object != nil {
        godot.resource_saver_remove_resource_format_saver(
            godot.singleton_resource_saver(),
            cast(godot.Resource_Format_Saver)odin_saver_object,
        )
        refcounted_release(odin_saver_object)
        odin_saver_object = nil
    }

    delete(saver_virtuals)
    saver_virtuals = nil
}
