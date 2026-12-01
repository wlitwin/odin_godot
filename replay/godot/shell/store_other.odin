#+build !darwin
#+build !linux
package replay_godot_shell

import gd "godot:godot"
import rgd "godot:replay/godot"

// Web builds keep party credentials in browser storage inside Party itself.
// Other native platforms have no credential store, so a party cannot open.
Party_Store :: struct {}

@(private)
party_store_open :: proc(s: ^Shell($S, $C, $A, $E, $N), local: bool) -> (rgd.Party_Storage, bool) {
    return {}, gd.IS_WEB
}

@(private)
party_store_close :: proc(store: ^Party_Store) {}
