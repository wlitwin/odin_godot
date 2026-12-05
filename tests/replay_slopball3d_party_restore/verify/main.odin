package main
import "core:fmt"
import "core:os"
import provision_sqlite "godot:replay/provision/sqlite"
import provision "godot:replay/provision"
import net "godot:replay/net"
import lobby "godot:replay/lobby"
import schema "godot:replay/schema"
import game "godot:examples/replay_slopball3d/shared/pitch"

main :: proc() {
    assert((len(os.args) == 3 || len(os.args) == 4) && (os.args[2] == "source" || os.args[2] == "continued"))

    if len(os.args) == 4 {
        assert(os.args[3] == "host" || os.args[3] == "striker")
    }

    owner := len(os.args) == 4 && os.args[3] == "striker" ? u16(2) : u16(1)
    source := os.args[2] == "source"
    store: provision_sqlite.Store
    assert(provision_sqlite.open(&store, os.args[1]) == .None)
    defer provision_sqlite.close(&store)
    rooms: [8]provision.Bundle
    n, err := provision_sqlite.load_all(&store, game.CONTENT, rooms[:])
    assert(err == .None && n == 1)
    saved, found, loaded := provision_sqlite.checkpoint_load(&store, rooms[0].record.room, game.CONTENT, game.model())
    defer provision_sqlite.stored_checkpoint_destroy(&saved)
    assert(found && loaded == .None && saved.publication.revision == (source ? u64(1) : u64(2)))
    cp: net.Checkpoint(game.World, game.Control, game.Action, game.SEATS)
    defer net.checkpoint_destroy(&cp)
    assert(net.checkpoint_decode(&cp, saved.bytes, game.model(), game.CONTENT) == .None)
    w := &cp.frame.state
    assert(game.state_valid(w^) && w.started)
    assert(cp.header.epoch == (source ? u64(1) : u64(2)) && w.ball.epoch == cp.header.epoch)
    assert(
        lobby.text(&w.names[0]) == "Captain" &&
        lobby.text(&w.names[1]) == "Striker" &&
        lobby.text(&w.names[2]) == "Wing",
    )

    for player in w.players[:3] {
        assert(player.initialized && player.connected)
    }

    if source {
        pose := w.ball.value
        assert(
            pose.angular[0] * pose.angular[0] + pose.angular[1] * pose.angular[1] + pose.angular[2] * pose.angular[2] >
            0.25,
        )
        assert(abs(pose.rotation[0]) + abs(pose.rotation[1]) + abs(pose.rotation[2]) > 0.05)
        velocity := w.ball.value.linear
        assert(
            w.won == 0 &&
            w.tick >= w.kickoff_until &&
            w.ball.owner == 1 &&
            w.ball.sequence > 0 &&
            velocity[0] * velocity[0] + velocity[2] * velocity[2] > 1 &&
            w.left + w.right > 0,
        )
    } else {
        assert(
            cp.header.local_seat == owner && saved.publication.publisher.member == u64(owner) && w.ball.sequence > 0,
        )

        if owner == 1 {
            assert(w.left >= 2)
        } else {
            assert(w.right > 0)
        }
    }

    codec: schema.Schema
    assert(schema.init(&codec, game.World).error == .None)
    defer schema.destroy(&codec)
    bytes := make([]u8, codec.wire_size)
    defer delete(bytes)
    assert(schema.encode(&codec, w^, bytes).error == .None)
    fmt.printf(
        "SLOPBALL3D_PUBLISHED_STATE stage=%s tick=%d hash=%d epoch=%d revision=%d round=%d score=%d-%d owner=%d sequence=%d authority_seat=%d complete=true names=true\n",
        os.args[2],
        cp.frame.tick,
        schema.digest(bytes) & 0x7fff_ffff_ffff_ffff,
        cp.header.epoch,
        saved.publication.revision,
        w.round,
        w.left,
        w.right,
        w.ball.owner,
        w.ball.sequence,
        cp.header.local_seat,
    )
    pose := w.ball.value
    fmt.printf("SLOPBALL3D_PUBLISHED_POSE [%v,%v,%v,%v]\n", pose.position, pose.rotation, pose.linear, pose.angular)
}
