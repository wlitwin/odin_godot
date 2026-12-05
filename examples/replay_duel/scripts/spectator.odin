package replay_duel

import "core:fmt"
import "core:reflect"
import gd "godot:godot"
import "godot:launch"
import r "godot:replay"
import p2p "godot:replay/p2p"
import recovery "godot:replay/recovery"
import transport "godot:replay/transport"
import view "godot:replay/view"
import game "../shared/duel"
import schema "godot:replay/schema"
import storagegd "godot:replay/godot/storage"
import transportgd "godot:replay/godot/transport"

duel_watch_source :: proc(self: ^ReplayDuel, now: u64) {
    if self.watch_source_failed {
        return
    }

    if self.watch_failover &&
       self.listening &&
       self.watch_source.ready &&
       self.peer.timeline.confirmed >= 300 &&
       self.watch_source.transfer.acknowledged.archive.tick >= 250 {
        self.watch_retired, self.watch_source_failed = true, true
        p2p.watch_source_destroy(&self.watch_source)
        transport.close(&self.watch_wire)
        gd.print(
            fmt.tprintf("RDP_WATCH_SOURCE_RETIRED confirmed=%d player_continues=true", self.peer.timeline.confirmed),
        )
        return
    }

    transport.delay_time(&self.watch_delay, now)
    transport.poll(&self.watch_wire)

    if self.peer.timeline.confirmed >= 150 && !self.watch_join_reported {
        self.watch_join_reported = true
        gd.print(fmt.tprintf("RDP_WATCH_JOIN_READY tick=%d", self.peer.timeline.confirmed))
    }

    if !self.watch_source.ready {
        remotes: [16]transport.Peer_Id

        if transport.status(&self.watch_wire) != .Connected || duel_remotes(self, true, remotes[:]) != 1 {
            return
        }

        cfg := recovery.DEFAULT_CONFIG
        cfg.retry_ms, cfg.timeout_ms = 50, 1000
        point: p2p.Watch_Anchor
        resume: ^p2p.Watch_Anchor
        binding := u64(77)

        if self.watch_failover && !self.listening {
            value, error := duel_watch_anchor_read()

            if error == .Waiting {
                return
            }

            if error != .None {
                duel_watch_source_stop(self, error)
                return
            }

            point = value
            resume = &point
            binding = 78
        }

        if err := p2p.watch_source_init(
            &self.watch_source,
            &self.peer,
            remotes[0],
            self.watch_wire,
            binding,
            cfg,
            resume = resume,
        ); err != .None {
            if err != .Waiting {
                duel_watch_source_stop(self, err)
            }

            return
        }

        if resume != nil {
            gd.print(
                fmt.tprintf(
                    "RDP_WATCH_SOURCE_RESUMED local=%d anchor=%d confirmed=%d",
                    self.peer.local,
                    point.tick,
                    self.peer.timeline.confirmed,
                ),
            )
        }
    }

    if err := p2p.watch_source_pump(&self.watch_source, now); err != .None && err != .Transport {
        duel_watch_source_stop(self, err)
    }
}

duel_watch_source_stop :: proc(self: ^ReplayDuel, error: p2p.Error) {
    gd.print(fmt.tprintf("RDP_WATCH_SOURCE_STOP error=%v", error))
    self.watch_source_failed = true
    p2p.watch_source_destroy(&self.watch_source)
    transport.close(&self.watch_wire)
}

duel_watch_process :: proc(self: ^ReplayDuel, now: u64) {
    if self.watch_failover &&
       self.watch.ready &&
       self.watch.has_world &&
       !self.watch_rebound &&
       transport.status(&self.wire) == .Disconnected {
        if !duel_watch_switch(self, now) {
            return
        }
    }

    if !self.watch.ready {
        transport.poll(&self.wire)

        if transport.status(&self.wire) != .Connected {
            return
        }

        cfg := duel_config(self)
        transfer := recovery.DEFAULT_CONFIG
        transfer.retry_ms, transfer.timeout_ms = 50, 1000

        if p2p.watch_init(
               &self.watch,
               r.Frame(game.World){state = game.initial(42)},
               game.model(),
               [2]transport.Peer_Id{1, 2},
               1,
               self.wire,
               77,
               cfg,
               transfer,
           ) !=
           .None {
            duel_fail(self, "watch init")
            return
        }
    }

    if self.watch_paused && !self.watch_resumed && now >= self.watch_pause_until {
        self.watch_resumed = true
        link := duel_link()
        transport.delay_faults(&self.delay, link.jitter_ms, link.loss_permyriad, link.duplicate_permyriad, 77)
        gd.print("RDP_WATCH_LINK_RESTORED")
    }

    if err := p2p.watch_pump(&self.watch, now); err != .None && err != .Transport {
        duel_fail(self, fmt.tprintf("watch %v tick=%d", err, self.watch.report.tick))
        return
    }

    frame, found := p2p.watch_current(&self.watch)

    if !found {
        return
    }

    timeline := p2p.watch_timeline(&self.watch)

    if self.watch_reset != self.watch.reset.sequence {
        self.watch_reset = self.watch.reset.sequence
        view.journal_destroy(&self.journal)
        view.journal_init(&self.journal, baseline = self.watch.reset.baseline_tick, cfg = {128, 32, 8192})
        base, _ := r.read(timeline, self.watch.reset.baseline_tick)
        self.baseline_shots, self.shots_begun, self.shots_canceled = base.state.shots, 0, 0
        gd.print(
            fmt.tprintf(
                "RDP_WATCH_RESET sequence=%d previous=%d baseline=%d",
                self.watch_reset,
                self.watch.reset.previous_tick,
                self.watch.reset.baseline_tick,
            ),
        )
    }

    for tick := self.journal.confirmed + 1; tick <= frame.tick; tick += 1 {
        events: [32]r.Occurrence(game.Event)
        n, err := r.copy_events(timeline, tick, events[:])

        if err != .None || view.sync_tick(&self.journal, tick, events[:n]) != .None {
            duel_fail(self, "watch event history")
            return
        }
    }

    if view.advance_time(&self.journal, frame.tick, frame.tick) != .None {
        duel_fail(self, "watch event time")
        return
    }

    changes: [256]view.Change(game.Event)

    for {
        n := view.drain(&self.journal, changes[:])

        if n == 0 {
            break
        }

        for change in changes[:n] {
            if change.occurrence.value.kind == .Shot {
                if change.kind == .Begin {
                    self.shots_begun += 1
                }

                if change.kind == .Cancel {
                    self.shots_canceled += 1
                }
            }
        }
    }

    paint(self, frame.state)
    gd.set_text(
        self.status,
        fmt.tprintf("Spectating   Tick %d   Kills %d : %d", frame.tick, frame.state.kills[0], frame.state.kills[1]),
    )
    blackout := launch.setting_int(DUEL_ENV, "watch_blackout_ms", 0)

    if self.test && blackout > 0 && !self.watch_paused && frame.tick >= 220 {
        self.watch_paused, self.watch_pause_until = true, now + u64(blackout)
        transport.delay_faults(&self.delay, 0, 10000, 0, 77)
        gd.print(fmt.tprintf("RDP_WATCH_BLACKOUT tick=%d duration_ms=%d", frame.tick, blackout))
    }

    if self.test && frame.tick == self.test_until && !self.reported {
        if !reference_equal(frame.state, self.test_until, self.neutral_until) ||
           self.baseline_shots + self.shots_begun - self.shots_canceled != frame.state.shots {
            duel_fail(self, "watch reference/events")
            return
        }

        if blackout > 0 && (!self.watch_resumed || self.watch.stats.resets < 2) {
            duel_fail(self, "watch blackout recovery")
            return
        }

        if self.watch_failover &&
           (!self.watch_rebound ||
                   self.watch.rebind_pending ||
                   self.watch.stats.rebinds != 1 ||
                   self.watch.stats.resets != 1) {
            duel_fail(self, "watch failover continuity")
            return
        }

        gd.print(
            fmt.tprintf(
                "RDP_WATCH_RESULT tick=%d hash=%d shots=%d hits=%d kills=%d,%d installs=%d replayed=%d resets=%d skipped=%d bytes=%d visible_shots=%d",
                frame.tick,
                self.watch.states[self.watch.active].chain,
                frame.state.shots,
                frame.state.hits,
                frame.state.kills[0],
                frame.state.kills[1],
                self.watch.stats.installed,
                self.watch.stats.replayed,
                self.watch.stats.resets,
                self.watch.stats.skipped_ticks,
                self.watch.stats.bytes,
                self.shots_begun,
            ),
        )
        gd.print("REPLAY_DUEL_WATCH_OK")

        if self.watch_failover {
            gd.print("REPLAY_DUEL_WATCH_FAILOVER_OK rebinds=1 extra_resets=0")
        }

        self.reported, self.done_at = true, now + 1000
    }

    when !gd.IS_WEB {
        if self.done_at != 0 && now >= self.done_at {
            gd.scene_tree_quit(gd.get_tree(self.owner), 0)
        }
    }
}

// Native fixture provider: two known loopback participants and a private
// control file carry the anchor. This is not public spectator authentication.
duel_watch_anchor_read :: proc() -> (p2p.Watch_Anchor, p2p.Error) {
    path := launch.setting(DUEL_ENV, "watch_control")

    if len(path) == 0 {
        return {}, .Invalid_Config
    }

    name := gd.new_string_odin(path)
    exists := gd.file_access_file_exists(name)
    gd.free_string(name)

    if !exists {
        return {}, .Waiting
    }

    bytes, error := storagegd.storage_read(path, 128)
    defer delete(bytes)

    if error != .None {
        return {}, .Invalid_Archive
    }

    codec: schema.Schema
    defer schema.destroy(&codec)

    if schema.init(&codec, p2p.Watch_Anchor).error != .None {
        return {}, .Schema
    }

    point: p2p.Watch_Anchor

    if schema.decode(&codec, &point, bytes).error != .None {
        return {}, .Invalid_Archive
    }

    return point, .None
}

duel_watch_switch :: proc(self: ^ReplayDuel, now: u64) -> bool {
    when gd.IS_WEB {
        duel_fail(self, "native spectator provider required")
        return false
    } else {
        before, known := p2p.watch_current(&self.watch)

        if !known {
            return false
        }

        transport.close(&self.wire)

        if !transportgd.enet_join(&self.enet, self.address, self.port + 2) {
            duel_fail(self, "replacement spectator connection")
            return false
        }

        base := transportgd.enet_transport(&self.enet)

        link := duel_link()

        if !transport.delay_init(&self.delay, base, link.latency_ms) {
            transport.close(&base)
            duel_fail(self, "replacement spectator delay")
            return false
        }

        transport.delay_faults(&self.delay, link.jitter_ms, link.loss_permyriad, link.duplicate_permyriad, 78)
        transport.delay_time(&self.delay, now)
        self.wire = transport.delay_transport(&self.delay)
        point, error := p2p.watch_rebind(&self.watch, 1, self.wire, 78, now)

        if error != .None {
            duel_fail(self, fmt.tprintf("watch rebind %v", error))
            return false
        }

        after, valid := p2p.watch_current(&self.watch)

        if !valid || !reflect.equal(after, before) || point.tick != before.tick {
            duel_fail(self, "watch retained frame")
            return false
        }

        codec: schema.Schema
        defer schema.destroy(&codec)
        bytes: [128]u8

        if schema.init(&codec, p2p.Watch_Anchor).error != .None ||
           schema.encode(&codec, point, bytes[:codec.wire_size]).error != .None ||
           storagegd.storage_write(launch.setting(DUEL_ENV, "watch_control"), bytes[:codec.wire_size], 128) != .None {
            duel_fail(self, "spectator anchor publication")
            return false
        }

        self.watch_rebound = true
        gd.print(fmt.tprintf("RDP_WATCH_REBOUND tick=%d chain=%d binding=78 retained=true", point.tick, point.chain))
        return true
    }
}
