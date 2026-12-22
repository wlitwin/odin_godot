package replay_net

import r "godot:replay"
import view "godot:replay/view"

// An omitted row is diagnosable. A declared action defaults to projecting
// its local state. A preview can animate without predicting a shared result.
Response :: enum u8 {Undeclared, Predict, Preview, Confirm, Watch}

Action_Rule :: struct {
    response: Response,
    buttons:  u64,
    edge:     bool,
}

action_rule :: proc(buttons: u64 = 0, response: Response = .Predict, edge := false) -> Action_Rule {
    return {response, buttons, edge}
}

Action_Plan :: struct {
    predicted, previews, edges, covered, overlap, missing, unexpected: u64,
    undeclared: int,
}

// One row per semantic action. Continuous axes and events without a button
// can also have a policy. Build this once at setup or when baking inputs.
action_plan :: proc(rules: []Action_Rule, buttons: u64) -> (plan: Action_Plan, valid: bool) {
    for rule in rules {
        if rule.response == .Undeclared || rule.response > .Watch {
            plan.undeclared += 1
            continue
        }
        plan.overlap |= plan.covered & rule.buttons
        plan.covered |= rule.buttons
        if rule.edge {plan.edges |= rule.buttons}
        if rule.response == .Predict {plan.predicted |= rule.buttons}
        if rule.response == .Preview {plan.previews |= rule.buttons}
    }
    plan.missing, plan.unexpected = buttons &~ plan.covered, plan.covered &~ buttons
    valid = len(rules) != 0 && plan.undeclared == 0 && plan.overlap | plan.missing | plan.unexpected == 0
    return
}

// Resolve a packed view field or a presentation route. Use one-based
// ownership like view.Entity_View. Unknown rules always fail closed.
response_source :: proc(rule: Action_Rule, owner, local: u16, available := true) -> view.Sample_Source {
    switch rule.response {
    case .Undeclared, .Confirm: return .Authoritative
    case .Watch: return .Observed
    case .Predict, .Preview: return view.sample_source(owner, local, available)
    }
    return .Authoritative
}

// Bind once. Callers cannot accidentally use a different function when
// replaying an input. Only a successful submission returns .Live.
Projection_Phase :: enum {Inactive, Live, Corrected, Reset}
Projection_Stats :: struct {
    submitted, corrections, replayed, resets, stalls, invalid: u64,
    peak_pending: int,
}

Predictor :: struct($S, $C, $Boundary: typeid, $N: int) {
    using projection: Client_Projection(S, C, N),
    step: proc(state: ^S, control: C, boundary: ^Boundary),
    stats: Projection_Stats,
    phase: Projection_Phase,
}

predictor_reset :: proc(
    p: ^Predictor($S, $C, $B, $N), initial: S, ack: u64,
    step: proc(state: ^S, control: C, boundary: ^B),
) {
    assert(step != nil)
    projection_reset(&p.projection, initial, ack)
    p.step, p.phase = step, .Reset
    p.stats.resets += 1
}

predict :: proc(p: ^Predictor($S, $C, $B, $N), seq: u64, control: C, boundary: ^B) -> Error {
    p.phase = .Inactive
    if p.step == nil {return .Not_Initialized}
    err := projection_step(&p.projection, seq, control, p.step, boundary)
    #partial switch err {
    case .None:
        p.phase = .Live
        p.stats.submitted += 1
        p.stats.peak_pending = max(p.stats.peak_pending, p.count)
    case .Capacity: p.stats.stalls += 1
    case: p.stats.invalid += 1
    }
    return err
}

reconcile :: proc(p: ^Predictor($S, $C, $B, $N), sample: S, ack: u64, boundary: ^B) -> Error {
    p.phase = .Inactive
    if p.step == nil {return .Not_Initialized}
    err := projection_reconcile(&p.projection, sample, ack, p.step, boundary)
    if err == .None {
        p.phase = .Corrected
        p.stats.corrections += 1
        p.stats.replayed += u64(p.count)
    } else {
        p.stats.invalid += 1
    }
    return err
}

// Command receipts for a projection that cannot guarantee complete
// per-tick event batches. Identity is scoped to one local owner and epoch.
// The occurrence tick is the command sequence, not the authority clock.
Feedback_Stats :: struct {
    started, updated, confirmed, cancelled, expired, duplicates, invalid, overflow: u64,
    pending, peak: int,
}

Feedback_Op :: enum {Start, Update, Accept, Reject}
Feedback_Result :: enum {Ignored, Begin, Update, Confirm, Cancel, Deferred, Duplicate, Invalid, Capacity, Expired, Late}

Feedback :: struct($Value: typeid, $N: int) {
    epoch, source, floor, clock: u64,
    stats: Feedback_Stats,
    entries: [N]struct {
        event: r.Occurrence(Value),
        state: Feedback_Result,
        expires: u64,
    },
}

feedback_id :: proc(f: ^Feedback($V, $N), sequence: u64, action: u32, part: u32 = 0) -> r.Event_Id {
    return {f.epoch, sequence, f.source, u64(action) << 32 | u64(part)}
}

// A new epoch fences old confirmations. Drain cancellations before replacing
// the owner. The output is bounded by the number of live entries.
feedback_reset :: proc(
    f: ^Feedback($V, $N), epoch: u64, owner: r.Seat, cancellations: []view.Change(V), floor: u64 = 0,
) -> (int, Error) {
    #assert(N > 0)
    if epoch <= f.epoch || owner < 0 || owner >= r.MAX_SEATS || !r.value_supported(V) {return 0, .Invalid_Input}
    if len(cancellations) < f.stats.pending {return 0, .Capacity}
    n := 0
    for &e in f.entries {
        if e.state == .Begin {
            cancellations[n] = {kind = .Cancel, occurrence = e.event}
            n += 1
        }
        e = {}
    }
    f.stats.pending = 0
    f.stats.cancelled += u64(n)
    f.epoch, f.source, f.floor, f.clock = epoch, r.seat_source(owner), floor, floor
    return n, .None
}

// Start is for a fresh local action. Accept and Reject require authoritative
// evidence. A Confirm never replays a Begin. Unmatched authority events may
// start once, e.g. after a lost prediction. Watch is routed through the
// ordinary observed clock; pass Accept only when the source is displayed.
feedback :: proc(
    f: ^Feedback($V, $N), rule: Action_Rule, id: r.Event_Id, op: Feedback_Op, value: V,
    expires: u64 = 0,
) -> (result: Feedback_Result, change: view.Change(V)) {
    if id.epoch != f.epoch || f.epoch == 0 || id.source != f.source || id.tick <= f.floor ||
       rule.response == .Undeclared || rule.response > .Watch || op > .Reject ||
       (op == .Start && expires != 0 && expires <= id.tick) {
        f.stats.invalid += 1
        return .Invalid, {}
    }
    if (op == .Start || op == .Update) && (rule.response == .Confirm || rule.response == .Watch) {
        return .Deferred, {}
    }
    free, found := -1, -1
    for e, i in f.entries {
        if e.state == .Ignored {
            if free < 0 {free = i}
        } else if e.event.id == id {
            found = i
            break
        }
    }
    if found >= 0 {
        e := &f.entries[found]
        // A timeout withdrew a preview, not the real object. Report a
        // late receipt once so the view can recover persistent visuals
        // without replaying a one-shot or resurrecting a rejected action.
        if e.state == .Expired && op == .Reject {
            // The view already withdrew the effect at its deadline.
            e.state = .Cancel
            return .Ignored, {}
        }
        if e.state == .Expired && op == .Accept {
            change = {kind = .Confirm, occurrence = {id, value}, previous = e.event.value, confirmed = true}
            e.state, e.event = .Confirm, change.occurrence
            f.stats.confirmed += 1
            return .Late, change
        }
        if e.state != .Begin || op == .Start {
            f.stats.duplicates += 1
            return .Duplicate, {}
        }
        change.occurrence, change.previous = e.event, e.event.value
        if op == .Update {
            f.stats.updated += 1
            e.event.value = value
            change.kind, change.occurrence = .Update, e.event
            return .Update, change
        }
        f.stats.pending -= 1
        if op == .Accept {
            f.stats.confirmed += 1
            e.state, e.event.value = .Confirm, value
            change.kind, change.occurrence, change.confirmed = .Confirm, e.event, true
            return .Confirm, change
        }
        e.state = .Cancel
        f.stats.cancelled += 1
        change.kind = .Cancel
        return .Cancel, change
    }
    if op == .Update {
        f.stats.invalid += 1
        return .Invalid, {}
    }
    if free < 0 {
        f.stats.overflow += 1
        return .Capacity, {}
    }
    e := &f.entries[free]
    e.event = {id, value}
    if op == .Reject {
        e.state = .Cancel
        return .Ignored, {}
    }
    f.stats.started += 1
    if op == .Start {
        e.state, e.expires = .Begin, expires
        f.stats.pending += 1
        f.stats.peak = max(f.stats.peak, f.stats.pending)
    } else {
        e.state = .Confirm
        f.stats.confirmed += 1
    }
    return .Begin, {kind = .Begin, occurrence = e.event, confirmed = op == .Accept}
}

// Expiry retires only the temporary presentation. A later authoritative
// snapshot still owns persistent state. Retain tombstones until a safe
// sequence frontier so even delayed duplicates cannot restart an effect.
feedback_advance :: proc(
    f: ^Feedback($V, $N), now, through: u64, cancellations: []view.Change(V), minimum_age: u64 = 0,
) -> (int, Error) {
    if f.epoch == 0 || now < f.clock || through < f.floor || through > now {return 0, .Invalid_Time}
    needed := 0
    for &e in f.entries {
        if e.state != .Begin {continue}
        if e.expires != 0 && now >= e.expires && now-e.event.id.tick >= minimum_age {needed += 1}
        else if e.event.id.tick <= through {return 0, .Invalid_Frame}
    }
    if needed > len(cancellations) {return 0, .Capacity}
    n := 0
    for &e in f.entries {
        if e.state == .Begin && e.expires != 0 && now >= e.expires && now-e.event.id.tick >= minimum_age {
            cancellations[n] = {kind = .Cancel, occurrence = e.event}
            n += 1
            e.state = .Expired
        }
        if e.event.id.tick <= through {e = {}}
    }
    f.stats.expired += u64(n)
    f.stats.pending -= n
    f.floor, f.clock = through, now
    return n, .None
}
