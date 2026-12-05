#+build !darwin
#+build !linux
package replay_room_service

import gd "godot:godot"
import net "godot:replay/net"
import provision "godot:replay/provision"
import checkpoint "godot:replay/provision/checkpoint"

// Builds for this target do not include SQLite, which holds each game's rooms
// and checkpoints (storage_native.odin), or a file system for the databases.
// These declarations have the same names and signatures so the service
// compiles here; opening storage reports that it is unavailable, and the
// service stops.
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

Checkpoint_Backend :: struct($S, $C, $A, $E: typeid, $N: int) {
    store:  ^Store,
    model:  net.Model(S, C, A, E, N),
    assets: checkpoint.Asset_Policy,
}

store_open :: proc(
    s: ^Store,
    path: string,
    create: bool = false,
    busy_ms: u32 = 100,
    allocator := context.allocator,
) -> Store_Error {
    storage_unavailable()
    return .Open
}

store_close :: proc(s: ^Store) {}

store_load_all :: proc(s: ^Store, content: u64, dst: []provision.Bundle) -> (count: int, error: Store_Error) {
    return 0, .Open
}

store_commit :: proc(user: rawptr, expected: u64, next: provision.Bundle) -> bool {
    return false
}

store_creation_guard :: proc(user: rawptr, room: u64) -> provision.Error {
    return .Storage
}

store_archive :: proc(user: rawptr, expected: provision.Bundle) -> bool {
    return false
}

store_checkpoint_backend :: proc(b: ^Checkpoint_Backend($S, $C, $A, $E, $N)) -> checkpoint.Backend {
    return {}
}

file_exists :: proc(path: string) -> bool {
    return false
}

private_directory_make :: proc(path: string) -> bool {
    storage_unavailable()
    return false
}

file_write :: proc(path: string, text: string) -> bool {
    return false
}

@(private = "file")
storage_unavailable :: proc() {
    gd.error(
        "The room service keeps its rooms in SQLite databases on disk, which builds for this target do not include.",
    )
}
