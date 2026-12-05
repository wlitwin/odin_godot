package replay_p2p_wasm
import r "godot:replay"
import p2p "godot:replay/p2p"
import transport "godot:replay/transport"
import game "../../../examples/replay_duel/shared/duel"

@(require) instantiate :: proc() {
    p: p2p.Runner(game.World, game.Input, game.Event, 2)
    p2p.init(&p, r.Frame(game.World){state = game.initial()}, game.model(), [2]transport.Peer_Id{1, 2}, 0, {})
    p2p.profile_set(&p, r.Profile_Clock {
        read = proc(user: rawptr) -> (u64, bool) {
            return 0, true
        },
    })
    p2p.pump(&p, 0)
    p2p.advance(&p, game.Input{})
    p2p.reconnect(&p, p.wire, 0)
    a, decoded: p2p.Archive(game.World, game.Input, game.Event, 2)
    p2p.archive_capture(&p, &a)
    bytes, _ := p2p.archive_encode(&a, game.model())
    defer delete(bytes)
    p2p.archive_decode(&decoded, bytes, game.model(), p.cfg.content)
    p2p.destroy(&p)
    report: p2p.Replay_Report
    p2p.restore(&p, &decoded, game.model(), [2]transport.Peer_Id{1, 2}, 0, {}, report = &report)
    p2p.destroy(&p)
    p2p.archive_destroy(&a)
    p2p.archive_destroy(&decoded)
    watch: p2p.Watch(game.World, game.Input, game.Event, 2)
    p2p.watch_init(
        &watch,
        r.Frame(game.World){state = game.initial()},
        game.model(),
        [2]transport.Peer_Id{1, 2},
        1,
        {},
        77,
    )
    p2p.watch_pump(&watch, 0)
    p2p.watch_current(&watch)
    p2p.watch_timeline(&watch)
    anchor, _ := p2p.watch_rebind(&watch, 1, {}, 78, 0)
    p2p.watch_anchor(&watch)
    p2p.watch_destroy(&watch)
    source: p2p.Watch_Source(game.World, game.Input, game.Event, 2)
    p2p.watch_source_init(&source, &p, 2, {}, 78, resume = &anchor)
    p2p.watch_source_pump(&source, 0)
    p2p.watch_source_destroy(&source)
}
