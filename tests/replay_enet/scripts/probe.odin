//gd:extends Node
//gd:class ReplayWireProbe
package replay_enet_probe

import "core:fmt"
import gd "godot:godot"
import r "godot:replay"
import schema "godot:replay/schema"
import transport "godot:replay/transport"
import game "godot:examples/replay_hello/shared/hello"
import transportgd "godot:replay/godot/transport"

ReplayWireProbe :: struct {
    owner:                       gd.Node,
    enet:                        transportgd.Enet,
    wire:                        transport.Transport,
    schema:                      schema.Schema,
    server, ready, failed:       bool,
    started, last_send, done_at: u64,
    reliable, unreliable:        bool,
    budget_deferrals:            u32,
    peers:                       [2]transport.Peer_Id,
    acked:                       [2]bool,
    // Unreliable stream to a client that services its connection slowly.
    streams:                     [2]Probe_Stream,
    stream_requested:            bool,
    stream_received, stream_end: int,
    stream_end_ms:               u64,
}

PROBE_STREAM_PACKETS :: 90

Probe_Stream :: struct {
    active, done: bool,
    sent:         int,
    last_ms:      u64,
    lowest_rate:  f64,
}

replay_wire_probe_ready :: proc(self: ^ReplayWireProbe) {
    self.started = u64(gd.time_get_ticks_msec(gd.singleton_time()))
    self.server = gd.env_string("REPLAY_TRANSPORT_ROLE", "client") == "host"
    port := gd.env_int("REPLAY_TRANSPORT_PORT", 49420)

    if port <= 0 || port > 65535 {
        replay_wire_probe_fail(self, "port")
        return
    }

    if report := schema.init(&self.schema, r.Frame(game.World)); report.error != .None {
        replay_wire_probe_fail(self, "schema")
        return
    }

    ok: bool

    if self.server {
        ok = transportgd.enet_host(&self.enet, u16(port), 2, bind_ip = "127.0.0.1")
    } else {
        ok = transportgd.enet_join(&self.enet, "127.0.0.1", u16(port))
    }

    if !ok {
        replay_wire_probe_fail(self, "open")
        return
    }

    self.wire = transportgd.enet_transport(&self.enet)
    self.ready = true

    if self.server {
        gd.print("REPLAY_ENET_HOST_READY")
    }
}

replay_wire_probe_process :: proc(self: ^ReplayWireProbe, dt: f64) {
    if !self.ready || self.failed {
        return
    }

    now := u64(gd.time_get_ticks_msec(gd.singleton_time()))

    if now - self.started > 15000 {
        replay_wire_probe_fail(self, "timeout")
        return
    }

    transport.poll(&self.wire)

    if self.done_at != 0 {
        if now >= self.done_at {
            gd.scene_tree_quit(gd.get_tree(self.owner), 0)
        }

        return
    }

    if !self.server && transport.status(&self.wire) == .Connected && now - self.last_send >= 50 {
        if !self.reliable {
            request := [1]u8{1}
            transport.send(&self.wire, 1, .Reliable, request[:])
        }

        if !self.unreliable {
            request := [1]u8{3}
            transport.send(&self.wire, 1, .Unreliable, request[:])
        }

        self.last_send = now
    }

    buffer: [transport.MAX_PACKET_BYTES]u8

    for _ in 0 ..< 64 {
        received := transport.receive(&self.wire, buffer[:1])

        if received.state == .Empty {
            break
        }

        if received.state == .Buffer_Too_Small {
            retained := received
            received = transport.receive(&self.wire, buffer[:])

            if received.state != .Received ||
               received.from != retained.from ||
               received.channel != retained.channel ||
               received.generation != retained.generation ||
               received.count != retained.count {
                replay_wire_probe_fail(self, "retained packet metadata")
                return
            }

            self.budget_deferrals += 1
        }

        if received.state != .Received {
            replay_wire_probe_fail(self, "receive")
            return
        }

        if received.generation == 0 || received.generation != transport.peer_generation(&self.wire, received.from) {
            replay_wire_probe_fail(self, "connection generation")
            return
        }

        if self.server {
            if received.count != 1 || received.from <= 1 {
                replay_wire_probe_fail(self, "sender metadata")
                return
            }

            index := -1

            for peer, i in self.peers {
                if peer == received.from {
                    index = i
                }
            }

            if index < 0 {
                for &peer, i in self.peers {
                    if peer == 0 {
                        peer = received.from
                        index = i
                        break
                    }
                }
            }

            if index < 0 {
                replay_wire_probe_fail(self, "peer limit")
                return
            }

            if self.acked[index] {
                continue
            }

            if buffer[0] == 2 {
                self.acked[index] = true
                continue
            }

            if buffer[0] == 4 {
                if !self.streams[index].active && !self.streams[index].done {
                    self.streams[index] = {
                        active      = true,
                        lowest_rate = 1,
                    }
                }

                continue
            }

            if buffer[0] != 1 && buffer[0] != 3 {
                replay_wire_probe_fail(self, "request")
                return
            }

            frame := r.Frame(game.World) {
                tick  = 10,
                state = game.initial({}),
            }
            actor, _ := r.pool_get(&frame.state.actors, frame.state.players[0])
            actor.body.position[0] = 432
            meta := schema.Envelope_Meta {
                kind    = 1,
                epoch   = 1,
                tick    = frame.tick,
                content = 0x48454c4c4f,
            }

            if schema.pack(&self.schema, frame, meta, buffer[:]).error != .None {
                replay_wire_probe_fail(self, "encode")
                return
            }

            if transport.send(
                   &self.wire,
                   received.from,
                   received.channel,
                   buffer[:schema.HEADER_BYTES + self.schema.wire_size],
               ) !=
               .Sent {
                replay_wire_probe_fail(self, "send")
                return
            }
        } else {
            if received.from != 1 {
                replay_wire_probe_fail(self, "authority transport id")
                return
            }

            if received.count <= 3 && (buffer[0] == 5 || buffer[0] == 6 || buffer[0] == 7) {
                if received.channel != (buffer[0] == 5 ? transport.Channel.Unreliable : transport.Channel.Reliable) {
                    replay_wire_probe_fail(self, "stream channel")
                    return
                }

                if buffer[0] == 5 {
                    self.stream_received += 1
                } else if buffer[0] == 7 && self.stream_end == 0 {
                    self.stream_end = int(buffer[1]) | int(buffer[2]) << 8
                    self.stream_end_ms = now
                }

                continue
            }

            frame: r.Frame(game.World)
            meta, report := schema.unpack(
                &self.schema,
                &frame,
                buffer[:received.count],
                schema.Envelope_Meta{kind = 1, epoch = 1, content = 0x48454c4c4f},
            )

            if report.error != .None || meta.tick != frame.tick {
                replay_wire_probe_fail(self, "decode")
                return
            }

            actor, ok := r.pool_get(&frame.state.actors, frame.state.players[0])

            if !ok || frame.tick != 10 || actor.body.position[0] != 432 {
                replay_wire_probe_fail(self, "state")
                return
            }

            if received.channel == .Reliable {
                self.reliable = true
            } else {
                self.unreliable = true
            }
        }
    }

    if self.server {
        probe_stream_send(self, now)
    }

    if self.server && self.acked[0] && self.acked[1] {
        gd.print("REPLAY_ENET_SERVER_OK")
        self.done_at = now + 250
    }

    if !self.server && self.reliable && self.unreliable && self.stream_end == 0 {
        // Service the connection only every 40 ms while the authority streams,
        // as a loaded or descheduled process does. Its round trips grow well
        // past the connection's first measurements.
        if !self.stream_requested {
            request := [1]u8{4}
            transport.send(&self.wire, 1, .Reliable, request[:])
            self.stream_requested = true
        }

        gd.os_delay_msec(gd.singleton_os(), 40)
        return
    }

    if !self.server && self.reliable && self.unreliable {
        if self.budget_deferrals < 2 {
            replay_wire_probe_fail(self, "receive retention not exercised")
            return
        }

        // Unreliable packets may be delivered after the reliable end marker.
        if now - self.stream_end_ms < 150 {
            return
        }

        if !probe_throttle_fixed(self, 1) {
            replay_wire_probe_fail(self, "ENet can still lower the authority connection's throttle")
            return
        }

        // Loopback loses nothing: every unreliable packet must arrive even
        // though the slow service raised the measured round trip.
        if self.stream_received != self.stream_end || self.stream_end != PROBE_STREAM_PACKETS {
            replay_wire_probe_fail(
                self,
                fmt.tprintf("unreliable stream lost packets: %d of %d", self.stream_received, self.stream_end),
            )
            return
        }

        ack := [1]u8{2}
        transport.send(&self.wire, 1, .Reliable, ack[:])
        gd.print(
            fmt.tprintf(
                "REPLAY_ENET_CLIENT_OK id=%d retained=%d stream=%d",
                transportgd.enet_id(&self.enet),
                self.budget_deferrals,
                self.stream_received,
            ),
        )
        self.done_at = now + 500
    }
}

// Every 16 ms send one unreliable and one reliable packet to each streaming
// client, then a reliable end marker with the unreliable count. ENet measures
// round trips from the reliable ones. Record the lowest share of unreliable
// packets ENet would let through for that client during the stream.
probe_stream_send :: proc(self: ^ReplayWireProbe, now: u64) {
    for &stream, index in self.streams {
        if !stream.active || now - stream.last_ms < 16 {
            continue
        }

        stream.last_ms = now
        stream.lowest_rate = min(stream.lowest_rate, probe_unreliable_rate(self, self.peers[index]))

        if stream.sent == PROBE_STREAM_PACKETS {
            end := [3]u8{7, u8(stream.sent), u8(stream.sent >> 8)}

            if transport.send(&self.wire, self.peers[index], .Reliable, end[:]) == .Sent {
                stream.active, stream.done = false, true
                gd.print(fmt.tprintf("REPLAY_ENET_STREAM peer=%d lowest_rate=%.2f", index, stream.lowest_rate))

                if stream.lowest_rate < 1 {
                    replay_wire_probe_fail(self, "ENet throttled the unreliable stream")
                } else if !probe_throttle_fixed(self, self.peers[index]) {
                    replay_wire_probe_fail(self, "ENet can still lower this connection's throttle")
                }
            }

            continue
        }

        data := [3]u8{5, u8(stream.sent), u8(stream.sent >> 8)}
        filler := [1]u8{6}

        if transport.send(&self.wire, self.peers[index], .Unreliable, data[:]) != .Sent ||
           transport.send(&self.wire, self.peers[index], .Reliable, filler[:]) != .Sent {
            replay_wire_probe_fail(self, "stream send")
            return
        }

        stream.sent += 1
    }
}

// Whether a slow round trip can no longer lower this connection's throttle.
// Whether a lowered throttle shows up in one run depends on ENet's first round
// trip measurements, so the setting itself is checked too.
probe_throttle_fixed :: proc(self: ^ReplayWireProbe, id: transport.Peer_Id) -> bool {
    packet := gd.e_net_multiplayer_peer_get_peer(cast(gd.E_Net_Multiplayer_Peer)self.enet.peer, gd.Int(id))

    if packet == nil {
        return false
    }

    defer gd.release_ref(packet)
    return gd.e_net_packet_peer_get_statistic(packet, .Peer_Packet_Throttle_Deceleration) == 0
}

// The share of unreliable sends ENet currently lets through to one peer: its
// packet throttle over the throttle limit.
probe_unreliable_rate :: proc(self: ^ReplayWireProbe, id: transport.Peer_Id) -> f64 {
    packet := gd.e_net_multiplayer_peer_get_peer(cast(gd.E_Net_Multiplayer_Peer)self.enet.peer, gd.Int(id))

    if packet == nil {
        return 1
    }

    defer gd.release_ref(packet)
    limit := gd.e_net_packet_peer_get_statistic(packet, .Peer_Packet_Throttle_Limit)
    return limit > 0 ? gd.e_net_packet_peer_get_statistic(packet, .Peer_Packet_Throttle) / limit : 1
}

replay_wire_probe_fail :: proc(self: ^ReplayWireProbe, reason: string) {
    self.failed = true
    gd.print(fmt.tprintf("REPLAY_ENET_FAIL %s", reason))
    gd.scene_tree_quit(gd.get_tree(self.owner), 1)
}

replay_wire_probe_exit_tree :: proc(self: ^ReplayWireProbe) {
    transport.close(&self.wire)
    schema.destroy(&self.schema)
}
