package godot

// Ergonomic helpers for dynamic (by-name) property get/set — hand-written and owned here
// (binding regeneration only rewrites *.gen.odin).
//
// These wrap Object::set / Object::get, building the StringName + Variant for you so a
// property can be poked by name without the raw Variant conversions:
//
//     gd.set_int(self.owner, "value", 42)
//     v := gd.get_int(self.owner, "value")
//
// Property names and string values may be any Odin string (see the STRINGS note in
// Ergonomics.odin).

// set_value sets `prop` on `obj` from an already-built Variant. `value` is NOT consumed —
// the caller still owns it (destroy non-POD Variants with gd.variant_destroy when done).
set_value :: proc "contextless" (obj: Object, prop: string, value: Variant) {
    name := new_string_name_odin(prop)
    defer free_string_name(name)
    object_set(obj, name, value)
}

// set_int sets an integer property by name.
set_int :: proc "contextless" (obj: Object, prop: string, v: i64) {
    i := Int(v)
    set_value(obj, prop, variant_from_int(&i))
}

// set_float sets a float property by name.
set_float :: proc "contextless" (obj: Object, prop: string, v: f64) {
    f := Float(v)
    set_value(obj, prop, variant_from_float(&f))
}

// set_bool sets a bool property by name.
set_bool :: proc "contextless" (obj: Object, prop: string, v: bool) {
    b := v
    set_value(obj, prop, variant_from_bool(&b))
}

// set_string sets a String property by name from an Odin string (the temporary String and
// Variant are freed here).
set_string :: proc "contextless" (obj: Object, prop: string, v: string) {
    s := new_string_odin(v)
    defer free_string(s)
    sv := variant_from_string(&s)
    defer variant_destroy(&sv)
    set_value(obj, prop, sv)
}

// get_value reads `prop` on `obj` as a raw Variant. The returned Variant is OWNED BY THE
// CALLER — destroy it with gd.variant_destroy when done (a no-op for POD content).
get_value :: proc "contextless" (obj: Object, prop: string) -> Variant {
    name := new_string_name_odin(prop)
    defer free_string_name(name)
    return object_get(obj, name)
}

// get_int reads an integer property by name.
get_int :: proc "contextless" (obj: Object, prop: string) -> i64 {
    v := get_value(obj, prop)
    defer variant_destroy(&v) // the property may not actually be an int — free whatever came back
    return variant_to_int(&v)
}

// get_float reads a float property by name.
get_float :: proc "contextless" (obj: Object, prop: string) -> f64 {
    v := get_value(obj, prop)
    defer variant_destroy(&v)
    return variant_to_float(&v)
}

// get_bool reads a bool property by name.
get_bool :: proc "contextless" (obj: Object, prop: string) -> bool {
    v := get_value(obj, prop)
    defer variant_destroy(&v)
    return variant_to_bool(&v)
}

// get_string reads a String property by name and returns it as an Odin `string` allocated
// from `allocator` — `context.temp_allocator` by default, which the core resets once per
// frame, so use the result now or pass a persistent allocator to keep it. Unlike the other
// property helpers it needs a context (it allocates); script procedures always have one.
get_string :: proc(obj: Object, prop: string, allocator := context.temp_allocator) -> string {
    v := get_value(obj, prop)
    defer variant_destroy(&v)
    s := variant_to_string(&v)
    defer free_string(s)
    return gd_string_to_odin(s, allocator)
}
