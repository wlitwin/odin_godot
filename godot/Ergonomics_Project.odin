package godot

// Ergonomic helpers for ProjectSettings — hand-written and owned here (binding regeneration
// only rewrites *.gen.odin). Setting names and string values may be any Odin string; the
// temporary Godot Strings are freed here.
//
// These wrap the ProjectSettings singleton (`singleton_project_settings()`) plus the
// generated `project_settings_*` procs, building the String + Variant for you so a
// project setting can be read/written by name without the raw Variant and singleton calls:
//
//     gd.set_setting_int("game/lives", 3)
//     lives := gd.get_setting_int("game/lives")
//     if gd.has_setting("game/lives") { ... }
//
// A setting set at runtime is NOT persisted to project.godot unless you also call
// ProjectSettings.save(); these helpers are for the in-session, autoload-style "register
// my game's settings on _ready" pattern (read back anywhere, GDScript or Odin).

// get_setting reads `name` as a raw Variant. Returns a NIL Variant when the setting is
// absent (same as ProjectSettings.get_setting with a null default). The returned Variant is
// OWNED BY THE CALLER — destroy it with gd.variant_destroy when done (no-op for POD content).
get_setting :: proc "contextless" (name: string) -> Variant {
    ps := singleton_project_settings()
    n := new_string_odin(name)
    defer free_string(n)
    return project_settings_get_setting(ps, n, Variant{})
}

// get_setting_or reads `name`, returning `default` (already a Variant) when it is absent.
// The returned Variant is OWNED BY THE CALLER (see get_setting); `default` is not consumed.
get_setting_or :: proc "contextless" (name: string, default: Variant) -> Variant {
    ps := singleton_project_settings()
    n := new_string_odin(name)
    defer free_string(n)
    return project_settings_get_setting(ps, n, default)
}

// set_setting writes `value` (an already-built Variant) to `name`. `value` is NOT consumed —
// the caller still owns it (destroy non-POD Variants with gd.variant_destroy when done).
set_setting :: proc "contextless" (name: string, value: Variant) {
    ps := singleton_project_settings()
    n := new_string_odin(name)
    defer free_string(n)
    project_settings_set_setting(ps, n, value)
}

// has_setting reports whether `name` is currently defined.
has_setting :: proc "contextless" (name: string) -> bool {
    ps := singleton_project_settings()
    n := new_string_odin(name)
    defer free_string(n)
    return bool(project_settings_has_setting(ps, n))
}

// ---- typed convenience setters (build the Variant for you) ----

// set_setting_int writes an integer setting by name.
set_setting_int :: proc "contextless" (name: string, v: i64) {
    i := Int(v)
    set_setting(name, variant_from_int(&i))
}

// set_setting_float writes a float setting by name.
set_setting_float :: proc "contextless" (name: string, v: f64) {
    f := Float(v)
    set_setting(name, variant_from_float(&f))
}

// set_setting_bool writes a bool setting by name.
set_setting_bool :: proc "contextless" (name: string, v: bool) {
    b := v
    set_setting(name, variant_from_bool(&b))
}

// set_setting_string writes a String setting by name from an Odin string (the temporary
// String and Variant are freed here).
set_setting_string :: proc "contextless" (name: string, v: string) {
    s := new_string_odin(v)
    defer free_string(s)
    sv := variant_from_string(&s)
    defer variant_destroy(&sv)
    set_setting(name, sv)
}

// ---- typed convenience getters (variant_to_* the result) ----

// get_setting_int reads an integer setting by name (0 when absent/non-int).
get_setting_int :: proc "contextless" (name: string) -> i64 {
    v := get_setting(name)
    defer variant_destroy(&v) // the setting may not actually be an int — free whatever came back
    return variant_to_int(&v)
}

// get_setting_float reads a float setting by name.
get_setting_float :: proc "contextless" (name: string) -> f64 {
    v := get_setting(name)
    defer variant_destroy(&v)
    return variant_to_float(&v)
}

// get_setting_bool reads a bool setting by name.
get_setting_bool :: proc "contextless" (name: string) -> bool {
    v := get_setting(name)
    defer variant_destroy(&v)
    return variant_to_bool(&v)
}

// get_setting_string reads a String setting by name and returns it as an Odin `string`
// allocated from `allocator` (`context.temp_allocator` by default, reset once per frame —
// pass a persistent allocator to keep it). Like gd.get_string, it needs a context.
get_setting_string :: proc(name: string, allocator := context.temp_allocator) -> string {
    v := get_setting(name)
    defer variant_destroy(&v)
    s := variant_to_string(&v)
    defer free_string(s)
    return gd_string_to_odin(s, allocator)
}
