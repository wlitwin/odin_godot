package replay_provision_sqlite_test

import "core:fmt"
import "core:testing"
import provision "godot:replay/provision"
import provision_sqlite "godot:replay/provision/sqlite"
import authority_sqlite "godot:replay/authority/sqlite"
import schema "godot:replay/schema"

@(test)
archived_bundle_is_exact_private_history_and_remains_reserved_after_restart :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/room-archive.sqlite3", DIRECTORY)
    defer delete(path)
    s: provision_sqlite.Store
    r: provision.Room
    setup(&s, &r, path)
    defer provision_sqlite.close(&s)
    defer provision.close(&r)
    before := r.bundle
    testing.expect(t, provision_sqlite.archive(&s, before))
    _, found, error := provision_sqlite.load(&s, 44, 55)
    testing.expect(t, !found && error == .None)
    testing.expect_value(t, provision_sqlite.creation_guard(&s, 44), provision.Error.Denied)
    statement: authority_sqlite.Statement
    assert(
        authority_sqlite.sqlite3_prepare_v2(
            s.connection.db,
            "SELECT value FROM replay_provision_archive;",
            -1,
            &statement,
            nil,
        ) ==
        0,
    )
    assert(authority_sqlite.sqlite3_step(statement) == 100)
    size := authority_sqlite.sqlite3_column_bytes(statement, 0)
    data := authority_sqlite.sqlite3_column_blob(statement, 0)
    archived: provision.Bundle
    _, decoded := schema.unpack(
        &s.codec,
        &archived,
        (cast([^]u8)data)[:int(size)],
        {kind = 0x5052, epoch = u64(provision.VERSION), content = 55},
    )
    testing.expect(t, decoded.error == .None && archived == before)
    authority_sqlite.sqlite3_finalize(statement)
    provision_sqlite.close(&s)
    assert(provision_sqlite.open(&s, path) == .None)
    testing.expect_value(t, provision_sqlite.creation_guard(&s, 44), provision.Error.Denied)
    inventory: [provision.MAX_ROOMS]provision.Bundle
    count, loaded := provision_sqlite.load_all(&s, 55, inventory[:])
    testing.expect(t, loaded == .None && count == 0)
    replacement, created := provision.make_room(44, 55, {0 = 99}, address())
    assert(created == .None)
    testing.expect(t, !provision_sqlite.commit(&s, 0, replacement))
}

@(test)
archive_cas_and_ignored_delete_cannot_remove_or_duplicate_active_state :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/room-archive-atomic.sqlite3", DIRECTORY)
    defer delete(path)
    s: provision_sqlite.Store
    r: provision.Room
    setup(&s, &r, path)
    defer provision_sqlite.close(&s)
    defer provision.close(&r)
    stale := r.bundle
    _, issued := provision.invite(&r, ADMIN, INVITE, .Player)
    assert(issued == .None)
    current := r.bundle
    testing.expect(t, !provision_sqlite.archive(&s, stale))
    assert(
        authority_sqlite.sqlite3_exec(
            s.connection.db,
            "CREATE TRIGGER refuse_archive BEFORE DELETE ON replay_provision BEGIN SELECT RAISE(IGNORE); END;",
            nil,
            nil,
            nil,
        ) ==
        0,
    )
    testing.expect(t, !provision_sqlite.archive(&s, current))
    loaded, found, error := provision_sqlite.load(&s, 44, 55)
    testing.expect(t, found && error == .None && loaded == current)
    testing.expect_value(t, provision_sqlite.creation_guard(&s, 44), provision.Error.None)
}
