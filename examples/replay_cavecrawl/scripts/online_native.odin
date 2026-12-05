#+build darwin, linux
package replay_cavecrawl
import gd "godot:godot"
import "godot:launch"
import provision_sqlitegd "godot:replay/godot/provision_sqlite"
import rgd "godot:replay/godot"
import game "../shared/cave"

online_native_init :: proc(self: ^ReplayCave, local: bool) -> (rgd.Party_Storage, bool) {
    store := new(provision_sqlitegd.Party_Store)
    self.online.native = store
    path := gd.new_string_odin(launch.setting(CAVE_ENV, "rooms_db", "user://rooms.sqlite3"))
    defer gd.free_string(path)
    absolute := gd.project_settings_globalize_path(gd.singleton_project_settings(), path)
    defer gd.free_string(absolute)

    if !provision_sqlitegd.party_store_open(store, gd.gd_string_to_odin(absolute), game.CONTENT, true, local) {
        return {}, false
    }

    cert_path := launch.setting(CAVE_ENV, "room_ca")

    if cert_path != "" {
        cert := gd.new_x509_certificate()
        gd.ref_counted_init_ref(cert)
        defer online_unref(cert)
        cp := gd.new_string_odin(cert_path)
        defer gd.free_string(cp)

        if gd.x509_certificate_load(cert, cp) != .Ok {
            return {}, false
        }

        self.online.tls = gd.tls_options_client(cert, gd.string_empty())
    }

    return provision_sqlitegd.party_storage(store), true
}

online_native_close :: proc(self: ^ReplayCave) {
    if self.online.native != nil {
        store := cast(^provision_sqlitegd.Party_Store)self.online.native
        provision_sqlitegd.party_store_close(store)
        free(store)
    }
}
