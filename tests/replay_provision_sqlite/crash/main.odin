package main

import "core:fmt"
import "core:os"
import "core:time"
import authority "godot:replay/authority"
import authority_sqlite "godot:replay/authority/sqlite"
import provision "godot:replay/provision"
import provision_sqlite "godot:replay/provision/sqlite"
import schema "godot:replay/schema"

ADMIN :: provision.Secret {
    0 = 41,
}
INVITE :: provision.Secret {
    0 = 42,
}
CLAIM :: provision.Secret {
    0 = 43,
}

Owner :: struct {
    store: provision_sqlite.Store,
    stall: bool,
}

clock :: proc(_: rawptr) -> (u64, bool) {
    return 0, true
}

address :: proc() -> authority.Endpoint {
    e, _ := authority.endpoint("127.0.0.1", 45001)
    return e
}

commit :: proc(user: rawptr, expected: u64, next: provision.Bundle) -> bool {
    o := cast(^Owner)user

    if !o.stall {
        return provision_sqlite.commit(&o.store, expected, next)
    }

    // Crash inside the actual SQLite transaction containing a valid full join.
    s := &o.store
    assert(authority_sqlite.sqlite3_exec(s.connection.db, "BEGIN IMMEDIATE;", nil, nil, nil) == 0)
    assert(
        schema.pack(&s.codec, next, {kind = 0x5052, epoch = 1, tick = next.record.revision, content = 55}, s.buffer).error ==
        .None,
    )
    statement: authority_sqlite.Statement
    assert(
        authority_sqlite.sqlite3_prepare_v2(
            s.connection.db,
            "UPDATE replay_provision SET value=?1;",
            -1,
            &statement,
            nil,
        ) ==
        0,
    )
    assert(authority_sqlite.sqlite3_bind_blob(statement, 1, raw_data(s.buffer), i32(len(s.buffer)), nil) == 0)
    assert(authority_sqlite.sqlite3_step(statement) == 101)
    authority_sqlite.sqlite3_finalize(statement)
    fmt.println("REPLAY_PROVISION_UNCOMMITTED")

    for {
        time.sleep(100 * time.Millisecond)
    }
}

main :: proc() {
    assert(len(os.args) == 3)
    mode, path := os.args[1], os.args[2]
    o: Owner
    r: provision.Room
    assert(provision_sqlite.open(&o.store, path, mode == "create") == .None)
    defer provision_sqlite.close(&o.store)
    defer provision.close(&r)

    if mode == "create" {
        b, err := provision.make_room(44, 55, ADMIN, address())
        assert(err == .None)
        assert(provision.open(&r, b, commit, &o, {read = clock}) == .None)
        _, error := provision.invite(&r, ADMIN, INVITE, .Trusted_Peer)
        assert(error == .None)
        assert(authority.coordinator_start(&r.service.coordinator, {1, 1}, 1, 0) == .None)
        fmt.println("REPLAY_PROVISION_CREATED")
        return
    }

    b, found, err := provision_sqlite.load(&o.store, 44, 55)
    assert(found && err == .None)

    if mode == "verify-uncommitted" {
        assert(b.record.members[1] == (authority.Member{}) && b.invites[0].remaining == 1)
    }

    if mode == "verify-committed" {
        assert(b.record.members[1].identity.member == 2 && b.invites[0].remaining == 0)
    }

    assert(provision.open(&r, b, commit, &o, {read = clock}) == .None)
    o.stall = mode == "uncommitted"
    g, error := provision.join(&r, {44, INVITE}, CLAIM, address())
    assert(error == .None)
    assert(g.identity == (authority.Identity{2, 1}) && g.can_host && g.trusted_authority)

    if mode == "committed" {
        fmt.println("REPLAY_PROVISION_COMMITTED")

        for {
            time.sleep(100 * time.Millisecond)
        }
    }

    if mode == "verify-committed" {
        assert(g.key == b.enrollments[1].key && g.token == b.enrollments[1].token)
    }

    assert(r.bundle.record.epoch == 1 && r.service.coordinator.restarted && !r.service.coordinator.active)
    fmt.printf(
        "REPLAY_PROVISION_CRASH_OK mode=%s epoch=%d generation=%d members=2 remaining=0\n",
        mode,
        r.bundle.record.epoch,
        r.bundle.record.coordinator_generation,
    )
}
