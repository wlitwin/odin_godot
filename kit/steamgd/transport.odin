package kit_steamgd

// The Steam transport record: Steam's counterpart of the control-plane
// checklist in kit/netgd/transport.odin. It gives Steam the same entry points
// as the other transports: the begin_* pair that kit/boot uses to open a host
// or join, per-peer introspection, and a rendezvous description. Without it, a
// Steam game would have to write the two-step setup that every other transport
// wraps, and the Kit features keyed on those entry points (the lobby flow, the
// host-migration configuration, the control-plane pump) would not run for it.
//
// Where the Steam lobby fits: Steam's setup is asynchronous in a way ENet's is
// not. You ask for a lobby and the answer arrives on a signal. That part stays
// in the game's signal handlers (see the flow described in steamgd.odin),
// because it is a Steam conversation and not a transport operation. What the
// entry points below take is the endpoint that conversation produces:
//
//     // on_lobby_created(result, lobby_id):   host
//     kboot.boot_open_host(&self.boot, &ksteam.TRANSPORT, {}, name)
//     ksteam.invite_overlay(u64(lobby_id))
//
//     // on_lobby_joined(lobby_id, ...):       guest
//     kboot.boot_open_join(&self.boot, &ksteam.TRANSPORT, endpoint_of(u64(lobby_id)), name, token)
//
// From there everything above the wire is the same as with ENet.

import ksess "godot:kit/session"
import netgd "godot:kit/netgd"

// The record. Four slots are intentionally nil; each is a deliberate
// limitation, not an omission:
//
//   pump    - nothing to service. GodotSteam's peer is polled inside the
//             engine's own multiplayer step, exactly like ENet's.
//   close   - the wire closes its owned peer, same as ENet. What outlives the
//             peer is lobby membership, and the lobby id belongs to the game (a
//             signal handed it over). Call leave_lobby with it on the way back
//             to the menu.
//   link    - GodotSteam exposes no per-peer rtt, jitter or loss through the
//             MultiplayerPeer interface, so the netgraph leaves its link row
//             blank instead of printing a zero. (The session's own ping
//             column still works, because it is measured by Kit.)
//   address - the one that matters: there is no verified way to ask which Steam
//             id is behind a multiplayer peer, so no announcement can name a
//             successor. `rendezvous` is therefore .None, and host migration is
//             off on Steam instead of armed but silently unable to work
//             (succession_announce reports this once, naming this transport).
//             Filling it is a small change (GodotSteam's SteamMultiplayerPeer
//             exposes the mapping on builds that have it), but it cannot be
//             verified from this repository (no Steam client, no linked
//             extension, every call is by name), and a migration path that has
//             never run is worse than a stated absence. Fill the slot against a
//             real build, add the Rendezvous_Kind arm, and Steam migrates.
TRANSPORT := netgd.Transport {
    name       = "steam",
    rendezvous = .None,
    open_host  = steam_open_host,
    open_join  = steam_open_join,
}

// The lobby id a signal handed you, mapped to the endpoint its owner answers on.
// (Steam addresses peers by Steam id, not by lobby: the lobby is the directory
// and the owner's id is the address.)
endpoint_of :: proc(lobby_id: u64) -> netgd.Endpoint {
    return {peer_id = lobby_owner(lobby_id)}
}

@(private = "file")
steam_open_host :: proc(
    wire: ^netgd.Session_Wire,
    at: netgd.Endpoint,
    name: string,
    token: u64,
    dedicated: bool,
) -> bool {
    if !host_peer(wire.node) {
        return false
    }

    ksess.session_host_start(wire.ses, name, token, dedicated)
    return true
}

@(private = "file")
steam_open_join :: proc(
    wire: ^netgd.Session_Wire,
    at: netgd.Endpoint,
    name: string,
    token: u64,
    spectate: bool,
) -> bool {
    if at.peer_id == 0 {
        // The lobby answered with no owner (a dead or unjoined lobby): refuse
        // here rather than installing a peer pointed at nobody, which would
        // show up much later as an unexplained join timeout.
        return false
    }

    if !client_peer(wire.node, at.peer_id) {
        return false
    }

    ksess.session_client_start(wire.ses, token, name, spectate)
    return true
}
