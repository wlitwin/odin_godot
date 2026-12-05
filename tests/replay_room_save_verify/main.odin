package main

import "core:fmt"
import "core:os"
import provision_sqlite "godot:replay/provision/sqlite"
import provision "godot:replay/provision"
import r "godot:replay"
import net "godot:replay/net"
import play "godot:replay/play"
import cave "godot:examples/replay_cavecrawl/shared/cave"

main :: proc() {
    assert(len(os.args) == 2 || (len(os.args) == 3 && os.args[2] == "creator"))
    // The publishing host is player 1 (the creator) or player 2; the checkpoint
    // header and the room member id both use that number.
    player := len(os.args) == 3 ? u16(1) : u16(2)
    seat := r.Seat(player - 1)
    store: provision_sqlite.Store
    assert(provision_sqlite.open(&store, os.args[1]) == .None)
    defer provision_sqlite.close(&store)
    rooms: [2]provision.Bundle
    count, error := provision_sqlite.load_all(&store, cave.CONTENT, rooms[:])
    assert(error == .None && count >= 1 && count <= 2)
    published := 0

    for room in rooms[:count] {
        saved, found, loaded := provision_sqlite.checkpoint_load(&store, room.record.room, cave.CONTENT, cave.model())
        defer provision_sqlite.stored_checkpoint_destroy(&saved)
        assert(loaded == .None)

        if !found {
            continue
        }

        published += 1
        assert(saved.publication.revision >= 2 && saved.publication.point.scope.epoch == 2)
        cp: net.Checkpoint(cave.World, cave.Control, cave.Action, cave.SEATS)
        defer net.checkpoint_destroy(&cp)
        assert(net.checkpoint_decode(&cp, saved.bytes, cave.model(), cave.CONTENT) == .None)
        assert(cp.header.epoch == 2 && cp.header.local_seat == player && cp.frame.tick > 0)
        assert(saved.publication.publisher == room.record.owner && saved.publication.publisher.member == u64(player))
        gems := play.inventory_count(cp.frame.state.players[seat].bag[:], cave.GEM)
        torches := play.inventory_count(cp.frame.state.players[1 - seat].bag[:], cave.TORCH)
        assert(gems == 3 && torches >= 1)
        fmt.printf(
            "REPLAY_ROOM_SAVE_DURABLE_OK revision=%d tick=%d epoch=2 local_seat=%d gems=%d torches=%d\n",
            saved.publication.revision,
            cp.frame.tick,
            player,
            gems,
            torches,
        )
    }

    assert(published == 1)
}
