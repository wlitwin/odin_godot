package replay_provision_sqlite_test

import "core:fmt"
import "core:os"
import "core:testing"
import authority "godot:replay/authority"
import authority_sqlite "godot:replay/authority/sqlite"
import provision "godot:replay/provision"
import provision_sqlite "godot:replay/provision/sqlite"

DIRECTORY :: #config(REPLAY_PROVISION_TEST_DIR, "/tmp")
ADMIN :: provision.Secret {
    0 = 41,
}
INVITE :: provision.Secret {
    0 = 42,
}
CLAIM :: provision.Secret {
    0 = 43,
}

clock :: proc(_: rawptr) -> (u64, bool) {
    return 0, true
}

address :: proc() -> authority.Endpoint {
    e, _ := authority.endpoint("127.0.0.1", 45001)
    return e
}

setup :: proc(s: ^provision_sqlite.Store, r: ^provision.Room, path: string) {
    assert(provision_sqlite.open(s, path, true) == .None)
    b, err := provision.make_room(44, 55, ADMIN, address())
    assert(err == .None)
    assert(provision.open(r, b, provision_sqlite.commit, s, {read = clock}) == .None)
}

@(test)
durable_join_retry_and_authority_updates_share_one_revision :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/reopen.sqlite3", DIRECTORY)
    defer delete(path)
    s: provision_sqlite.Store
    r: provision.Room
    setup(&s, &r, path)
    defer provision_sqlite.close(&s)
    defer provision.close(&r)
    ticket, err := provision.invite(&r, ADMIN, INVITE, .Trusted_Peer)
    testing.expect_value(t, err, provision.Error.None)
    g, error := provision.join(&r, ticket, CLAIM, address())
    testing.expect_value(t, error, provision.Error.None)
    testing.expect_value(t, authority.coordinator_start(&r.service.coordinator, {1, 1}, 1, 0), authority.Error.None)
    testing.expect_value(
        t,
        authority.coordinator_nominate(&r.service.coordinator, {1, 1}, 1, g.identity, 9, 0),
        authority.Error.None,
    )
    before := r.bundle
    provision.close(&r)
    provision_sqlite.close(&s)
    testing.expect_value(t, provision_sqlite.open(&s, path), provision_sqlite.Error.None)
    loaded, found, load_error := provision_sqlite.load(&s, 44, 55)
    testing.expect(t, found && load_error == .None)
    testing.expect_value(t, loaded, before)
    testing.expect_value(
        t,
        provision.open(&r, loaded, provision_sqlite.commit, &s, {read = clock}),
        provision.Error.None,
    )
    revision := r.bundle.record.revision
    retry, retry_error := provision.join(&r, ticket, CLAIM, address())
    testing.expect_value(t, retry_error, provision.Error.None)
    testing.expect_value(t, retry, g)
    testing.expect_value(t, r.bundle.record.revision, revision)
    testing.expect(t, r.service.coordinator.restarted && !r.service.coordinator.active)
    testing.expect_value(t, r.bundle.record.coordinator_generation, u64(2))
    testing.expect_value(t, r.bundle.record.epoch, u64(1))
    _, _, wrong_content := provision_sqlite.load(&s, 44, 56)
    testing.expect_value(t, wrong_content, provision_sqlite.Error.Read)
}

@(test)
another_process_revision_and_readonly_database_cannot_publish_join_credentials :: proc(t: ^testing.T) {
    for mode in 0 ..< 2 {
        path := fmt.aprintf("%s/conflict-%d.sqlite3", DIRECTORY, mode)
        defer delete(path)
        s, other: provision_sqlite.Store
        r, restarted: provision.Room
        setup(&s, &r, path)
        ticket, _ := provision.invite(&r, ADMIN, INVITE, .Player)

        if mode == 0 {
            assert(provision_sqlite.open(&other, path) == .None)
            b, found, err := provision_sqlite.load(&other, 44, 55)
            assert(found && err == .None)
            assert(provision.open(&restarted, b, provision_sqlite.commit, &other, {read = clock}) == .None)
        } else {
            assert(authority_sqlite.sqlite3_exec(s.connection.db, "PRAGMA query_only=ON;", nil, nil, nil) == 0)
        }

        g, err := provision.join(&r, ticket, CLAIM, address())
        testing.expect_value(t, err, provision.Error.Storage)
        testing.expect_value(t, g, provision.Grant{})
        testing.expect(t, r.service.coordinator.poisoned)
        b, found, error := provision_sqlite.load(&s, 44, 55)
        testing.expect(
            t,
            found && error == .None && b.record.members[1] == (authority.Member{}) && b.invites[0].remaining == 1,
        )
        provision.close(&restarted)
        provision.close(&r)
        provision_sqlite.close(&other)
        provision_sqlite.close(&s)
    }
}

@(test)
private_file_modes_missing_files_and_corrupt_storage_fail_without_recreation :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/private.sqlite3", DIRECTORY)
    defer delete(path)
    s: provision_sqlite.Store
    r: provision.Room
    testing.expect_value(t, provision_sqlite.open(&s, path), provision_sqlite.Error.Open)
    setup(&s, &r, path)
    defer provision.close(&r)
    defer provision_sqlite.close(&s)
    info, err := os.lstat(path, context.allocator)
    defer os.file_info_delete(info, context.allocator)
    testing.expect(t, err == nil && info.mode == (os.Permissions{.Read_User, .Write_User}))
    testing.expect_value(
        t,
        authority_sqlite.sqlite3_exec(
            s.connection.db,
            "UPDATE replay_provision SET value=zeroblob(1);",
            nil,
            nil,
            nil,
        ),
        i32(0),
    )
    _, found, error := provision_sqlite.load(&s, 44, 55)
    testing.expect(t, !found && error == .Read)
    provision.close(&r)
    provision_sqlite.close(&s)
    testing.expect_value(t, provision_sqlite.open(&s, path, true), provision_sqlite.Error.None)
    _, found, error = provision_sqlite.load(&s, 44, 55)
    testing.expect(t, !found && error == .Read)
    provision_sqlite.close(&s)
    testing.expect(t, os.chmod(path, os.perm(0o644)) == nil)
    testing.expect_value(t, provision_sqlite.open(&s, path, true), provision_sqlite.Error.Configuration)
    info2, _ := os.lstat(path, context.allocator)
    defer os.file_info_delete(info2, context.allocator)
    testing.expect_value(t, info2.mode, os.perm(0o644))
}

@(test)
startup_inventory_is_bounded_and_transactional :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/inventory.sqlite3", DIRECTORY)
    defer delete(path)
    s: provision_sqlite.Store
    r, second: provision.Room
    setup(&s, &r, path)
    defer provision_sqlite.close(&s)
    defer provision.close(&r)
    defer provision.close(&second)
    b, err := provision.make_room(45, 55, {0 = 49}, address())
    testing.expect_value(t, err, provision.Error.None)
    testing.expect_value(
        t,
        provision.open(&second, b, provision_sqlite.commit, &s, {read = clock}),
        provision.Error.None,
    )
    dst: [2]provision.Bundle
    count, error := provision_sqlite.load_all(&s, 55, dst[:])
    testing.expect(t, error == .None && count == 2)
    testing.expect(t, dst[0].record.room == 44 && dst[1].record.room == 45)
    before := dst
    count, error = provision_sqlite.load_all(&s, 55, dst[:1])
    testing.expect(t, error == .Configuration && count == 0 && dst == before)
    count, error = provision_sqlite.load_all(&s, 56, dst[:])
    testing.expect(t, error == .Read && count == 0 && dst == before)
    testing.expect_value(
        t,
        authority_sqlite.sqlite3_exec(
            s.connection.db,
            "UPDATE replay_provision SET value=zeroblob(1) WHERE room=x'2d00000000000000';",
            nil,
            nil,
            nil,
        ),
        i32(0),
    )
    count, error = provision_sqlite.load_all(&s, 55, dst[:])
    testing.expect(t, error == .Read && count == 0 && dst == before)
}
