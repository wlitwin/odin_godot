package replay_net

import "core:fmt"

import "core:mem"
import r "godot:replay"
import sc "godot:replay/schema"

@(private)
Kind :: enum u16 {
    Hello = 1,
    Welcome,
    Reject,
    Inputs,
    Action,
    Facts,
    Snapshot,
    Resync,
    Heartbeat,
    Snapshot_Delta,
    Snapshot_Ack,
    Baseline_Miss,
    Removed,
    Observation,
    Inputs_Compact,
    Features,
    Snapshot_Part,
    Snapshot_Delta_Lz4,
    Recent_Facts,
    Epoch_Query,
    Epoch_Reply,
    Facts_Request,
    Snapshot_Parity,
    Snapshot_Delta_Shuffled,
    Recent_Actions,
    Observation_Compact,
    Recent_Facts_Compact,
    Physics_Part,
    Physics_Ack,
    Physics_Facts,
    Physics_Request,
    Physics_Status,
    Snapshot_Compact,
}

@(private)
Hello_Packet :: struct {
    contract:  u64,
    token:     Token,
    spectator: bool,
    sent_ms, incarnation: u64,
}

@(private)
Reject_Packet :: struct {
    reason: Reject,
}

@(private)
Removed_Packet :: struct {
    generation, serial: u64,
    reason: Reject,
}

@(private)
Request_Packet :: struct {
    generation, serial, sequence, sent_ms: u64,
}

@(private)
Control_Sample :: struct($Control: typeid) {
    tick:  u64,
    value: Control,
    view:  View_Stamp,
}

@(private)
Inputs_Packet :: struct($Control: typeid) {
    generation, serial: u64,
    count:   u8,
    samples: [INPUT_WINDOW]Control_Sample(Control),
}

@(private)
Observation_Packet :: struct($Control: typeid) {
    generation, serial: u64,
    sample: Control_Sample(Control),
}

@(private)
Action_Packet :: struct($Action: typeid) {
    generation, serial, sequence, tick: u64,
    value: Action,
}

@(private)
Welcome_Packet :: struct($State, $Control: typeid, $Seats: int) {
    generation, serial: u64,
    seat:            u16,
    echo_ms:         u64,
    action_settled:  u64,
    action_received: u64,
    completed_count: u8,
    completed:       [ACTION_CAPACITY]Action_Outcome,
    frame:           r.Frame(State),
    held:            [Seats]Control,
}

@(private)
Snapshot_Packet :: struct($State, $Control: typeid, $Seats: int) {
    snapshot_id: u64,
    generation, serial, action_settled, input_newest: u64,
    frame: r.Frame(State),
    held:  [Seats]Control,
}

@(private)
Snapshot_Ack :: struct {
    generation, serial, id, hash: u64,
}

// Peers advertise optional payload codecs after each Welcome.
@(private)
Features_Packet :: struct {
    generation, serial, features: u64,
    part_bytes: u16,
}

@(private)
Snapshot_Part_Header :: struct {
    generation, serial, id, digest: u64,
    total: u32,
    index, part_bytes: u16,
}

@(private)
Recent_Facts_Header :: struct {
    generation, serial: u64,
    count: u8,
}

@(private)
Facts_Request :: struct {
    generation, serial, first: u64,
    missing: u32,
}

@(private)
Facts_Header :: struct {
    generation, serial, tick: u64,
    count: u16,
}

@(private)
Facts_Packet :: struct($Event: typeid) {
    generation, serial, tick: u64,
    count:  u16,
    events: [WIRE_EVENTS]r.Occurrence(Net_Event(Event)),
}

// The facts schema's type: Facts_Packet with the events as the wire carries them.
@(private)
Wire_Facts_Packet :: struct($Event: typeid) {
    generation, serial, tick: u64,
    count:  u16,
    events: [WIRE_EVENTS]r.Occurrence(Wire_Event(Event)),
}

@(private)
Codecs :: struct {
    layout: State_Layout,
    hello, reject, request, controls, action_value, event_value, state, replica: sc.Schema,
    inputs, action, welcome, snapshot, facts: sc.Schema,
    snapshot_ack, fact_header, occurrence:    sc.Schema,
    removed, observation: sc.Schema,
    view_stamp, features, snapshot_part, recent_facts, epoch_query, facts_request: sc.Schema,
}

@(private)
codecs_init :: proc(
    c: ^Codecs,
    $State, $Control, $Action, $Event: typeid,
    $Seats: int,
    allocator: mem.Allocator,
    replication: bool = false,
    layout: State_Layout = {},
) -> Setup_Report {
    if !state_layout_valid(layout) {
        return setup_problem(.Invalid_Model, "model.state_codec", "invalid layout")
    }

    c.layout = layout
    public := sc.DEFAULT_OPTIONS
    public.projection = .Public
    types := [?]typeid{Hello_Packet, Reject_Packet, Request_Packet, Control, Action, Event, State}
    schemas := [?]^sc.Schema{&c.hello, &c.reject, &c.request, &c.controls, &c.action_value, &c.event_value, &c.state}

    names := [?]string{"protocol.Hello", "protocol.Reject", "protocol.Request", "Control", "Action", "Event", "State"}

    for schema, i in schemas {
        options := sc.DEFAULT_OPTIONS

        if i == 6 {
            if layout.id != 0 {
                continue
            }

            options = public
        }

        if report := schema_setup(schema, types[i], names[i], options, allocator); report.error != .None {
            return report
        }

        if schema.wire_size + sc.HEADER_BYTES > 65536 {
            return setup_problem(
                .Invalid_Schema,
                names[i],
                fmt.tprintf(
                    "wire size %d plus header %d exceeds packet limit 65536",
                    schema.wire_size,
                    sc.HEADER_BYTES,
                ),
            )
        }
    }

    // Pass instantiated generic types directly. This Odin toolchain emits a nil
    // typeid for a generic type expression inside a typeid array literal.
    if replication && layout.id == 0 {
        if report := schema_setup(&c.replica, Replica(State, Control, Seats), "protocol.replica", public, allocator);
           report.error != .None {
            return report
        }
    }

    if report := schema_setup(&c.inputs, Inputs_Packet(Control), "protocol.inputs", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return report
    }

    if report := schema_setup(&c.action, Action_Packet(Action), "protocol.action", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return report
    }

    if layout.id != 0 {
        if report := schema_setup(
            &c.welcome,
            Welcome_Packet(u64, Control, Seats),
            "protocol.welcome",
            public,
            allocator,
        ); report.error != .None {
            return report
        }

        if report := schema_setup(
            &c.snapshot,
            Snapshot_Packet(u64, Control, Seats),
            "protocol.snapshot",
            public,
            allocator,
        ); report.error != .None {
            return report
        }
    } else {
        if report := schema_setup(
            &c.welcome,
            Welcome_Packet(State, Control, Seats),
            "protocol.welcome",
            public,
            allocator,
        ); report.error != .None {
            return report
        }

        if report := schema_setup(
            &c.snapshot,
            Snapshot_Packet(State, Control, Seats),
            "protocol.snapshot",
            public,
            allocator,
        ); report.error != .None {
            return report
        }
    }

    if report := schema_setup(&c.facts, Wire_Facts_Packet(Event), "protocol.facts", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return report
    }

    if report := schema_setup(&c.snapshot_ack, Snapshot_Ack, "protocol.snapshot_ack", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return report
    }

    if report := schema_setup(&c.fact_header, Facts_Header, "protocol.fact_header", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return report
    }

    if report := schema_setup(
        &c.occurrence,
        r.Occurrence(Wire_Event(Event)),
        "protocol.occurrence",
        sc.DEFAULT_OPTIONS,
        allocator,
    ); report.error != .None {
        return report
    }

    if report := schema_setup(&c.removed, Removed_Packet, "protocol.removed", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return report
    }

    if report := schema_setup(
        &c.observation,
        Observation_Packet(Control),
        "protocol.observation",
        sc.DEFAULT_OPTIONS,
        allocator,
    ); report.error != .None {
        return report
    }

    if report := schema_setup(&c.view_stamp, View_Stamp, "protocol.view_stamp", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return report
    }

    if report := schema_setup(&c.features, Features_Packet, "protocol.features", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return report
    }

    if report := schema_setup(
        &c.snapshot_part,
        Snapshot_Part_Header,
        "protocol.snapshot_part",
        sc.DEFAULT_OPTIONS,
        allocator,
    ); report.error != .None {
        return report
    }

    if report := schema_setup(
        &c.recent_facts,
        Recent_Facts_Header,
        "protocol.recent_facts",
        sc.DEFAULT_OPTIONS,
        allocator,
    ); report.error != .None {
        return report
    }

    if report := schema_setup(&c.epoch_query, Epoch_Query, "protocol.epoch_query", sc.DEFAULT_OPTIONS, allocator);
       report.error != .None {
        return report
    }

    if report := schema_setup(
        &c.facts_request,
        Facts_Request,
        "protocol.facts_request",
        sc.DEFAULT_OPTIONS,
        allocator,
    ); report.error != .None {
        return report
    }

    packets := [?]^sc.Schema{&c.inputs, &c.action, &c.welcome, &c.snapshot, &c.facts}

    packet_names := [?]string {
        "protocol.inputs",
        "protocol.action",
        "protocol.welcome",
        "protocol.snapshot",
        "protocol.facts",
    }

    for packet, i in packets {
        size := packet.wire_size

        if packet == &c.welcome || packet == &c.snapshot {
            size += layout.bytes
        }

        if size + sc.HEADER_BYTES > 65536 {
            return setup_problem(
                .Invalid_Schema,
                packet_names[i],
                fmt.tprintf("wire size %d plus header %d exceeds packet limit 65536", size, sc.HEADER_BYTES),
            )
        }
    }

    return {}
}

@(private)
codecs_destroy :: proc(c: ^Codecs) {
    schemas := [?]^sc.Schema {
        &c.hello,
        &c.reject,
        &c.request,
        &c.controls,
        &c.action_value,
        &c.event_value,
        &c.state,
        &c.replica,
        &c.inputs,
        &c.action,
        &c.welcome,
        &c.snapshot,
        &c.facts,
    }
    extra := [?]^sc.Schema {
        &c.snapshot_ack,
        &c.fact_header,
        &c.occurrence,
        &c.removed,
        &c.observation,
        &c.view_stamp,
        &c.features,
        &c.snapshot_part,
        &c.recent_facts,
        &c.epoch_query,
        &c.facts_request,
    }

    for schema in schemas {
        sc.destroy(schema)
    }

    for schema in extra {
        sc.destroy(schema)
    }
}

// The hello binds both contracts. Epoch discovery and checkpoint lookup
// only need the model. Incompatible peers receive an explicit rejection
// before exchanging any connected messages.
session_contract :: proc(model: u64) -> u64 {
    return (model ~ (0x5749524500000000 | PROTOCOL_VERSION)) * 0x100000001b3
}

@(private)
contract_hash :: proc(
    c: ^Codecs,
    cfg: Config,
    seats: int,
    timing: Control_Timing = .Scheduled,
    replication: u64 = 0,
    action_timing: Action_Timing = .Scheduled,
    action_schedule: u64 = 0,
    authority_policy: u64 = 0,
) -> u64 {
    values := [?]u64 {
        MODEL_VERSION,
        u64(seats),
        u64(cfg.hz),
        u64(cfg.require_permit),
        u64(cfg.max_rewind),
        u64(cfg.max_view_span),
        u64(cfg.view_slack),
        u64(cfg.watch_delay),
        c.controls.fingerprint,
        c.action_value.fingerprint,
        c.event_value.fingerprint,
        c.state.fingerprint,
        c.inputs.fingerprint,
        c.action.fingerprint,
        c.welcome.fingerprint,
        c.snapshot.fingerprint,
        c.facts.fingerprint,
        c.snapshot_ack.fingerprint,
        c.fact_header.fingerprint,
        c.occurrence.fingerprint,
    }
    h := u64(0xcbf29ce484222325)

    for value in values {
        h = (h ~ value) * 0x100000001b3
    }

    // Preserve the existing scheduled contract and wire/archive layouts. A
    // latest-observation model is a distinct, explicitly negotiated capability.
    if timing != .Scheduled {
        h = (h ~ (0x4f42535600000000 | u64(timing))) * 0x100000001b3
        h = (h ~ c.observation.fingerprint) * 0x100000001b3
    }

    // Only opted-in peers negotiate the public state codec (revision 1).
    if c.layout.id != 0 {
        h = (h ~ 0x5354415445570001) * 0x100000001b3
        h = (h ~ c.layout.id) * 0x100000001b3
        h = (h ~ u64(c.layout.bytes)) * 0x100000001b3
    }

    if replication != 0 {
        h = (h ~ 0x5245504c49434131) * 0x100000001b3
        h = (h ~ replication) * 0x100000001b3
    }

    if action_timing != .Scheduled {
        h = (h ~ (0x414354494f4e0000 | u64(action_timing))) * 0x100000001b3
    }

    if action_schedule != 0 {
        h = (h ~ 0x4143545343484431) * 0x100000001b3
        h = (h ~ action_schedule) * 0x100000001b3
    }

    if authority_policy != 0 {
        h = (h ~ 0x41555448504f4c31) * 0x100000001b3
        h = (h ~ authority_policy) * 0x100000001b3
    }

    return h
}
