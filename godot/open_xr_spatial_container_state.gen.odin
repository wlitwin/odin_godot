package godot

import __bindgen_gde "godot:gdext"

Open_Xr_Spatial_Container_State_Constants :: enum {
}
Open_Xr_Spatial_Container_State_Bounds_Mode :: enum int {
    Bounds_Mode_Bounded = 0,
    Bounds_Mode_Immersive = 1,
}



open_xr_spatial_container_state_name_ref :: proc "contextless" () -> ^String_Name {
    return &__class_name
}

open_xr_spatial_container_state_name :: proc "contextless" () -> String_Name {
    return __class_name
}

new_open_xr_spatial_container_state :: proc "contextless" () -> Open_Xr_Spatial_Container_State {
    return cast(Open_Xr_Spatial_Container_State)__bindgen_gde.classdb_construct_object(open_xr_spatial_container_state_name_ref())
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

open_xr_spatial_container_state_get_bounds_mode :: proc "contextless" (
    self: Open_Xr_Spatial_Container_State,
) -> (ret: Open_Xr_Spatial_Container_State_Bounds_Mode) {
    @(static) __ptr: __bindgen_gde.MethodBindPtr
    if __ptr == nil {
        _gde_name := new_string_name_cstring("get_bounds_mode", true)
        __ptr = __bindgen_gde.classdb_get_method_bind(&__class_name, &_gde_name, 1708123309)
    }
    self := self
    args := []__bindgen_gde.TypePtr {
    }
    __return_storage: Int
    __bindgen_gde.object_method_bind_ptrcall(__ptr, self, raw_data(args), &__return_storage)
    ret = Open_Xr_Spatial_Container_State_Bounds_Mode(__return_storage)
    return
}

open_xr_spatial_container_state_is_interactable :: proc "contextless" (
    self: Open_Xr_Spatial_Container_State,
) -> (ret: Bool) {
    @(static) __ptr: __bindgen_gde.MethodBindPtr
    if __ptr == nil {
        _gde_name := new_string_name_cstring("is_interactable", true)
        __ptr = __bindgen_gde.classdb_get_method_bind(&__class_name, &_gde_name, 36873697)
    }
    self := self
    args := []__bindgen_gde.TypePtr {
    }
    __bindgen_gde.object_method_bind_ptrcall(__ptr, self, raw_data(args), &ret)
    return
}

open_xr_spatial_container_state_is_visible :: proc "contextless" (
    self: Open_Xr_Spatial_Container_State,
) -> (ret: Bool) {
    @(static) __ptr: __bindgen_gde.MethodBindPtr
    if __ptr == nil {
        _gde_name := new_string_name_cstring("is_visible", true)
        __ptr = __bindgen_gde.classdb_get_method_bind(&__class_name, &_gde_name, 36873697)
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
open_xr_spatial_container_state_init :: proc "contextless" () {
    __class_name = new_string_name_cstring("OpenXRSpatialContainerState", true)
}

@(private = "file")
__class_name: String_Name