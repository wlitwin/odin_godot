package replay_assets_test

import "core:testing"
import assets "godot:replay/assets"
import r "godot:replay"
import schema "godot:replay/schema"

@(test)
references_are_portable_and_cache_reads_do_not_mutate_content :: proc(t: ^testing.T) {
    c: assets.Cache
    testing.expect_value(t, assets.cache_init(&c), assets.Error.None)
    defer assets.cache_destroy(&c)
    bytes := [4]u8{1, 2, 3, 4}
    ref, err := assets.cache_put(&c, bytes[:])
    testing.expect_value(t, err, assets.Error.None)
    bytes[0] = 9
    copy1, read := assets.cache_copy(&c, ref)
    defer delete(copy1)
    testing.expect_value(t, read, assets.Error.None)
    testing.expect_value(t, copy1[0], u8(1))
    copy1[0] = 8
    copy2, _ := assets.cache_copy(&c, ref)
    defer delete(copy2)
    testing.expect_value(t, copy2[0], u8(1))
    testing.expect_value(t, assets.reference(copy2), ref)
    codec: schema.Schema
    defer schema.destroy(&codec)
    testing.expect_value(t, schema.init(&codec, assets.Ref).error, schema.Error.None)
    testing.expect_value(t, codec.wire_size, assets.REF_BYTES)
    timeline: r.Timeline(assets.Ref, u8, u8)
    testing.expect_value(
        t,
        r.init(&timeline, r.Frame(assets.Ref){state = ref}, proc(s: ^assets.Ref, i: u8, ctx: ^r.Step(u8)) {}),
        r.Error.None,
    )
    defer r.destroy(&timeline)
}

@(test)
corruption_and_capacity_preserve_existing_pinned_assets :: proc(t: ^testing.T) {
    c: assets.Cache
    assets.cache_init(&c, {2, 8, 8})
    defer assets.cache_destroy(&c)
    first := [4]u8{1, 2, 3, 4}
    other := [4]u8{5, 6, 7, 8}
    ref, _ := assets.cache_put(&c, first[:])
    assets.cache_pin(&c, ref)
    _, err := assets.cache_put(&c, other[:], ref)
    testing.expect_value(t, err, assets.Error.Integrity)
    testing.expect_value(t, c.count, 1)
    testing.expect(t, assets.cache_has(&c, ref))
    second, _ := assets.cache_put(&c, other[:])
    testing.expect_value(t, c.bytes, 8)
    other[0] = 9
    _, err = assets.cache_put(&c, other[:])
    testing.expect_value(t, err, assets.Error.Capacity)
    testing.expect_value(t, c.bytes, 8)
    testing.expect_value(t, assets.cache_discard(&c, ref), assets.Error.Pinned)
    testing.expect_value(t, assets.cache_discard(&c, second), assets.Error.None)
    _, err = assets.cache_put(&c, other[:])
    testing.expect_value(t, err, assets.Error.None)
    assets.cache_unpin(&c, ref)
    testing.expect_value(t, assets.cache_discard(&c, ref), assets.Error.None)
    testing.expect(t, !assets.cache_has(&c, ref))
}
