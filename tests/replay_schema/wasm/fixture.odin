package replay_schema_wasm

import schema "godot:replay/schema"
import r "godot:replay"
import transport "godot:replay/transport"
import game "../../../examples/replay_hello/shared/hello"
import transportgd "godot:replay/godot/transport"

@(require) instantiate :: proc() {
    s: schema.Schema
    schema.init(&s, r.Frame(game.World))
    frame := r.Frame(game.World) {
        state = game.initial({}),
    }
    bytes: [16384]u8
    schema.pack(&s, frame, schema.Envelope_Meta{kind = 1, epoch = 1}, bytes[:])
    schema.unpack(&s, &frame, bytes[:schema.HEADER_BYTES + s.wire_size], schema.Envelope_Meta{kind = 1, epoch = 1})
    schema.edit_scalar(&s, &frame, 0, "1", nil)
    text, _ := schema.scalar_text(&s, frame, 0)
    delete(text)
    schema.destroy(&s)
    tl: game.Timeline
    r.init(&tl, frame, game.timeline_step)
    r.advance(&tl, game.Input{})
    r.correct(&tl, frame, nil)
    r.reset_checkpoint(&tl, frame, 2)
    r.destroy(&tl)
    m: transport.Memory
    transport.memory_init(&m)
    a, b: transport.Memory_Endpoint
    transport.memory_open(&m, &a, 1)
    transport.memory_open(&m, &b, 2)
    ta, tb := transport.memory_transport(&a), transport.memory_transport(&b)
    transport.send(&ta, 2, .Reliable, bytes[:8])
    transport.memory_advance(&m, 1)
    transport.receive(&tb, bytes[:])
    transport.close(&ta)
    transport.close(&tb)
    transport.memory_destroy(&m)
    e: transportgd.Enet
    transportgd.enet_host(&e, 0)
    transportgd.enet_join(&e, "127.0.0.1", 1)
    wire := transportgd.enet_transport(&e)
    transport.poll(&wire)
    transport.receive(&wire, bytes[:])
    transport.close(&wire)
}
