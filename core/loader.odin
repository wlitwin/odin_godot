package core

import "godot:gdext"
import "godot:godot"
import "core:strings"

// ----------------------------------------------------------------------------
// Two ResourceFormatLoaders turn `.odin` files into OdinScript resources: the file
// text becomes the script source; nothing executes. A loader may run off the main
// thread, so it only touches the resource it is constructing.
//
//   * OdinResourceFormatLoader loads authored `.odin` scripts, the ones a node can
//     use as its script.
//   * OdinGeneratedSourceLoader loads scriptgen's `*.gen.odin` build output as a
//     generated OdinScript, so the script editor can show one: from Find in Files,
//     or as a tab saved in the project's editor layout and reopened at the next
//     start. A generated script cannot be attached to a node, and the editor shows
//     it read-only (see odin_script_set_generated in script.odin).
//
// Generated files need a loader of their own because Godot asks the first loader
// that recognizes a path whether to write a `.uid` file beside it
// (ResourceLoader::should_create_uid_file), and a loader that implements
// `_get_resource_uid` manages UIDs itself. Authored scripts keep their `.uid` files;
// the generated loader implements `_get_resource_uid` and reports no UID, so build
// output never gains `.uid` files.
// ----------------------------------------------------------------------------

@(private = "file")
Loader_Class :: struct {
    name:     godot.String_Name,
    virtuals: [dynamic]Virtual_Entry,
    object:   gdext.ObjectPtr, // the registered loader, kept for the extension's lifetime
}

@(private = "file")
authored_loader: Loader_Class

@(private = "file")
generated_loader: Loader_Class

@(private = "file")
GENERATED_SUFFIX :: ".gen.odin"

@(private = "file")
is_generated_path :: proc(path: string) -> bool {
    return strings.has_suffix(path, GENERATED_SUFFIX)
}

@(private = "file")
is_authored_path :: proc(path: string) -> bool {
    return strings.has_suffix(path, ".odin") && !is_generated_path(path)
}

// The ResourceLoader singleton resolved by-name (the generated
// `singleton_resource_loader` looks up the wrong name "Resource_Loader").
@(private = "file")
get_resource_loader :: proc "contextless" () -> godot.Resource_Loader {
    @(static) ptr: gdext.ObjectPtr

    if ptr == nil {
        name := godot.new_string_name_cstring("ResourceLoader", true)
        ptr = gdext.global_get_singleton(&name)
    }

    return cast(godot.Resource_Loader)ptr
}

OdinResourceFormatLoader :: struct {
    object: gdext.ObjectPtr,
}

@(private = "file")
odin_loader_binding_callbacks := gdext.InstanceBindingCallbacks {
    create    = nil,
    free      = nil,
    reference = nil,
}

// `class_user_data` is the class's Loader_Class (set at registration).
@(private = "file")
loader_create_instance :: proc "c" (class_user_data: rawptr) -> gdext.ObjectPtr {
    context = gdext.godot_context()
    class := cast(^Loader_Class)class_user_data
    object := gdext.classdb_construct_object(godot.resource_format_loader_name_ref())
    self := new(OdinResourceFormatLoader)
    self.object = object
    gdext.object_set_instance(object, &class.name, self)
    gdext.object_set_instance_binding(object, gdext.library, self, &odin_loader_binding_callbacks)
    return object
}

@(private = "file")
loader_free_instance :: proc "c" (class_user_data: rawptr, instance: gdext.ExtensionClassInstancePtr) {
    context = gdext.godot_context()

    if instance == nil {
        return
    }

    free(cast(^OdinResourceFormatLoader)instance)
}

@(private = "file")
loader_get_virtual_call_data :: proc "c" (class_user_data: rawptr, name: gdext.StringNamePtr) -> rawptr {
    context = gdext.godot_context()
    class := cast(^Loader_Class)class_user_data
    return lookup_virtual(class.virtuals[:], name)
}

// ---- authored-script virtuals ----

@(private = "file")
ld_get_recognized_extensions :: proc "c" (
    instance: gdext.ExtensionClassInstancePtr,
    args: [^]gdext.TypePtr,
    ret: gdext.TypePtr,
) {
    context = gdext.godot_context()
    ret_psa(ret, make_psa("odin"))
}

@(private = "file")
ld_handles_type :: proc "c" (instance: gdext.ExtensionClassInstancePtr, args: [^]gdext.TypePtr, ret: gdext.TypePtr) {
    context = gdext.godot_context()
    type := string_name_to_odin(cast(gdext.StringNamePtr)args[0])
    defer delete(type)
    handled := type == "Script" || type == "OdinScript" || type == "Resource"
    ret_bool(ret, handled)
}

// A generated file reports no type (the generated loader does not implement this
// virtual), so the editor's file catalog never treats one as a script: no script icon,
// no drag and drop onto a node, no entry in the script Quick Open dialog.
@(private = "file")
ld_get_resource_type :: proc "c" (
    instance: gdext.ExtensionClassInstancePtr,
    args: [^]gdext.TypePtr,
    ret: gdext.TypePtr,
) {
    context = gdext.godot_context()
    path := (cast(^godot.String)args[0])^
    odin_path := string_to_odin(path)
    defer delete(odin_path)

    if is_authored_path(odin_path) {
        ret_string(ret, godot.new_string_cstring("OdinScript"))
    } else {
        ret_string(ret, godot.new_string_cstring(""))
    }
}

@(private = "file")
ld_recognize_path :: proc "c" (instance: gdext.ExtensionClassInstancePtr, args: [^]gdext.TypePtr, ret: gdext.TypePtr) {
    context = gdext.godot_context()
    path := (cast(^godot.String)args[0])^
    odin_path := string_to_odin(path)
    defer delete(odin_path)
    ret_bool(ret, is_authored_path(odin_path))
}

@(private = "file")
ld_load :: proc "c" (instance: gdext.ExtensionClassInstancePtr, args: [^]gdext.TypePtr, ret: gdext.TypePtr) {
    context = gdext.godot_context()
    load_script((cast(^godot.String)args[0])^, false, ret)
}

// Read the file at `path` into a new OdinScript and return it, or the ERROR int when the
// file cannot be read. `generated` marks scriptgen output (odin_script_set_generated).
@(private = "file")
load_script :: proc(path: godot.String, generated: bool, ret: gdext.TypePtr) {
    // Use the STATIC FileAccess.get_file_as_string (instance == nil). The generated
    // instance-method wrappers pass `&self` as the object pointer, which is wrong for
    // Ref-typed receivers like File_Access and crashes; static methods avoid that.
    text := godot.file_access_get_file_as_string(path)

    // An unreadable path must return the ERROR int, not a valid empty script — a broken
    // res:// reference would otherwise "load" fine and only fail later at instance time.
    // get_file_as_string returns "" for both an empty file and a failure; get_open_error
    // (static, set by the underlying open) disambiguates.
    if open_err := godot.file_access_get_open_error(); open_err != .Ok {
        err_code := i64(godot.Error.Err_File_Cant_Open)
        err_v := godot.variant_from_int(&err_code)
        ret_variant(ret, err_v)
        return
    }

    object, self := odin_script_construct()

    if generated {
        odin_script_set_generated(self)
    }

    odin_script_set_source(self, text)

    v := godot.variant_from_object(cast(^godot.Object)&object)
    ret_variant(ret, v)
}

// ---- generated-file virtuals ----

@(private = "file")
gl_recognize_path :: proc "c" (instance: gdext.ExtensionClassInstancePtr, args: [^]gdext.TypePtr, ret: gdext.TypePtr) {
    context = gdext.godot_context()
    path := (cast(^godot.String)args[0])^
    odin_path := string_to_odin(path)
    defer delete(odin_path)
    ret_bool(ret, is_generated_path(odin_path))
}

// No extensions of its own: the authored loader already lists `odin`, which is all the
// filesystem scan and the file dialogs need. Recognition is by path suffix.
@(private = "file")
gl_get_recognized_extensions :: proc "c" (
    instance: gdext.ExtensionClassInstancePtr,
    args: [^]gdext.TypePtr,
    ret: gdext.TypePtr,
) {
    context = gdext.godot_context()
    ret_psa(ret, make_psa())
}

// No UID for any path. Implementing this virtual keeps Godot from writing `.uid` files
// beside generated files. Authored scripts still get theirs: in the editor ResourceLoader
// asks every loader for a path's UID until one has it, and the authored loader reads the
// `.uid` file.
@(private = "file")
gl_get_resource_uid :: proc "c" (
    instance: gdext.ExtensionClassInstancePtr,
    args: [^]gdext.TypePtr,
    ret: gdext.TypePtr,
) {
    ret_int(ret, i64(godot.Resource_Uid_Constants.INVALID_ID))
}

@(private = "file")
gl_load :: proc "c" (instance: gdext.ExtensionClassInstancePtr, args: [^]gdext.TypePtr, ret: gdext.TypePtr) {
    context = gdext.godot_context()
    load_script((cast(^godot.String)args[0])^, true, ret)
}

// Register `class` as `name` with `virtuals`, construct one loader of it and add that to
// ResourceLoader at the front, so it is asked before the engine's own loaders.
@(private = "file")
loader_class_register :: proc(class: ^Loader_Class, name: cstring, virtuals: []Virtual_Entry) {
    gdext.string_name_new_with_latin1_chars(&class.name, name, true)

    class.virtuals = make([dynamic]Virtual_Entry, 0, 16) // reserve: gdext allocator .Resize is broken (drops data)
    append(&class.virtuals, ..virtuals)

    class_info := gdext.ExtensionClassCreationInfo2 {
        is_virtual                  = false,
        is_abstract                 = false,
        is_exposed                  = true,
        create_instance_func        = loader_create_instance,
        free_instance_func          = loader_free_instance,
        get_virtual_call_data_func  = loader_get_virtual_call_data,
        call_virtual_with_data_func = call_virtual_with_data,
        class_userdata              = class,
    }

    register_extension_class(&class.name, godot.resource_format_loader_name_ref(), &class_info)

    // classdb_construct_object gives us one owned RefCounted reference; ResourceLoader
    // takes another while registered. Shutdown removes its ref, then releases ours.
    class.object = gdext.classdb_construct_object(&class.name)
    godot.resource_loader_add_resource_format_loader(
        get_resource_loader(),
        cast(godot.Resource_Format_Loader)class.object,
        true,
    )
}

@(private = "file")
loader_class_unregister :: proc(class: ^Loader_Class) {
    if class.object != nil {
        godot.resource_loader_remove_resource_format_loader(
            get_resource_loader(),
            cast(godot.Resource_Format_Loader)class.object,
        )
        refcounted_release(class.object)
        class.object = nil
    }

    delete(class.virtuals)
    class.virtuals = nil
}

odin_loader_register :: proc() {
    loader_class_register(
        &authored_loader,
        "OdinResourceFormatLoader",
        {
            {name = "_get_recognized_extensions", fn = ld_get_recognized_extensions},
            {name = "_handles_type", fn = ld_handles_type},
            {name = "_get_resource_type", fn = ld_get_resource_type},
            {name = "_recognize_path", fn = ld_recognize_path},
            {name = "_load", fn = ld_load},
        },
    )
    loader_class_register(
        &generated_loader,
        "OdinGeneratedSourceLoader",
        {
            {name = "_get_recognized_extensions", fn = gl_get_recognized_extensions},
            {name = "_recognize_path", fn = gl_recognize_path},
            {name = "_get_resource_uid", fn = gl_get_resource_uid},
            {name = "_load", fn = gl_load},
        },
    )
}

odin_loader_unregister :: proc() {
    loader_class_unregister(&generated_loader)
    loader_class_unregister(&authored_loader)
}
