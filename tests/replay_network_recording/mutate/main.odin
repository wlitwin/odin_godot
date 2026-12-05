package main

import "core:fmt"
import "core:os"
import diagnostic "godot:replay/diagnostic"
import net "godot:replay/net"
import game "../../../examples/replay_scrapyard/shared/game"
import recording "../../../examples/replay_scrapyard/shared/recording"
World :: game.World
Action :: game.Action
IDENTITY :: recording.CONTEXT
source_model :: game.model

Archive :: diagnostic.Recording(World, net.Batch(game.Control, Action, game.SEATS), net.Net_Event(game.Event))

main :: proc() {
    if len(os.args) != 3 {
        os.exit(2)
    }

    bytes, error := os.read_entire_file(os.args[1], context.allocator)
    assert(error == nil)
    defer delete(bytes)
    archive: Archive
    defer diagnostic.recording_destroy(&archive)
    assert(diagnostic.recording_decode(&archive, bytes, IDENTITY) == .None && len(archive.ticks) > 0)
    last := &archive.ticks[len(archive.ticks) - 1]
    last.frame.state.players[0].shots += 1
    changed, changed_error := diagnostic.recording_encode(&archive)
    assert(changed_error == .None)
    defer delete(changed)
    assert(os.write_entire_file(fmt.tprintf("%s.state.rplrec", os.args[2]), changed) == nil)
    last.frame.state.players[0].shots -= 1
    last.input.controls[0].move[0] = 2
    invalid, invalid_error := diagnostic.recording_encode(&archive)
    assert(invalid_error == .None)
    defer delete(invalid)
    assert(os.write_entire_file(fmt.tprintf("%s.input.rplrec", os.args[2]), invalid) == nil)
}
