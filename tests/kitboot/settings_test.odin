package kit_boot_test

// Engine-free checks for settings_merge, the merge of the Inspector's Session
// group into a game's Options and Network_Config: which value wins, what a zero
// means, and what the role readers answer. The scene's text fields are
// gd.String values, which the merge converts through the engine; a stub
// installed before any test runs stands in for that conversion and reads the
// test's Odin string straight out of the handle.

import "core:testing"
import "godot:gdext"
import gd "godot:godot"
import kboot "godot:kit/boot"
import "godot:launch"

// A gd.String for these tests: its handle holds a pointer to an Odin string.
text :: proc(s: ^string) -> gd.String {
    out: gd.String
    out.opaque[0] = uintptr(s)
    return out
}

@(init)
stub_string_conversion :: proc "contextless" () {
    gdext.string_to_utf8_chars = proc "c" (self: gdext.StringPtr, out: cstring, limit: i64) -> i64 {
        held := (cast(^gd.String)self).opaque[0]

        if held == 0 {
            return 0
        }

        s := (cast(^string)held)^

        if out != nil {
            dst := cast([^]u8)rawptr(out)

            for i in 0 ..< min(i64(len(s)), limit) {
                dst[i] = s[i]
            }
        }

        return i64(len(s))
    }
}

// A scene slot the merge only copies, never dereferences.
fake_lobby :: proc() -> gd.Packed_Scene {
    return cast(gd.Packed_Scene)rawptr(uintptr(0x1000))
}

scene_title := "SCENE TITLE"
scene_legend := "Arrows move"
scene_address := "10.0.0.2"

// Every row set, as a designer might leave them.
scene_settings :: proc() -> kboot.Settings {
    return {
        rows = {role = .Host, port = 5000, address = text(&scene_address)},
        title = text(&scene_title),
        legend = text(&scene_legend),
        min_players = 3,
        host_migration = true,
        profile = .Listen_Server_Action,
        tick_rate = 30,
        max_fps = 60,
        keep_vsync = true,
        lobby_scene = fake_lobby(),
    }
}

@(test)
settings_fill_what_the_code_leaves_unset :: proc(t: ^testing.T) {
    s := scene_settings()
    opts, cfg := kboot.settings_merge(&s, kboot.Options{env = "TEST"}, {})

    testing.expect_value(t, opts.env, "TEST") // wiring stays the code's
    testing.expect_value(t, opts.title, "SCENE TITLE")
    testing.expect_value(t, opts.status, "")
    testing.expect_value(t, opts.legend, "Arrows move")
    testing.expect_value(t, opts.role, launch.Role.Host)
    testing.expect_value(t, opts.min_players, 3)
    testing.expect(t, opts.host_migration, "the scene's Host Migration applies")
    testing.expect_value(t, opts.port, 5000)
    testing.expect_value(t, opts.address, "10.0.0.2")
    testing.expect_value(t, opts.signaling, "")
    testing.expect_value(t, opts.max_fps, 60)
    testing.expect(t, opts.keep_vsync, "the scene's Keep V-Sync applies")
    testing.expect(t, opts.lobby_scene == fake_lobby(), "the scene's lobby slot is lent to Options")
    testing.expect(t, opts.chat_scene == nil && opts.score_scene == nil, "empty slots stay empty")

    // A zero Network_Config takes the scene's profile and tick rate.
    want := kboot.network_profile(.Listen_Server_Action)
    want.session.tick_hz = 30
    testing.expect(t, cfg == want, "the scene's profile with the scene's tick rate")
}

@(test)
settings_lose_to_values_the_code_passes :: proc(t: ^testing.T) {
    s := scene_settings()
    code_cfg := kboot.network_profile(.Dedicated_Competitive)
    opts, cfg := kboot.settings_merge(
        &s,
        kboot.Options{title = "CODE TITLE", role = .Solo, min_players = 1, port = 7000, address = "192.0.2.1"},
        code_cfg,
    )

    testing.expect_value(t, opts.title, "CODE TITLE")
    testing.expect_value(t, opts.role, launch.Role.Solo)
    testing.expect_value(t, opts.min_players, 1)
    testing.expect_value(t, opts.port, 7000)
    testing.expect_value(t, opts.address, "192.0.2.1")
    testing.expect_value(t, opts.legend, "Arrows move") // still unset in code

    // An explicit Network_Config replaces the scene's profile and tick rate.
    testing.expect(t, cfg == code_cfg, "the code's Network_Config is kept whole")
}

@(test)
settings_zero_in_code_means_use_the_scene :: proc(t: ^testing.T) {
    s := scene_settings()
    opts, _ := kboot.settings_merge(&s, kboot.Options{min_players = 0, keep_vsync = false, port = 0}, {})

    testing.expect_value(t, opts.min_players, 3)
    testing.expect_value(t, opts.port, 5000)
    testing.expect(t, opts.keep_vsync, "keep_vsync = false in code cannot turn the scene's choice off")
}

@(test)
settings_of_a_new_node_are_the_framework_defaults :: proc(t: ^testing.T) {
    s := kboot.Settings {
        min_players = 2, // the export's default=2
    }
    opts, cfg := kboot.settings_merge(&s, {}, {})

    testing.expect(t, opts == kboot.Options{min_players = 2}, "a new node adds nothing but its shown default")
    testing.expect(t, cfg == kboot.network_profile(.Friends_Coop), "a new node selects Friends co-op")
}

@(test)
role_readers_fall_back_to_code_and_scene :: proc(t: ^testing.T) {
    // With no launch-setting prefix, only the fallbacks answer.
    b: kboot.Boot
    testing.expect_value(t, kboot.boot_role(&b), launch.Role.Lobby)
    b.default_role = .Watch // what boot_attach stores from Options.role
    testing.expect_value(t, kboot.boot_role(&b), launch.Role.Watch)

    s := scene_settings()
    testing.expect_value(t, kboot.settings_role(&s, ""), launch.Role.Host)
}
