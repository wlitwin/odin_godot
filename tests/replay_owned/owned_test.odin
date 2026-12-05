package replay_owned_test

import "core:testing"
import "core:reflect"
import r "godot:replay"
import owned "godot:replay/owned"
import schema "godot:replay/schema"

Value :: struct {
    x, velocity, spin: f32,
}

rules :: proc() -> owned.Rules(Value) {
    return {valid = proc(user: rawptr, v: Value) -> bool {
            return(
                owned.finite(v.x) &&
                owned.finite(v.velocity) &&
                owned.finite(v.spin) &&
                abs(v.x) <= 1000 &&
                abs(v.velocity) <= 100 &&
                abs(v.spin) <= 20 \
            )
        }, transition = proc(user: rawptr, before, after: Value, elapsed: u64) -> bool {
            return abs(after.x - before.x) <= f32(elapsed + 1) * 10
        }}
}

make_state :: proc() -> owned.State(Value) {
    s: owned.State(Value)
    assert(owned.init(&s, {1, 0, 1}, 1, 0, 1, Value{0, 20, 5}, rules()) == .None)
    return s
}

@(test)
handoff_keeps_old_owner_until_prepared_sample_then_fences_its_revision :: proc(t: ^testing.T) {
    s := make_state()
    first := owned.Sample(Value){owned.scope(s), 1, 3, {1, 20, 5}}
    testing.expect(t, owned.accept(&s, 1, first, 3, rules()).applied)
    testing.expect_value(t, owned.offer(&s, 2, 4, 20), owned.Error.None)
    testing.expect_value(t, s.owner, u16(1))
    testing.expect(t, reflect.equal(s.pending.baseline, first.value))
    first.sequence, first.produced, first.value.x = 2, 4, 2
    testing.expect(t, owned.accept(&s, 1, first, 5, rules()).applied)
    prepared := owned.Sample(Value){owned.offer_scope(s), 1, 90, s.pending.baseline}
    result := owned.accept(&s, 2, prepared, 6, rules())
    testing.expect(t, result.applied && result.transferred && result.error == .None)
    testing.expect_value(t, s.owner, u16(2))
    testing.expect_value(t, s.active_since, u64(6))
    testing.expect_value(t, s.value.velocity, f32(20))
    testing.expect_value(t, s.value.spin, f32(5))
    testing.expect_value(t, owned.accept(&s, 1, first, 7, rules()).error, owned.Error.Stale_Scope)
    testing.expect(t, owned.valid(s, rules()))
}

@(test)
bad_samples_and_duplicate_conflicts_are_atomic :: proc(t: ^testing.T) {
    s := make_state()
    sample := owned.Sample(Value){owned.scope(s), 1, 4, {2, 30, 3}}
    testing.expect(t, owned.accept(&s, 1, sample, 4, rules()).applied)
    before := s
    duplicate := owned.accept(&s, 1, sample, 5, rules())
    testing.expect(t, duplicate.error == .None && !duplicate.applied && reflect.equal(before, s))
    sample.value.x = 3
    testing.expect_value(t, owned.accept(&s, 1, sample, 5, rules()).error, owned.Error.Conflict)
    sample.sequence = 2
    sample.produced = 3
    testing.expect_value(t, owned.accept(&s, 1, sample, 5, rules()).error, owned.Error.Invalid_Time)
    sample.produced = 5
    sample.value.x = 500
    testing.expect_value(t, owned.accept(&s, 1, sample, 5, rules()).error, owned.Error.Invalid_Transition)
    sample.value.x = 2
    sample.value.velocity = 101
    testing.expect_value(t, owned.accept(&s, 1, sample, 5, rules()).error, owned.Error.Invalid_Value)
    sample.value.velocity = 30
    testing.expect_value(t, owned.accept(&s, 2, sample, 5, rules()).error, owned.Error.Invalid_Owner)
    sample.scope.key.generation += 1
    testing.expect_value(t, owned.accept(&s, 1, sample, 5, rules()).error, owned.Error.Stale_Scope)
    testing.expect(t, reflect.equal(before, s))
}

@(test)
expired_and_canceled_offers_cannot_reuse_their_reserved_revision :: proc(t: ^testing.T) {
    s := make_state()
    owned.offer(&s, 2, 1, 2)
    stale := owned.Sample(Value){owned.offer_scope(s), 1, 0, s.pending.baseline}
    testing.expect_value(t, owned.accept(&s, 2, stale, 3, rules()).error, owned.Error.Expired)
    testing.expect(t, owned.expire(&s, 3))
    owned.offer(&s, 2, 3, 20)
    testing.expect(t, s.pending.revision > stale.scope.revision)
    testing.expect_value(t, owned.accept(&s, 2, stale, 4, rules()).error, owned.Error.Stale_Scope)
    newest := s.pending.revision
    testing.expect_value(t, owned.cancel(&s, 4), owned.Error.None)
    owned.offer(&s, 2, 5, 20)
    testing.expect(t, s.pending.revision > newest && s.owner == 1)
    testing.expect(t, owned.valid(s, rules()))
}

@(test)
epoch_and_explicit_cuts_preserve_complete_values_and_reject_prior_scopes :: proc(t: ^testing.T) {
    s := make_state()
    owned.offer(&s, 2, 2, 20)
    old := owned.Sample(Value){owned.scope(s), 1, 2, s.value}
    before := s.value
    testing.expect_value(t, owned.bind_epoch(&s, 2, 3), owned.Error.None)
    testing.expect(t, reflect.equal(before, s.value) && s.pending.revision == 0 && s.owner == 1)
    testing.expect_value(t, owned.accept(&s, 1, old, 4, rules()).error, owned.Error.Stale_Scope)
    testing.expect_value(t, owned.bind_epoch(&s, 1, 4), owned.Error.Invalid_Epoch)
    reset := Value{500, -30, -2}
    testing.expect_value(t, owned.cut(&s, 0, reset, 4, rules()), owned.Error.None)
    testing.expect(t, reflect.equal(reset, s.value) && s.owner == 0 && s.sequence == 0)
    testing.expect_value(
        t,
        owned.accept(&s, 0, owned.Sample(Value){owned.scope(s), 1, 0, reset}, 5, rules()).error,
        owned.Error.Invalid_Owner,
    )
    testing.expect(t, owned.valid(s, rules()))
}

@(test)
canonical_owner_state_roundtrip_retains_pending_handoff_and_sample_frontiers :: proc(t: ^testing.T) {
    s := make_state()
    sample := owned.Sample(Value){owned.scope(s), 9, 22, {4, 25, 3}}
    owned.accept(&s, 1, sample, 4, rules())
    owned.offer(&s, 2, 5, 30)
    codec: schema.Schema
    defer schema.destroy(&codec)
    testing.expect_value(t, schema.init(&codec, owned.State(Value)).error, schema.Error.None)
    bytes := make([]u8, codec.wire_size)
    defer delete(bytes)
    testing.expect_value(t, schema.encode(&codec, s, bytes).error, schema.Error.None)
    restored: owned.State(Value)
    testing.expect_value(t, schema.decode(&codec, &restored, bytes).error, schema.Error.None)
    testing.expect(t, reflect.equal(s, restored) && owned.valid(restored, rules()))
    next := owned.Sample(Value){owned.offer_scope(restored), 1, 900, restored.pending.baseline}
    testing.expect(t, owned.accept(&restored, 2, next, 8, rules()).transferred)
    testing.expect(t, r.value_supported(owned.State(Value)))
}

@(test)
exhausted_revisions_and_reference_values_fail_before_mutation :: proc(t: ^testing.T) {
    s := make_state()
    s.revision_counter = max(u64)
    before := s
    testing.expect_value(t, owned.offer(&s, 2, 1, 5), owned.Error.Exhausted)
    testing.expect_value(t, owned.cut(&s, 1, s.value, 1, rules()), owned.Error.Exhausted)
    testing.expect_value(t, owned.bind_epoch(&s, 2, 1), owned.Error.Exhausted)
    testing.expect(t, reflect.equal(before, s))
    invalid: owned.State(^i32)
    rule := owned.Rules(^i32) {
        valid = proc(user: rawptr, value: ^i32) -> bool {
            return true
        },
    }
    testing.expect_value(t, owned.init(&invalid, {1, 0, 1}, 1, 0, 1, cast(^i32)nil, rule), owned.Error.Invalid_Value)
}
