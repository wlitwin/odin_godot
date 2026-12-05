package recovery_wasm

import net "godot:replay/net"
import recovery "godot:replay/recovery"
import transport "godot:replay/transport"
import sample "../shared/archive"

@(require) instantiate :: proc() {
    s: sample.Server
    sample.authority(&s)
    cp: sample.Checkpoint
    net.checkpoint_capture(&s, &cp)
    sender: recovery.Sender
    receiver: recovery.Receiver(sample.World, sample.Control, sample.Action, sample.Event, sample.SEATS)
    scope := recovery.Scope{11, 1, 22, sample.CONTENT}
    wire: transport.Transport
    recovery.sender_init(&sender, scope, 2, wire)
    recovery.receiver_init(&receiver, scope, 1, wire, sample.model())
    recovery.sender_publish(&sender, &cp, sample.model(), 0)
    recovery.sender_update(&sender, 1)
    recovery.sender_receive(&sender, 2, nil, 1)
    recovery.receiver_receive(&receiver, 1, nil, 1)
    recovery.receiver_update(&receiver, 1)
    receipt, _ := recovery.receiver_latest(&receiver)
    recovery.receiver_checkpoint(&receiver, receipt.archive)
    link: recovery.Link(sample.World, sample.Control, sample.Action, sample.Event, sample.SEATS)
    recovery.link_init(&link, wire)
    recovery.link_pump(&link, 0)
    s.wire = recovery.link_game_transport(&link)
    recovery.link_target(&link, &s, 2)
    recovery.link_server(&link, &s, 0)
    // This fixture's authority archive has a deliberately large world. Runtime
    // owners stay at stable heap addresses instead of exhausting the WASM stack.
    client := new(net.Client(sample.World, sample.Control, sample.Action, sample.Event, sample.SEATS))
    defer free(client)
    recovery.link_client(&link, client, 0)
    recovery.link_untarget(&link)
    recovery.link_destroy(&link)
    recovery.sender_destroy(&sender)
    recovery.receiver_destroy(&receiver)
    net.checkpoint_destroy(&cp)
    net.server_destroy(&s)
}
