package definitions_test
import "core:testing"
import definitions "godot:replay/definitions"

@(test)
artifacts_roundtrip_and_reject_wrong_contract_without_publishing :: proc(t: ^testing.T) {
    source, target: definitions.Store(Definition)
    assert(definitions.init(&source, 2).error == .None)
    assert(definitions.init(&target, 2).error == .None)
    defer definitions.destroy(&source)
    defer definitions.destroy(&target)
    ref, report := definitions.publish(&source, Definition{3, 4}, 12)
    assert(report.error == .None)
    bytes, exported := definitions.artifact_export(&source, ref, 99)
    assert(exported.error == .None)
    defer delete(bytes)
    imported, result := definitions.artifact_import(&target, bytes, 12, 99)
    testing.expect(t, result.error == .None && imported == ref)
    value, found := definitions.get(&target, imported)
    testing.expect(t, found && value == (Definition{3, 4}))
    _, result = definitions.artifact_import(&target, bytes, 13, 99)
    testing.expect_value(t, result.error, definitions.Error.Schema)
    _, result = definitions.artifact_import(&target, bytes, 12, 98)
    testing.expect_value(t, result.error, definitions.Error.Invalid)
    wrong: definitions.Store(struct {
            speed: f32,
            count: u32,
        })
    assert(definitions.init(&wrong, 1).error == .None)
    defer definitions.destroy(&wrong)
    _, result = definitions.artifact_import(&wrong, bytes, 12)
    testing.expect_value(t, result.error, definitions.Error.Schema)
    _, result = definitions.artifact_import(&target, bytes[:len(bytes) - 1], 12)
    testing.expect_value(t, result.error, definitions.Error.Schema)
    bytes[len(bytes) - 1] ~= 1
    _, result = definitions.artifact_import(&target, bytes, 12)
    testing.expect_value(t, result.error, definitions.Error.Schema)
    still, _ := definitions.get(&target, ref)
    testing.expect_value(t, still, value)
}

@(test)
registry_rejects_missing_duplicate_and_bad_definitions_atomically :: proc(t: ^testing.T) {
    registry: definitions.Registry(Definition, u32)
    assert(definitions.registry_init(&registry, 8))
    defer definitions.registry_destroy(&registry)
    required := [2]u32{0, 6}
    values := [2]definitions.Archetype(Definition, u32){{0, {3, 4}, 10}, {6, {5, 6}, 20}}

    validator := proc(a: definitions.Archetype(Definition, u32)) -> definitions.Report {
        if a.definition.speed < 0 || a.local == 0 {
            return definitions.problem(.Invalid, "$entry", "invalid definition or local view")
        }

        return {}
    }

    testing.expect_value(
        t,
        definitions.registry_publish(&registry, values[:], required[:], validator).error,
        definitions.Error.None,
    )
    first, _ := definitions.registry_get(&registry, 0)
    values[1].id = 0
    testing.expect_value(
        t,
        definitions.registry_publish(&registry, values[:], required[:], validator).error,
        definitions.Error.Invalid,
    )
    values[1].id = 7
    testing.expect_value(
        t,
        definitions.registry_publish(&registry, values[:], required[:], validator).error,
        definitions.Error.Missing,
    )
    values[1].id = 6
    values[1].definition.speed = -1
    testing.expect_value(
        t,
        definitions.registry_publish(&registry, values[:], required[:], validator).error,
        definitions.Error.Invalid,
    )
    still, _ := definitions.registry_get(&registry, 0)
    testing.expect(t, still == first && registry.count == 2)
    values[1] = {6, {7, 8}, 30}
    assert(definitions.registry_publish(&registry, values[:], required[:], validator).error == .None)
    replaced, _ := definitions.registry_get(&registry, 6)
    testing.expect_value(t, replaced.local, u32(30))
}
