package definitions_test

import "core:math"
import "core:testing"
import definitions "godot:replay/definitions"

Definition :: struct {
    speed: f32,
    count: u16,
}

@(test)
versions_are_immutable_bounded_and_pinned_until_dependencies_retire :: proc(t: ^testing.T) {
    store: definitions.Store(Definition)
    assert(definitions.init(&store, 2).error == .None)
    defer definitions.destroy(&store)
    first, report := definitions.publish(&store, Definition{3, 4}, 1)
    testing.expect_value(t, report.error, definitions.Error.None)
    same, _ := definitions.publish(&store, Definition{3, 4}, 1)
    testing.expect_value(t, same, first)
    second, _ := definitions.publish(&store, Definition{5, 4}, 1)
    testing.expect(t, second != first)
    testing.expect_value(t, definitions.pin(&store, first), definitions.Error.None)
    testing.expect_value(t, definitions.remove(&store, first), definitions.Error.In_Use)
    testing.expect_value(t, definitions.destroy(&store), definitions.Error.In_Use)
    _, report = definitions.publish(&store, Definition{7, 4}, 1)
    testing.expect_value(t, report.error, definitions.Error.Capacity)
    value, found := definitions.get(&store, first)
    value.speed = 99
    original, _ := definitions.get(&store, first)
    testing.expect(t, found && original.speed == 3)
    testing.expect_value(t, definitions.unpin(&store, first), definitions.Error.None)
    testing.expect_value(t, definitions.remove(&store, first), definitions.Error.None)
    _, found = definitions.get(&store, first)
    testing.expect(t, !found)
    third, _ := definitions.publish(&store, Definition{3, 4}, 2)
    testing.expect(t, third != first && third.semantic == 2)
}

@(test)
bad_values_and_game_validation_publish_nothing_and_keep_owned_diagnostics :: proc(t: ^testing.T) {
    store: definitions.Store(Definition)
    assert(definitions.init(&store, 2).error == .None)
    defer definitions.destroy(&store)
    _, report := definitions.publish(&store, Definition{math.inf_f32(1), 4}, 1)
    testing.expect(t, report.error == .Schema && definitions.report_path(&report) == "$.speed")
    _, report = definitions.publish(&store, Definition{3, 4}, 1, proc(value: Definition) -> definitions.Report {
        return definitions.problem(.Invalid, "$.count", "too many")
    })
    testing.expect(t, report.error == .Invalid && definitions.report_message(&report) == "too many")

    for entry in store.entries {
        testing.expect(t, !entry.live)
    }

    bad: definitions.Store(string)
    report = definitions.init(&bad, 1)
    testing.expect_value(t, report.error, definitions.Error.Schema)
    testing.expect_value(t, definitions.destroy(&bad), definitions.Error.None)
    testing.expect(t, len(definitions.report_message(&report)) > 0)
}
