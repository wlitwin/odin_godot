package play

// play/actions installs an input map from a table of (action, key) and
// (action, mouse button) rows. Installing is idempotent: a scene reload runs
// ready() again, and a second add would stack duplicate events, so the install
// returns early when the first action already exists.
//
//	play.actions_install(
//	    {{"sy_up", .W}, {"sy_down", .S}, {"sy_talk", .Enter}},
//	    {{"sy_fire", .Left}, {"sy_ping", .Middle}},
//	)
//
// Gamepad axes/buttons stay yours (their deadzone/threshold knobs are
// per-game); these two tables cover keyboard and mouse bindings.

import gd "godot:godot"

Key_Row :: struct {
    action: string,
    key:    gd.Key,
}

Mouse_Row :: struct {
    action: string,
    button: gd.Mouse_Button,
}

actions_install :: proc "contextless" (keys: []Key_Row, mice: []Mouse_Row = nil) {
    if len(keys) > 0 && gd.has_action(keys[0].action) {
        return // a scene reload ran ready again; the map is already installed
    }

    if len(keys) == 0 && len(mice) > 0 && gd.has_action(mice[0].action) {
        return
    }

    for k in keys {
        gd.add_action(k.action)
        gd.action_add_key(k.action, i64(k.key))
    }

    for m in mice {
        gd.add_action(m.action)
        gd.action_add_mouse_button(m.action, i64(m.button))
    }
}
