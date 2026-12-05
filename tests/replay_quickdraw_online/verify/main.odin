package main

import "core:fmt"
import "core:os"
import provision_sqlite "godot:replay/provision/sqlite"
import provision "godot:replay/provision"
import net "godot:replay/net"
import lobby "godot:replay/lobby"
import game "godot:examples/replay_quickdraw/shared/duel"

main :: proc() {
    assert(len(os.args) == 2)
    store: provision_sqlite.Store
    assert(provision_sqlite.open(&store, os.args[1]) == .None)
    defer provision_sqlite.close(&store)
    rooms: [8]provision.Bundle
    count, err := provision_sqlite.load_all(&store, game.CONTENT, rooms[:])
    assert(err == .None && count >= 1)

    for room in rooms[:count] {
        saved, found, loaded := provision_sqlite.checkpoint_load(&store, room.record.room, game.CONTENT, game.model())
        defer provision_sqlite.stored_checkpoint_destroy(&saved)
        assert(found && loaded == .None && saved.publication.revision >= 2 && saved.publication.point.scope.epoch == 2)
        cp: net.Checkpoint(game.World, game.Control, game.Action, game.SEATS)
        defer net.checkpoint_destroy(&cp)
        assert(net.checkpoint_decode(&cp, saved.bytes, game.model(), game.CONTENT) == .None)
        w := &cp.frame.state
        assert(w.started && w.hits > 0 && w.lobs > 0 && w.players[2].boots)
        assert(
            lobby.text(&w.names[0]) == "Marshal" &&
            lobby.text(&w.names[1]) == "Deputy" &&
            lobby.text(&w.names[2]) == "Rider",
        )
        fmt.printf(
            "RQ_PARTY_PUBLICATION_OK room=%d revision=%d epoch=2 tick=%d hits=%d lobs=%d names=true\n",
            room.record.room,
            saved.publication.revision,
            cp.frame.tick,
            w.hits,
            w.lobs,
        )
    }
}
