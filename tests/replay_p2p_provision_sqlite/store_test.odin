package p2p_store_test

import "core:crypto"
import "core:fmt"
import "core:os"
import "core:testing"
import authority "godot:replay/authority"
import authority_sqlite "godot:replay/authority/sqlite"
import provision "godot:replay/provision"
import p2p_provision "godot:replay/p2p/provision"
import p2p_provision_sqlite "godot:replay/p2p/provision/sqlite"

DIRECTORY :: #config(REPLAY_P2P_PROVISION_TEST_DIR, "/tmp")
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

entropy :: proc(_: rawptr, dst: []u8) -> bool {
    crypto.rand_bytes(dst)
    return true
}

address :: proc() -> authority.Endpoint {
    e, _ := authority.endpoint("127.0.0.1", 45001)
    return e
}

setup :: proc(s: ^p2p_provision_sqlite.Store, r: ^p2p_provision.Room, path: string, players: u8 = 2, room: u64 = 871) {
    assert(p2p_provision_sqlite.open(s, path, true) == .None)
    b, error := p2p_provision.make_room(room, 55, players, ADMIN, address(), {read = entropy})
    assert(error == .None)
    assert(p2p_provision.open(r, b, p2p_provision_sqlite.commit, s, {read = clock}, {}, {read = entropy}) == .None)
}

@(test)
restart_preserves_count_keys_and_exact_enrollment_retry :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/restart.sqlite3", DIRECTORY)
    defer delete(path)
    s: p2p_provision_sqlite.Store
    r: p2p_provision.Room
    setup(&s, &r, path)
    defer p2p_provision_sqlite.close(&s)
    defer p2p_provision.close(&r)
    ticket, error := p2p_provision.invite(&r, ADMIN, INVITE)
    testing.expect_value(t, error, provision.Error.None)
    g, joined := p2p_provision.join(&r, ticket, CLAIM, address())
    testing.expect_value(t, joined, provision.Error.None)
    before := r.bundle
    p2p_provision.close(&r)
    p2p_provision_sqlite.close(&s)
    testing.expect_value(t, p2p_provision_sqlite.open(&s, path), p2p_provision_sqlite.Error.None)
    loaded, found, err := p2p_provision_sqlite.load(&s, 871, 55)
    testing.expect(t, found && err == .None && loaded == before)
    testing.expect_value(
        t,
        p2p_provision.open(&r, loaded, p2p_provision_sqlite.commit, &s, {read = clock}, {}, {read = entropy}),
        provision.Error.None,
    )
    retry, retried := p2p_provision.join(&r, ticket, CLAIM, address())
    testing.expect(t, retried == .None && retry == g && !g.can_host && !g.trusted_authority)
    reg, ready := p2p_provision.registry(&r)
    testing.expect(t, ready == .None && reg.match.count == 2 && reg.credentials[1].key == g.key)
    // A caller cannot silently reinterpret the room as a larger match.
    changed := r.bundle
    changed.players = 3
    changed.enrollment.record.revision += 1
    testing.expect(
        t,
        !p2p_provision_sqlite.commit(&s, r.bundle.enrollment.record.revision, changed) && s.error == .Conflict,
    )
    _, _, wrong := p2p_provision_sqlite.load(&s, 871, 56)
    testing.expect_value(t, wrong, p2p_provision_sqlite.Error.Read)
}

@(test)
concurrent_owner_and_readonly_store_fence_unpublished_credentials :: proc(t: ^testing.T) {
    for mode in 0 ..< 2 {
        path := fmt.aprintf("%s/conflict-%d.sqlite3", DIRECTORY, mode)
        defer delete(path)
        s, other: p2p_provision_sqlite.Store
        r, restarted: p2p_provision.Room
        setup(&s, &r, path)
        ticket, _ := p2p_provision.invite(&r, ADMIN, INVITE)

        if mode == 0 {
            assert(p2p_provision_sqlite.open(&other, path) == .None)
            b, found, error := p2p_provision_sqlite.load(&other, 871, 55)
            assert(found && error == .None)
            assert(
                p2p_provision.open(
                    &restarted,
                    b,
                    p2p_provision_sqlite.commit,
                    &other,
                    {read = clock},
                    {},
                    {read = entropy},
                ) ==
                .None,
            )
        } else {
            assert(authority_sqlite.sqlite3_exec(s.connection.db, "PRAGMA query_only=ON;", nil, nil, nil) == 0)
        }

        g, error := p2p_provision.join(&r, ticket, CLAIM, address())
        testing.expect(t, error == .Storage && g == (provision.Grant{}))
        _, unavailable := p2p_provision.registry(&r)
        testing.expect_value(t, unavailable, provision.Error.Storage)
        b, found, err := p2p_provision_sqlite.load(&s, 871, 55)
        testing.expect(
            t,
            found &&
            err == .None &&
            b.players == 2 &&
            b.enrollment.invites[0].remaining == 1 &&
            b.enrollment.record.members[1] == (authority.Member{}),
        )
        p2p_provision.close(&restarted)
        p2p_provision.close(&r)
        p2p_provision_sqlite.close(&other)
        p2p_provision_sqlite.close(&s)
    }
}

@(test)
inventory_and_private_file_validation_fail_without_partial_results :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/inventory.sqlite3", DIRECTORY)
    defer delete(path)
    s: p2p_provision_sqlite.Store
    r, other: p2p_provision.Room
    setup(&s, &r, path)
    defer p2p_provision_sqlite.close(&s)
    defer p2p_provision.close(&r)
    defer p2p_provision.close(&other)
    b, error := p2p_provision.make_room(872, 55, 3, {0 = 50}, address(), {read = entropy})
    testing.expect_value(t, error, provision.Error.None)
    testing.expect_value(
        t,
        p2p_provision.open(&other, b, p2p_provision_sqlite.commit, &s, {read = clock}, {}, {read = entropy}),
        provision.Error.None,
    )
    dst: [2]p2p_provision.Bundle
    count, err := p2p_provision_sqlite.load_all(&s, 55, dst[:])
    testing.expect(t, err == .None && count == 2 && dst[0].players == 2 && dst[1].players == 3)
    before := dst
    count, err = p2p_provision_sqlite.load_all(&s, 55, dst[:1])
    testing.expect(t, err == .Configuration && count == 0 && dst == before)
    count, err = p2p_provision_sqlite.load_all(&s, 56, dst[:])
    testing.expect(t, err == .Read && count == 0 && dst == before)
    testing.expect(
        t,
        authority_sqlite.sqlite3_exec(
            s.connection.db,
            "UPDATE replay_p2p_provision SET value=zeroblob(1);",
            nil,
            nil,
            nil,
        ) ==
        0,
    )
    count, err = p2p_provision_sqlite.load_all(&s, 55, dst[:])
    testing.expect(t, err == .Read && count == 0 && dst == before)
    p2p_provision.close(&other)
    p2p_provision.close(&r)
    p2p_provision_sqlite.close(&s)
    info, e := os.lstat(path, context.allocator)
    defer os.file_info_delete(info, context.allocator)
    testing.expect(t, e == nil && info.mode == (os.Permissions{.Read_User, .Write_User}))
    testing.expect(t, os.chmod(path, os.perm(0o644)) == nil)
    testing.expect_value(t, p2p_provision_sqlite.open(&s, path), p2p_provision_sqlite.Error.Configuration)
}
