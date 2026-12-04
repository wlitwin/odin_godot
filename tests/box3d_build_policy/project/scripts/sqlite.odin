package box3d_policy_probe

// The system SQLite is an ordinary dynamic dependency of this script library.
foreign import sqlite "system:sqlite3"

foreign sqlite {
    sqlite3_libversion_number :: proc "c" () -> i32 ---
}

@(gd_method)
probe_sqlite_version :: proc(self: ^Probe) -> int {
    return int(sqlite3_libversion_number())
}
