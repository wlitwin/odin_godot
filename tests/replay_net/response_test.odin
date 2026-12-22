package replay_net_test

import "core:testing"
import net "godot:replay/net"
import view "godot:replay/view"

@(test)
response_plan_requires_an_explicit_choice_for_each_action :: proc(t: ^testing.T) {
    rows := [4]net.Action_Rule{
        net.action_rule(1),
        net.action_rule(2, .Preview, true),
        net.action_rule(4, .Confirm, true),
        net.action_rule(response = .Watch),
    }
    plan, valid := net.action_plan(rows[:], 7)
    testing.expect(t, valid && plan.predicted == 1 && plan.previews == 2 && plan.edges == 6)
    testing.expect_value(t, net.response_source(rows[0], 4, 4), view.Sample_Source.Predicted)
    testing.expect_value(t, net.response_source(rows[0], 4, 1), view.Sample_Source.Observed)
    testing.expect_value(t, net.response_source(rows[0], 4, 4, false), view.Sample_Source.Observed)
    testing.expect_value(t, net.response_source(rows[0], 0, 0), view.Sample_Source.Observed)
    testing.expect_value(t, net.response_source(rows[1], 1, 1), view.Sample_Source.Predicted)
    testing.expect_value(t, net.response_source(rows[2], 1, 1), view.Sample_Source.Authoritative)
    testing.expect_value(t, net.response_source(rows[3], 1, 1), view.Sample_Source.Observed)
    rows[0] = {}
    rows[1].buttons = 12
    plan, valid = net.action_plan(rows[:], 7)
    testing.expect(t, !valid && plan.missing == 3 && plan.unexpected == 8 && plan.undeclared == 1 && plan.overlap == 4)
    testing.expect_value(t, net.response_source(rows[0], 1, 1), view.Sample_Source.Authoritative)
}

@(test)
predictor_applies_one_binding_and_gates_presentation :: proc(t: ^testing.T) {
    p: net.Predictor(int, int, int, 2)
    wall := 30
    testing.expect_value(t, net.predict(&p, 1, 2, &wall), net.Error.Not_Initialized)
    net.predictor_reset(&p, 1, 0, projection_move)
    testing.expect_value(t, net.predict(&p, 1, 2, &wall), net.Error.None)
    testing.expect(t, p.phase == .Live && p.state == 3)
    testing.expect_value(t, net.predict(&p, 1, 2, &wall), net.Error.Invalid_Input)
    testing.expect(t, p.phase == .Inactive && p.state == 3)
    testing.expect_value(t, net.predict(&p, 2, 4, &wall), net.Error.None)
    testing.expect_value(t, net.predict(&p, 3, 1, &wall), net.Error.Capacity)
    wall = 6
    testing.expect_value(t, net.reconcile(&p, 4, 1, &wall), net.Error.None)
    testing.expect(t, p.phase == .Corrected && p.state == 6 && p.count == 1)
    testing.expect_value(t, net.reconcile(&p, 0, 0, &wall), net.Error.Invalid_Frame)
    testing.expect(t, p.state == 6 && p.stats.submitted == 2 && p.stats.invalid == 2 &&
                      p.stats.replayed == 1 && p.stats.peak_pending == 2 && p.stats.stalls == 1)
}

@(test)
sparse_receipts_are_scoped_and_do_not_replay_effects :: proc(t: ^testing.T) {
    f: net.Feedback(u32, 3)
    cancel: [3]view.Change(u32)
    rule := net.action_rule(response = .Preview)
    _, err := net.feedback_reset(&f, 1, 4, nil)
    testing.expect_value(t, err, net.Error.None)
    id := net.feedback_id(&f, 12, 2)
    testing.expect(t, id.source == 5 && id.epoch == 1)
    result, effect := net.feedback(&f, rule, id, .Start, 99, 24)
    testing.expect(t, result == .Begin && !effect.confirmed && effect.occurrence.value == 99)
    result, _ = net.feedback(&f, rule, id, .Start, 12, 24)
    testing.expect(t, result == .Duplicate && f.stats.pending == 1)
    result, effect = net.feedback(&f, rule, id, .Update, 100)
    testing.expect(t, result == .Update && effect.previous == 99)
    // Separate effect of the same command, and an authority-only event.
    second := net.feedback_id(&f, 12, 2, 1)
    result, _ = net.feedback(&f, rule, second, .Start, 1, 18)
    testing.expect(t, result == .Begin)
    final := net.action_rule(response = .Confirm)
    hit := net.feedback_id(&f, 16, 9)
    result, _ = net.feedback(&f, final, hit, .Start, 1)
    testing.expect(t, result == .Deferred && f.stats.pending == 2)
    result, effect = net.feedback(&f, final, hit, .Accept, 1)
    testing.expect(t, result == .Begin && effect.confirmed)
    result, _ = net.feedback(&f, rule, net.feedback_id(&f, 17, 2), .Start, 1)
    testing.expect(t, result == .Capacity && f.stats.pending == 2)
    result, effect = net.feedback(&f, rule, id, .Accept, 105)
    testing.expect(t, result == .Confirm && effect.previous == 100 && effect.occurrence.value == 105 && effect.confirmed)
    result, _ = net.feedback(&f, rule, id, .Accept, 105)
    testing.expect(t, result == .Duplicate)
    _, err = net.feedback_advance(&f, 18, 9, nil)
    testing.expect(t, err == .Capacity && f.stats.pending == 1)
    n, e := net.feedback_advance(&f, 18, 9, cancel[:])
    testing.expect(t, n == 1 && e == .None && cancel[0].occurrence.id == second && cancel[0].kind == .Cancel)
    result, _ = net.feedback(&f, rule, second, .Accept, 1)
    testing.expect(t, result == .Late && f.stats.expired == 1)
    result, _ = net.feedback(&f, rule, second, .Accept, 1)
    testing.expect(t, result == .Duplicate)
    _, err = net.feedback_advance(&f, 17, 10, cancel[:])
    testing.expect(t, err == .Invalid_Time)
    _, err = net.feedback_advance(&f, 24, 20, cancel[:])
    testing.expect(t, err == .None)
    result, _ = net.feedback(&f, rule, second, .Start, 2)
    testing.expect(t, result == .Invalid)
    before := net.feedback_id(&f, 26, 1)
    result, _ = net.feedback(&f, rule, before, .Accept, 42)
    testing.expect(t, result == .Begin)
    result, _ = net.feedback(&f, rule, before, .Start, 42)
    testing.expect(t, result == .Duplicate)
    key := net.feedback_id(&f, 25, 1)
    net.feedback(&f, rule, key, .Start, 2)
    result, effect = net.feedback(&f, rule, key, .Reject, 0)
    testing.expect(t, result == .Cancel && effect.occurrence.value == 2 && f.stats.cancelled == 1)
    active := net.feedback_id(&f, 27, 1)
    net.feedback(&f, rule, active, .Start, 1)
    _, err = net.feedback_advance(&f, 28, 27, cancel[:])
    testing.expect(t, err == .Invalid_Frame && f.stats.pending == 1)
    _, err = net.feedback_reset(&f, 2, 1, nil)
    testing.expect(t, err == .Capacity && f.epoch == 1)
    n, e = net.feedback_reset(&f, 2, 1, cancel[:])
    testing.expect(t, n == 1 && e == .None && cancel[0].occurrence.id == active && f.stats.pending == 0)
    result, _ = net.feedback(&f, rule, active, .Accept, 2)
    testing.expect(t, result == .Invalid)
    result, _ = net.feedback(&f, rule, net.feedback_id(&f, 27, 1), .Start, 1)
    testing.expect(t, result == .Begin)
}

@(test)
adaptive_deadline_and_late_refusal :: proc(t: ^testing.T) {
    f: net.Feedback(u32, 2)
    changes: [2]view.Change(u32)
    net.feedback_reset(&f,1,1,nil)
    id := net.feedback_id(&f,10,1)
    rule := net.action_rule(response=.Preview)
    net.feedback(&f,rule,id,.Start,1,12)
    n, err := net.feedback_advance(&f,12,0,changes[:],10)
    testing.expect(t,n == 0 && err == .None && f.stats.pending == 1)
    n, err = net.feedback_advance(&f,20,0,changes[:],10)
    testing.expect(t,n == 1 && err == .None && f.stats.pending == 0)
    answer,_ := net.feedback(&f,rule,id,.Reject,0)
    testing.expect(t,answer == .Ignored)
    answer,_ = net.feedback(&f,rule,id,.Accept,1)
    testing.expect(t,answer == .Duplicate && f.stats.confirmed == 0)
}
