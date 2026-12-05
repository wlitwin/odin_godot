#+build darwin, linux
package replay_room_service

import "core:os"
import provision_sqlite "godot:replay/provision/sqlite"

// Each game's rooms and checkpoints live in a SQLite database on disk, which
// desktop and server builds include. storage_other.odin declares the same
// names for other targets, where the service stops when it opens storage.
Store :: provision_sqlite.Store
Store_Error :: provision_sqlite.Error
Checkpoint_Backend :: provision_sqlite.Checkpoint_Backend

store_open :: provision_sqlite.open
store_close :: provision_sqlite.close
store_load_all :: provision_sqlite.load_all
store_commit :: provision_sqlite.commit
store_creation_guard :: provision_sqlite.creation_guard
store_archive :: provision_sqlite.archive
store_checkpoint_backend :: provision_sqlite.checkpoint_backend

file_exists :: proc(path: string) -> bool {
    return os.exists(path)
}

// Creates a directory only the service's user can read, write and enter.
private_directory_make :: proc(path: string) -> bool {
    return os.make_directory(path, {.Read_User, .Write_User, .Execute_User}) == nil
}

file_write :: proc(path: string, text: string) -> bool {
    return os.write_entire_file(path, text) == nil
}
