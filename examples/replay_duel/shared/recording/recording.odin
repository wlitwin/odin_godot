package duel_recording

import r "godot:replay"
import p2p "godot:replay/p2p"
import game "../duel"

Report :: struct {
    error:                        p2p.Error,
    phase:                        p2p.Phase,
    base, head, confirmed, chain: u64,
    disagreement:                 p2p.Mismatch,
    replay:                       p2p.Replay_Report,
}

// Pure archive inspection/replay; no transport, filesystem, or Godot calls.
verify :: proc(bytes: []u8) -> Report {
    a: game.Archive
    defer p2p.archive_destroy(&a)

    if err := p2p.archive_decode(&a, bytes, game.model(), game.CONTENT); err != .None {
        return {error = err}
    }

    result := Report {
        phase        = a.header.phase,
        base         = a.base.tick,
        head         = a.header.head,
        confirmed    = a.header.confirmed,
        chain        = a.header.chain,
        disagreement = a.header.mismatch,
    }
    p: game.Runner
    defer p2p.destroy(&p)
    result.error = p2p.restore(
        &p,
        &a,
        game.model(),
        a.peers.roster,
        r.Seat(a.header.local),
        {},
        report = &result.replay,
    )
    return result
}
