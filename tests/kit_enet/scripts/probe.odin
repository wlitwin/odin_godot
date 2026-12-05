//gd:extends Node
//gd:class KitEnetProbe
package kit_enet_probe

// One end of a two-process ENet run through kit/netgd (tests/kit_enet). Each
// frame, each end sends one numbered stream packet with `netgd.send_stream`
// and one reliable packet with `netgd.send_reliable`, as a Kit session sends
// its snapshots or inputs beside its reliable messages. The reliable packets
// make ENet measure a round trip every frame. After a few seconds each end
// reports how many stream packets it sent, and the other end checks that it
// received every one, that ENet's packet throttle for the connection stayed
// at full scale on every frame, and that Kit configured the throttle not to
// decelerate.

import "core:fmt"
import gd "godot:godot"
import netgd "godot:kit/netgd"

STREAM_MS :: 6000 // how long each end streams
GRACE_MS :: 500 // how long each end waits for trailing stream packets after the other end's report
TIMEOUT_MS :: 20000
MIN_STREAM_PACKETS :: 120 // fewer means the run did not stream for long enough to judge

MSG_STREAM :: u8(1)
MSG_RELIABLE :: u8(2)
MSG_END :: u8(3)

KitEnetProbe :: struct {
    owner:                      gd.Node,
    host, failed, judged:       bool,
    started, streaming, quit:   u64, // milliseconds; 0 = not yet
    end_sent:                   bool,
    peer:                       int, // the other end's engine peer id; 0 until connected
    sent, received:             int, // stream packets
    peer_sent:                  int, // the other end's count from its report; -1 until it arrives
    peer_end_at:                u64,
    frames:                     int, // frames on which the throttle was sampled
    lowest_throttle, scale:     f64,
    deceleration, acceleration: f64,
}

kit_enet_probe_ready :: proc(self: ^KitEnetProbe) {
    self.started = now_ms()
    self.host = gd.env_string("KIT_ENET_ROLE", "client") == "host"
    self.peer_sent = -1
    self.lowest_throttle = -1
    port := gd.env_int("KIT_ENET_PORT", 0)

    if port <= 0 || port > 65535 {
        fail(self, "KIT_ENET_PORT is not a port")
        return
    }

    opened := gd.host(self.owner, port, 1) if self.host else gd.join(self.owner, "127.0.0.1", port)

    if !opened {
        fail(self, "could not open ENet")
        return
    }

    if netgd.listen_packets(self.owner, "on_packet") != .Ok {
        fail(self, "could not listen for packets")
        return
    }

    if self.host {
        gd.print("KIT_ENET_HOST_READY")
    }
}

kit_enet_probe_process :: proc(self: ^KitEnetProbe, delta: f64) {
    now := now_ms()

    if self.quit != 0 {
        if now >= self.quit {
            gd.scene_tree_quit(gd.get_tree(self.owner), self.failed ? 1 : 0)
        }

        return
    }

    if now > self.started + TIMEOUT_MS {
        fail(self, "timeout")
        return
    }

    if !begin(self) {
        return
    }

    if now < self.streaming + STREAM_MS {
        stream := [5]u8{MSG_STREAM, u8(self.sent), u8(self.sent >> 8), u8(self.sent >> 16), u8(self.sent >> 24)}

        if netgd.send_stream(self.owner, self.peer, stream[:]) != .Ok {
            fail(self, "stream send")
            return
        }

        self.sent += 1
        reliable := [1]u8{MSG_RELIABLE}

        if netgd.send_reliable(self.owner, self.peer, reliable[:]) != .Ok {
            fail(self, "reliable send")
            return
        }
    } else if !self.end_sent {
        report := [5]u8{MSG_END, u8(self.sent), u8(self.sent >> 8), u8(self.sent >> 16), u8(self.sent >> 24)}

        if netgd.send_reliable(self.owner, self.peer, report[:]) != .Ok {
            fail(self, "report send")
            return
        }

        self.end_sent = true
    }

    sample_throttle(self)

    if self.end_sent && self.peer_sent >= 0 && now >= self.peer_end_at + GRACE_MS {
        judge(self)
    }
}

@(gd_method)
kit_enet_probe_on_packet :: proc(self: ^KitEnetProbe, id: gd.Int, packet: gd.Packed_Byte_Array) {
    packet := packet
    bytes := netgd.pba_view(&packet)

    if self.judged || len(bytes) == 0 {
        return
    }

    if !begin(self) || int(id) != self.peer {
        fail(self, "a packet from an unknown peer")
        return
    }

    switch bytes[0] {
    case MSG_STREAM:
        self.received += 1
    case MSG_RELIABLE:
    case MSG_END:
        if len(bytes) != 5 {
            fail(self, "a malformed report")
            return
        }

        self.peer_sent = int(bytes[1]) | int(bytes[2]) << 8 | int(bytes[3]) << 16 | int(bytes[4]) << 24
        self.peer_end_at = now_ms()
    case:
        fail(self, "an unknown packet")
    }
}

@(private = "file")
now_ms :: proc() -> u64 {
    return u64(gd.time_get_ticks_msec(gd.singleton_time()))
}

// Whether the other end is connected. The first time it is, record its
// engine peer id (the server, 1, for the client; the one connected client for
// the host) and start streaming.
@(private = "file")
begin :: proc(self: ^KitEnetProbe) -> bool {
    if self.peer != 0 {
        return true
    }

    mp := gd.node_get_multiplayer(self.owner)
    defer gd.release_ref(mp)

    if mp == nil {
        return false
    }

    peers := gd.multiplayer_api_get_peers(mp)
    defer gd.free_packed_int32_array(peers)

    if gd.packed_int32_array_size(&peers) != 1 {
        return false
    }

    self.peer = int(gd.packed_int32_array_get(&peers, 0))
    self.streaming = now_ms()
    return true
}

// ENet's statistics for the connection to the other end, read every frame
// while it is connected.
@(private = "file")
sample_throttle :: proc(self: ^KitEnetProbe) {
    mp := gd.node_get_multiplayer(self.owner)
    defer gd.release_ref(mp)
    transport := gd.multiplayer_api_get_multiplayer_peer(mp)
    defer gd.release_ref(transport)

    if transport == nil || !gd.object_is_class(transport, gd.e_net_multiplayer_peer_name()) {
        return
    }

    endpoint := gd.e_net_multiplayer_peer_get_peer(cast(gd.E_Net_Multiplayer_Peer)transport, gd.Int(self.peer))
    defer gd.release_ref(endpoint)

    if endpoint == nil || gd.e_net_packet_peer_get_state(endpoint) != .State_Connected {
        return
    }

    throttle := gd.e_net_packet_peer_get_statistic(endpoint, .Peer_Packet_Throttle)
    self.lowest_throttle = self.frames == 0 ? throttle : min(self.lowest_throttle, throttle)
    self.scale = f64(gd.E_Net_Packet_Peer_Constants.PACKET_THROTTLE_SCALE)
    self.deceleration = gd.e_net_packet_peer_get_statistic(endpoint, .Peer_Packet_Throttle_Deceleration)
    self.acceleration = gd.e_net_packet_peer_get_statistic(endpoint, .Peer_Packet_Throttle_Acceleration)
    self.frames += 1
}

@(private = "file")
judge :: proc(self: ^KitEnetProbe) {
    self.judged = true
    role := self.host ? "HOST" : "CLIENT"
    gd.print(
        fmt.tprintf(
            "KIT_ENET_STREAM role=%s sent=%d peer_sent=%d received=%d frames=%d lowest_throttle=%.0f of %.0f deceleration=%.0f acceleration=%.0f",
            role,
            self.sent,
            self.peer_sent,
            self.received,
            self.frames,
            self.lowest_throttle,
            self.scale,
            self.deceleration,
            self.acceleration,
        ),
    )

    switch {
    case self.sent < MIN_STREAM_PACKETS || self.peer_sent < MIN_STREAM_PACKETS:
        fail(self, "too few stream packets to judge")
    case self.frames == 0:
        fail(self, "the connection was never sampled")
    case self.lowest_throttle < self.scale:
        fail(self, fmt.tprintf("ENet's packet throttle fell to %.0f of %.0f", self.lowest_throttle, self.scale))
    case self.deceleration != 0:
        fail(self, fmt.tprintf("ENet's throttle deceleration is %.0f, not 0", self.deceleration))
    case self.received != self.peer_sent:
        fail(
            self,
            fmt.tprintf("received %d of the %d stream packets the other end sent", self.received, self.peer_sent),
        )
    case:
        gd.print(fmt.tprintf("KIT_ENET_%s_OK", role))
        // Stay connected long enough for the other end to finish its own count.
        self.quit = now_ms() + GRACE_MS
    }
}

@(private = "file")
fail :: proc(self: ^KitEnetProbe, reason: string) {
    if self.failed {
        return
    }

    self.failed = true
    self.judged = true
    gd.print(fmt.tprintf("KIT_ENET_FAIL %s %s", self.host ? "host" : "client", reason))
    self.quit = now_ms()
}
