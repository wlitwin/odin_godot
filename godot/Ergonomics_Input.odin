package godot

// Ergonomic helpers for InputMap — hand-written and owned here (binding regeneration only
// rewrites *.gen.odin).
//
// Action names may be any Odin string (see the STRINGS note in Ergonomics.odin).
//
// These let Odin code DEFINE input actions at runtime (the autoload-style "register the
// game's actions on _ready" pattern), wrapping the InputMap singleton
// (`singleton_input_map()`) plus the generated `input_map_*` procs and constructing the
// InputEvent* objects for you:
//
//     gd.action_add_key("fire", i64(gd.Key.Space))         // or a raw keycode
//     gd.action_add_mouse_button("fire", i64(gd.Mouse_Button.Left))
//     // (the binders define the action on first use; call gd.add_action
//     // yourself only to set a non-default analog deadzone)
//     ...
//     if gd.is_action_pressed("fire") { shoot() }
//
// Once registered, the action is visible to GDScript too (InputMap.has_action,
// Input.is_action_pressed, Input.action_press). Actions added at runtime are NOT written
// to project.godot; this is for in-session registration.

// add_action defines a new input action `name`. `deadzone` is the analog dead-zone
// threshold (matches Godot's default of 0.5).
add_action :: proc "contextless" (name: string, deadzone := f32(0.5)) {
    n := new_string_name_odin(name)
    defer free_string_name(n)
    input_map_add_action(singleton_input_map(), n, f64(deadzone))
}

// has_action reports whether action `name` is currently defined.
has_action :: proc "contextless" (name: string) -> bool {
    n := new_string_name_odin(name)
    defer free_string_name(n)
    return bool(input_map_has_action(singleton_input_map(), n))
}

// erase_action removes the action `name`.
erase_action :: proc "contextless" (name: string) {
    n := new_string_name_odin(name)
    defer free_string_name(n)
    input_map_erase_action(singleton_input_map(), n)
}

// Adding an event to an UNDEFINED action is a silent no-op plus a runtime
// error later at the poll site — the puttputt dogfood walked straight into
// it. The binders define the action themselves (Godot default deadzone) so
// the one-liner in the header comment is actually sufficient.
@(private = "file")
ensure_action :: proc "contextless" (im: Input_Map, n: String_Name) {
    if !bool(input_map_has_action(im, n)) {
        input_map_add_action(im, n, 0.5)
    }
}

// action_add_key binds a keyboard key to `action` (defining the action on first
// use). `keycode` is a Godot `Key` value (pass `i64(gd.Key.Space)` etc.); both
// keycode and physical_keycode are set so the binding works regardless of
// keyboard layout matching.
action_add_key :: proc "contextless" (action: string, keycode: i64) {
    im := singleton_input_map()
    ev := new_input_event_key()
    ref_counted_init_ref(ev)
    defer release_ref(ev)
    input_event_key_set_keycode(ev, Key(keycode))
    input_event_key_set_physical_keycode(ev, Key(keycode))
    n := new_string_name_odin(action)
    defer free_string_name(n)
    ensure_action(im, n)
    input_map_action_add_event(im, n, ev)
}

// action_add_mouse_button binds a mouse button to `action` (defining the action
// on first use). `button_index` is a Godot `Mouse_Button` value (pass
// `i64(gd.Mouse_Button.Left)` etc.).
action_add_mouse_button :: proc "contextless" (action: string, button_index: i64) {
    im := singleton_input_map()
    ev := new_input_event_mouse_button()
    ref_counted_init_ref(ev)
    defer release_ref(ev)
    input_event_mouse_button_set_button_index(ev, Mouse_Button(button_index))
    n := new_string_name_odin(action)
    defer free_string_name(n)
    ensure_action(im, n)
    input_map_action_add_event(im, n, ev)
}

// The runtime polling helpers below mirror Godot's `Input.*` method names (so a GDScript habit
// transfers directly), each collapsing the Input singleton + StringName construction + the
// exact_match/deadzone arguments.

// is_action_pressed reports whether `action` is currently held down.
is_action_pressed :: proc "contextless" (action: string) -> bool {
    n := new_string_name_odin(action)
    defer free_string_name(n)
    return bool(input_is_action_pressed(singleton_input(), n, false))
}

// is_action_just_pressed / is_action_just_released — true only on the frame the action's state
// changed (the usual "fire on press, not while held" check).
is_action_just_pressed :: proc "contextless" (action: string) -> bool {
    n := new_string_name_odin(action)
    defer free_string_name(n)
    return bool(input_is_action_just_pressed(singleton_input(), n, false))
}

is_action_just_released :: proc "contextless" (action: string) -> bool {
    n := new_string_name_odin(action)
    defer free_string_name(n)
    return bool(input_is_action_just_released(singleton_input(), n, false))
}

// get_action_strength — analog strength of `action` in 0..1 (1 for a pressed digital input).
get_action_strength :: proc "contextless" (action: string) -> f64 {
    n := new_string_name_odin(action)
    defer free_string_name(n)
    return input_get_action_strength(singleton_input(), n, false)
}

// get_axis — `positive` strength minus `negative` strength (e.g. "ui_right" minus "ui_left"), in
// -1..1. The classic 1-D movement input.
get_axis :: proc "contextless" (negative, positive: string) -> f64 {
    neg := new_string_name_odin(negative)
    defer free_string_name(neg)
    pos := new_string_name_odin(positive)
    defer free_string_name(pos)
    return input_get_axis(singleton_input(), neg, pos)
}

// get_vector — a 2-D input vector from four actions (the classic WASD / left-stick movement),
// already deadzone-clamped and length-limited by Godot. A negative `deadzone` (the default) uses
// each action's own configured deadzone.
get_vector :: proc "contextless" (
    negative_x, positive_x, negative_y, positive_y: string,
    deadzone := f32(-1),
) -> Vector2 {
    nx := new_string_name_odin(negative_x)
    defer free_string_name(nx)
    px := new_string_name_odin(positive_x)
    defer free_string_name(px)
    ny := new_string_name_odin(negative_y)
    defer free_string_name(ny)
    py := new_string_name_odin(positive_y)
    defer free_string_name(py)
    return input_get_vector(singleton_input(), nx, px, ny, py, f64(deadzone))
}

// action_press / action_release — synthesize an action press (optionally analog `strength`) or
// release, as if the player triggered it (handy for AI, replays, tests, on-screen buttons).
action_press :: proc "contextless" (action: string, strength := f32(1)) {
    n := new_string_name_odin(action)
    defer free_string_name(n)
    input_action_press(singleton_input(), n, f64(strength))
}

action_release :: proc "contextless" (action: string) {
    n := new_string_name_odin(action)
    defer free_string_name(n)
    input_action_release(singleton_input(), n)
}
