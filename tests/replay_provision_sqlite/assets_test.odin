package replay_provision_sqlite_test

import "core:fmt"
import "core:testing"
import assets "godot:replay/assets"
import authority "godot:replay/authority"
import checkpoint "godot:replay/provision/checkpoint"
import provision_sqlite "godot:replay/provision/sqlite"
import authority_sqlite "godot:replay/authority/sqlite"
import provision "godot:replay/provision"
import net "godot:replay/net"
import schema "godot:replay/schema"
import transfer "godot:replay/transfer"
import f "publication_fixture"

asset_policy :: proc() -> checkpoint.Asset_Policy {
    return {collect = proc(_: rawptr, root: []u8, dst: []assets.Ref, codec: ^net.Checkpoint_Codec) -> (int, bool) {
            cp: net.Checkpoint(f.World, u8, u8, 1)
            defer net.checkpoint_destroy(&cp)

            if len(dst) < 2 || net.checkpoint_decode(&cp, root, f.model(), 55, codec = codec) != .None {
                return 0, false
            }

            copy(dst, cp.frame.state.images[:])
            return 2, true
        }, validate = proc(_: rawptr, _: assets.Ref, bytes: []u8) -> bool {
            return len(bytes) > 0 && bytes[0] == 'A'
        }}
}

asset_cache :: proc(cache: ^assets.Cache) -> [2]assets.Ref {
    assert(assets.cache_init(cache) == .None)
    first, e1 := assets.cache_put(cache, transmute([]u8)string("Asset first"))
    assert(e1 == .None)
    second, e2 := assets.cache_put(cache, transmute([]u8)string("Asset second"))
    assert(e2 == .None)
    return {first, second}
}

asset_unchecked_package :: proc(root: []u8, point: authority.Point, refs: []assets.Ref, cache: ^assets.Cache) -> []u8 {
    body, error := assets.bundle_encode(
        root,
        refs,
        cache,
        {epoch = point.scope.epoch, tick = point.archive.tick, content = point.scope.content},
    )
    assert(error == .None)
    defer delete(body)
    bytes := make([]u8, schema.HEADER_BYTES + len(body))
    assert(
        schema.pack_bytes(checkpoint.PACKAGE_SCHEMA, {kind = checkpoint.PACKAGE_KIND, epoch = point.scope.epoch, tick = point.archive.tick, content = point.scope.content}, body, bytes).error ==
        .None,
    )
    return bytes
}

@(test)
asset_complete_publication_reopens_into_an_empty_cache_without_granting_authority :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/assets-reopen.sqlite3", DIRECTORY)
    defer delete(path)
    cache: assets.Cache
    refs := asset_cache(&cache)
    defer assets.cache_destroy(&cache)
    x: f.Fixture
    f.open(&x, path, refs)
    defer f.close(&x)
    point, root := f.checkpoint(&x, 1)
    defer delete(root)
    _, missing := provision_sqlite.checkpoint_publish(
        &x.store,
        x.room.bundle.record,
        0,
        point,
        root,
        f.model(),
        assets = asset_policy(),
    )
    testing.expect_value(t, missing, provision_sqlite.Error.Schema)
    payload, encoded := checkpoint.package_encode(root, point, &cache, asset_policy())
    assert(encoded == .None)
    defer delete(payload)
    before := x.room.bundle.record
    publication, error := provision_sqlite.checkpoint_publish(
        &x.store,
        before,
        0,
        point,
        root,
        f.model(),
        payload = payload,
        assets = asset_policy(),
    )
    testing.expect_value(t, error, provision_sqlite.Error.None)
    retry, replayed := provision_sqlite.checkpoint_publish(
        &x.store,
        before,
        0,
        point,
        root,
        f.model(),
        payload = payload,
        assets = asset_policy(),
    )
    testing.expect(t, replayed == .None && retry == publication)
    assets.cache_destroy(&cache)
    provision.close(&x.room)
    provision_sqlite.close(&x.store)
    assert(provision_sqlite.open(&x.store, path) == .None)
    saved, found, loaded := provision_sqlite.checkpoint_load(&x.store, 44, 55, f.model(), assets = asset_policy())
    defer provision_sqlite.stored_checkpoint_destroy(&saved)
    testing.expect(
        t,
        found && loaded == .None && saved.publication == publication && len(saved.payload) > len(saved.bytes),
    )
    assert(assets.cache_init(&cache) == .None)
    testing.expect_value(
        t,
        checkpoint.package_install(saved.payload, saved.bytes, point, &cache, asset_policy()),
        checkpoint.Error.None,
    )
    testing.expect(t, assets.cache_has(&cache, refs[0]) && assets.cache_has(&cache, refs[1]) && cache.count == 2)
    stored, exists, read := provision_sqlite.load(&x.store, 44, 55)
    testing.expect(t, exists && read == .None && stored.record == before)
}

@(test)
missing_extra_invalid_assets_and_readonly_storage_do_not_replace_previous_publication :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/assets-reject.sqlite3", DIRECTORY)
    defer delete(path)
    cache: assets.Cache
    refs := asset_cache(&cache)
    defer assets.cache_destroy(&cache)
    x: f.Fixture
    f.open(&x, path, refs)
    defer f.close(&x)
    point, root := f.checkpoint(&x, 1)
    defer delete(root)
    payload, _ := checkpoint.package_encode(root, point, &cache, asset_policy())
    defer delete(payload)
    _, error := provision_sqlite.checkpoint_publish(
        &x.store,
        x.room.bundle.record,
        0,
        point,
        root,
        f.model(),
        payload = payload,
        assets = asset_policy(),
    )
    assert(error == .None)
    next, next_root := f.checkpoint(&x, 2)
    defer delete(next_root)
    missing := asset_unchecked_package(next_root, next, refs[:1], &cache)
    defer delete(missing)
    _, e1 := provision_sqlite.checkpoint_publish(
        &x.store,
        x.room.bundle.record,
        1,
        next,
        next_root,
        f.model(),
        payload = missing,
        assets = asset_policy(),
    )
    testing.expect_value(t, e1, provision_sqlite.Error.Schema)
    extra_ref, _ := assets.cache_put(&cache, transmute([]u8)string("Asset extra"))
    extra_refs := [3]assets.Ref{refs[0], refs[1], extra_ref}
    extra := asset_unchecked_package(next_root, next, extra_refs[:], &cache)
    defer delete(extra)
    _, e2 := provision_sqlite.checkpoint_publish(
        &x.store,
        x.room.bundle.record,
        1,
        next,
        next_root,
        f.model(),
        payload = extra,
        assets = asset_policy(),
    )
    testing.expect_value(t, e2, provision_sqlite.Error.Schema)
    next_payload, _ := checkpoint.package_encode(next_root, next, &cache, asset_policy())
    defer delete(next_payload)
    assert(authority_sqlite.sqlite3_exec(x.store.connection.db, "PRAGMA query_only=ON;", nil, nil, nil) == 0)
    _, e3 := provision_sqlite.checkpoint_publish(
        &x.store,
        x.room.bundle.record,
        1,
        next,
        next_root,
        f.model(),
        payload = next_payload,
        assets = asset_policy(),
    )
    testing.expect_value(t, e3, provision_sqlite.Error.Write)
    saved, found, loaded := provision_sqlite.checkpoint_load(&x.store, 44, 55, f.model(), assets = asset_policy())
    defer provision_sqlite.stored_checkpoint_destroy(&saved)
    testing.expect(
        t,
        found &&
        loaded == .None &&
        saved.publication.point == point &&
        transfer.hash(saved.payload) == transfer.hash(payload),
    )
    assert(authority_sqlite.sqlite3_exec(x.store.connection.db, "PRAGMA query_only=OFF;", nil, nil, nil) == 0)
    assert(
        authority_sqlite.sqlite3_exec(
            x.store.connection.db,
            "UPDATE replay_room_checkpoint_package SET bytes=zeroblob(0);",
            nil,
            nil,
            nil,
        ) ==
        0,
    )
    bad, exists, corrupt := provision_sqlite.checkpoint_load(&x.store, 44, 55, f.model(), assets = asset_policy())
    defer provision_sqlite.stored_checkpoint_destroy(&bad)
    testing.expect(t, !exists && corrupt == .Read && !bad.ready && len(bad.bytes) == 0 && len(bad.payload) == 0)
    testing.expect_value(t, transfer.hash(saved.payload), transfer.hash(payload))
}

@(test)
signed_asset_bundle_roundtrip_restores_from_durable_bytes_after_old_cache_is_destroyed :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/assets-protocol.sqlite3", DIRECTORY)
    defer delete(path)
    cache: assets.Cache
    refs := asset_cache(&cache)
    defer assets.cache_destroy(&cache)
    x := new(Protocol_Fixture)
    defer free(x)
    protocol_open(x, path, refs)
    defer protocol_close(x)
    x.backend.assets = asset_policy()
    point, root := f.checkpoint(&x.base, 1)
    defer delete(root)
    payload, encoded := checkpoint.package_encode(root, point, &cache, asset_policy())
    assert(encoded == .None)
    defer delete(payload)
    q := protocol_request(x, .Upload, 1, 0, point)
    q.payload = checkpoint.payload_for(point, payload)
    assert(checkpoint.client_begin(&x.client, q, payload) == .None)
    protocol_finish(x)
    testing.expect(t, x.client.phase == .Complete && x.client.reply.publication.point == point)
    assets.cache_destroy(&cache)
    x.now = 2500
    restore_fresh_owner(x)
    prepared: authority.Prepared
    defer authority.prepared_destroy(&prepared)
    publication := restore_download(x, &prepared)
    assert(assets.cache_init(&cache) == .None)
    testing.expect_value(
        t,
        checkpoint.package_install(x.client.saved.payload, prepared.bytes, point, &cache, asset_policy()),
        checkpoint.Error.None,
    )
    testing.expect(t, cache.count == 2 && assets.cache_has(&cache, refs[0]) && assets.cache_has(&cache, refs[1]))
    assert(checkpoint.client_restore(&x.client, &x.lease, publication, &prepared) == .None)
    protocol_finish(x)
    testing.expect(t, x.client.phase == .Complete && x.lease.view.epoch == 2)
}

@(test)
bundle_cache_install_and_transfer_size_limits_fail_without_partial_results :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/assets-capacity.sqlite3", DIRECTORY)
    defer delete(path)
    cache: assets.Cache
    refs := asset_cache(&cache)
    defer assets.cache_destroy(&cache)
    x: f.Fixture
    f.open(&x, path, refs)
    defer f.close(&x)
    point, root := f.checkpoint(&x, 1)
    defer delete(root)
    payload, _ := checkpoint.package_encode(root, point, &cache, asset_policy())
    defer delete(payload)
    small: assets.Cache
    assert(assets.cache_init(&small, {1, 128 * 1024, 128 * 1024}) == .None)
    defer assets.cache_destroy(&small)
    testing.expect_value(
        t,
        checkpoint.package_install(payload, root, point, &small, asset_policy()),
        checkpoint.Error.Capacity,
    )
    testing.expect(t, small.count == 0 && small.bytes == 0)
    bad_policy := asset_policy()
    bad_policy.validate = proc(_: rawptr, _: assets.Ref, _: []u8) -> bool {
        return false
    }
    testing.expect_value(
        t,
        checkpoint.package_install(payload, root, point, &small, bad_policy),
        checkpoint.Error.Schema,
    )
    testing.expect(t, small.count == 0)
    // The generic bundle's caller-selected limit is checked before allocation.
    too_large, limited := assets.bundle_encode(
        root,
        refs[:],
        &cache,
        {epoch = 1, content = 55, tick = point.archive.tick},
        limit = len(root),
    )
    testing.expect(t, limited == .Capacity && len(too_large) == 0)
}

@(test)
restore_commit_fails_if_asset_package_disappears_after_validation :: proc(t: ^testing.T) {
    path := fmt.aprintf("%s/assets-restore-guard.sqlite3", DIRECTORY)
    defer delete(path)
    cache: assets.Cache
    refs := asset_cache(&cache)
    defer assets.cache_destroy(&cache)
    x: f.Fixture
    f.open(&x, path, refs)
    defer f.close(&x)
    point, root := f.checkpoint(&x, 1)
    defer delete(root)
    payload, _ := checkpoint.package_encode(root, point, &cache, asset_policy())
    defer delete(payload)
    publication, error := provision_sqlite.checkpoint_publish(
        &x.store,
        x.room.bundle.record,
        0,
        point,
        root,
        f.model(),
        payload = payload,
        assets = asset_policy(),
    )
    assert(error == .None)
    descriptor := checkpoint.payload_for(point, payload)
    candidate := x.room.service.coordinator
    candidate.commit = proc(_: rawptr, _: u64, _: authority.Record) -> bool {
        return true
    }
    assert(authority.coordinator_recover_published(&candidate, {1, 1}, 1, 2, point, 2500) == .None)
    next := x.room.bundle
    next.record = candidate.record
    x.store.recovery_publication, x.store.recovery_payload = &publication, &descriptor

    defer {
        x.store.recovery_publication, x.store.recovery_payload = nil, nil
    }

    assert(
        authority_sqlite.sqlite3_exec(
            x.store.connection.db,
            "DELETE FROM replay_room_checkpoint_package;",
            nil,
            nil,
            nil,
        ) ==
        0,
    )
    testing.expect(
        t,
        !provision_sqlite.commit(&x.store, x.room.bundle.record.revision, next) && x.store.error == .Conflict,
    )
    stored, found, loaded := provision_sqlite.load(&x.store, 44, 55)
    testing.expect(t, found && loaded == .None && stored.record == x.room.bundle.record)
    bad, exists, invalid := provision_sqlite.checkpoint_load(&x.store, 44, 55, f.model(), assets = asset_policy())
    defer provision_sqlite.stored_checkpoint_destroy(&bad)
    testing.expect(t, !exists && invalid == .Schema && !bad.ready)
}
