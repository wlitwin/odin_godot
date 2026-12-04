package replay_net

import "core:fmt"

import bcap "godot:box3d/limits"

import "core:mem"
import bd "godot:box3d/diagnostics"
import r "godot:replay"
import sc "godot:replay/schema"
import tr "godot:replay/transport"

Physics_Schemas :: struct {
    state, occurrence, accepted, decisions: sc.Schema,
    chunk, ack, fact, status:               sc.Schema,
}

// Steady-state driver feedback (wire revision 2). Accepted facts already carry
// every decision and a complete signature per tick, so a predicting client
// confirms without complete images; this small reliable message supplies the
// runtime-only values a Snapshot used to: the authority head it was sent at,
// this peer's newest received input (arrival-margin feedback for the lead
// controller) and its settled action sequence.
Physics_Status :: struct {
    generation, serial, tick:     u64,
    action_settled, input_newest: u64,
}

Physics_Metadata :: struct($N: int) {
    tick:      u64,
    decisions: Accepted_Decisions(N),
}

Physics_Input_Receipt :: struct {
    tick, generation: u64,
    digest:           bd.Digest,
}

Physics_Action_Receipt :: struct {
    sequence, tick: u64,
    digest:         bd.Digest,
}

Physics_Sent_View :: struct {
    proof:              Sent_View,
    generation, serial: u64,
}

Physics_Tx :: struct {
    data:                         Complete_Data,
    id, tick, generation, serial: u64,
    purpose:                      Complete_Purpose,
    part:                         int,
    waiting_ack:                  bool,
    digest:                       bd.Digest,
}

Physics_Assembly :: struct {
    id, tick, generation, serial: u64,
    purpose:                      Complete_Purpose,
    digest:                       bd.Digest,
    data:                         Complete_Data,
    mask:                         [(bcap.NETWORK_PARTS + 63) / 64]u64,
    received, parts:              int,
}

Physics_Chunk_Header :: struct {
    generation, serial, id:       u64,
    total, index, parts, purpose: u32,
    digest:                       bd.Digest,
}

Physics_Ack :: struct {
    generation, serial, id: u64,
    digest:                 bd.Digest,
}

Physics_Fact_Header :: struct {
    generation, serial: u64,
    version, count:     u32,
}

// Facts carry only a signature's complete digest (wire revision 2): SHA-256
// over the encoded identity, epoch, tick and every part length and digest.
FACT_DIGEST_BYTES :: size_of(bd.Digest)

// Matching identity, epoch, tick and complete digest is exactly a full
// Signature match (complete commits to every part), and also works for the
// compact signatures facts carry.
physics_signature_match :: proc(a, b: bd.Signature) -> bool {
    return a.identity == b.identity && a.epoch == b.epoch && a.tick == b.tick && a.complete == b.complete
}

@(private)
Physics_Sign_Cache :: struct {
    epoch, tick: u64,
    complete:    bd.Digest,
}

Server_Physics :: struct($S, $C, $A, $E: typeid, $N: int) {
    allocator:        mem.Allocator,
    signed:           [PHYSICS_HISTORY]Physics_Sign_Cache, // one signature per authority tick, shared by every peer
    schemas:          Physics_Schemas,
    metadata:         []Physics_Metadata(N),
    views:            [MAX_PEERS][PHYSICS_HISTORY]Physics_Sent_View,
    input_receipts:   [MAX_PEERS][PHYSICS_HISTORY]Physics_Input_Receipt,
    action_receipts:  [MAX_PEERS][ACTION_CAPACITY]Physics_Action_Receipt,
    tx:               [MAX_PEERS]Physics_Tx,
    next_id:          u64,
    charged:          u64,
    trace:            bd.Trace,
    last_frame_error: r.Error,
}

Client_Physics :: struct($S, $C, $A, $E: typeid, $N: int) {
    allocator:                                                    mem.Allocator,
    schemas:                                                      Physics_Schemas,
    accepted:                                                     Accepted_Ledger(C, A, N),
    assemblies:                                                   [2]Physics_Assembly,
    pending:                                                      Complete_Data,
    pending_checkpoint:                                           ^r.Complete_Checkpoint(S, Net_Event(E)),
    pending_purpose:                                              Complete_Purpose,
    pending_id:                                                   u64,
    charged:                                                      u64,
    trace:                                                        bd.Trace,
    trace_charge:                                                 u64,
    signatures:                                                   [PHYSICS_HISTORY]bd.Signature,
    actual_mismatch:                                              Complete_View,
    waiting_tick:                                                 u64,
    repairs, confirmed_matches, verified_compares, full_compares: u64,
    last_planned_depth, last_checked_prefix, last_executed_steps: u64,
    last_frame_error:                                             r.Error,
}

physics_config_default :: proc() -> Config {
    cfg := DEFAULT_CONFIG
    cfg.history = PHYSICS_HISTORY
    cfg.hz = bcap.TICK_HZ
    cfg.lead = 2
    cfg.max_prediction = PHYSICS_DEFAULT_WINDOW
    cfg.max_future = PHYSICS_DEFAULT_WINDOW
    cfg.max_rewind = min(8, PHYSICS_WINDOW)
    cfg.max_view_span = 8
    cfg.snapshot_every = 3
    cfg.watch_delay = 0
    cfg.egress_bytes_per_second = 8 * 1024 * 1024
    cfg.egress_bytes_per_pump = 256 * 1024
    return cfg
}

@(private)
physics_config_check :: proc(model: Model($S, $C, $A, $E, $N), cfg: Config) -> Setup_Report {
    if !model.complete_state {
        return setup_problem(
            .Invalid_Config,
            "model.complete_state",
            "complete physics requires a complete-state model",
        )
    }

    if report := complete_codec_check(model.complete_codec); report.error != .None {
        return report
    }

    for check in ([]Setup_Range {
            {
                "network.history",
                i64(cfg.history),
                PHYSICS_HISTORY,
                PHYSICS_HISTORY,
                "complete physics must match the selected history profile; start with physics_config()",
            },
            {
                "network.hz",
                i64(cfg.hz),
                bcap.TICK_HZ,
                bcap.TICK_HZ,
                "complete physics must match the backend tick rate",
            },
            {
                "network.max_prediction",
                i64(cfg.max_prediction),
                0,
                PHYSICS_WINDOW,
                "complete physics prediction window",
            },
            {"network.max_future", i64(cfg.max_future), 0, PHYSICS_WINDOW, "complete physics future-input window"},
            {"network.lead", i64(cfg.lead), 0, PHYSICS_WINDOW - 2, "complete physics lead window"},
            {"network.max_rewind", i64(cfg.max_rewind), 0, PHYSICS_WINDOW, "complete physics rewind window"},
            {"network.snapshot_every", i64(cfg.snapshot_every), 0, 8, "complete physics snapshot interval"},
        }) {
        if report := setup_range(check); report.error != .None {
            return report
        }
    }

    if cfg.egress_bytes_per_pump < COMPLETE_PART_BYTES + 512 {
        return setup_problem(
            .Invalid_Config,
            "network.egress_bytes_per_pump",
            fmt.tprintf(
                "complete physics needs at least %d bytes per pump; got %d",
                COMPLETE_PART_BYTES + 512,
                cfg.egress_bytes_per_pump,
            ),
        )
    }

    if model.group.id != 0 {
        return setup_problem(
            .Invalid_Config,
            "model.group.id",
            "complete physics does not support prediction groups; expected 0",
        )
    }

    if model.replication.id != 0 {
        return setup_problem(
            .Invalid_Config,
            "model.replication.id",
            "complete physics does not support recipient projections; expected 0",
        )
    }

    if model.control_timing != .Scheduled {
        return setup_problem(.Invalid_Config, "model.control_timing", "complete physics requires Scheduled controls")
    }

    return {}
}

@(private)
physics_schemas_init :: proc(
    s: ^Physics_Schemas,
    $S, $C, $A, $E: typeid,
    $N: int,
    model: Model(S, C, A, E, N),
    allocator: mem.Allocator,
    setup: ^Setup_Report = nil,
) -> Error {
    if report := schema_setup(&s.state, S, "State", sc.DEFAULT_OPTIONS, allocator); report.error != .None {
        return setup_assign(setup, report)
    }

    if report := schema_setup(
        &s.occurrence,
        r.Occurrence(Wire_Event(E)),
        "physics.occurrence",
        sc.DEFAULT_OPTIONS,
        allocator,
    ); report.error != .None {
        return setup_assign(setup, report)
    }

    if report := schema_setup(&s.accepted, Accepted_Input(C, A, N), "physics.accepted", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return setup_assign(setup, report)
    }

    if report := schema_setup(&s.decisions, Accepted_Decisions(N), "physics.decisions", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return setup_assign(setup, report)
    }

    if report := schema_setup(&s.chunk, Physics_Chunk_Header, "physics.chunk", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return setup_assign(setup, report)
    }

    if report := schema_setup(&s.ack, Physics_Ack, "physics.ack", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return setup_assign(setup, report)
    }

    if report := schema_setup(&s.fact, Physics_Fact_Header, "physics.fact", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return setup_assign(setup, report)
    }

    if report := schema_setup(&s.status, Physics_Status, "physics.status", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return setup_assign(setup, report)
    }

    game, error := complete_game_schema(&s.state, &s.occurrence, model.complete_codec.game_rules)

    if error != .None || game != model.complete_codec.identity.game_schema {
        return setup_fail(
            setup,
            .Checkpoint_Contract,
            "model.complete_codec.identity.game_schema",
            "game schema does not match this codec; rebuild it from the current State and Event types",
        )
    }

    controls, actions: sc.Schema
    defer sc.destroy(&controls)
    defer sc.destroy(&actions)

    if report := schema_setup(&controls, C, "Control", sc.DEFAULT_OPTIONS, allocator); report.error != .None {
        return setup_assign(setup, report)
    }

    if report := schema_setup(&actions, A, "Action", sc.DEFAULT_OPTIONS, allocator); report.error != .None {
        return setup_assign(setup, report)
    }

    inputs, input_error := complete_input_schema(&s.accepted, &controls, &actions, &s.decisions)

    if input_error != .None || inputs != model.complete_codec.identity.input_schema {
        return setup_fail(
            setup,
            .Checkpoint_Contract,
            "model.complete_codec.identity.input_schema",
            "input schema does not match this codec; rebuild it from the current Control and Action types",
        )
    }

    if s.state.wire_size > 65536 ||
       s.accepted.wire_size +
               s.fact.wire_size +
               WIRE_EVENTS * s.occurrence.wire_size +
               bd.SIGNATURE_BYTES +
               sc.HEADER_BYTES >
           tr.MAX_PACKET_BYTES {
        return .Capacity
    }

    return .None
}

@(private)
physics_schemas_destroy :: proc(s: ^Physics_Schemas) {
    sc.destroy(&s.state)
    sc.destroy(&s.occurrence)
    sc.destroy(&s.accepted)
    sc.destroy(&s.decisions)
    sc.destroy(&s.chunk)
    sc.destroy(&s.ack)
    sc.destroy(&s.fact)
    sc.destroy(&s.status)
    s^ = {}
}

@(private)
server_physics_init :: proc(s: ^Server($S, $C, $A, $E, $N), setup: ^Setup_Report = nil) -> Error {
    bytes := u64(size_of(Server_Physics(S, C, A, E, N))) + u64(PHYSICS_HISTORY) * size_of(Physics_Metadata(N))

    if error := s.model.complete_codec.reserve(s.model.complete_codec.catalog, bytes); error != .None {
        return error
    }

    pointer, allocation_error := mem.alloc(
        size_of(Server_Physics(S, C, A, E, N)),
        align_of(Server_Physics(S, C, A, E, N)),
        s.allocator,
    )

    if allocation_error != .None {
        s.model.complete_codec.release(s.model.complete_codec.catalog, bytes)
        return .Capacity
    }

    s.physics = cast(^Server_Physics(S, C, A, E, N))pointer
    s.physics^ = {
        allocator = s.allocator,
        charged   = bytes,
    }

    if error := physics_schemas_init(&s.physics.schemas, S, C, A, E, N, s.model, s.allocator, setup); error != .None {
        return error
    }

    s.physics.metadata = make([]Physics_Metadata(N), PHYSICS_HISTORY, s.allocator)
    return .None
}

@(private)
server_physics_destroy :: proc(s: ^Server($S, $C, $A, $E, $N)) {
    if s.physics == nil {
        return
    }

    p := s.physics

    for &tx in p.tx {
        complete_data_destroy(&tx.data)
    }

    bd.trace_destroy(&p.trace)
    physics_schemas_destroy(&p.schemas)
    delete(p.metadata, p.allocator)
    s.model.complete_codec.release(s.model.complete_codec.catalog, p.charged)
    mem.free(p, p.allocator)
    s.physics = nil
}

@(private)
client_physics_init :: proc(c: ^Client($S, $C, $A, $E, $N), setup: ^Setup_Report = nil) -> Error {
    bytes := u64(size_of(Client_Physics(S, C, A, E, N))) + u64(PHYSICS_HISTORY) * size_of(Accepted_Input(C, A, N))

    if bytes > 8 * 1024 * 1024 {
        return .Capacity
    }

    if error := c.model.complete_codec.reserve(c.model.complete_codec.catalog, bytes); error != .None {
        return error
    }

    pointer, allocation_error := mem.alloc(
        size_of(Client_Physics(S, C, A, E, N)),
        align_of(Client_Physics(S, C, A, E, N)),
        c.allocator,
    )

    if allocation_error != .None {
        c.model.complete_codec.release(c.model.complete_codec.catalog, bytes)
        return .Capacity
    }

    c.physics = cast(^Client_Physics(S, C, A, E, N))pointer
    c.physics^ = {
        allocator = c.allocator,
        charged   = bytes,
    }

    if error := physics_schemas_init(&c.physics.schemas, S, C, A, E, N, c.model, c.allocator, setup); error != .None {
        return error
    }

    return accepted_ledger_init(&c.physics.accepted, c.cfg.epoch, 0, 8 * 1024 * 1024, c.allocator)
}

@(private)
client_physics_destroy :: proc(c: ^Client($S, $C, $A, $E, $N)) {
    if c.physics == nil {
        return
    }

    p := c.physics

    for &assembly in p.assemblies {
        complete_data_destroy(&assembly.data)
    }

    complete_data_destroy(&p.pending)

    if p.pending_checkpoint != nil {
        r.complete_checkpoint_destroy(p.pending_checkpoint)
        mem.free(p.pending_checkpoint, p.allocator)
    }

    if p.trace_charge != 0 {
        c.model.complete_codec.release(c.model.complete_codec.catalog, p.trace_charge)
    }

    bd.trace_destroy(&p.trace)
    complete_view_destroy(&p.actual_mismatch)
    accepted_ledger_destroy(&p.accepted)
    physics_schemas_destroy(&p.schemas)
    c.model.complete_codec.release(c.model.complete_codec.catalog, p.charged)
    mem.free(p, p.allocator)
    c.physics = nil
}

@(private)
physics_contract :: proc(base: u64, identity: bd.Identity) -> u64 {
    byte: [8]u8

    for i in 0 ..< 8 {
        byte[i] = u8(base >> uint(i * 8))
    }

    one := [?]u8{1}
    view := bd.Frame_View {
        identity = identity,
        epoch = 1,
        parts = {.Solver = one[:], .Game = nil, .Side = nil, .Observations = nil, .Occurrences = nil},
    }
    signature, error := bd.sign(view)

    if error != .None {
        return 0
    }

    fields := [?]bd.Descriptor{{tag = "legacy", bytes = byte[:]}, {tag = "physics", bytes = signature.complete[:]}}
    digest, hash_error := bd.hash_descriptors("odin-godot.replay.net-contract.v1", fields[:])

    if hash_error != .None {
        return 0
    }

    result: u64

    for i in 0 ..< 8 {
        result |= u64(digest[i]) << uint(i * 8)
    }

    return result
}
