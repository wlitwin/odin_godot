package replay_net_wasm

import r "godot:replay"
import net "godot:replay/net"
import transport "godot:replay/transport"
import rgd "godot:replay/godot"
import view "godot:replay/view"
import game "../../../examples/replay_hello/shared/hello"
import diagnostic "godot:replay/diagnostic"

@(require) instantiate :: proc() {
    s: net.Server(game.World, game.Control, game.Action, game.Event, 2)
    c: net.Client(game.World, game.Control, game.Action, game.Event, 2)
    m: transport.Memory
    transport.memory_init(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    net.server_init(&s, r.Frame(game.World){}, game.model(), transport.memory_transport(&a))
    token: net.Token
    token[0] = 1
    net.client_init(&c, game.model(), transport.memory_transport(&b), token)
    net.server_pump(&s, 0)
    net.client_pump(&c, 0)
    net.server_step(&s)
    archive: diagnostic.Recording(game.World, net.Batch(game.Control, game.Action, 2), net.Net_Event(game.Event))
    diagnostic.recording_capture(&archive, &s.timeline, diagnostic.Recording_Context{1, 1, 60})
    capture: r.Audit_Capture(game.World, net.Batch(game.Control, game.Action, 2), net.Net_Event(game.Event))
    diagnostic.recording_verify(
        &archive,
        diagnostic.Recording_Context{1, 1, 60},
        net.recording_model(&s.model),
        &capture,
    )
    diagnostic.recording_destroy(&archive)
    r.audit_capture_destroy(&capture)
    net.client_step(&c, game.Control{})
    net.client_issue(&c, game.Action{fire = true})
    intent: net.Action_Intent(game.Action)
    net.intent_capture(&intent, game.Action{fire = true})
    net.client_intent(&c, &intent)
    net.server_intent(&s, &intent)
    net.intent_resolve(&intent, 1, {sequence = 1, tick = 1, applied = true})
    net.intent_recover(&intent, net.Client_Recovery{from_epoch = 1, to_epoch = 2})
    net.intent_cancel(&intent)
    net.intent_reset(&intent)
    net.client_observed(&c)
    net.client_authority(&c, 2, transport.memory_transport(&b))
    net.client_recovery(&c)
    cp, decoded: net.Checkpoint(game.World, game.Control, game.Action, 2)
    net.checkpoint_capture(&s, &cp)
    bytes, _ := net.checkpoint_encode(&cp, game.model())
    net.checkpoint_decode(&decoded, bytes, game.model(), 1)
    mapped, _ := net.checkpoint_convert_actions(
        bytes,
        game.model(),
        1,
        game.model(),
        2,
        proc(a: game.Action) -> (game.Action, bool) {
            return a, true
        },
    )
    delete(mapped)
    resumed: net.Server(game.World, game.Control, game.Action, game.Event, 2)
    net.server_restore(&resumed, &decoded, game.model(), {}, {epoch = 2})
    net.server_destroy(&resumed)
    net.checkpoint_destroy(&decoded)
    net.checkpoint_destroy(&cp)
    delete(bytes)
    net.client_destroy(&c)
    net.server_destroy(&s)
    wa, wb := transport.memory_transport(&a), transport.memory_transport(&b)
    transport.close(&wa)
    transport.close(&wb)
    transport.memory_destroy(&m)
}

// Compile the same portable hit declaration and ordinary view read on browser targets.
@(require) contact_view :: proc(s: ^rgd.Session(game.World, game.Control, game.Action, view.Contact(3), 2)) {
    bodies :: proc(_: ^game.World, _: ^view.Contact_Bodies(3, 2)) {}

    display: rgd.Contact_View(3, 2)
    rgd.session_render_sample(s, &display, bodies)
}

@(require) responsive :: proc() {
    step :: proc(state: ^int, control: int, wall: ^int) {state^ = min(state^ + control, wall^)}
    p: net.Predictor(int, int, int, 8)
    cap := 10
    net.predictor_reset(&p, 0, 0, step)
    net.predict(&p, 1, 2, &cap)
    net.reconcile(&p, 1, 1, &cap)
    f: net.Feedback(u32, 16)
    cancel: [16]view.Change(u32)
    net.feedback_reset(&f, 1, 0, cancel[:])
    net.feedback(&f, net.action_rule(), net.feedback_id(&f, 1, 0), .Start, 8, 6)
    net.feedback_advance(&f, 10, 1, cancel[:])
}
