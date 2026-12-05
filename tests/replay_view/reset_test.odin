package replay_view_test

import "core:testing"
import r "godot:replay"
import view "godot:replay/view"

@(test)
epoch_reset_cancels_retained_effects_and_starts_a_new_baseline :: proc(t: ^testing.T) {
    j: view.Journal(u32)
    view.journal_init(&j)
    defer view.journal_destroy(&j)
    events := [1]r.Occurrence(u32){{id = {epoch = 1, tick = 1, source = 5, key = 7}, value = 99}}
    view.sync_tick(&j, 1, events[:])
    testing.expect_value(t, view.journal_reset(&j, 2, 0), view.Error.Output_Full)
    changes: [8]view.Change(u32)
    view.drain(&j, changes[:])
    testing.expect_value(t, view.journal_reset(&j, 2, 0), view.Error.None)
    testing.expect_value(t, view.drain(&j, changes[:]), 1)
    testing.expect_value(t, changes[0].kind, view.Change_Kind.Cancel)
    testing.expect_value(t, changes[0].occurrence.id.epoch, u64(1))
    events[0].id.epoch = 2
    testing.expect_value(t, view.sync_tick(&j, 1, events[:]), view.Error.None)
    testing.expect_value(t, view.drain(&j, changes[:]), 1)
    testing.expect_value(t, changes[0].kind, view.Change_Kind.Begin)
    testing.expect_value(t, changes[0].occurrence.id.epoch, u64(2))
}
