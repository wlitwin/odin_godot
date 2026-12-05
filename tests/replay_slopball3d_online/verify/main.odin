package main
import "core:fmt"
import "core:os"
import provision_sqlite "godot:replay/provision/sqlite"
import provision "godot:replay/provision"
import net "godot:replay/net"
import lobby "godot:replay/lobby"
import game "godot:examples/replay_slopball3d/shared/pitch"

main :: proc() {
    assert(len(os.args) == 2)
    store: provision_sqlite.Store
    assert(provision_sqlite.open(&store, os.args[1]) == .None)
    defer provision_sqlite.close(&store)
    rooms: [8]provision.Bundle
    count, err := provision_sqlite.load_all(&store, game.CONTENT, rooms[:])
    assert(err == .None && count > 0)

    for room in rooms[:count] {
        saved, found, loaded := provision_sqlite.checkpoint_load(&store, room.record.room, game.CONTENT, game.model())
        defer provision_sqlite.stored_checkpoint_destroy(&saved)
        assert(found && loaded == .None && saved.publication.revision >= 2 && saved.publication.point.scope.epoch == 2)
        cp: net.Checkpoint(game.World, game.Control, game.Action, game.SEATS)
        defer net.checkpoint_destroy(&cp)
        assert(net.checkpoint_decode(&cp, saved.bytes, game.model(), game.CONTENT) == .None)
        w := &cp.frame.state
        assert(game.state_valid(w^) && w.started && w.right > 0 && w.ball.epoch == 2 && w.ball.sequence > 0)
        assert(
            lobby.text(&w.names[0]) == "Captain" &&
            lobby.text(&w.names[1]) == "Striker" &&
            lobby.text(&w.names[2]) == "Wing",
        )
        fmt.printf(
            "RS3_PARTY_PUBLICATION_OK room=%d revision=%d epoch=2 tick=%d score=%d-%d owner=%d sequence=%d names=true\n",
            room.record.room,
            saved.publication.revision,
            cp.frame.tick,
            w.left,
            w.right,
            w.ball.owner,
            w.ball.sequence,
        )
    }
}
