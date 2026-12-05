#+build darwin, linux
package replay_godot_shell

import "core:fmt"
import gd "godot:godot"
import "godot:launch"
import rgd "godot:replay/godot"
import adapter "godot:replay/godot/provision_sqlite"

// Native builds keep party credentials in a SQLite file, by default
// user://<name>_rooms.sqlite3 (the `rooms_db` setting overrides it). A
// `room_ca` setting names a PEM certificate trusted for the party service.
Party_Store :: adapter.Party_Store

@(private)
party_store_open :: proc(s: ^Shell($S, $C, $A, $E, $N), local: bool) -> (rgd.Party_Storage, bool) {
    path := gd.new_string_odin(
        launch.setting(s.config.env, "rooms_db", fmt.tprintf("user://%s_rooms.sqlite3", s.config.name)),
    )
    defer gd.free_string(path)
    absolute := gd.project_settings_globalize_path(gd.singleton_project_settings(), path)
    defer gd.free_string(absolute)

    if !adapter.party_store_open(&s.store, gd.gd_string_to_odin(absolute), s.config.content, true, local) {
        return {}, false
    }

    if certificate := launch.setting(s.config.env, "room_ca"); certificate != "" {
        cert := gd.new_x509_certificate()
        gd.ref_counted_init_ref(cert)
        defer unref(cert)
        file := gd.new_string_odin(certificate)
        defer gd.free_string(file)

        if gd.x509_certificate_load(cert, file) != .Ok {
            return {}, false
        }

        s.tls = gd.tls_options_client(cert, gd.string_empty())
    }

    return adapter.party_storage(&s.store), true
}

@(private)
party_store_close :: proc(store: ^Party_Store) {
    if store.path != "" {
        adapter.party_store_close(store)
    }
}
