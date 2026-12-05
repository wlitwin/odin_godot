package kit_netgd

// kit/netgd — the engine-facing half of the toolkit's networking (kit/net is the
// pure core; THIS file is the only place the wire model touches Godot).
//
// Transport strategy: ride the engine's SceneMultiplayer raw-bytes path
// (`send_bytes` out, the `peer_packet` signal in) on top of whatever
// MultiplayerPeer the game installed — the existing ergonomic wrappers
// (gd.host/gd.join for ENet, gd.webrtc_host/webrtc_join for browser room codes)
// already handle peer creation, so the toolkit works over every transport those
// support, and Steam later slots in the same way. Using SceneMultiplayer's
// packet path keeps @(gd_rpc) and the engine's
// spawner/synchronizer interop working alongside the toolkit.
//
// CHANNEL PLAN (see the design doc's wire model):
//   channel 0 — untouched: the engine's own RPC/replication traffic.
//   CHANNEL_RELIABLE — commands, results, transitions, chat, join snapshots
//                      (send RELIABLE: discrete + rare, loss story = none needed).
//   CHANNEL_STREAM   — owner-authoritative state snapshots (send
//                      UNRELIABLE_ORDERED: last-value semantics, a drop is
//                      superseded by the next tick's snapshot).
//
// State ownership rule (same as the events package): NO package globals — a
// session's transport state lives in the owning SCRIPT's struct. These procs are
// stateless sugar.

import gd "godot:godot"
import ksess "godot:kit/session"
import "godot:gdext"
import "core:mem"

CHANNEL_RELIABLE :: 1
CHANNEL_STREAM :: 2

// Transfer-mode aliases so call sites read as intent, not enum spelunking.
RELIABLE :: gd.Multiplayer_Peer_Transfer_Mode.Transfer_Mode_Reliable
UNRELIABLE_ORDERED :: gd.Multiplayer_Peer_Transfer_Mode.Transfer_Mode_Unreliable_Ordered

@(private)
ENET_THROTTLE_INTERVAL_MS :: 5000 // ENet's default measurement interval
@(private)
ENET_THROTTLE_SCALE :: int(gd.E_Net_Packet_Peer_Constants.PACKET_THROTTLE_SCALE)

// Turn off ENet's packet throttle for one connection.
//
// ENet lowers a peer's packet throttle when an acknowledged round trip is
// longer than the previous interval's lowest by twice its variance, and then
// silently drops that share of the peer's outgoing unreliable packets. Godot
// services ENet once per frame, so every round trip includes the wait for
// each side's next frame, and ordinary frame pacing reads as congestion. The
// throttle then drops owner streams, simulation snapshots and inputs that the
// session has already counted as sent.
//
// Kit paces and bounds its own unreliable traffic: one owner-stream batch per
// network tick, one snapshot batch per recipient per snapshot interval within
// the profile's snapshot budget, and at most one input packet per frame, each
// under the session packet ceiling. A lost one is superseded by the next. The
// throttle cannot tell frame pacing from congestion, and only its deceleration
// decides whether a late round trip lowers it. So Kit sets the deceleration
// to 0, which keeps the throttle at full scale, and the acceleration to full
// scale, so a throttle that fell before Kit's first send returns to full scale
// in one step rather than two units at a time. ENet also sends this
// configuration to the remote peer, so the first packet Kit sends on a
// connection turns the throttle off in both directions.
@(private)
enet_unthrottle :: proc "contextless" (endpoint: gd.E_Net_Packet_Peer) {
    if gd.e_net_packet_peer_get_statistic(endpoint, .Peer_Packet_Throttle_Deceleration) != 0 {
        gd.e_net_packet_peer_throttle_configure(endpoint, ENET_THROTTLE_INTERVAL_MS, gd.Int(ENET_THROTTLE_SCALE), 0)
    }
}

// The ENet endpoint for peer `id` while its connection can carry a packet, or
// nil. A SceneMultiplayer peer ID may outlive the physical ENet connection
// during disconnect dispatch. Only query an ID in the current scene roster.
// The caller releases a returned endpoint.
@(private)
enet_live_endpoint :: proc "contextless" (enet: gd.E_Net_Multiplayer_Peer, id: int) -> gd.E_Net_Packet_Peer {
    endpoint := gd.e_net_multiplayer_peer_get_peer(enet, gd.Int(id))

    if endpoint != nil &&
       gd.e_net_packet_peer_is_active(endpoint) &&
       gd.e_net_packet_peer_get_state(endpoint) == .State_Connected &&
       gd.e_net_packet_peer_get_channels(endpoint) > 0 {
        return endpoint
    }

    gd.release_ref(endpoint)
    return nil
}

@(private)
enet_endpoint_live :: proc "contextless" (enet: gd.E_Net_Multiplayer_Peer, id: int) -> bool {
    endpoint := enet_live_endpoint(enet, id)
    defer gd.release_ref(endpoint)
    return endpoint != nil
}

// Prepare a send to ENet peer `id`: whether its connection can carry a
// packet, with ENet's packet throttle turned off on it.
@(private)
enet_endpoint_ready :: proc "contextless" (enet: gd.E_Net_Multiplayer_Peer, id: int) -> bool {
    endpoint := enet_live_endpoint(enet, id)
    defer gd.release_ref(endpoint)

    if endpoint == nil {
        return false
    }

    enet_unthrottle(endpoint)
    return true
}

// Send raw bytes to `peer` (0 = broadcast to all peers, >0 = that peer only,
// <0 = everyone except -peer — engine semantics). The bytes are copied into the
// engine packet; the caller's buffer is untouched and reusable immediately.
// A disconnected transport or absent positive target returns Err_Unavailable
// before invoking Godot's send path; this is not a successful delivery receipt.
//
// On an ENet server a broadcast goes to each listed peer whose ENet endpoint
// is still connected. A client that is leaving stays in Godot's peer list
// until its disconnect event is dispatched, but ENet releases its channels as
// soon as its disconnect arrives; Godot's own broadcast would still address
// it and log "Unable to send packet". Skipping it is not a refusal: the
// broadcast reaches everyone still connected.
//
// On ENet every send also turns off ENet's packet throttle for the endpoints
// it reaches, before the packet is queued (see enet_unthrottle).
send_to :: proc "contextless" (
    node: gd.Node,
    peer: int,
    bytes: []u8,
    mode: gd.Multiplayer_Peer_Transfer_Mode,
    channel: int,
) -> gd.Error {
    mp := gd.node_get_multiplayer(node)
    defer gd.release_ref(mp)

    if cast(rawptr)mp == nil {
        return .Failed
    }

    transport := gd.multiplayer_api_get_multiplayer_peer(mp)
    defer gd.release_ref(transport)

    if transport == nil || gd.multiplayer_peer_get_connection_status(transport) != .Connection_Connected {
        return .Err_Unavailable
    }

    if peer > 0 && !active_remote_peer(mp, ksess.Peer_Id(peer)) {
        return .Err_Unavailable
    }

    // The default MultiplayerAPI implementation IS SceneMultiplayer; a project
    // that swapped in a custom MultiplayerAPIExtension is outside the toolkit's
    // support (documented), so this cast is the supported path.
    sm := cast(gd.Scene_Multiplayer)mp

    // On an ENet server every destination is physical. During a leave its
    // scene-roster entry can still be present after the endpoint lost its channels.
    is_enet := gd.object_is_class(transport, gd.e_net_multiplayer_peer_name())
    enet_server := gd.multiplayer_api_is_server(mp) && is_enet
    enet := cast(gd.E_Net_Multiplayer_Peer)transport

    if peer > 0 && enet_server && !enet_endpoint_ready(enet, peer) {
        return .Err_Unavailable
    }

    // An ENet client's one physical endpoint is its server.
    if is_enet && !enet_server {
        _ = enet_endpoint_ready(enet, int(ksess.HOST_PEER))
    }

    pba := gd.new_packed_byte_array()
    defer gd.free_packed_byte_array(pba)

    if len(bytes) > 0 {
        gd.packed_byte_array_resize(&pba, gd.Int(len(bytes)))
        dst := gdext.packed_byte_array_operator_index(cast(gdext.TypePtr)&pba, 0)
        mem.copy(dst, raw_data(bytes), len(bytes))
    }

    if peer > 0 || !enet_server {
        return gd.scene_multiplayer_send_bytes(sm, pba, gd.Int(peer), mode, gd.Int(channel))
    }

    ids := gd.multiplayer_api_get_peers(mp)
    defer gd.free_packed_int32_array(ids)
    result := gd.Error.Ok

    for i in 0 ..< gd.packed_int32_array_size(&ids) {
        id := int(gd.packed_int32_array_get(&ids, i))

        if id == -peer || !enet_endpoint_ready(enet, id) {
            continue
        }

        if status := gd.scene_multiplayer_send_bytes(sm, pba, gd.Int(id), mode, gd.Int(channel)); status != .Ok {
            result = status
        }
    }

    return result
}

// Reliable-channel convenience (commands/transitions/chat/snapshots).
send_reliable :: proc "contextless" (node: gd.Node, peer: int, bytes: []u8) -> gd.Error {
    return send_to(node, peer, bytes, RELIABLE, CHANNEL_RELIABLE)
}

// Stream-channel convenience (owner-authoritative per-tick snapshots).
send_stream :: proc "contextless" (node: gd.Node, peer: int, bytes: []u8) -> gd.Error {
    return send_to(node, peer, bytes, UNRELIABLE_ORDERED, CHANNEL_STREAM)
}

// Wire `node`'s SceneMultiplayer `peer_packet(id, packet)` signal to `method` —
// an @(gd_method) on the SAME node's script:
//
//     @(gd_method)
//     session_on_packet :: proc(self: ^Session, id: gd.Int, packet: gd.Packed_Byte_Array) {
//         r := knet.reader_make(netgd.pba_view(&packet))
//         ...
//     }
//
// Call it once, after the node is inside the tree (get_multiplayer needs that).
listen_packets :: proc "contextless" (node: gd.Node, method: string) -> gd.Error {
    mp := gd.node_get_multiplayer(node)
    defer gd.release_ref(mp)

    if cast(rawptr)mp == nil {
        return .Failed
    }

    return gd.connect_to(mp, "peer_packet", node, method)
}

// Zero-copy view of a Packed_Byte_Array's contents — the packet-handler alias
// for gd.packed_byte_array_view, which is where the helper lives now (an
// engine-type ergonomic, beside the engine type: kit/save was importing the
// whole of kit/netgd for this one proc to read a file). Kept under the short
// name because every @(gd_method) packet handler in the tree opens with it.
pba_view :: proc "contextless" (pba: ^gd.Packed_Byte_Array) -> []u8 {
    return gd.packed_byte_array_view(pba)
}
