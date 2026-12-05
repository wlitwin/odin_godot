package replay_scrapyard_test

import "core:testing"
import "core:encoding/json"
import "core:reflect"
import r "godot:replay"
import schema "godot:replay/schema"
import game "../../examples/replay_scrapyard/shared/game"
import profile "../../examples/replay_scrapyard/shared/profile"

@(test)
automatic_loadout_resolves_again_for_a_new_seat :: proc(t: ^testing.T) {
    w := game.initial()
    value := game.Profile {
        look      = 0,
        iron      = 5,
        abilities = {5, 6},
        meta      = {7, 2},
        name      = game.name("axle"),
    }
    first, ok := profile.resolve(value, profile.AUTOMATIC_ALL, 0, &w.catalog)
    testing.expect(t, ok)
    second, valid := profile.resolve(value, profile.AUTOMATIC_ALL, 1, &w.catalog)
    testing.expect(t, valid)
    testing.expect_value(t, first.look, u8(1))
    testing.expect_value(t, first.iron, u8(0))
    testing.expect_value(t, second.look, u8(2))
    testing.expect_value(t, second.iron, u8(1))
    testing.expect_value(t, first.abilities, [2]u8{1, 2})
    testing.expect_value(t, first.meta, value.meta)
    mixed, mixed_ok := profile.resolve(value, 3, 2, &w.catalog)
    testing.expect(t, mixed_ok)
    testing.expect_value(t, mixed.look, u8(0))
    testing.expect_value(t, mixed.iron, u8(2))
    testing.expect_value(t, mixed.abilities, value.abilities)
    explicit, explicit_ok := profile.resolve(value, 0, 3, &w.catalog)
    testing.expect(t, explicit_ok && reflect.equal(explicit, value))
    _, bad := profile.resolve(value, 16, 0, &w.catalog)
    testing.expect(t, !bad)
    _, observer := profile.resolve(value, 15, r.NO_SEAT, &w.catalog)
    testing.expect(t, !observer)
}

@(test)
every_picker_can_enter_and_leave_auto_without_exposing_sparse_holes :: proc(t: ^testing.T) {
    w := game.initial()
    w.catalog.guns[1] = {}
    w.catalog.guns[2] = {}
    w.catalog.abilities[1] = {}
    w.catalog.abilities[2] = {}
    value := game.Profile {
        ready     = true,
        abilities = {3, 4},
    }

    for field in 0 ..< 4 {
        bit := u8(1) << uint(field)
        next, mask := profile.cycle(&w.catalog, value, 15, field, 1)
        testing.expect(t, mask & bit == 0 && !next.ready)

        if field >= 2 {
            testing.expect_value(t, next.abilities[field - 2], u8(3))
        }

        _, back := profile.cycle(&w.catalog, next, mask, field, -1)
        testing.expect_value(t, back, u8(15))
        last, last_mask := profile.cycle(&w.catalog, value, 15, field, -1)
        testing.expect(t, last_mask & bit == 0)
        _, wrapped := profile.cycle(&w.catalog, last, last_mask, field, 1)
        testing.expect_value(t, wrapped, u8(15))
    }

    resolved, ok := profile.resolve(value, 15, 1, &w.catalog)
    testing.expect(t, ok)
    testing.expect_value(t, resolved.iron, u8(3))
    testing.expect_value(t, resolved.abilities, [2]u8{3, 3})
}

@(test)
profile_v2_keeps_automatic_flags_and_rejects_undefined_bits :: proc(t: ^testing.T) {
    record := profile.Record {
        identity = {0 = 17},
        profile = {look = 2, iron = 1, abilities = {1, 2}},
        automatic = 15,
    }
    bytes, err := profile.encode(record)
    defer delete(bytes)
    testing.expect_value(t, err, profile.Error.None)
    got, read := profile.decode(bytes, record.identity)
    testing.expect_value(t, read, profile.Error.None)
    testing.expect(t, reflect.equal(got, record))
    record.automatic = 16
    bad, write := profile.encode(record)
    defer delete(bad)
    testing.expect_value(t, write, profile.Error.Value)
}

@(test)
saved_explicit_profile_keeps_choices_identity_and_metadata :: proc(t: ^testing.T) {
    expected: profile.Record
    testing.expect(t, json.unmarshal(#load("fixtures/current/profile.json", []u8), &expected) == nil)
    bytes := #load("fixtures/current/profile.bin", []u8)
    before := schema.digest(bytes)
    record, err := profile.decode(bytes, expected.identity)
    testing.expect_value(t, err, profile.Error.None)
    testing.expect(t, reflect.equal(record, expected))
    testing.expect_value(t, record.automatic, u8(0))
    testing.expect(
        t,
        record.profile.look == 2 && record.profile.iron == 1 && record.profile.abilities == ([2]u8{5, 1}),
    )
    testing.expect(t, record.profile.meta.cores == 7 && record.profile.meta.parts == 2)
    encoded, written := profile.encode(record)
    defer delete(encoded)
    testing.expect_value(t, written, profile.Error.None)
    restored, read := profile.decode(encoded, expected.identity)
    testing.expect_value(t, read, profile.Error.None)
    testing.expect(t, reflect.equal(restored, record))
    testing.expect_value(t, schema.digest(bytes), before)
    _, wrong := profile.decode(bytes, [32]u8{0 = 99})
    testing.expect_value(t, wrong, profile.Error.Identity)
    old_bytes := #load(
        "../../docs/replay/results/usability-legacy-2026-11-16/scrapyard/originals/scrapyard/profile1/profile.bin",
        []u8,
    )
    _, obsolete := profile.decode(old_bytes, expected.identity)
    testing.expect_value(t, obsolete, profile.Error.Codec)
}
