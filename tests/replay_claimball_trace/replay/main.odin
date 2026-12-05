package main
import "core:fmt"
import "core:os"
import "core:reflect"
import schema "godot:replay/schema"
import trace "godot:replay/transport/trace"
import net "godot:replay/net"
import transport "godot:replay/transport"
import view "godot:replay/view"
import claimball_trace "godot:tests/replay_claimball_trace/shared"
import game "godot:examples/replay_claimball/shared/pitch"

main :: proc() {
    assert(len(os.args) == 2)
    data, error := os.read_entire_file(os.args[1], context.allocator)
    assert(error == nil)
    defer delete(data)
    log: trace.Log
    assert(trace.decode(&log, data) == .None)
    defer trace.destroy(&log)
    player: trace.Replay
    wire := trace.replay(&player, &log)
    first, ok := trace.read_mark(&player, 1)
    assert(ok)
    hc, fc: schema.Schema
    assert(
        schema.init(&hc, claimball_trace.Header).error == .None &&
        schema.init(&fc, claimball_trace.Frame).error == .None,
    )
    defer schema.destroy(&hc)
    defer schema.destroy(&fc)
    header: claimball_trace.Header
    assert(schema.decode(&hc, &header, trace.payload(&log, first)).error == .None)
    assert(header.drain_capacity > 0 && header.drain_capacity <= net.WIRE_EVENTS * 8)
    client: net.Client(game.World, game.Control, game.Action, game.Event, game.SEATS)
    assert(
        net.client_init(
            &client,
            game.model(),
            wire,
            header.token,
            true,
            transport.Peer_Id(header.authority),
            claimball_trace.config(header),
            incarnation = header.incarnation,
        ) ==
        .None,
    )
    defer net.client_destroy(&client)

    if header.query {
        assert(net.client_discover_epoch(&client, header.query_nonce) == .None)
    }

    if header.mixed {
        net.client_remote_observed(&client)
    }

    client.snapshot_parts_enabled, client.lz4_snapshots_enabled, client.snapshot_erasure_enabled, client.snapshot_shuffle_enabled =
        header.parts, header.lz4, header.erasure, header.shuffle
    client.fact_repair_enabled, client.action_copies_enabled, client.reuse_equal_corrections =
        header.facts, header.actions, header.reuse
    changes := make([]view.Change(net.Net_Event(game.Event)), header.drain_capacity)
    defer delete(changes)
    frames, kicks := u64(0), u64(0)

    for !trace.finished(&player) {
        entry := log.entries[player.index]

        if entry.operation == .Mark && entry.peer == 3 {
            _, consumed := trace.read_mark(&player, 3)
            assert(consumed)
            claimball_trace.request_refresh(&client)
            continue
        }

        mark, found := trace.next_mark(&player, 2)
        assert(found)
        error := net.client_pump(&client, mark.generation)

        if player.error != .None {
            fmt.printf("TRACE_DIVERGED frame=%d operation=%d error=%v\n", frames, player.index, player.error)
            os.exit(1)
        }

        assert(error == .None)
        net.client_recovery(&client)
        count := view.drain(&client.journal, changes[:])
        expected: claimball_trace.Frame
        assert(schema.decode(&fc, &expected, trace.payload(&log, mark)).error == .None)
        actual := claimball_trace.observation(&client, changes[:count])

        if !reflect.equal(actual, expected) {
            fmt.printf("TRACE_STATE_MISMATCH frame=%d expected=%v actual=%v\n", frames, expected, actual)
            os.exit(1)
        }

        for change in changes[:count] {
            if change.kind == .Begin &&
               change.occurrence.value.kind == .Gameplay &&
               change.occurrence.value.value.kind == .Kick {
                kicks += 1
            }
        }

        _, consumed := trace.read_mark(&player, 2)
        assert(consumed)
        frames += 1
    }

    fmt.printf(
        "CLAIMBALL_TRACE_REPLAY_OK frames=%d operations=%d world_tick=%d kicks=%d resyncs=%d\n",
        frames,
        len(log.entries),
        client.authority_frame.tick,
        kicks,
        client.stats.resyncs,
    )
}
