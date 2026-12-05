package replay_cavecrawl
import gd "godot:godot"
import transport "godot:replay/transport"
import schema "godot:replay/schema"

Packet_Meter :: struct {
    base:                                 transport.Transport,
    active:                               bool,
    counts, bytes:                        [64]u64,
    observation_body, observation_sparse: u64,
}

packet_meter: Packet_Meter

packet_meter_begin :: proc(self: ^ReplayCave) {
    if gd.env_int("CAVE_COMPARE_PACKETS", 0) != 1 {
        return
    }

    assert(self.session.link.ready)
    packet_meter = {
        base   = self.session.link.router.wire,
        active = true,
    }
    self.session.link.router.wire = {
        user = &packet_meter,
        send = proc(
            user: rawptr,
            to: transport.Peer_Id,
            channel: transport.Channel,
            bytes: []u8,
        ) -> transport.Send_Result {
            meter := cast(^Packet_Meter)user
            result := transport.send(&meter.base, to, channel, bytes)

            if result == .Sent {
                meta, _, report := schema.inspect(bytes)
                kind := int(meta.kind)

                if report.error != .None || kind >= 63 {
                    kind = 63
                }

                meter.counts[kind] += 1
                meter.bytes[kind] += u64(len(bytes))

                if report.error == .None && kind == 14 {
                    body := bytes[schema.HEADER_BYTES:]
                    nonzero := 0

                    for b in body {
                        if b != 0 {
                            nonzero += 1
                        }
                    }

                    meter.observation_body += u64(len(body))
                    meter.observation_sparse += u64(min(len(body), (len(body) + 7) / 8 + nonzero))
                }
            }

            return result
        },
        receive = proc(user: rawptr, dst: []u8) -> transport.Received {
            return transport.receive(&(cast(^Packet_Meter)user).base, dst)
        },
        poll = proc(user: rawptr) {
            transport.poll(&(cast(^Packet_Meter)user).base)
        },
        status = proc(user: rawptr) -> transport.Status {
            return transport.status(&(cast(^Packet_Meter)user).base)
        },
        connected = proc(user: rawptr, peer: transport.Peer_Id) -> bool {
            return transport.peer_connected(&(cast(^Packet_Meter)user).base, peer)
        },
        generation = proc(user: rawptr, peer: transport.Peer_Id) -> u64 {
            return transport.peer_generation(&(cast(^Packet_Meter)user).base, peer)
        },
    }
}

packet_meter_end :: proc(self: ^ReplayCave) {
    if packet_meter.active {
        self.session.link.router.wire = packet_meter.base
        packet_meter.active = false
    }
}

@(gd_method)
replay_cave_bench_packet :: proc(self: ^ReplayCave, kind: gd.Int, bytes: bool) -> gd.Int {
    if kind == -1 {
        return gd.Int(packet_meter.observation_body)
    }

    if kind == -2 {
        return gd.Int(packet_meter.observation_sparse)
    }

    if kind < 0 || kind >= 64 {
        return -1
    }

    return gd.Int(bytes ? packet_meter.bytes[kind] : packet_meter.counts[kind])
}
