package replay_authority_sqlite_test

import "core:fmt"
import "core:testing"
import authority "godot:replay/authority"
import authority_sqlite "godot:replay/authority/sqlite"

DIRECTORY :: #config(REPLAY_SQLITE_TEST_DIR, "/tmp")

@(test)
sqlite_reopen_preserves_epoch_and_rejects_stale_cas_from_another_connection :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/reopen.sqlite3", DIRECTORY)
    defer delete(path)
    s, other: authority_sqlite.Store
    defer authority_sqlite.close(&s)
    defer authority_sqlite.close(&other)
    testing.expect_value(t, authority_sqlite.open(&s, path), authority_sqlite.Error.Open)
    testing.expect_value(t, authority_sqlite.open(&s, path, true), authority_sqlite.Error.None)
    record := authority.record_make(17, 18, {1, 1})
    address, _ := authority.endpoint("127.0.0.1", 45500)
    record.members[0] = {
        identity          = {1, 1},
        endpoint          = address,
        enabled           = true,
        can_host          = true,
        trusted_authority = true,
    }
    c: authority.Coordinator
    testing.expect_value(
        t,
        authority.coordinator_init(&c, record, authority_sqlite.commit, &s, 0),
        authority.Error.None,
    )
    testing.expect_value(t, authority.coordinator_start(&c, {1, 1}, 1, 0), authority.Error.None)
    testing.expect_value(t, authority_sqlite.open(&other, path), authority_sqlite.Error.None)
    loaded, found, err := authority_sqlite.load(&other, 17, 18)
    testing.expect(t, found)
    testing.expect_value(t, err, authority_sqlite.Error.None)
    testing.expect_value(t, loaded.epoch, u64(1))
    restarted: authority.Coordinator
    testing.expect_value(
        t,
        authority.coordinator_init(&restarted, loaded, authority_sqlite.commit, &other, 100),
        authority.Error.None,
    )
    testing.expect_value(t, authority.coordinator_renew(&c, {1, 1}, 1, 2, 10, 100), authority.Error.Storage)
    testing.expect_value(t, s.error, authority_sqlite.Error.Conflict)
    authority_sqlite.close(&other)
    authority_sqlite.close(&s)
    testing.expect_value(t, authority_sqlite.open(&s, path), authority_sqlite.Error.None)
    loaded, found, err = authority_sqlite.load(&s, 17, 18)
    testing.expect(t, found && err == .None)
    testing.expect_value(t, loaded.epoch, u64(1))
    testing.expect_value(t, loaded.coordinator_generation, u64(2))
}

@(test)
sqlite_write_failure_cannot_publish_a_grant_or_replace_the_prior_record :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/failure.sqlite3", DIRECTORY)
    defer delete(path)
    s: authority_sqlite.Store
    defer authority_sqlite.close(&s)
    authority_sqlite.open(&s, path, true)
    record := authority.record_make(19, 20, {1, 1})
    address, _ := authority.endpoint("127.0.0.1", 45500)
    record.members[0] = {
        identity          = {1, 1},
        endpoint          = address,
        enabled           = true,
        can_host          = true,
        trusted_authority = true,
    }
    c: authority.Coordinator
    authority.coordinator_init(&c, record, authority_sqlite.commit, &s, 0)
    testing.expect_value(t, authority_sqlite.sqlite3_exec(s.db, "PRAGMA query_only=ON;", nil, nil, nil), i32(0))
    testing.expect_value(t, authority.coordinator_start(&c, {1, 1}, 1, 0), authority.Error.Storage)
    loaded, found, err := authority_sqlite.load(&s, 19, 20)
    testing.expect(t, found && err == .None)
    testing.expect_value(t, loaded.epoch, u64(0))
    testing.expect(t, c.poisoned)
}
