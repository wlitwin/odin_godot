package kit_sim

// Discrete commands on the sim lane: @(gd_command) on a ticking class.
//
// A command is everything an input bit is not: it carries arguments, it can be
// rejected, and it fires once. Its effects may live in predicted fields, which
// resimulation re-derives on every reconcile, so the coop loop's optimistic apply
// and revert buffer and the lane's rewind and replay would fight over one
// baseline. The resolution is a single authority over ordering: the command becomes
// part of the tick timeline.
//
//   * The issuer schedules it at its next local tick T and sends it reliably,
//     stamped with the tick. The client's lead exists so that tick-stamped messages
//     arrive before the server simulates T; a late arrival (a lag spike) executes
//     at the server's next tick instead, and history is never rewritten.
//   * Both sides execute inside the tick pipeline, after the entity tick thunks and
//     before the world pass: ticks integrate, commands change the settled state,
//     and the world pass decides the outcome.
//   * The command's body runs once per peer. On the client's live pass, the change
//     it made to predicted fields is captured as a patch (the changed fields and
//     their bytes after the command). Resimulation applies the patch again instead
//     of re-running the command, because a replayed predicate would read delta-lane
//     state from the wrong time (the gold it already spent) and repeat delta-lane
//     writes.
//   * Delta-lane writes are speculative and kept under a revert buffer (the coop
//     rule, limited to the non-predicted subset): a rejection or a timeout restores
//     them, and the next reconcile rebuilds the predicted half. The server's
//     verdict travels on the reliable channel.
//
// The rules, enforced on both ends: owner access is the default; a command declaring
// `any_seat` accepts any playing seat, and `authority` never crosses ingress.
// Prediction scope and command authority are separate questions: a contested
// open command speculates, while a watched open command is still issuable but waits
// for authority state. Marking a class contested (which predict-world does to
// every avatar) never silently opens its commands to every seat.
// Bursts chain per entity (cmd_settle re-executes survivors in seq order);
// the per-player pending cap is an untrusted-input bound, not a rule.

import "core:mem"
import "core:slice"
import knet "godot:kit/net"
import ksess "godot:kit/session"

// Generated per command: decode args, run the command (and its `_apply` hook when
// declared), fire its `_then` on the authority at execution time. The typed
// rejection reason keeps decode and gameplay failures distinct.
Cmd_Exec :: proc(entity: rawptr, args: []u8, lane: ^Lane, by: knet.Player_Id) -> knet.Action_Reject_Reason

// The command's predicted-effect hook, when the game declares `<verb>_apply`:
// pure (recorded args, predicted fields), re-run by every resimulation with the
// corrected earlier state. This makes relative effects (an impulse) exact where
// the recorded-bytes patch would pin stale absolute values. With an apply hook,
// the command itself does not touch predicted fields: its predicate and its
// delta-lane writes still run only once.
Cmd_Apply :: proc(entity: rawptr, args: []u8, lane: ^Lane)

// A sim command's wire id. The rule for how ids are assigned is documented at
// knet.Command_Desc.id (script generation's cmd_wire_id implements it); this type
// follows the same rule for the tick-scheduled lane. It is distinct from knet.Cmd_Id:
// a coop command id and a sim command id go through nearly identical issue procedures
// (knet.command_issue and lane_command), so the separate types stop a game that uses
// both from passing one namespace's id to the other's procedure. On the wire it is
// still a u16 (lane_command writes u16(id)).
Cmd_Id :: distinct u16

// A client's issued-command sequence number, unique per issuer on this lane, like
// knet.Intent_Seq in the coop loop. It is a u32, about 4 billion commands per session,
// and travels on the wire as a plain u32.
Cmd_Seq :: distinct u32

Sim_Cmd :: struct {
    // The same callback-free descriptor embedded by knet.Command_Desc. Only the
    // execution callbacks below differ between the two models.
    using action: knet.Action_Desc(Cmd_Id),
    exec:         Cmd_Exec,
    apply:        Cmd_Apply, // nil = patch mode (recorded post-bytes replay)
}

@(private)
sim_cmd_execute :: proc(
    cmd: ^Sim_Cmd,
    entity: rawptr,
    args: []u8,
    lane: ^Lane,
    by: knet.Player_Id,
) -> knet.Action_Reject_Reason {
    if cmd.exec == nil {
        return .Malformed
    }

    return cmd.exec(entity, args, lane, by)
}

// id → slot in the entity's command slice (-1 = unknown id: reject). Sets are
// a handful of commands — a scan beats any table.
@(private)
sim_cmd_find :: proc(cmds: []Sim_Cmd, id: Cmd_Id) -> int {
    for c, i in cmds {
        if c.id == id {
            return i
        }
    }

    return -1
}

// How long a command may sit unanswered before the client treats silence as
// rejection and restores its revert buffer: the lane's ring depth (l.slots).
// Past that horizon the entry can no longer reconcile anyway.

// The most scheduled-but-unexecuted commands the host will hold per player
// — an untrusted-input cap, far above any legitimate burst.
CMD_HOST_CAP :: 16

// The internal state of an issued command, deliberately not knet's Action_Outcome.
// Action_Outcome is the generated issue wrapper's return value for the game
// (Rejected, Predicted, Applied); this is a Cmd_Out's private in-flight state
// (Pending until the host answers). The members differ and are not merged: a sim
// command never returns .Applied (even the host's own issue runs at the stamped
// tick, never inline, and .Applied belongs to the coop loop), so the two enums name
// different things at different layers. Neither crosses the wire: SIM_VERDICT sends
// an Action_Reject_Reason, which is decoded into the private Accepted or Rejected
// state here.
Cmd_Verdict :: enum u8 {
    Pending,
    Accepted,
    Rejected,
}

// A client's issued command: the record that resimulations replay from.
@(private)
Cmd_Out :: struct {
    seq:          Cmd_Seq,
    tick:         u64, // local execution tick
    issued_clock: u64, // lane-frame clock; keeps timeout moving when sim ticks stall
    id:           knet.Net_Id,
    cmd:          Cmd_Id, // the command's stable wire id (Sim_Cmd.id — resolved by lookup, never a position)
    args:         []u8, // owned
    executed:     bool,
    local_reason: knet.Action_Reject_Reason, // apply-mode resims gate on the typed local verdict
    mask:         u64, // predict-subset ordinals the command changed
    patch:        []u8, // their post-exec bytes, packed (owned)
    revert:       []u8, // delta-subset capture from before the exec (owned)
    verdict:      Cmd_Verdict,
    reason:       knet.Action_Reject_Reason,
    notified:     bool,
}

// A host-side scheduled command, executed at `tick` inside run_tick.
@(private)
Cmd_In :: struct {
    tick: u64,
    from: knet.Player_Id,
    seq:  Cmd_Seq,
    id:   knet.Net_Id,
    cmd:  Cmd_Id, // the command's stable wire id (Sim_Cmd.id)
    args: []u8, // owned
}

// ---------------------------------------------------------------------------
// The delta subset — replicated fields that are neither predicted nor
// owner-streamed: what a speculative command may write outside the resim's
// jurisdiction, and therefore what a rejection must put back.

delta_lane_size :: proc(desc: ^knet.Entity_Desc) -> int {
    return knet.subset_view(desc, .Delta).struct_bytes
}

delta_lane_capture :: proc(dst: []u8, entity: rawptr, desc: ^knet.Entity_Desc) {
    knet.subset_capture(knet.subset_view(desc, .Delta), entity, dst)
}

delta_lane_restore :: proc(entity: rawptr, desc: ^knet.Entity_Desc, src: []u8) {
    knet.subset_restore(knet.subset_view(desc, .Delta), entity, src)
}

// ---------------------------------------------------------------------------
// The predicted-field patch: which predict-subset fields a live execution
// changed (a bit per subset ordinal) and their post-exec bytes, packed in
// subset order. Absolute values by design — replays write what the command
// wrote; recommend absolute-style mutations (gear = BOOTS) over relative
// ones for predicted fields a command touches.

// Diff the entity's live predict set against `pre` (its capture from before
// the exec). Returns the mask and the packed changed bytes' length; `dst`
// is caller-sized to predict_size.
cmd_patch_diff :: proc(dst: []u8, pre: []u8, entity: rawptr, desc: ^knet.Entity_Desc) -> (mask: u64, n: int) {
    v := knet.subset_view(desc, .Predicted)

    for e, ord in v.entries {
        f := v.fields[e.field]
        off := int(e.struct_off)
        ep := ([^]u8)(rawptr(uintptr(entity) + f.offset))

        if mem.compare(ep[:f.size], pre[off:off + f.size]) != 0 {
            mask |= u64(1) << u32(ord)
            copy(dst[n:], ep[:f.size])
            n += f.size
        }
    }

    return mask, n
}

cmd_patch_apply :: proc(entity: rawptr, desc: ^knet.Entity_Desc, mask: u64, patch: []u8) {
    v := knet.subset_view(desc, .Predicted)
    n := 0

    for e, ord in v.entries {
        f := v.fields[e.field]

        if mask & (u64(1) << u32(ord)) != 0 {
            mem.copy(rawptr(uintptr(entity) + f.offset), raw_data(patch[n:]), f.size)
            n += f.size
        }
    }
}

// ---------------------------------------------------------------------------
// The driver half: issue, wire, execute, verdict, retire.

@(private)
cmd_out_free :: proc(c: ^Cmd_Out) {
    delete(c.args)
    delete(c.patch)
    delete(c.revert)
}

@(private)
cmd_tracked :: proc(l: ^Lane, id: knet.Net_Id) -> ^Tracked {
    for &tr in l.tracked {
        if tr.id == id {
            return &tr
        }
    }

    return nil
}

Lane_Command_Result :: struct {
    scheduled: bool,
    reason:    knet.Action_Reject_Reason,
    seq:       Cmd_Seq,
}

// Detailed issue result for generated wrappers. The final authority verdict is
// delivered through the same session command callbacks as co-op actions.
lane_command :: proc(l: ^Lane, id: knet.Net_Id, cmd: Cmd_Id, args: []u8) -> Lane_Command_Result {
    if lane_world_refuse(l) {
        return {reason = .Malformed}
    }

    context.allocator = l.allocator // the owned arg copies free under lane roots later
    tr := cmd_tracked(l, id)

    if tr == nil || tr.cmds == nil {
        return {reason = .Stale}
    }

    slot := sim_cmd_find(tr.cmds, cmd)

    if slot < 0 {
        return {reason = .Malformed}
    }

    policy := tr.cmds[slot].policy

    if !knet.action_args_allowed(policy, len(args)) {
        return {reason = .Malformed}
    }

    if l.ses.is_host {
        // The authority's own command: schedule at the next tick, no wire, no
        // speculation — its execution is the truth.
        queued := make([]u8, len(args))
        copy(queued, args)
        append(&l.cmd_in, Cmd_In{tick = l.ticker.tick + 1, from = l.ses.me, id = id, cmd = cmd, args = queued})
        return {scheduled = true}
    }

    // Access and prediction are separate. Owner refuses a non-owner locally;
    // Authority never crosses the wire; Any_Seat may target a watched object
    // (it simply has no local ledger on which to speculate before truth lands).
    if !l.anchored {
        return {reason = .Stale}
    }

    if !knet.action_access_allows(policy, l.ses.me, tr.owner, false) {
        return {reason = .Access}
    }

    pending := 0

    for c in l.cmd_out {
        if c.verdict == .Pending {
            pending += 1
        }
    }

    if pending >= CMD_HOST_CAP {
        return {reason = .Rate} // mirror the host's cap — a legitimate burst never queues this deep
    }

    if l.cmd_seq == Cmd_Seq(max(u32)) {
        // Never wrap to zero or into the authority's replay window. Four billion
        // commands is a session-lifetime boundary, not a sequence-reset protocol.
        return {reason = .Stale}
    }

    owned := make([]u8, len(args))
    copy(owned, args)
    l.cmd_seq += 1
    append(
        &l.cmd_out,
        Cmd_Out {
            seq = l.cmd_seq,
            tick = l.ticker.tick + 1,
            issued_clock = l.cmd_clock,
            id = id,
            cmd = cmd,
            args = owned,
        },
    )
    w := ksess.session_app_begin(l.ses, l.tag)
    knet.write_u8(w, SIM_CMD)
    knet.write_u32(w, u32(l.cmd_seq)) // seq crosses as a plain u32
    knet.write_u64(w, l.ticker.tick + 1)
    knet.write_net_id(w, id)
    knet.write_u16(w, u16(cmd)) // the id crosses as a plain u16
    knet.write_bytes(w, args)
    ksess.session_app_flush(l.ses, ksess.HOST_PEER) // reliable: commands are one-shots
    return {scheduled = true, seq = l.cmd_seq}
}

@(private)
cmd_send_verdict :: proc(l: ^Lane, to: knet.Player_Id, seq: Cmd_Seq, reason: knet.Action_Reject_Reason) {
    if to == l.ses.me {
        return
    }

    if p, seated := ksess.session_player(l.ses, to); seated && p.connected && p.peer != ksess.NO_PEER {
        w := ksess.session_app_begin(l.ses, l.tag)
        knet.write_u8(w, SIM_VERDICT)
        knet.write_u32(w, u32(seq))
        knet.write_u8(w, u8(reason))
        ksess.session_app_flush(l.ses, p.peer)
    }
}

@(private)
cmd_refuse :: proc(
    l: ^Lane,
    from: knet.Player_Id,
    seq: Cmd_Seq,
    reason: knet.Action_Reject_Reason,
    id: knet.Net_Id,
    cmd: Cmd_Id,
) {
    assert(reason != .None)
    l.stat_cmd_rejected += 1
    cmd_send_verdict(l, from, seq, reason)
    ksess.session_action_executed(l.ses, .Scheduled, u32(seq), from, id, u16(cmd), reason)
}

// Access is checked on arrival and at execution: a reliable command may sit
// queued while its issuer disconnects, becomes a spectator, or loses ownership.
@(private)
cmd_authorized :: proc(l: ^Lane, from: knet.Player_Id, tr: ^Tracked, slot: int) -> bool {
    if from == l.ses.me {
        return true // an authority-authored command is already inside the trust boundary
    }

    p, seated := ksess.session_player(l.ses, from)

    if !seated || !p.connected || p.spectator || slot < 0 || slot >= len(tr.cmds) {
        return false
    }

    return knet.action_access_allows(tr.cmds[slot].policy, from, tr.owner, false)
}

// Any tick-scheduled command still in flight on this entity? The session's
// write guard exempts such an entity: the command's speculative delta-lane
// writes are legal until the entry retires (cmd_retire then takes a new baseline).
// kboot.boot_lane installs this as the session's guard exemption.
lane_cmd_inflight :: proc(l: ^Lane, id: knet.Net_Id) -> bool {
    for c in l.cmd_out {
        if c.id == id {
            return true
        }
    }

    return false
}

// Host: file an arriving SIM_CMD (handler discipline — no game code here).
@(private)
cmd_handle :: proc(l: ^Lane, from: knet.Player_Id, from_peer: ksess.Peer_Id, r: ^knet.Reader) {
    seq := Cmd_Seq(knet.read_u32(r))
    tick := knet.read_u64(r)
    id := knet.read_net_id(r)
    cmd := Cmd_Id(knet.read_u16(r))
    args := knet.read_bytes_limited(r, knet.ACTION_ARGS_MAX)
    tr := cmd_tracked(l, id)
    slot := tr != nil && tr.cmds != nil ? sim_cmd_find(tr.cmds, cmd) : -1
    policy := knet.Action_Policy{}
    owner := knet.PLAYER_ID_INVALID

    if tr != nil {
        owner = tr.owner

        if slot >= 0 {
            policy = tr.cmds[slot].policy
        }
    }

    held := 0

    for c in l.cmd_in {
        if c.from == from {
            held += 1
        }
    }

    decision := ksess.session_authority_action_admit(
        l.ses,
        ksess.Authority_Action_Request {
            model = .Scheduled,
            player = from,
            peer = from_peer,
            seq = u32(seq),
            entity = id,
            action = u16(cmd),
            packet_bytes = len(r.data),
            payload_valid = !r.err && len(knet.reader_remaining(r)) == 0,
            target_exists = tr != nil,
            action_exists = slot >= 0,
            owner = owner,
            policy = policy,
            args_bytes = len(args),
            args_valid = slot >= 0 && knet.action_args_allowed(policy, len(args)),
            has_tick = true,
            tick = tick,
            authority_tick = l.ticker.tick,
            max_future_tick = u64(l.lead_max),
            queue_depth = held,
            queue_limit = CMD_HOST_CAP,
        },
    )

    if !decision.admitted {
        if decision.stage == .Budget {
            l.stat_cmd_rate_dropped += 1
        } else if decision.stage == .Queue {
            l.stat_cmd_capped += 1
        }

        if decision.respond {
            cmd_refuse(l, from, seq, decision.reason, id, cmd)
        } else {
            l.stat_cmd_rejected += 1
        }

        return
    }

    queued := make([]u8, len(args))
    copy(queued, args)
    // Late arrivals (a lag spike outran the lead) execute at the next tick —
    // history is never rewritten; the client's reconcile absorbs the slip.
    at := max(tick, l.ticker.tick + 1)
    append(&l.cmd_in, Cmd_In{tick = at, from = from, seq = seq, id = id, cmd = cmd, args = queued})
}

// Client: the authority answered (handler discipline — file it; the revert
// itself waits for the frame, where all game-state mutation lives).
@(private)
cmd_handle_verdict :: proc(l: ^Lane, r: ^knet.Reader) {
    seq := Cmd_Seq(knet.read_u32(r))
    reason := knet.Action_Reject_Reason(knet.read_u8(r))

    if r.err || !knet.action_reject_reason_valid(reason) || len(knet.reader_remaining(r)) != 0 {
        r.err = true
        return
    }

    for &c in l.cmd_out {
        if c.seq == seq && c.verdict == .Pending {
            c.reason = reason
            c.verdict = reason == .None ? Cmd_Verdict.Accepted : Cmd_Verdict.Rejected
            return
        }
    }
}

// Inside run_tick, after entity thunks and before the world pass: ticks
// integrate, commands mutate the settled state, the world pass adjudicates.
@(private)
run_cmds :: proc(l: ^Lane, t: u64) {
    if l.ses.is_host {
        for i := 0; i < len(l.cmd_in); {
            c := &l.cmd_in[i]

            if c.tick != t {
                i += 1
                continue
            }

            reason := knet.Action_Reject_Reason.Stale

            if tr := cmd_tracked(l, c.id); tr != nil && tr.cmds != nil {
                slot := sim_cmd_find(tr.cmds, c.cmd)

                if slot < 0 {
                    reason = .Malformed
                } else if cmd_authorized(l, c.from, tr, slot) {
                    reason = sim_cmd_execute(&tr.cmds[slot], tr.entity, c.args, l, c.from)
                } else {
                    reason = .Access
                }
            }

            if reason != .None {
                l.stat_cmd_rejected += 1
            }

            cmd_send_verdict(l, c.from, c.seq, reason)
            ksess.session_action_executed(l.ses, .Scheduled, u32(c.seq), c.from, c.id, u16(c.cmd), reason)
            delete(c.args)
            ordered_remove(&l.cmd_in, i)
        }

        return
    }

    for &c in l.cmd_out {
        if c.tick != t {
            continue
        }

        tr := cmd_tracked(l, c.id)

        if tr == nil || tr.hist == nil {
            continue // untracked (or demoted) since issue: nothing to patch
        }

        slot := sim_cmd_find(tr.cmds, c.cmd)

        if slot < 0 || !knet.action_predicts(tr.cmds[slot].policy) {
            continue // scheduled without local execution; authority state lands normally
        }

        if !l.resimming && !c.executed {
            // The live pass: run the command once, bracketed by captures — the
            // delta-lane revert for a rejection, the predicted-field patch
            // (or the apply hook) for every replay after this one.
            c.executed = true
            cmd_exec_local(l, &c, tr, l.ses.me)
        } else if l.resimming && c.executed && c.verdict != .Rejected {
            if ap := tr.cmds[slot].apply; ap != nil {
                if c.local_reason == .None {
                    ap(tr.entity, c.args, l) // exact: re-run with corrected pre-state
                }
            } else if c.mask != 0 {
                cmd_patch_apply(tr.entity, tr.desc, c.mask, c.patch)
            }
        }
    }
}

// Lifecycle cleanup for reliable commands whose packets outlive their target
// or issuer. These are called by lane_untrack/lane_drop_player in lane.odin.
@(private)
cmd_forget_entity :: proc(l: ^Lane, id: knet.Net_Id) {
    for i := 0; i < len(l.cmd_in); {
        if l.cmd_in[i].id != id {
            i += 1
            continue
        }

        delete(l.cmd_in[i].args)
        ordered_remove(&l.cmd_in, i)
    }

    for i := 0; i < len(l.cmd_out); {
        if l.cmd_out[i].id != id {
            i += 1
            continue
        }

        l.cmd_out[i].verdict = .Rejected
        l.cmd_out[i].reason = .Stale
        l.cmd_out[i].executed = false // target is gone; there is nothing left to unwind
        cmd_notify_resolved(l, &l.cmd_out[i])
        cmd_out_free(&l.cmd_out[i])
        ordered_remove(&l.cmd_out, i)
    }
}

@(private)
cmd_forget_player :: proc(l: ^Lane, player: knet.Player_Id) {
    for i := 0; i < len(l.cmd_in); {
        if l.cmd_in[i].from != player {
            i += 1
            continue
        }

        ksess.session_action_executed(
            l.ses,
            .Scheduled,
            u32(l.cmd_in[i].seq),
            player,
            l.cmd_in[i].id,
            u16(l.cmd_in[i].cmd),
            .Stale,
        )
        delete(l.cmd_in[i].args)
        ordered_remove(&l.cmd_in, i)
    }
}

// One speculative execution, capture-bracketed. `re` re-executions (the
// chain's replay after an earlier rejection) discard the predicted-field
// writes — the resims rebuild those from the fresh patch/apply — but keep
// the delta-lane ones: they are the re-applied speculation.
@(private = "file")
cmd_exec_local :: proc(l: ^Lane, c: ^Cmd_Out, tr: ^Tracked, me: knet.Player_Id, re := false) {
    // Capture stable handles up front: the command may spawn a projectile
    // (lane_spawn_predicted), which appends to l.tracked and can reallocate it —
    // `tr` would then dangle. The entity struct, its descriptor, the command
    // slice, and the History all live outside that array and stay put.
    entity, dsc, cmds, hist := tr.entity, tr.desc, tr.cmds, tr.hist
    idx := sim_cmd_find(cmds, c.cmd) // the command's slot, resolved from its stable id

    if idx < 0 {
        c.local_reason = .Malformed // unknown command id — same-build issue makes this unreachable
        return
    }

    if n := delta_lane_size(dsc); n > 0 {
        if c.revert == nil {
            c.revert = make([]u8, n)
        }

        delta_lane_capture(c.revert, entity, dsc)
    }

    pre := make([]u8, hist.size, context.temp_allocator)
    predict_capture(pre, entity, dsc)
    c.mask = 0
    delete(c.patch)
    c.patch = nil
    l.cmd_exec_seq = u32(c.seq) // a predicted spawn inside this command tags itself with the seq (spawn keys are raw u32)
    local_reason := sim_cmd_execute(&cmds[idx], entity, c.args, l, me)
    c.local_reason = local_reason
    l.cmd_exec_seq = 0

    if c.local_reason == .None && cmds[idx].apply == nil {
        scratch := make([]u8, hist.size, context.temp_allocator)
        mask, n := cmd_patch_diff(scratch, pre, entity, dsc)

        if n > 0 {
            c.mask = mask
            c.patch = make([]u8, n)
            copy(c.patch, scratch[:n])
        }
    }

    if re {
        // Off-tick re-execution: predicted fields go back to what the frame
        // held; the effect lands through the next resim like everything else.
        predict_restore(entity, dsc, pre)
    }
    // A locally-false command wrote nothing (check-then-mutate is the command
    // contract) — the entry stays for the server's answer anyway: its state
    // may say yes, and the authoritative state will carry the effect.
}

// Client: the head jumped forward to `head` and never simulates the ticks it
// skipped. A command scheduled on one of them has not run here yet, so it moves
// to the first tick that runs, the way the authority runs a command that arrives
// after its tick at its next one. Its wire stamp stays as sent.
@(private)
cmd_skip_to :: proc(l: ^Lane, head: u64) {
    for &c in l.cmd_out {
        if !c.executed && c.verdict == .Pending && c.tick <= head {
            c.tick = head + 1
        }
    }
}

// Client, once per frame (outside the tick loop): land rejections and
// timeouts. The predicted half is self-healing — a rejected entry simply
// stops replaying and the next reconcile rebuilds predicted state from the
// survivors — but the delta-lane revert stack must unwind in order: a later
// speculation's revert buffer captured the earlier one's writes, so a lone
// restore would clobber it. On a rejection: restore reverts newest→rejected
// for that entity, drop the rejected one, re-execute the survivors in seq
// order (fresh reverts, fresh patches; predicted writes discarded — the
// resim rebuilds them).
@(private)
cmd_notify_resolved :: proc(l: ^Lane, c: ^Cmd_Out) {
    if c.notified || c.verdict == .Pending {
        return
    }

    reason := c.reason

    if c.verdict == .Accepted {
        reason = .None
    } else if reason == .None {
        reason = .Predicate
    }

    ksess.session_action_resolved(l.ses, .Scheduled, u32(c.seq), c.id, u16(c.cmd), reason)
    c.notified = true
}

@(private)
cmd_settle :: proc(l: ^Lane) {
    for i := 0; i < len(l.cmd_out); i += 1 {
        c := &l.cmd_out[i]

        if c.verdict == .Pending && l.cmd_clock > c.issued_clock + u64(l.slots) {
            c.verdict = .Rejected // silence past the horizon = a lost seat or a dead host
            c.reason = .Timeout
        }

        if c.verdict == .Accepted {
            cmd_notify_resolved(l, c)
            continue
        }

        if c.verdict != .Rejected {
            continue
        }

        if !c.executed {
            cmd_notify_resolved(l, c)
            continue
        }

        // A refused fire despawns the projectile it predicted (no-op if it
        // spawned none) — the verdict is the instant despawn; the sweep is the
        // backstop for a fire whose spawn simply never arrives.
        lane_spawn_reject(l, u32(c.seq)) // spawn match keys are raw u32
        tr := cmd_tracked(l, c.id)

        if tr == nil || tr.hist == nil {
            c.executed = false
            c.mask = 0
            cmd_notify_resolved(l, c)
            continue // untracked since issue: nothing to unwind into
        }

        // Survivors: executed entries for the same entity issued after this
        // one (seq order == issue order == capture order).
        later := make([dynamic]^Cmd_Out, context.temp_allocator)

        for &o in l.cmd_out {
            if o.id == c.id && o.executed && o.seq > c.seq && o.verdict != .Rejected {
                append(&later, &o)
            }
        }

        for j := len(later) - 1; j >= 0; j -= 1 {
            if later[j].revert != nil {
                delta_lane_restore(tr.entity, tr.desc, later[j].revert)
            }
        }

        if c.revert != nil {
            delta_lane_restore(tr.entity, tr.desc, c.revert)
        }

        c.executed = false
        c.mask = 0
        c.local_reason = .None

        for o in later {
            // A survivor's re-exec may spawn (lane_spawn_predicted appends to
            // l.tracked and can reallocate it) — a ^Tracked held across the
            // loop would dangle for the next survivor. Re-resolve each pass.
            tr = cmd_tracked(l, c.id)

            if tr == nil {
                break
            }

            cmd_exec_local(l, o, tr, l.ses.me, re = true)
        }

        cmd_notify_resolved(l, c)
    }
}

// Client, after a reconcile anchored authoritative tick `auth`: entries at
// or before it are settled history — resims never revisit them. Accepted
// effects live in truth now; a rejected entry retires only once cmd_settle
// has landed its revert (executed drops to false there) — the reconcile
// runs first each frame, and freeing the revert before it runs would discard
// the unwind.
//
// An entity's entries retire in issue order. While an earlier entry waits
// for its verdict or its unwind, the entries after it stay: cmd_settle
// re-runs them if that earlier command is refused. The authority sends both
// verdicts at the commands' tick and often the batch covering that tick in
// the same frame, so an accepted command is regularly settled here before
// the refusal ahead of it has been unwound.
@(private)
cmd_retire :: proc(l: ^Lane, auth: u64) {
    waiting := make([dynamic]knet.Net_Id, context.temp_allocator) // entities with an entry left in place

    for i := 0; i < len(l.cmd_out); {
        c := &l.cmd_out[i]
        settled := c.verdict == .Accepted || (c.verdict == .Rejected && !c.executed)

        if settled && c.tick <= auth && !slice.contains(waiting[:], c.id) {
            // Take a new baseline of the entity's session copy: the entry's
            // speculative delta-lane writes are no longer exempt from the write
            // guard. An accepted command's writes stand as authoritative state, and a
            // rejected one's were already undone by cmd_settle.
            knet.registry_accept_writes(&l.ses.reg, c.id)
            cmd_out_free(c)
            ordered_remove(&l.cmd_out, i)
            continue
        }

        if !slice.contains(waiting[:], c.id) {
            append(&waiting, c.id)
        }

        i += 1
    }
}
