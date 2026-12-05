#+build !darwin
#+build !linux
package replay_duel_service

import gd "godot:godot"
import p2p_provision "godot:replay/p2p/provision"

// Builds for this target do not include SQLite, which holds the private room
// inventory (storage_native.odin). These declarations have the same names and
// signatures so the service compiles here; opening storage reports that it is
// unavailable, and the service stops.
Store :: struct {}

// The SQLite store's error values.
Store_Error :: enum {
    None,
    Invalid,
    Open,
    Configuration,
    Schema,
    Read,
    Conflict,
    Write,
}

store_open :: proc(
    s: ^Store,
    path: string,
    create: bool = false,
    busy_ms: u32 = 100,
    allocator := context.allocator,
) -> Store_Error {
    gd.error("The duel service keeps its rooms in a SQLite database, which builds for this target do not include.")
    return .Open
}

store_close :: proc(s: ^Store) {}

store_load_all :: proc(s: ^Store, content: u64, dst: []p2p_provision.Bundle) -> (count: int, error: Store_Error) {
    return 0, .Open
}

store_commit :: proc(user: rawptr, expected: u64, next: p2p_provision.Bundle) -> bool {
    return false
}
