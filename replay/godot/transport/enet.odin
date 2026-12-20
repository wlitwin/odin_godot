package replay_godot_transport

import gd "godot:godot"
import r "godot:replay"
import tr "godot:replay/transport"

// ENet supplies construction/addressing; the shared adapter owns the raw peer,
// packet buffers, bounded connection registry and callback lifetime.
Enet :: struct {
    using packets: Multiplayer_Transport,
}

enet_host :: proc(e: ^Enet, port: u16, max_clients: u16 = 32, bind_ip := "*", allocator := context.allocator) -> bool {
    when gd.IS_WEB {
        return false
    } else {
        if e.peer != nil || max_clients == 0 || max_clients > 4095 {
            return false
        }

        peer := gd.new_e_net_multiplayer_peer()

        if peer == nil {
            return false
        }

        gd.ref_counted_init_ref(peer)
        defer gd.release_ref(peer)

        if !multiplayer_attach(&e.packets, cast(gd.Multiplayer_Peer)peer, int(max_clients), allocator) {
            return false
        }

        e.configure_peer = enet_unthrottle

        ip := gd.new_string_odin(bind_ip)
        gd.e_net_multiplayer_peer_set_bind_ip(peer, ip)
        gd.free_string(ip)

        if gd.e_net_multiplayer_peer_create_server(peer, gd.Int(port), gd.Int(max_clients), 0, 0, 0) != .Ok {
            multiplayer_close(&e.packets)
            return false
        }

        return true
    }
}

enet_join :: proc(e: ^Enet, address: string, port: u16, allocator := context.allocator) -> bool {
    when gd.IS_WEB {
        return false
    } else {
        if e.peer != nil {
            return false
        }

        peer := gd.new_e_net_multiplayer_peer()

        if peer == nil {
            return false
        }

        gd.ref_counted_init_ref(peer)
        defer gd.release_ref(peer)

        // A host can announce the other connected peers to a joining client.
        if !multiplayer_attach(&e.packets, cast(gd.Multiplayer_Peer)peer, r.NET_PEERS, allocator) {
            return false
        }

        e.configure_peer = enet_unthrottle

        addr := gd.new_string_odin(address)
        err := gd.e_net_multiplayer_peer_create_client(peer, addr, gd.Int(port), 0, 0, 0, 0)
        gd.free_string(addr)

        if err != .Ok {
            multiplayer_close(&e.packets)
            return false
        }

        return true
    }
}

// ENet's packet throttle drops outgoing unreliable packets after a round trip
// longer than the previous interval's lowest by twice its variance. Replay
// services the connection once per frame, so ordinary frame pacing reads as
// congestion and the throttle can fall to zero, dropping every snapshot and
// input for hundreds of milliseconds while Replay counts them as sent. Replay
// budgets its own egress, so a zero deceleration keeps the throttle at its
// full scale. ENet sends this configuration to the remote peer as well.
@(private)
ENET_THROTTLE_INTERVAL_MS :: 5000
@(private)
ENET_THROTTLE_SCALE :: gd.Int(gd.E_Net_Packet_Peer_Constants.PACKET_THROTTLE_SCALE)

@(private)
enet_unthrottle :: proc(peer: gd.Multiplayer_Peer, id: gd.Int) {
    endpoint := gd.e_net_multiplayer_peer_get_peer(cast(gd.E_Net_Multiplayer_Peer)peer, id)
    defer gd.release_ref(endpoint)

    if endpoint != nil {
        gd.e_net_packet_peer_throttle_configure(endpoint, ENET_THROTTLE_INTERVAL_MS, ENET_THROTTLE_SCALE, 0)
    }
}

enet_transport :: proc(e: ^Enet) -> tr.Transport {
    return multiplayer_transport(&e.packets)
}

enet_id :: proc(e: ^Enet) -> tr.Peer_Id {
    return multiplayer_id(&e.packets)
}
