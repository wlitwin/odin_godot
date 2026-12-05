package replay_view_test

import "core:testing"
import view "godot:replay/view"
import r "godot:replay"

@(test)
visual_cues_update_confirm_cancel_without_restarting_or_reusing_identity :: proc(t: ^testing.T) {
    c: view.Cues([2]f32)
    assert(view.cues_init(&c, 1, capacity = 1, history = 8))
    defer view.cues_destroy(&c)
    event := view.Change([2]f32) {
        kind = .Begin,
        occurrence = {id = {1, 1, 10, 20}, value = {2, 3}},
    }
    testing.expect(t, view.cues_change(&c, event, .4))
    key := c.slots[0].key
    view.cues_advance(&c, .1)
    event.kind = .Update
    event.occurrence.value = {4, 5}
    testing.expect(t, !view.cues_change(&c, event, 2))
    testing.expect_value(t, c.slots[0].value, ([2]f32{4, 5}))
    testing.expect_value(t, c.slots[0].seconds, .4)
    testing.expect_value(t, c.slots[0].age, .1)
    event.kind = .Confirm
    view.cues_change(&c, event, .4)
    testing.expect(t, c.slots[0].confirmed)
    event.kind = .Cancel
    view.cues_change(&c, event, .4)
    testing.expect(t, !c.slots[0].active)
    event.kind = .Begin
    testing.expect(t, !view.cues_change(&c, event, .4))
    event.occurrence.id.tick = 2
    testing.expect(t, view.cues_change(&c, event, .4))
    testing.expect(t, c.slots[0].key > key)
    view.cues_advance(&c, 1)
    testing.expect(t, !c.slots[0].active)
    testing.expect(t, !view.cues_change(&c, event, .4))
}

@(test)
visual_cues_have_bounded_capacity_and_explicit_epoch_and_retirement :: proc(t: ^testing.T) {
    c: view.Cues(u32)
    assert(view.cues_init(&c, 2, baseline = 5, capacity = 1, history = 4))
    defer view.cues_destroy(&c)
    event := view.Change(u32) {
        kind = .Begin,
        occurrence = {id = {2, 6, 1, 1}, value = 9},
    }
    testing.expect(t, view.cues_change(&c, event, 1))
    event.occurrence.id.tick = 7
    testing.expect(t, !view.cues_change(&c, event, 1))
    testing.expect_value(t, c.stats.dropped, u64(1))
    view.cues_clear(&c)
    testing.expect(t, !view.cues_change(&c, event, 1))
    testing.expect(t, !view.cues_epoch(&c, 2, 7))
    testing.expect(t, view.cues_epoch(&c, 3, 7))
    testing.expect(t, !view.cues_change(&c, event, 1))
    event.occurrence.id = {3, 8, 1, 1}
    testing.expect(t, view.cues_change(&c, event, 1))
    testing.expect(t, view.one_shots_retire(&c.ledger, 8))
    view.cues_clear(&c)
    testing.expect(t, !view.cues_change(&c, event, 1))
    testing.expect(t, !view.cues_advance(&c, -1))
    event.occurrence.id.tick = 9
    testing.expect(t, !view.cues_change(&c, event, 0))
}

@(test)
visual_cues_consume_actual_reconciliation_and_do_not_drop_queued_rebase_effects :: proc(t: ^testing.T) {
    j: view.Journal(Event)
    assert(view.journal_init(&j, cfg = {8, 3, 24}) == .None)
    defer view.journal_destroy(&j)
    view.journal_set_policy(&j, policy)
    c: view.Cues(Event)
    assert(view.cues_init(&c, 1))
    defer view.cues_destroy(&c)
    events := [2]r.Occurrence(Event){occ(1, 1, .Speculative), occ(1, 2, .Watched)}
    assert(view.sync_tick(&j, 1, events[:]) == .None)
    out: [8]view.Change(Event)
    n := view.drain(&j, out[:])

    for change in out[:n] {
        view.cues_change(&c, change, 1)
    }

    testing.expect_value(t, c.stats.begun, u64(1))
    events[0].value.amount = 33
    assert(view.sync_tick(&j, 1, events[:]) == .None)
    n = view.drain(&j, out[:])

    for change in out[:n] {
        view.cues_change(&c, change, 1)
    }

    testing.expect_value(t, c.stats.updated, u64(1))
    assert(view.advance_time(&j, 1, 0) == .None)
    assert(view.journal_rebase(&j, 100) == .None)
    n = view.drain(&j, out[:])

    for change in out[:n] {
        view.cues_change(&c, change, 1)
    }

    testing.expect_value(t, c.stats.begun, u64(2))
    testing.expect_value(t, c.stats.confirmed, u64(1))
    assert(view.journal_reset(&j, 2, 100) == .None)
    testing.expect(t, view.cues_epoch(&c, 2, 100))
    n = view.drain(&j, out[:])

    for change in out[:n] {
        view.cues_change(&c, change, 1)
    }

    for cue in c.slots {
        testing.expect(t, !cue.active)
    }

    bad: view.Cues([]u8)
    testing.expect(t, !view.cues_init(&bad, 1))
    testing.expect(t, len(bad.slots) == 0)
}
