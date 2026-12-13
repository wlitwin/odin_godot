package godot

import __bindgen_gde "godot:gdext"

Line_Base3d_Constants :: enum {
}
Line_Base3d_Mesh_Alignment :: enum int {
    Mesh_Alignment_Local = 0,
    Mesh_Alignment_Billboard = 1,
    Mesh_Alignment_Max = 2,
}
Line_Base3d_Tiling_Mode :: enum int {
    Tiling_Mode_Stretch = 0,
    Tiling_Mode_Tile = 1,
    Tiling_Max = 2,
}
Line_Base3d_Material_Mode :: enum int {
    Material_Mode_Mix = 0,
    Material_Mode_Add = 1,
    Material_Mode_Custom = 2,
    Material_Mode_Max = 3,
}



line_base3d_name_ref :: proc "contextless" () -> ^String_Name {
    return &__class_name
}

line_base3d_name :: proc "contextless" () -> String_Name {
    return __class_name
}

new_line_base3d :: proc "contextless" () -> Line_Base3d {
    return cast(Line_Base3d)__bindgen_gde.classdb_construct_object(line_base3d_name_ref())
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


// properties

// Only interns the class StringName (used for object construction and as the
// class argument when methods lazily resolve their binds). Method binds are NOT
// fetched here -- see the note above the methods section.
line_base3d_init :: proc "contextless" () {
    __class_name = new_string_name_cstring("LineBase3D", true)
}

@(private = "file")
__class_name: String_Name