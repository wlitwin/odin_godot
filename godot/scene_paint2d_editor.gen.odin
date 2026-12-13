package godot

import __bindgen_gde "godot:gdext"

Scene_Paint2d_Editor_Constants :: enum {
}



scene_paint2d_editor_name_ref :: proc "contextless" () -> ^String_Name {
    return &__class_name
}

scene_paint2d_editor_name :: proc "contextless" () -> String_Name {
    return __class_name
}

new_scene_paint2d_editor :: proc "contextless" () -> Scene_Paint2d_Editor {
    return cast(Scene_Paint2d_Editor)__bindgen_gde.classdb_construct_object(scene_paint2d_editor_name_ref())
}

// methods
//
// Method binds are resolved LAZILY on first call (the `@(static) __ptr` guard),
// NOT eagerly in `_init`. Many engine classes (Node, Control, the *Server
// singletons, ...) are only registered with ClassDB at later initialization
// levels (Servers/Scene), while `godot.init()` runs at the extension entry
// (Core level). Eagerly fetching every bind there returned null for ~91% of
// methods (a 16k-line `mb is null` flood). Resolving on first call defers the
// fetch to a point where the owning class is registered, mirroring how the
// builtin/variant methods already work. A genuinely unresolvable bind stays
// nil and the following ptrcall surfaces it at the call site.
//
// VARARG methods (`is_vararg` in extension_api.json) cannot use ptrcall — Godot
// aborts with "ptrcall can't be used with vararg methods". They instead go
// through `object_method_bind_call`: the fixed declared args are marshalled to
// Variants, the variadic `extra: ..Variant` are appended, and the returned
// Variant is converted to the declared return type (Variant passed through,
// `Error`/ints via variant_to_int, void ignored).

scene_paint2d_editor_register_scene_provider :: proc "contextless" (
    self: Scene_Paint2d_Editor,
    control_: Control,
    callback_: Callable,
) {
    @(static) __ptr: __bindgen_gde.MethodBindPtr
    if __ptr == nil {
        _gde_name := new_string_name_cstring("register_scene_provider", true)
        __ptr = __bindgen_gde.classdb_get_method_bind(&__class_name, &_gde_name, 2575427985)
    }
    self := self
    control_ := control_
    callback_ := callback_
    args := []__bindgen_gde.TypePtr {
        &control_,
        &callback_,
    }
    __bindgen_gde.object_method_bind_ptrcall(__ptr, self, raw_data(args), nil)
}

scene_paint2d_editor_unregister_scene_provider :: proc "contextless" (
    self: Scene_Paint2d_Editor,
    control_: Control,
) {
    @(static) __ptr: __bindgen_gde.MethodBindPtr
    if __ptr == nil {
        _gde_name := new_string_name_cstring("unregister_scene_provider", true)
        __ptr = __bindgen_gde.classdb_get_method_bind(&__class_name, &_gde_name, 1496901182)
    }
    self := self
    control_ := control_
    args := []__bindgen_gde.TypePtr {
        &control_,
    }
    __bindgen_gde.object_method_bind_ptrcall(__ptr, self, raw_data(args), nil)
}

scene_paint2d_editor_set_painted_scene :: proc "contextless" (
    self: Scene_Paint2d_Editor,
    scene_: Node2d,
) {
    @(static) __ptr: __bindgen_gde.MethodBindPtr
    if __ptr == nil {
        _gde_name := new_string_name_cstring("set_painted_scene", true)
        __ptr = __bindgen_gde.classdb_get_method_bind(&__class_name, &_gde_name, 2735608809)
    }
    self := self
    scene_ := scene_
    args := []__bindgen_gde.TypePtr {
        &scene_,
    }
    __bindgen_gde.object_method_bind_ptrcall(__ptr, self, raw_data(args), nil)
}

scene_paint2d_editor_get_painted_scene :: proc "contextless" (
    self: Scene_Paint2d_Editor,
) -> (ret: Node2d) {
    @(static) __ptr: __bindgen_gde.MethodBindPtr
    if __ptr == nil {
        _gde_name := new_string_name_cstring("get_painted_scene", true)
        __ptr = __bindgen_gde.classdb_get_method_bind(&__class_name, &_gde_name, 3536679914)
    }
    self := self
    args := []__bindgen_gde.TypePtr {
    }
    __bindgen_gde.object_method_bind_ptrcall(__ptr, self, raw_data(args), &ret)
    return
}


// properties

// Only interns the class StringName (used for object construction and as the
// class argument when methods lazily resolve their binds). Method binds are NOT
// fetched here -- see the note above the methods section.
scene_paint2d_editor_init :: proc "contextless" () {
    __class_name = new_string_name_cstring("ScenePaint2DEditor", true)
}

@(private = "file")
__class_name: String_Name