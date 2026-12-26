package replay_net

import "core:math"
import "core:reflect"
import r "godot:replay"
import sc "godot:replay/schema"
import tr "godot:replay/transport"
import view "godot:replay/view"
import delta "godot:replay/delta"

client_init :: proc(
    c: ^Client($State, $Control, $Action, $Event, $Seats),
    model: Model(State, Control, Action, Event, Seats),
    wire: tr.Transport,
    token: Token,
    spectator: bool = false,
    authority: tr.Peer_Id = 1,
    cfg := DEFAULT_CONFIG,
    allocator := context.allocator,
    permit: Permit = {},
    incarnation: u64 = 0,
    ownership: Runner_Ownership = {},
    setup: ^Setup_Report = nil,
) -> (
    result: Error,
) {
    if setup != nil {
        setup^ = {}
    }

    stage := "client"
    defer setup_finish(setup, result, stage, "initialization failed at this step")
    #assert(Seats >= 1 && Seats <= r.NET_SEATS)

    if model.complete_state {
        if report := complete_codec_check(model.complete_codec); report.error != .None {
            return setup_assign(setup, report)
        }

        if report := physics_config_check(model, cfg); report.error != .None {
            return setup_assign(setup, report)
        }
    }

    if c.owner_cleanup || c.initialized {
        return setup_fail(
            setup,
            .Invalid_Config,
            "client",
            "destroy the previous runner and finish pending owner cleanup before initializing again",
        )
    }

    if report := config_check(cfg); report.error != .None {
        return setup_assign(setup, report)
    }

    if authority == 0 {
        return setup_fail(setup, .Invalid_Config, "authority", "authority peer id must be nonzero")
    }

    if !token_valid(token) {
        return setup_fail(setup, .Invalid_Config, "token", "provide a nonzero stable player token")
    }

    if cfg.require_permit && permit.allow == nil {
        return setup_fail(setup, .Fenced, "permit.allow", "required when network.require_permit is true")
    }

    stage = "ownership.runner"

    if error := runner_context_check(ownership, allocator, &c.model, model.complete_state); error != .None {
        return error
    }

    stage = "model.ownership"

    if error := model_context_check(model, runner_managed(ownership)); error != .None {
        return error
    }

    stage = "wire.ownership"

    if error := owned_context_check(ownership.wire, wire.user, runner_managed(ownership)); error != .None {
        return error
    }

    stage = "permit.ownership"

    if error := owned_context_check(ownership.permit, permit.user, runner_managed(ownership)); error != .None {
        return error
    }

    c.ownership = ownership
    c.allocator = allocator
    c.model = model
    c.wire = wire
    c.permit = permit

    stage = "client.ownership"

    if error := client_access(c); error != .None {
        c^ = {}
        return error
    }

    stage = "ownership.retains"

    if error := runner_retain(&c.owner_retains, ownership, &c.model); error != .None {
        cleanup := client_destroy(c)

        if setup != nil {
            setup.cleanup_error = cleanup
        }

        return error
    }

    committed := false

    defer if !committed {
        cleanup := client_destroy(c)

        if setup != nil {
            setup.cleanup_error = cleanup
        }
    }

    if report := model_check(model); report.error != .None {
        return setup_assign(setup, report)
    }

    if model.replication.id != 0 && !spectator && model.group.id == 0 {
        return setup_fail(
            setup,
            .Invalid_Model,
            "model.group.id",
            "a predicting client with recipient-specific replication needs a prediction group",
        )
    }

    c.allocator, c.model, c.cfg, c.wire, c.token, c.spectator, c.authority =
        allocator, model, cfg, wire, token, spectator, authority
    c.permit = permit
    c.incarnation = incarnation

    stage = "model.complete_codec"

    if model.complete_state {
        stage = "model.complete_codec.acquire"

        if model.complete_codec.acquire != nil {
            if error := model.complete_codec.acquire(model.complete_codec.catalog); error != .None {
                return error
            }

            c.complete_lease = true
        }

        stage = "State"
        payload := physics_client_payload(State, Control, Action, Event, Seats)

        if payload > 8 * 1024 * 1024 {
            return .Capacity
        }

        bytes := payload + PHYSICS_SCHEMA_RESERVE

        stage = "model.complete_codec.reserve"

        if error := model.complete_codec.reserve(model.complete_codec.catalog, bytes); error != .None {
            return error
        }

        c.complete_charge = bytes
    }

    if report := codecs_init(
        &c.codecs,
        State,
        Control,
        Action,
        Event,
        Seats,
        allocator,
        model.replication.id != 0,
        model.state_codec.layout,
    ); report.error != .None {
        return setup_assign(setup, report)
    }

    if !spectator && c.codecs.state.excluded_fields != 0 && model.replication.id == 0 {
        return setup_fail(
            setup,
            .Invalid_Model,
            "model.replication",
            "a predicting client with authority-only state needs a replication policy",
        )
    }

    c.contract = contract_hash(
        &c.codecs,
        cfg,
        Seats,
        model.control_timing,
        replication = model.replication.id,
        action_timing = model.action_timing,
        action_schedule = model.action_schedule.id,
        authority_policy = model.authority.id,
    )

    stage = "timeline"

    thunk := proc(state: ^State, input: Batch(Control, Action, Seats), ctx: ^r.Step(Net_Event(Event))) {
        network_step(state, input, ctx)
    }

    if model.complete_state {
        if c.codecs.state.excluded_fields != 0 {
            return setup_fail(
                setup,
                .Invalid_Model,
                "State",
                "complete physics requires all state fields; public schema excludes authority-only fields",
            )
        }

        if error := client_physics_init(c, setup); error != .None {
            return error
        }

        c.contract = physics_contract(c.contract, model.complete_codec.identity)
        metadata := physics_codecs_bytes(&c.codecs) + physics_schemas_bytes(&c.physics.schemas)

        if metadata > PHYSICS_SCHEMA_RESERVE {
            return .Capacity
        }

        model.complete_codec.release(model.complete_codec.catalog, PHYSICS_SCHEMA_RESERVE - metadata)
        c.complete_charge -= PHYSICS_SCHEMA_RESERVE - metadata
    } else if r.init(
           &c.timeline,
           r.Frame(State){},
           thunk,
           {cfg.history, WIRE_EVENTS},
           cfg.epoch,
           allocator,
           &c.model,
       ) !=
       .None {
        return .Invalid_Model
    }

    stage = "presentation.journal"

    if view.journal_init(
           &c.journal,
           epoch = cfg.epoch,
           cfg = {cfg.history, WIRE_EVENTS, cfg.history * WIRE_EVENTS * 2},
           allocator = allocator,
       ) !=
       .None {
        return .Invalid_Model
    }

    stage = "client.storage"
    client_install_policy(c)
    c.facts = make([]Facts_Packet(Event), cfg.history, allocator)
    c.observed = make([]r.Frame(State), cfg.history, allocator)
    c.observed_valid = make([]bool, cfg.history, allocator)
    c.observed_ids = make([]u64, cfg.history, allocator)
    c.rxb = make([]u8, tr.MAX_PACKET_BYTES + sc.CONNECTED_HEADROOM, allocator)
    c.txb = make([]u8, tr.MAX_PACKET_BYTES, allocator)
    c.input_scratch = make([]u8, c.codecs.inputs.wire_size, allocator)
    c.input_sent = make([]Input_Sent, cfg.history, allocator)

    if !model.complete_state {
        if !delta.cache_init(&c.snapshot_rx, snapshot_bytes(&c.codecs), cfg.snapshot_history, allocator) {
            return .Invalid_Config
        }

        c.snapshot_scratch = make([]u8, snapshot_bytes(&c.codecs), allocator)
        c.snapshot_ticks = make([]u64, cfg.snapshot_history, allocator)
    }

    c.snapshot_parts_enabled, c.lz4_snapshots_enabled, c.fact_repair_enabled, c.snapshot_erasure_enabled, c.snapshot_shuffle_enabled, c.action_copies_enabled =
        true, true, true, true, true, true
    c.compact_observations_enabled = true
    c.compact_recent_facts_enabled = true
    c.compact_deltas_enabled = true
    c.phase, c.initialized = .Joining, true
    committed = true
    c.lead_ticks, c.clock_scale = cfg.lead, 1

    for &held in c.held {
        held = model.neutral
    }

    return .None
}

client_destroy :: proc(c: ^Client($State, $Control, $Action, $Event, $Seats)) -> Error {
    if error := client_access(c, .Read); error != .None {
        return error
    }

    if c.owner_cleanup {
        retains := c.owner_retains
        c^ = {}

        if error := runner_drop(&retains); error != .None {
            c.owner_retains = retains
            c.owner_cleanup = true
            return error
        }

        return .None
    }

    client_physics_destroy(c)
    client_parts_reset(c)

    if r.destroy(&c.timeline) != .None {
        return .Invalid_Model
    }

    view.journal_destroy(&c.journal)
    codecs_destroy(&c.codecs)
    delete(c.facts, c.allocator)
    delete(c.observed, c.allocator)
    delete(c.observed_valid, c.allocator)
    delete(c.observed_ids, c.allocator)
    delete(c.rxb, c.allocator)
    delete(c.txb, c.allocator)
    delete(c.input_scratch, c.allocator)
    delete(c.input_sent, c.allocator)
    delta.cache_destroy(&c.snapshot_rx)
    delete(c.snapshot_scratch, c.allocator)
    delete(c.shuffle_workspace, c.allocator)
    delete(c.snapshot_ticks, c.allocator)

    if c.complete_charge != 0 {
        c.model.complete_codec.release(c.model.complete_codec.catalog, c.complete_charge)
    }

    if c.complete_lease {
        c.model.complete_codec.drop(c.model.complete_codec.catalog)
    }

    retains := c.owner_retains
    c^ = {}

    if error := runner_drop(&retains); error != .None {
        c.owner_retains = retains
        c.owner_cleanup = true
        return error
    }

    return .None
}

// Operation-local owner replacement. On success retired owns the old full
// table; close its old connection, then release/retry these handles. A failed
// candidate preserves Client/Timeline; retired can contain only failed-candidate
// cleanup handles when a decline prevents immediate cleanup. Never discard it.
Context_Replacement :: struct {
    wire, permit: Owned_Context,
    retired:      r.Owner_Retains,
}

@(private)
context_replacement_prepare :: proc(
    c: ^Client($S, $C, $A, $E, $N),
    replacement: ^Context_Replacement,
    wire: tr.Transport,
    permit: Permit,
    replace_permit: bool,
) -> (
    Runner_Ownership,
    Runner_Retains,
    Error,
) {
    candidate := c.ownership

    if replacement != nil {
        if replacement.retired.count != 0 {
            return {}, {}, .Wrong_Phase
        }

        for owner in replacement.retired.owners {
            if !r.owner_is_nil(owner) {
                return {}, {}, .Wrong_Phase
            }
        }

        candidate.wire = replacement.wire

        if replace_permit {
            candidate.permit = replacement.permit
        }
    }

    if error := runner_context_check(candidate, c.allocator, &c.model, c.model.complete_state); error != .None {
        return {}, {}, error
    }

    managed := runner_managed(candidate)

    if error := owned_context_check(candidate.wire, wire.user, managed); error != .None {
        return {}, {}, error
    }

    if error := owned_context_check(candidate.permit, permit.user, managed); error != .None {
        return {}, {}, error
    }

    retained: Runner_Retains

    if replacement != nil {
        if error := runner_retain(&retained, candidate, &c.model); error != .None {
            if r.owner_retains_drop(&retained) != .None {
                replacement.retired = retained
            }

            return {}, {}, error
        }
    }

    return candidate, retained, .None
}

@(private)
context_replacement_commit :: proc(
    c: ^Client($S, $C, $A, $E, $N),
    replacement: ^Context_Replacement,
    candidate: Runner_Ownership,
    retained: Runner_Retains,
) {
    if replacement == nil {
        return
    }

    replacement.retired = c.owner_retains
    c.ownership = candidate
    c.owner_retains = retained
}

// Reuse the stable token and outstanding action IDs on a new connection.
client_reconnect :: proc(
    c: ^Client($State, $Control, $Action, $Event, $Seats),
    wire: tr.Transport,
    replacement: ^Context_Replacement = nil,
    new_permit: ^Permit = nil,
) -> Error {
    if error := client_access(c); error != .None {
        return error
    }

    if !c.initialized {
        return .Not_Initialized
    }

    permit := c.permit

    if new_permit != nil {
        permit = new_permit^

        if c.cfg.require_permit && permit.allow == nil {
            return .Fenced
        }
    }

    candidate, retained, error := context_replacement_prepare(c, replacement, wire, permit, new_permit != nil)

    if error != .None {
        return error
    }

    if new_permit != nil && permit.allow != nil && !permit.allow(permit.user, c.cfg.epoch) {
        if replacement != nil && r.owner_retains_drop(&retained) != .None {
            replacement.retired = retained
        }

        return .Fenced
    }

    client_physics_reset_transient(c)
    c.wire, c.phase, c.hello_sent, c.time_set = wire, .Joining, false, false

    if new_permit != nil {
        c.permit = permit
    }

    c.rejection = .None
    c.observer_names_negotiated = false
    c.compact_observations_negotiated = false
    client_timing_reset(c)
    context_replacement_commit(c, replacement, candidate, retained)
    return .None
}

client_issue :: proc(
    c: ^Client($State, $Control, $Action, $Event, $Seats),
    action: Action,
) -> (
    sequence: u64,
    error: Error,
) {
    if error := client_access(c); error != .None {
        return 0, error
    }

    // A receipt-time request has no authority execution tick to miss. During a
    // same-epoch resync, retain it in the existing bounded action queue and wait
    // for Welcome to rebind delivery. Joining/migration still need a new identity.
    resync_queue := c.phase == .Resyncing && !c.recovering && c.seat_number != 0 && c.generation != 0 && c.serial != 0

    if !c.initialized || (c.phase != .Running && !resync_queue) || c.spectator {
        return 0, .Wrong_Phase
    }

    if !permitted(c.cfg.require_permit, c.permit, c.cfg.epoch) {
        return 0, .Fenced
    }

    if c.model.action == nil || c.model.action_valid == nil || !c.model.action_valid(action) {
        return 0, .Invalid_Input
    }

    timing := action_timing_for(c.model, action)

    if timing > .Receipt {
        return 0, .Invalid_Input
    }

    if resync_queue && timing != .Receipt {
        return 0, .Wrong_Phase
    }

    if c.action_count + c.outcome_count >= ACTION_CAPACITY ||
       c.next_action >= max(u64) >> 8 ||
       c.timeline.head == max(u64) {
        return 0, .Capacity
    }

    due := c.timeline.head + 1

    for existing in c.actions[:c.action_count] {
        if !existing.predicted {
            if existing.tick == max(u64) {
                return 0, .Capacity
            }

            due = max(due, existing.tick + 1)
        }
    }

    if due - c.timeline.head > u64(c.cfg.max_future) {
        return 0, .Capacity
    }

    c.next_action += 1
    c.actions[c.action_count] = {
        sequence = c.next_action,
        tick     = due,
        value    = action,
    }
    c.action_count += 1
    client_send_actions(c, false)
    client_recent_actions(c)
    return c.next_action, .None
}

client_step :: proc(c: ^Client($State, $Control, $Action, $Event, $Seats), control: Control) -> Error {
    if error := client_access(c); error != .None {
        return error
    }

    if (c.model.complete_state && c.physics == nil) || (!c.model.complete_state && r.external_enabled(&c.timeline)) {
        return .Incomplete_State
    }

    if !c.initialized || c.phase != .Running || c.spectator {
        return .Wrong_Phase
    }

    if c.physics != nil && c.physics.waiting_tick != 0 {
        return .Capacity
    }

    if !permitted(c.cfg.require_permit, c.permit, c.cfg.epoch) {
        return .Fenced
    }

    if !c.model.control_valid(control) {
        return .Invalid_Input
    }

    if c.timeline.head - c.timeline.confirmed >= u64(c.cfg.max_prediction) ||
       (c.model.control_timing == .Scheduled && c.timeline.head < c.authority_tick_seen) {
        // Prediction capacity is a forward-step bound, not evidence that retained
        // authority/facts are invalid. Keep receiving so an ordinary correction
        // or complete ahead snapshot can resume this runner without a new Welcome.
        // Do not capture fresh controls for a tick the authority has already reached,
        // even when a small old correction temporarily frees prediction capacity.
        c.stats.stalls += 1
        return .Capacity
    }

    batch := Batch(Control, Action, Seats) {
        controls = c.held,
    }

    if c.model.group.id != 0 {
        batch.prediction_group, batch.prediction_seat = c.model.group.id, c.seat_number
    }

    for &value, i in batch.controls {
        if i + 1 != int(c.seat_number) {
            value = c.model.group.id != 0 ? c.model.neutral : c.model.hold(value)
        }
    }

    tick := c.timeline.head + 1
    own, stamp := control, c.presented

    // Input delay: this tick plays the sample scheduled (and already sent)
    // input_delay ticks ago; without one (just after Welcome) hold the last.
    if c.input_delay > 0 {
        slot := c.delayed[tick % u64(len(c.delayed))]

        if slot.valid && slot.tick == tick {
            own, stamp = slot.value, slot.stamp
        } else {
            own, stamp = c.model.hold(c.held[c.seat_number - 1]), {}
        }
    }

    batch.controls[c.seat_number - 1] = own
    batch.stamps[c.seat_number - 1] = stamp

    if stamp.valid {
        batch.views[c.seat_number - 1] = {stamp.from_tick, stamp.to_tick, stamp.fraction, .Historical}
    }

    predicted_index := -1

    for &action, i in c.actions[:c.action_count] {
        if !action.predicted && action.tick <= tick {
            batch.has_action[c.seat_number - 1] = true
            batch.actions[c.seat_number - 1] = action.value
            batch.sequences[c.seat_number - 1] = action.sequence
            action.predicted = true
            predicted_index = i
            break
        }
    }

    gate: r.Commit_Gate

    if c.cfg.require_permit {
        gate = c.permit
    }

    started, timed := profile_start(c.profile_clock)
    result := r.advance(&c.timeline, batch, gate)
    profile_finish(&c.profile_metrics, .Advance, c.profile_clock, started, timed, c.profile_user, c.profile_sample)

    if result.error == .Commit_Rejected {
        if predicted_index >= 0 {
            c.actions[predicted_index].predicted = false
        }

        return .Fenced
    }

    if result.error != .None {
        if predicted_index >= 0 {
            c.actions[predicted_index].predicted = false
        }

        if c.physics != nil {
            c.physics.last_frame_error = result.error

            if result.error == .Resource_Limit {
                return .Capacity
            }
        }

        c.phase = .Failed
        return .Simulation
    }

    c.held = batch.controls

    if c.input_delay > 0 {
        future := tick + u64(c.input_delay)
        c.delayed[future % u64(len(c.delayed))] = {future, control, c.presented, true}
    }

    if err := client_sync_predicted(c, tick); err != .None {
        return err
    }

    client_send_inputs(c)
    client_input_stepped(c, tick)
    return .None
}

client_pump :: proc(c: ^Client($State, $Control, $Action, $Event, $Seats), now_ms: u64) -> Error {
    if error := client_access(c); error != .None {
        return error
    }

    if !c.initialized {
        return .Not_Initialized
    }

    physics_catchups := c.stats.snapshot_catchups
    started, timed := profile_start(c.profile_clock)
    defer profile_finish(&c.profile_metrics, .Pump, c.profile_clock, started, timed, c.profile_user, c.profile_sample)

    if !permitted(c.cfg.require_permit, c.permit, c.cfg.epoch) {
        tr.poll(&c.wire)
        return .Fenced
    }

    if c.time_set && now_ms < c.now {
        return .Invalid_Time
    }

    dt := c.time_set ? f64(now_ms - c.now) / 1000 : 0

    if !c.time_set {
        c.started, c.last_received = now_ms, now_ms
    }

    // A local pump stall contaminates outstanding turnaround samples. Fresh
    // submissions will calibrate again; the current bootstrap bound is retained.
    if c.time_set && now_ms - c.now > max(u64(250), (u64(c.cfg.snapshot_every) + 2) * 1000 / u64(c.cfg.hz)) {
        client_timing_reset(c)
    }

    // Inputs sent before a pump gap longer than the arrival reserve cannot show
    // where this client sends after it; their late reports must not start a catch-up.
    if c.time_set && (now_ms - c.now) * u64(c.cfg.hz) > INPUT_ARRIVAL_RESERVE * 1000 {
        client_input_settle(c, c.timeline.head)
    }

    c.now, c.time_set = now_ms, true
    tr.poll(&c.wire)

    if tr.status(&c.wire) == .Disconnected {
        c.phase = .Disconnected
        return .None
    }

    if c.phase == .Joining && (!c.hello_sent || c.now - c.last_hello >= 500) {
        if c.epoch_query_pending {
            if client_send(
                   c,
                   &c.codecs.epoch_query,
                   .Epoch_Query,
                   Epoch_Query{c.epoch_query_nonce, c.contract},
                   0,
                   .Reliable,
               ) ==
               .Sent {
                c.last_hello = c.now
                c.hello_sent = true
            }
        } else {
            packet := Hello_Packet{session_contract(c.contract), c.token, c.spectator, c.now, c.incarnation}

            if client_send(c, &c.codecs.hello, .Hello, packet, 0, .Reliable) == .Sent {
                c.last_hello = c.now
                c.hello_sent = true
            }
        }
    }

    if c.phase == .Resyncing && (!c.hello_sent || c.now - c.last_hello >= 500) {
        packet := Request_Packet{c.generation, c.serial, c.request_sequence, c.now}

        if client_send(c, &c.codecs.request, .Resync, packet, c.timeline.head, .Reliable) == .Sent {
            c.last_hello = c.now
            c.hello_sent = true
        }
    }

    bytes := 0

    for _ in 0 ..< c.cfg.packets_per_pump {
        remaining := c.cfg.bytes_per_pump - bytes

        if remaining <= sc.CONNECTED_HEADROOM {
            break
        }

        // receive retains a packet when the remaining budget cannot hold it.
        // Every legal packet fits a fresh pump (config minimum = transport max).
        packet := tr.receive(&c.wire, receive_space(c.rxb, remaining))

        if packet.state == .Empty || packet.state == .Disconnected || packet.state == .Buffer_Too_Small {
            break
        }

        if packet.state != .Received {
            c.stats.rejected_packets += 1
            continue
        }

        bytes += packet.count

        // Untrusted senders still consume receive work, even though their bytes
        // are not attributed to the authority's accepted-traffic counters.
        if packet.from != c.authority {
            c.stats.rejected_packets += 1
            continue
        }

        c.stats.rx_packets += 1
        c.stats.rx_bytes += u64(packet.count)

        if !permitted(c.cfg.require_permit, c.permit, c.cfg.epoch) {
            return .Fenced
        }

        frame := incoming(&c.codecs, &c.cfg, c.rxb, packet.count)
        if frame == nil {
            c.stats.rejected_packets += 1
            continue
        }
        bytes += len(frame) - packet.count
        if err := client_receive(c, frame); err != .None {
            return err
        }
    }

    if c.phase == .Running {
        client_features(c)
        client_parts_expire(c)
        client_request_facts(c)

        if err := client_present_snapshot(c, dt); err != .None {
            return err
        }

        // Complete snapshots or signed facts can confirm during packet processing above.
        // Mature the existing journal before restoring held prediction lead.
        // A later Welcome may already have bootstrapped this same pump.
        if c.physics != nil &&
           !c.spectator &&
           (c.stats.snapshot_catchups != physics_catchups || c.facts_contiguous > c.timeline.confirmed) &&
           c.timeline.head == c.timeline.confirmed {
            if err := client_bootstrap(c); err != .None {
                return err
            }
        }

        client_input_catchup(c)
        client_recent_actions(c)

        if c.now - c.last_action_send >= 500 {
            client_send_actions(c, true)
            c.last_action_send = c.now
        }

        if c.now - c.last_heartbeat >= 500 {
            client_send(
                c,
                &c.codecs.request,
                .Heartbeat,
                Request_Packet{generation = c.generation, serial = c.serial},
                c.timeline.head,
                .Unreliable,
            )
            c.last_heartbeat = c.now
            client_ack_snapshot(c)
        }
    }

    if c.phase != .Rejected && c.now - c.last_received > c.cfg.timeout_ms {
        c.phase = .Disconnected
    }

    return .None
}

// Apply authority progress, mature watched effects, then rebuild prediction lead
// in that order. A mid-receive call uses zero elapsed time: the pump advances the
// presentation clock by its elapsed duration only once, after packet delivery.
@(private)
client_present_snapshot :: proc(c: ^Client($State, $Control, $Action, $Event, $Seats), dt: f64) -> Error {
    if error := client_access(c); error != .None {
        return error
    }

    if c.physics != nil {
        return client_physics_present(c, dt)
    }

    catchups := c.stats.snapshot_catchups

    if err := client_apply_snapshot(c); err != .None {
        return err
    }

    latest := c.authority_frame.tick
    target := f64(latest > u64(c.cfg.watch_delay) ? max(latest - u64(c.cfg.watch_delay), c.baseline) : c.baseline)
    scale := clamp(1 + (target - c.watch_clock) * 0.05, 0.9, 1.1)
    c.watch_clock = min(c.watch_clock + dt * f64(c.cfg.hz) * scale, f64(latest))
    // A sparse delivery/local stall must not leave the view slowly chasing
    // old snapshots for seconds. Keep it within the declared presentation
    // slack, then skip an interpolation gap wider than the server accepts.
    before_catchup := c.watch_clock
    lag := u64(c.cfg.watch_delay) + u64(c.cfg.view_slack)
    floor := latest > lag ? max(latest - lag, c.baseline) : c.baseline
    c.watch_clock = max(c.watch_clock, f64(floor))

    if a, b, _, found := client_observed(c); found && b.tick - a.tick > u64(c.cfg.max_view_span) {
        c.watch_clock = f64(b.tick)
    }

    if c.watch_clock > before_catchup {
        c.stats.watch_catchups += 1
    }

    watch := max(c.journal.watch_tick, u64(c.watch_clock))

    if err := view.advance_time(&c.journal, c.journal.confirmed, watch); err != .None {
        return client_presentation_failure(c, .Watch, watch, err)
    }

    // Catch-up may confirm a long range containing watched effects. Mature
    // those retained entries before bootstrap prediction wraps their slots.
    if c.stats.snapshot_catchups != catchups {
        if err := client_bootstrap(c); err != .None {
            return err
        }
    }

    return .None
}

client_outcomes :: proc(
    c: ^Client($State, $Control, $Action, $Event, $Seats),
    dst: []Action_Outcome,
    recovered: []bool = nil,
) -> int {
    if error := client_access(c); error != .None {
        return 0
    }

    n := min(len(dst), c.outcome_count)

    for i in 0 ..< n {
        index := (c.outcome_head + i) % ACTION_CAPACITY
        dst[i] = c.outcomes[index]

        if i < len(recovered) {
            recovered[i] = c.outcome_recovered[index]
        }
    }

    c.outcome_head = (c.outcome_head + n) % ACTION_CAPACITY
    c.outcome_count -= n
    return n
}

// Authoritative sparse frames for watched views. Never use predicted history as
// an opponent's observed truth; interpolation stays entirely in presentation.
client_observed :: proc(
    c: ^Client($State, $Control, $Action, $Event, $Seats),
    through := max(u64),
) -> (
    a, b: r.Frame(State),
    alpha: f32,
    ok: bool,
) {
    if error := client_access(c); error != .None {
        return {}, {}, 0, false
    }

    if c.phase != .Running {
        return
    }

    clock := min(c.watch_clock, f64(through))
    lower, upper := -1, -1

    for frame, i in c.observed {
        if !c.observed_valid[i] {
            continue
        }

        if f64(frame.tick) <= clock && (lower < 0 || frame.tick > c.observed[lower].tick) {
            lower = i
        }

        if f64(frame.tick) >= clock && (upper < 0 || frame.tick < c.observed[upper].tick) {
            upper = i
        }
    }

    if lower < 0 {
        lower = upper
    }

    if upper < 0 {
        upper = lower
    }

    if lower < 0 {
        return
    }

    a = c.observed[lower]
    b = c.observed[upper]

    if b.tick > a.tick {
        alpha = f32(clamp((clock - f64(a.tick)) / f64(b.tick - a.tick), 0, 1))
    }

    return a, b, alpha, true
}

@(private)
client_receive :: proc(c: ^Client($State, $Control, $Action, $Event, $Seats), bytes: []u8) -> (error: Error) {
    if error := client_access(c); error != .None {
        return error
    }

    meta, _, report := sc.inspect(bytes)

    if report.error != .None {
        c.stats.rejected_packets += 1
        return
    }

    if meta.kind == u16(Kind.Epoch_Reply) {
        client_epoch_reply(c, bytes, meta)
        return
    }

    if c.epoch_query_pending {
        c.stats.rejected_packets += 1
        return
    }

    expected := sc.Envelope_Meta {
        kind    = meta.kind,
        epoch   = c.cfg.epoch,
        content = c.cfg.content,
    }

    if c.physics != nil &&
       Kind(meta.kind) != .Reject &&
       Kind(meta.kind) != .Removed &&
       Kind(meta.kind) != .Physics_Part &&
       Kind(meta.kind) != .Physics_Facts &&
       Kind(meta.kind) != .Physics_Status {
        c.stats.rejected_packets += 1
        return
    }

    #partial switch Kind(meta.kind) {
    case .Reject:
        if c.phase != .Joining {
            return
        }

        packet: Reject_Packet
        _, report = sc.unpack(&c.codecs.reject, &packet, bytes, expected)

        if report.error != .None {
            c.stats.rejected_packets += 1
            return
        }

        c.phase, c.rejection = .Rejected, packet.reason
    case .Welcome:
        packet: Welcome_Packet(State, Control, Seats)

        if !unpack_welcome(&c.codecs, c.model.state_codec, &packet, bytes, expected) ||
           packet.generation == 0 ||
           packet.serial == 0 ||
           int(packet.seat) > Seats ||
           (packet.seat == 0) != c.spectator ||
           packet.frame.tick != meta.tick ||
           packet.completed_count > ACTION_CAPACITY ||
           !replica_valid(c.model, packet.frame.state, packet.held, recipient_of(packet.seat, c.spectator)) ||
           !welcome_valid(packet) {
            c.stats.rejected_packets += 1
            return
        }

        if packet.generation < c.generation ||
           (packet.generation == c.generation && packet.serial <= c.serial && c.phase != .Joining) {
            return
        }

        client_welcome(c, packet)
    case .Removed:
        packet: Removed_Packet
        _, report = sc.unpack(&c.codecs.removed, &packet, bytes, expected)

        if report.error != .None || packet.generation != c.generation || packet.serial != c.serial {
            c.stats.rejected_packets += 1
            return
        }

        c.phase, c.rejection = .Rejected, packet.reason
    case .Physics_Part:
        if c.physics == nil {
            c.stats.rejected_packets += 1
            return
        }

        return client_physics_part(c, bytes, expected)
    case .Physics_Status:
        if c.physics == nil {
            c.stats.rejected_packets += 1
            return
        }

        client_physics_status(c, bytes, expected)
    case .Physics_Facts:
        if c.physics == nil {
            c.stats.rejected_packets += 1
            return
        }

        return client_physics_fact(c, bytes, expected)
    case .Features:
        client_features_reply(c, bytes, expected)
    case .Recent_Facts_Compact:
        if c.phase == .Running && c.snapshot_parts_enabled && c.features_sent && c.compact_recent_facts_enabled {
            return client_recent_facts_compact(c, bytes, expected)
        }
    case .Recent_Facts:
        if c.phase == .Running && c.snapshot_parts_enabled {
            return client_recent_facts(c, bytes, expected)
        }
    case .Facts:
        if !client_current_facts_open(c) {
            return
        }

        packet: Facts_Packet(Event)

        if !unpack_facts(&c.codecs, &packet, bytes, expected) ||
           packet.generation != c.generation ||
           packet.serial != c.serial ||
           packet.tick != meta.tick ||
           packet.count > WIRE_EVENTS {
            c.stats.rejected_packets += 1
            return
        }

        return client_accept_facts(c, packet)
    case .Snapshot_Part, .Snapshot_Parity:
        if c.phase != .Running ||
           !c.snapshot_parts_enabled ||
           meta.kind == u16(Kind.Snapshot_Parity) && !c.snapshot_erasure_enabled {
            return
        }

        client_snapshot_part(c, bytes, expected)
    case .Snapshot_Delta_Lz4, .Snapshot_Delta_Shuffled, .Snapshot_Compact:
        if c.phase != .Running || !c.snapshot_parts_enabled {
            return
        }

        client_snapshot(c, bytes, expected, true)
    case .Snapshot, .Snapshot_Delta:
        if c.phase != .Running {
            return
        }

        client_snapshot(c, bytes, expected, meta.kind == u16(Kind.Snapshot_Delta))
    case:
        c.stats.rejected_packets += 1
    }

    return
}

@(private)
client_welcome :: proc(
    c: ^Client($State, $Control, $Action, $Event, $Seats),
    packet: Welcome_Packet(State, Control, Seats),
) {
    if error := client_access(c); error != .None {
        return
    }

    checkpoint: ^r.Complete_Checkpoint(State, Net_Event(Event))
    client_welcome_core(c, packet, checkpoint)
}

@(private)
Welcome_Facts :: struct($Event: typeid) {
    facts: []Facts_Packet(Event),
    first, through, generation, serial: u64,
}

@(private)
welcome_fact_batch :: proc(source: ^Welcome_Facts($Event), tick: u64) -> ([]r.Occurrence(Net_Event(Event)), bool) {
    if source.first == 0 || tick < source.first || tick > source.through || len(source.facts) == 0 {
        return nil, false
    }

    fact := &source.facts[tick % u64(len(source.facts))]

    if fact.tick != tick ||
       fact.generation != source.generation ||
       fact.serial != source.serial ||
       int(fact.count) > len(fact.events) {
        return nil, false
    }

    return fact.events[:fact.count], true
}

@(private)
welcome_tail_outcome :: proc(
    source: ^Welcome_Facts($Event),
    outcome: Action_Outcome,
    seat: u16,
) -> (
    found, valid: bool,
) {
    if source.first == 0 {
        return false, true
    }

    for offset in u64(0) ..< source.through - source.first + 1 {
        tick := source.first + offset
        events, ready := welcome_fact_batch(source, tick)

        if !ready {
            return false, false
        }

        for occurrence in events {
            event := occurrence.value

            if event.kind != .Action_Result ||
               event.seat != seat_from_number(seat) ||
               event.sequence != outcome.sequence {
                continue
            }

            if found ||
               occurrence.id.tick != outcome.tick ||
               event.applied != outcome.applied ||
               event.reason != outcome.reason {
                return false, false
            }

            found = true
        }
    }

    return found, true
}

@(private)
client_welcome_core :: proc(
    c: ^Client($State, $Control, $Action, $Event, $Seats),
    packet: Welcome_Packet(State, Control, Seats),
    complete: ^r.Complete_Checkpoint(State, Net_Event(Event)),
) {
    if error := client_access(c); error != .None {
        return
    }

    packet := packet
    changing_epoch := c.recovering
    had_world := c.has_world
    tail := Welcome_Facts(Event) {
        facts      = c.facts,
        generation = c.generation,
        serial     = c.serial,
    }
    authority: view.Journal_Authority(Net_Event(Event))

    // Only the accepted same-generation Welcome may reconcile facts from the
    // old serial. Unknown or missing history is never filled with empty batches.
    if had_world && !changing_epoch && packet.generation == c.generation && packet.serial > c.serial {
        through := min(c.facts_contiguous, packet.frame.tick)

        if through > c.journal.confirmed {
            tail.first, tail.through = c.journal.confirmed + 1, through
            authority = {
                through = through,
                user = &tail,
                read = proc(user: rawptr, tick: u64) -> ([]r.Occurrence(Net_Event(Event)), bool) {
                    return welcome_fact_batch(cast(^Welcome_Facts(Event))user, tick)
                },
            }
        }
    }

    recovered: [ACTION_CAPACITY]bool

    for outcome, i in packet.completed[:packet.completed_count] {
        found, valid := welcome_tail_outcome(&tail, outcome, c.seat_number)

        if !valid {
            c.stats.rejected_packets += 1
            return
        }

        recovered[i] = !found
    }

    if changing_epoch && c.journal.queue_count != 0 {
        c.stats.rejected_packets += 1
        return
    }

    rebase: view.Journal_Rebase(Net_Event(Event))

    if had_world && !changing_epoch {
        candidate, err := view.journal_rebase_prepare(&c.journal, packet.frame.tick, &authority)

        if err != .None {
            // A full output queue needs a consumer drain, then the ordinary
            // correlated Resync retry. Do not install only half of the reset.
            if err != .Output_Full {
                c.stats.rejected_packets += 1
            }

            return
        }

        rebase = candidate
    }

    if (c.phase == .Joining || c.phase == .Resyncing) && packet.echo_ms <= c.now {
        rtt := min(c.now - packet.echo_ms, c.cfg.timeout_ms)
        measured := u32((rtt * u64(c.cfg.hz) + 999) / 1000) + 4
        delay := u32(0)

        if c.cfg.input_delay_max > 0 &&
           !c.spectator &&
           c.model.control_timing == .Scheduled &&
           rtt > u64(c.cfg.input_delay_ping_ms) {
            over := rtt - u64(c.cfg.input_delay_ping_ms)
            delay = u32(min((over * u64(c.cfg.hz) + 999) / 1000, u64(c.cfg.input_delay_max)))
        }

        // Samples sent `delay` ticks early need that much less lead.
        c.input_delay = delay
        c.lead_ticks = clamp(
            max(measured > delay ? measured - delay : 0, c.cfg.lead),
            c.cfg.lead,
            min(c.cfg.max_future - 2, c.cfg.max_prediction - 2),
        )
    }

    prediction, projected := group_frame(c.model, packet.frame, packet.seat, c.spectator)

    if !projected {
        c.phase = .Failed
        return
    }

    if c.physics != nil {
        if complete == nil {
            c.stats.rejected_packets += 1
            return
        }

        error: r.Error

        if c.has_world {
            error = r.reset_complete(&c.timeline, complete, c.cfg.epoch)
        } else {
            error = r.init_complete(
                &c.timeline,
                complete,
                model_callback(State, Control, Action, Event, Seats),
                {c.cfg.history, WIRE_EVENTS},
                c.allocator,
                user = &c.model,
                user_owner = c.ownership.model.owner,
                user_data = c.ownership.model.data,
            )
        }

        if error != .None {
            c.stats.rejected_packets += 1
            return
        }
    } else if r.reset_checkpoint(&c.timeline, prediction, c.cfg.epoch) != .None {
        c.stats.rejected_packets += 1
        return
    }

    if had_world && !changing_epoch {
        // Reset succeeded. Commit while old stream, seat and fact storage still
        // match preflight; a tail-only verdict uses this journal route once.
        if view.journal_rebase_commit(&rebase) != .None {
            c.phase = .Failed
            return
        }
    }

    if changing_epoch {
        client_reconcile_actions(c, packet)
    } else {
        for outcome, i in packet.completed[:packet.completed_count] {
            client_outcome(c, outcome, recovered[i])
        }

        client_retire(c, packet.action_settled)
        c.next_action = max(c.next_action, packet.action_received)
        c.last_outcome = max(c.last_outcome, packet.action_settled)
    }

    client_timing_reset(c)
    client_parts_reset(c)
    c.delayed = {} // samples scheduled under the previous Welcome were never accepted here
    c.features_sent = false
    c.fact_repair_negotiated, c.fact_repair_sent, c.fact_repair_last = false, false, 0
    c.action_copies_negotiated, c.action_copies_sent, c.action_copies_last = false, false, 0
    c.observer_names_negotiated = false
    c.compact_observations_negotiated = false
    c.generation, c.serial, c.seat_number = packet.generation, packet.serial, packet.seat
    c.baseline, c.facts_contiguous, c.authority_tick_seen = packet.frame.tick, packet.frame.tick, packet.frame.tick
    c.authority_frame = packet.frame
    c.held = packet.held
    c.watch_clock = f64(packet.frame.tick)
    c.has_pending = false
    c.presented = {}
    c.correction = {}
    delta.cache_clear(&c.snapshot_rx)
    c.snapshot_latest, c.snapshot_latest_hash, c.baseline_request_id = 0, 0, 0

    for &fact in c.facts {
        fact = {}
    }

    for &valid in c.observed_valid {
        valid = false
    }

    client_note_observed(c, packet.frame)

    if changing_epoch {
        if view.journal_reset(&c.journal, c.cfg.epoch, packet.frame.tick) != .None {
            c.phase = .Failed
            return
        }
    } else if !had_world {
        // First admission may discover an epoch different from the initial
        // query hint. There is no prior admitted world's output to preserve.
        view.journal_destroy(&c.journal)
        view.journal_init(
            &c.journal,
            epoch = c.cfg.epoch,
            baseline = packet.frame.tick,
            cfg = {c.cfg.history, WIRE_EVENTS, c.cfg.history * WIRE_EVENTS * 2},
            allocator = c.allocator,
        )
    }

    client_install_policy(c)
    c.phase, c.last_received = .Running, c.now
    c.has_world = true
    c.view_reset += 1

    // Bootstrap lead with held neutral inputs, without sampling fresh action edges
    // into ticks that are already in transit behind the authority.
    if err := client_bootstrap(c); err != .None && err != .Fenced {
        c.phase = .Failed
        return
    }

    if !changing_epoch {
        for &action in c.actions[:c.action_count] {
            action.sent = false
        }

        client_send_actions(c, false)
    }
}

@(private)
client_bootstrap :: proc(c: ^Client($State, $Control, $Action, $Event, $Seats)) -> Error {
    if error := client_access(c); error != .None {
        return error
    }

    if c.spectator {
        return .None
    }

    for _ in 0 ..< c.lead_ticks {
        batch := Batch(Control, Action, Seats) {
            controls = c.held,
        }

        if c.model.group.id != 0 {
            batch.prediction_group, batch.prediction_seat = c.model.group.id, c.seat_number
        }

        for &control, i in batch.controls {
            control = c.model.group.id != 0 && i + 1 != int(c.seat_number) ? c.model.neutral : c.model.hold(control)
        }

        gate: r.Commit_Gate

        if c.cfg.require_permit {
            gate = c.permit
        }

        result := r.advance(&c.timeline, batch, gate)

        if result.error == .Commit_Rejected {
            return .Fenced
        }

        if result.error != .None {
            return .Simulation
        }

        c.held = batch.controls

        if err := client_sync_predicted(c, c.timeline.head); err != .None {
            return err
        }
    }

    return .None
}

@(private)
client_apply_snapshot :: proc(c: ^Client($State, $Control, $Action, $Event, $Seats)) -> Error {
    if error := client_access(c); error != .None {
        return error
    }

    if c.model.complete_state || r.external_enabled(&c.timeline) {
        return .Incomplete_State
    }

    // Facts may arrive in a burst after several snapshots have decoded. Always
    // choose the newest usable truth, even when an older pending one is usable.
    // A future pending snapshot is retained if no cached correction can apply.
    chosen := c.has_pending && c.pending.frame.tick <= c.facts_contiguous ? c.pending.frame.tick : 0
    best := -1

    for id, i in c.snapshot_rx.ids {
        tick := c.snapshot_ticks[i]

        if id != 0 && tick > max(chosen, c.timeline.confirmed) && tick <= c.facts_contiguous {
            best = i
            chosen = tick
        }
    }

    if best >= 0 {
        bytes, _, found := delta.cache_find(&c.snapshot_rx, c.snapshot_rx.ids[best])

        if !found || !decode_snapshot(&c.codecs, c.model.state_codec, &c.pending, bytes) {
            return .Invalid_Frame
        }

        c.has_pending = true
    }

    if !c.has_pending || c.pending.frame.tick > c.facts_contiguous {
        return .None
    }

    truth := c.pending.frame

    if truth.tick <= c.journal.confirmed {
        c.has_pending = false
        return .None
    }

    previous := c.journal.confirmed
    ahead := !c.spectator && truth.tick > c.timeline.head
    forecast := Remote_Forecast(Control, Seats) {
        held    = c.pending.held,
        seat    = c.seat_number,
        hold    = c.model.hold,
        grouped = c.model.group.id != 0,
        neutral = c.model.neutral,
    }

    if !c.spectator && truth.tick > c.timeline.confirmed {
        prediction, projected := group_frame(c.model, truth, c.seat_number, false)

        if !projected {
            c.phase = .Failed
            return .Invalid_Model
        }

        if ahead {
            // Complete state plus contiguous retained facts is sufficient to catch
            // up after a short local stall. Preserve the event journal and queues.
            if r.reset_checkpoint(&c.timeline, prediction, c.cfg.epoch) != .None {
                return .Simulation
            }

            c.stats.snapshot_catchups += 1
            c.view_reset += 1
            c.correction = {}
            client_input_settle(c, truth.tick)
        } else {
            before, _ := r.current(&c.timeline)
            fact := &c.facts[truth.tick % u64(c.cfg.history)]
            rewrite := r.Input_Rewrite(Batch(Control, Action, Seats)) {
                user = &forecast,
                apply = proc(
                    user: rawptr,
                    tick: u64,
                    original: Batch(Control, Action, Seats),
                ) -> Batch(Control, Action, Seats) {
                    f := cast(^Remote_Forecast(Control, Seats))user
                    input := original

                    for &control, i in input.controls {
                        if i + 1 != int(f.seat) {
                            f.held[i] = f.grouped ? f.neutral : f.hold(f.held[i])
                            control = f.held[i]
                        }
                    }

                    return input // local controls, action IDs and aiming context stay exact
                },
            }
            started, timed := profile_start(c.profile_clock)
            result: r.Result
            reused: int

            if c.reuse_equal_corrections {
                result, reused = r.correct_reusing(&c.timeline, prediction, fact.events[:fact.count], rewrite)
            } else {
                result = r.correct(&c.timeline, prediction, fact.events[:fact.count], rewrite)
            }

            profile_replay(
                &c.stats,
                c.profile_clock,
                started,
                timed,
                result.steps,
                &c.profile_metrics,
                c.profile_user,
                c.profile_sample,
            )

            if result.error == .History_Missing {
                client_resync(c, truth.tick > c.timeline.head ? .Snapshot_Ahead : .History_Missing, truth.tick)
                return .None
            }

            if result.error != .None {
                c.phase = .Failed
                return .Simulation
            }

            c.stats.corrections += 1
            c.stats.replayed_ticks += u64(result.steps - reused)
            c.stats.reused_correction_ticks += u64(reused)
            after, _ := r.current(&c.timeline)
            c.correction = {c.stats.corrections, truth.tick, before, after, u32(result.steps - reused)}
        }
    } else if c.spectator {
        if r.reset_checkpoint(&c.timeline, truth, c.cfg.epoch) != .None {
            return .Simulation
        }
    }

    for tick := previous + 1; tick <= truth.tick; tick += 1 {
        fact := &c.facts[tick % u64(c.cfg.history)]

        if fact.tick != tick {
            client_resync(c, .Facts_Missing, tick)
            return .None
        }

        if err := view.sync_tick(&c.journal, tick, fact.events[:fact.count]); err != .None {
            return client_presentation_failure(c, .Authority_Batch, tick, err)
        }

        for occurrence in fact.events[:fact.count] {
            e := occurrence.value

            if e.kind == .Action_Result && e.seat == seat_from_number(c.seat_number) {
                client_outcome(c, Action_Outcome{e.sequence, tick, e.applied, e.reason})
            }
        }
    }

    if err := view.advance_time(&c.journal, truth.tick, c.journal.watch_tick); err != .None {
        return client_presentation_failure(c, .Confirmation, truth.tick, err)
    }

    for tick := truth.tick + 1; tick <= c.timeline.head; tick += 1 {
        if err := client_sync_predicted(c, tick); err != .None {
            return err
        }
    }

    c.authority_frame = truth
    c.held = forecast.held
    client_input_feedback(c, c.pending.input_newest, truth.tick)
    client_note_observed(c, truth, c.pending.snapshot_id)
    client_retire(c, c.pending.action_settled)
    c.has_pending = false
    // The pump advances the watched clock before rebuilding an ahead snapshot's
    // prediction lead; otherwise its ring may overwrite unpresented history.
    return .None
}

@(private)
Remote_Forecast :: struct($C: typeid, $N: int) {
    held:    [N]C,
    seat:    u16,
    hold:    proc(c: C) -> C,
    grouped: bool,
    neutral: C,
}

@(private)
client_sync_predicted :: proc(c: ^Client($State, $Control, $Action, $Event, $Seats), tick: u64) -> Error {
    if error := client_access(c); error != .None {
        return error
    }

    storage: [WIRE_EVENTS]r.Occurrence(Net_Event(Event))
    n, err := r.copy_events(&c.timeline, tick, storage[:])

    if err != .None {
        return .Simulation
    }

    if err := view.sync_tick(&c.journal, tick, storage[:n]); err != .None {
        return client_presentation_failure(c, .Predicted_Batch, tick, err)
    }

    return .None
}

@(private)
client_send_inputs :: proc(c: ^Client($State, $Control, $Action, $Event, $Seats)) {
    if error := client_access(c); error != .None {
        return
    }

    if c.model.control_timing == .Latest_Observation {
        if input, ok := r.read_input(&c.timeline, c.timeline.head); ok {
            packet := Observation_Packet(Control) {
                c.generation,
                c.serial,
                {c.timeline.head, input.controls[c.seat_number - 1], input.stamps[c.seat_number - 1]},
            }
            client_send_observation(c, packet)
        }

        return
    }

    packet := Inputs_Packet(Control) {
        generation = c.generation,
        serial     = c.serial,
    }

    for &sample in packet.samples {
        sample.value = c.model.neutral
    }

    // Under input delay the newest samples are scheduled future ticks.
    last := c.timeline.head + u64(c.input_delay)
    first := max(c.timeline.confirmed + 1, last >= INPUT_WINDOW ? last - INPUT_WINDOW + 1 : 1)

    for tick := first; tick <= last; tick += 1 {
        if tick > c.timeline.head {
            slot := c.delayed[tick % u64(len(c.delayed))]

            if slot.valid && slot.tick == tick {
                packet.samples[packet.count] = {tick, slot.value, slot.stamp}
                packet.count += 1
            }
        } else if input, ok := r.read_input(&c.timeline, tick); ok {
            packet.samples[packet.count] = {tick, input.controls[c.seat_number - 1], input.stamps[c.seat_number - 1]}
            packet.count += 1
        }
    }

    if packet.count > 0 {
        client_send_input_packet(c, packet)
    }
}

@(private)
client_send_input_packet :: proc(c: ^Client($S, $C, $A, $E, $N), packet: Inputs_Packet(C)) {
    if error := client_access(c); error != .None {
        return
    }

    if !permitted(c.cfg.require_permit, c.permit, c.cfg.epoch) {
        return
    }

    if sc.encode(&c.codecs.inputs, packet, c.input_scratch).error != .None {
        return
    }

    meta := sc.Envelope_Meta {
        kind    = u16(Kind.Inputs_Compact),
        epoch   = c.cfg.epoch,
        tick    = c.timeline.head,
        content = c.cfg.content,
    }
    n, compact := compact_inputs_encode(&c.codecs, c.input_scratch, packet.count, c.txb[sc.HEADER_BYTES:])

    if !compact || n >= len(c.input_scratch) {
        meta.kind = u16(Kind.Inputs)
        n = len(c.input_scratch)

        if sc.pack_bytes(c.codecs.inputs.fingerprint, meta, c.input_scratch, c.txb).error != .None {
            return
        }
    } else if sc.pack_bytes(c.codecs.inputs.fingerprint, meta, c.txb[sc.HEADER_BYTES:sc.HEADER_BYTES + n], c.txb).error !=
       .None {
        return
    }

    bytes := c.txb[:sc.HEADER_BYTES + n]

    if client_send_frame(c, .Unreliable, bytes) == .Sent {
        for i in 0 ..< int(packet.count) {
            client_note_input_sent(c, packet.samples[i].tick)
        }
    }
}

@(private)
client_send_actions :: proc(c: ^Client($State, $Control, $Action, $Event, $Seats), retry: bool) {
    if error := client_access(c); error != .None {
        return
    }

    if c.phase != .Running {
        return
    }

    for &action in c.actions[:c.action_count] {
        if action.sent && !retry {
            continue
        }

        packet := Action_Packet(Action){c.generation, c.serial, action.sequence, action.tick, action.value}

        if client_send(c, &c.codecs.action, .Action, packet, action.tick, .Reliable) == .Sent {
            action.sent = true
        } else {
            break
        }
    }
}

@(private)
client_send :: proc(
    c: ^Client($State, $Control, $Action, $Event, $Seats),
    schema: ^sc.Schema,
    kind: Kind,
    value: $Packet,
    tick: u64,
    channel: tr.Channel,
) -> tr.Send_Result {
    if error := client_access(c); error != .None {
        return .Disconnected
    }

    if !permitted(c.cfg.require_permit, c.permit, c.cfg.epoch) {
        return .Backpressure
    }

    meta := sc.Envelope_Meta {
        kind    = u16(kind),
        epoch   = c.cfg.epoch,
        tick    = tick,
        content = c.cfg.content,
    }

    if sc.pack(schema, value, meta, c.txb).error != .None {
        return .Invalid
    }

    bytes := c.txb[:sc.HEADER_BYTES + schema.wire_size]
    return client_send_frame(c, channel, bytes)
}

@(private)
client_resync :: proc(
    c: ^Client($State, $Control, $Action, $Event, $Seats),
    reason: Resync_Reason,
    incoming_tick: u64,
) {
    if error := client_access(c); error != .None {
        return
    }

    if c.phase == .Resyncing {
        return
    }

    client_physics_reset_transient(c)
    c.phase, c.hello_sent, c.has_pending = .Resyncing, false, false
    c.request_sequence += 1
    c.stats.resyncs += 1
    c.resync_notice = {
        c.stats.resyncs,
        reason,
        c.timeline.head,
        c.journal.confirmed,
        c.facts_contiguous,
        incoming_tick,
        c.now,
    }
}

@(private)
client_note_observed :: proc(
    c: ^Client($State, $Control, $Action, $Event, $Seats),
    frame: r.Frame(State),
    id: u64 = 0,
) {
    if error := client_access(c); error != .None {
        return
    }

    index := int(frame.tick % u64(c.cfg.history))
    c.observed[index] = frame
    c.observed_valid[index] = true
    c.observed_ids[index] = id
}

@(private)
client_retire :: proc(c: ^Client($State, $Control, $Action, $Event, $Seats), through: u64) {
    if error := client_access(c); error != .None {
        return
    }

    kept := 0

    for action in c.actions[:c.action_count] {
        if action.sequence > through {
            c.actions[kept] = action
            kept += 1
        }
    }

    c.action_count = kept
}

@(private)
client_outcome :: proc(
    c: ^Client($State, $Control, $Action, $Event, $Seats),
    outcome: Action_Outcome,
    recovered: bool = false,
) {
    if error := client_access(c); error != .None {
        return
    }

    if outcome.sequence <= c.last_outcome {
        return
    }

    wanted := false

    for action in c.actions[:c.action_count] {
        if action.sequence == outcome.sequence {
            wanted = true
            break
        }
    }

    if wanted && c.outcome_count < ACTION_CAPACITY {
        index := (c.outcome_head + c.outcome_count) % ACTION_CAPACITY
        c.outcomes[index] = outcome
        c.outcome_recovered[index] = recovered
        c.outcome_count += 1
    }

    c.last_outcome = outcome.sequence
}

@(private)
set_observer_policy :: proc(j: ^view.Journal(Net_Event($Event))) {
    policy := proc(event: Net_Event(Event)) -> view.Policy {
        return .Watched
    }

    view.journal_set_policy(j, policy)
}

// Local effects answer prediction; remote effects mature at the same observed
// clock used by client_present. Gameplay ownership comes from Model.event_owner.
client_remote_observed :: proc(c: ^Client($S, $C, $A, $E, $N)) {
    if error := client_access(c); error != .None {
        return
    }

    c.mixed_presentation = true
    client_install_policy(c)
}

@(private)
client_install_policy :: proc(c: ^Client($S, $C, $A, $E, $N)) {
    if error := client_access(c); error != .None {
        return
    }

    c.journal.policy, c.journal.context_policy, c.journal.policy_user = nil, nil, nil

    if c.model.event_policy == nil && !c.mixed_presentation {
        if c.spectator {
            set_observer_policy(&c.journal)
        }

        return
    }

    c.journal.policy_user = c
    c.journal.context_policy = proc(user: rawptr, event: Net_Event(E)) -> view.Policy {
        client := cast(^Client(S, C, A, E, N))user

        if client_access(client) != .None {
            return .Watched
        }

        if client.spectator {
            return .Watched
        }

        policy := view.Policy.Speculative

        if event.kind == .Gameplay && client.model.event_policy != nil {
            policy = client.model.event_policy(event.value)
        }

        if policy == .Speculative && client.mixed_presentation && event.seat != seat_from_number(client.seat_number) {
            return .Watched
        }

        return policy
    }
}

@(private)
client_presentation_failure :: proc(
    c: ^Client($S, $C, $A, $E, $N),
    stage: Presentation_Stage,
    tick: u64,
    err: view.Error,
) -> Error {
    if error := client_access(c); error != .None {
        return error
    }

    j := &c.journal
    c.presentation_failure = {
        serial      = c.presentation_failure.serial + 1,
        stage       = stage,
        error       = err,
        epoch       = j.epoch,
        tick        = tick,
        head        = c.timeline.head,
        confirmed   = j.confirmed,
        watch_tick  = j.watch_tick,
        queue_count = j.queue_count,
    }

    if len(j.batches) > 0 {
        slot := &j.batches[tick % u64(len(j.batches))]
        c.presentation_failure.slot_valid, c.presentation_failure.slot_tick, c.presentation_failure.slot_count =
            slot.valid, slot.tick, slot.count
    }

    return .Presentation
}

@(private)
client_current_facts_open :: proc(c: ^Client($S, $C, $A, $E, $N)) -> bool {
    return c.phase == .Running || (c.phase == .Resyncing && c.has_world && !c.recovering)
}

@(private)
client_accept_facts :: proc(c: ^Client($S, $C, $A, $E, $N), packet: Facts_Packet(E)) -> (error: Error) {
    if error := client_access(c); error != .None {
        return error
    }

    if !client_current_facts_open(c) {
        return
    }

    packet := packet

    if packet.tick <= c.baseline || packet.tick <= c.journal.confirmed {
        return
    }

    for occurrence, i in packet.events[:packet.count] {
        if occurrence.id.tick != packet.tick || occurrence.id.epoch != c.cfg.epoch {
            c.stats.rejected_packets += 1
            return
        }

        for prior in packet.events[:i] {
            if prior.id == occurrence.id {
                c.stats.rejected_packets += 1
                return
            }
        }
    }

    if packet.tick - c.journal.confirmed >= u64(c.cfg.history) {
        // A refresh only borrows the old stream's bounded contiguous tail. Do
        // not advance the old world or publish effects while awaiting Welcome.
        if c.phase == .Resyncing {
            return
        }

        // A receive burst can contain more than one history window. Apply
        // any retained complete snapshot before discarding these facts. This
        // also handles unordered facts beyond a still-repairable earlier gap.
        if err := client_present_snapshot(c, 0); err != .None {
            return err
        }

        if c.phase != .Running {
            return
        }

        if packet.tick - c.journal.confirmed >= u64(c.cfg.history) {
            client_resync(c, .Facts_Overflow, packet.tick)
            return
        }
    }

    slot := &c.facts[packet.tick % u64(c.cfg.history)]

    if slot.tick == packet.tick && !reflect.equal(slot^, packet) {
        c.stats.rejected_packets += 1
        return
    }

    slot^ = packet
    c.authority_tick_seen = max(c.authority_tick_seen, packet.tick)

    for c.facts_contiguous < max(u64) {
        next := c.facts_contiguous + 1

        if c.facts[next % u64(c.cfg.history)].tick != next {
            break
        }

        c.facts_contiguous = next
    }

    c.last_received = c.now
    return
}

@(private)
client_access :: proc(c: ^Client($S, $C, $A, $E, $N), access: r.Owner_Access = .Execute) -> Error {
    if c == nil {
        return .Invalid_Model
    }

    if c.owner_cleanup {
        for owner in c.owner_retains.owners[:c.owner_retains.count] {
            if r.owner_access(owner, .Read) != .None {
                return .Invalid_Model
            }
        }

        return access == .Read ? Error.None : Error.Invalid_Model
    }

    if error := runner_context_check(c.ownership, c.allocator, &c.model, c.model.complete_state, access);
       error != .None {
        return error
    }

    managed := runner_managed(c.ownership)

    if error := model_context_check(c.model, managed, access); error != .None {
        return error
    }

    if error := owned_context_check(c.ownership.wire, c.wire.user, managed, access); error != .None {
        return error
    }

    if error := owned_context_check(c.ownership.permit, c.permit.user, managed, access); error != .None {
        return error
    }

    if error := owned_context_check(c.ownership.profile_clock, c.profile_clock.user, managed, access); error != .None {
        return error
    }

    if error := owned_context_check(c.ownership.profile_sample, c.profile_user, managed, access); error != .None {
        return error
    }

    return .None
}
