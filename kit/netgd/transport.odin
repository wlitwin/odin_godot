package kit_netgd

// transport describes what a transport must provide to open, service, close and
// introspect a connection (the control side of a transport).
//
// The data side is already abstract: every transport uses SceneMultiplayer's
// raw-bytes path, so steady-state traffic is byte-identical over ENet, WebRTC
// or Steam and nothing above wire_send can tell them apart. The control side
// (open, pump, close, identify a peer) differs per transport. A new transport
// needs a peer installer, a begin_* pair, boot entry points, boot_succ_config,
// a rendezvous kind, a link-quality source, and a decision about who pumps it.
// This record lists those items in one place so none is skipped by accident.
//
// One record per transport, filled once:
//
//     open_host / open_join   REQUIRED: bring the transport up and start the
//                             session over it (the two steps a game would
//                             otherwise repeat by hand). false = the transport
//                             refused.
//     pump                    optional: nil means the engine polls it (ENet,
//                             Steam). WebRTC's signaling socket is serviced by
//                             Kit, so it fills this and kit/boot calls it
//                             every frame; a game does not need to know which
//                             kind it holds.
//     close                   optional: nil means nothing is held open past
//                             the peer itself. Otherwise it releases whatever a
//                             fresh open_* would collide with.
//     link                    optional: the transport's own per-peer rtt,
//                             jitter and loss. nil is not zero: nil means "not
//                             available", and the netgraph shows blanks
//                             instead of a misleading value.
//     address                 optional: the rendezvous handle for a peer, as
//                             this transport addresses it. Host migration
//                             depends on this slot: a transport with no
//                             address lookup cannot name a successor, and
//                             succession says so once (succession.odin).
//     rendezvous              which rendezvous kind `address` feeds. .None = this
//                             transport cannot migrate; the record states it up front.
//
// A new transport that leaves a slot nil has declared a limitation instead of
// inheriting one by omission, and the limitation is the same every time
// (documented at the slot, not in the caller).
//
// This package forbids per-session state in package scope, because two
// sessions in one process would share it. These records hold no session state:
// they are constant tables of procs, and every operation takes the
// ^Session_Wire that owns the state. That is why there is no `user: rawptr`
// slot: a transport that needs its own state puts it on the wire it is handed,
// where teardown can already find it.

import gd "godot:godot"
import "godot:gdext"
import ksess "godot:kit/session"
import "core:mem"

// Where a run lives, in whatever form its transport understands. One record
// serves both host and join: the host fills in what it binds, the joiner what
// it dials. It uses the same fields as the successor announcement, so a
// survivor's decoded Rendezvous converts to an Endpoint directly.
//
// The string fields are views of the caller's storage; the open procedures use
// them synchronously (nothing here outlives the call).
Endpoint :: struct {
    addr:      string, // native: the host's address (join); web: the signaling server's URL (both)
    port:      int, // native: the port to bind or dial
    room:      string, // web: the room code, reserved on host (empty = let the signaling server assign), requested on join
    peer_id:   u64, // steam: the host's Steam id (join); the lobby flow hands it over
    max_peers: int, // host: the seat cap (0 = the transport's own default)
}

Transport :: struct {
    name:       string, // "enet" / "webrtc" / "steam" — status lines and logs
    rendezvous: Rendezvous_Kind, // the rendezvous flavor `address` feeds (.None = no migration on this transport)
    open_host:  proc(wire: ^Session_Wire, at: Endpoint, name: string, token: u64, dedicated: bool) -> bool,
    open_join:  proc(wire: ^Session_Wire, at: Endpoint, name: string, token: u64, spectate: bool) -> bool,
    pump:       proc(wire: ^Session_Wire),
    close:      proc(wire: ^Session_Wire),
    link:       proc(wire: ^Session_Wire, peer: ksess.Peer_Id) -> (rtt_ms, jitter_ms, loss_pct: f64, ok: bool),
    address:    proc(wire: ^Session_Wire, peer: ksess.Peer_Id, allocator: mem.Allocator) -> (addr: string, ok: bool),
}

// ---- host and join -----------------------------------------------------------

// Host over `t`. The wire remembers the transport, so every later operation
// (pump, close, link, address, the successor announcement) does not need to be
// told which transport it is using.
transport_host :: proc(
    wire: ^Session_Wire,
    t: ^Transport,
    at: Endpoint,
    name: string,
    token: u64 = 0,
    dedicated := false,
) -> bool {
    assert(t != nil && t.open_host != nil, "a Transport must fill open_host — see kit/netgd/transport.odin")

    if !t.open_host(wire, at, name, token, dedicated) {
        return false
    }

    wire.transport = t
    transport_note_peer(wire)
    return true
}

// Join over `t`. `spectate` takes a receive-only seat (ksess.Player.spectator).
transport_join :: proc(
    wire: ^Session_Wire,
    t: ^Transport,
    at: Endpoint,
    name: string,
    token: u64,
    spectate := false,
) -> bool {
    assert(t != nil && t.open_join != nil, "a Transport must fill open_join — see kit/netgd/transport.odin")

    if !t.open_join(wire, at, name, token, spectate) {
        return false
    }

    wire.transport = t
    transport_note_peer(wire)
    return true
}

// Which transport this wire uses. A wire opened directly (gd.host or
// gd.webrtc_host by hand, then wire_attach) never named one, so it reads as
// ENet. That is safe: every ENet operation below checks the class of the
// installed peer and answers ok=false when it is something else.
transport_of :: proc(wire: ^Session_Wire) -> ^Transport {
    return wire.transport if wire.transport != nil else &ENET
}

// The per-frame control-side pump. kit/boot calls this every frame for every
// game; a transport that needs no servicing costs one nil check. (A browser
// game that opens its room through a boot entry point therefore does not need
// to call web_poll from process() itself.)
transport_service :: proc(wire: ^Session_Wire) {
    t := transport_of(wire)

    if t.pump != nil {
        t.pump(wire)
    }
}

// Fold the transport's control state and the peer installed by this wire, so
// a fresh host can bind the same port. A replacement peer belongs to its new
// installer and is left alone. A raw wire_attach does not acquire a peer.
transport_close :: proc(wire: ^Session_Wire) {
    t := transport_of(wire)

    if t.close != nil && cast(rawptr)wire.node != nil {
        t.close(wire)
    }

    mp := wire.installed_mp
    installed_id := wire.installed_peer_id
    wire.installed_mp = nil
    wire.installed_peer_id = 0
    defer gd.release_ref(mp)

    if mp != nil && installed_id != 0 {
        peer := gd.multiplayer_api_get_multiplayer_peer(mp)
        defer gd.release_ref(peer)

        // A retained reference to our displaced peer must not keep its socket
        // open after this owner closes. Do not touch the replacement API peer.
        owned := gdext.object_get_instance_from_id(installed_id)

        if owned != nil {
            ref := cast(gd.Ref_Counted)owned

            if gd.ref_counted_reference(ref) {
                gd.multiplayer_peer_close(cast(gd.Multiplayer_Peer)owned)
                gd.release_ref(ref)
            }
        }

        if peer != nil && gd.object_get_instance_id(peer) == installed_id {
            gd.multiplayer_api_set_multiplayer_peer(mp, nil)
        }
    }
}

// Hand a synchronously installed peer to this wire without starting/resetting
// its Session. This is useful after restoring a save before opening its socket.
// Normal host/join flows use transport_host/transport_join instead. Close any
// previous owned transport BEFORE replacing its peer. Raw wire_attach alone
// continues to borrow a peer and never takes its ownership implicitly.
transport_adopt_peer :: proc(wire: ^Session_Wire, t: ^Transport) -> bool {
    if wire == nil || t == nil || wire.node == nil || t.rendezvous == .Web_Room || wire.installed_mp != nil {
        return false
    }

    wire.transport = t
    transport_note_peer(wire)
    return wire.installed_peer_id != 0
}

@(private = "file")
transport_note_peer :: proc(wire: ^Session_Wire) {
    gd.release_ref(wire.installed_mp)
    wire.installed_mp = nil
    wire.installed_peer_id = 0

    // WebRTC installs its peer asynchronously; its close callback owns that
    // per-node signaling/peer lifecycle. Do not claim a pre-existing peer.
    if wire.transport.rendezvous == .Web_Room {
        return
    }

    mp := gd.node_get_multiplayer(wire.node)

    if mp == nil {
        return
    }

    peer := gd.multiplayer_api_get_multiplayer_peer(mp)
    defer gd.release_ref(peer)

    if peer != nil {
        wire.installed_mp = mp
        wire.installed_peer_id = gd.object_get_instance_id(peer)
    } else {
        gd.release_ref(mp)
    }
}

// The transport's own view of a peer's link — see wire_link_quality, which is
// the name games call this by.
transport_link :: proc(wire: ^Session_Wire, peer: ksess.Peer_Id) -> (rtt_ms, jitter_ms, loss_pct: f64, ok: bool) {
    t := transport_of(wire)

    if t.link == nil {
        return
    }

    return t.link(wire, peer)
}

// The rendezvous handle for `peer`, as this transport addresses it: what a
// successor announcement carries so survivors can find the successor.
// ok=false means this transport has no address lookup (succession says so once
// and migration stays off) or the peer is unknown.
transport_address :: proc(
    wire: ^Session_Wire,
    peer: ksess.Peer_Id,
    allocator := context.temp_allocator,
) -> (
    addr: string,
    ok: bool,
) {
    t := transport_of(wire)

    if t.address == nil {
        return "", false
    }

    return t.address(wire, peer, allocator)
}

// ---- ENet ------------------------------------------------------------------

ENET := Transport {
    name       = "enet",
    rendezvous = .Native_Addr,
    open_host  = enet_open_host,
    open_join  = enet_open_join,
    // pump: the engine polls ENet inside its own multiplayer step.
    // close: no separate control state; transport_close releases the owned peer.
    link       = enet_link,
    address    = enet_address,
}

@(private = "file")
enet_open_host :: proc(wire: ^Session_Wire, at: Endpoint, name: string, token: u64, dedicated: bool) -> bool {
    if !gd.host(wire.node, at.port, at.max_peers if at.max_peers > 0 else 32) {
        return false
    }

    ksess.session_host_start(wire.ses, name, token, dedicated)
    return true
}

@(private = "file")
enet_open_join :: proc(wire: ^Session_Wire, at: Endpoint, name: string, token: u64, spectate: bool) -> bool {
    if !gd.join(wire.node, at.addr, at.port) {
        return false
    }

    ksess.session_client_start(wire.ses, token, name, spectate)
    return true
}

@(private = "file")
enet_link :: proc(wire: ^Session_Wire, peer: ksess.Peer_Id) -> (rtt_ms, jitter_ms, loss_pct: f64, ok: bool) {
    return enet_peer_stats(wire.node, peer)
}

@(private = "file")
enet_address :: proc(wire: ^Session_Wire, peer: ksess.Peer_Id, allocator: mem.Allocator) -> (addr: string, ok: bool) {
    return peer_address(wire.node, peer, allocator)
}

// ---- OFFLINE (single player) ------------------------------------------------
//
// The same game, alone: no network transport (ENet is absent from the web
// export, and there is nobody to reach anyway), but the session still needs to
// be a valid host. An OfflineMultiplayerPeer gives it unique id 1 and a place
// for its per-tick broadcasts to reach nobody cleanly. Without it, send_bytes
// with no peer installed prints "peer isn't set" every tick. It works
// identically on native and web; rendezvous is .None (nobody to migrate to).
OFFLINE := Transport {
    name       = "offline",
    rendezvous = .None,
    open_host  = offline_open_host,
    // open_join: single player has no join step; transport_join asserts.
    // pump/close/link/address: no separate control state; transport_close
    // releases the installed peer.
}

@(private = "file")
offline_open_host :: proc(wire: ^Session_Wire, at: Endpoint, name: string, token: u64, dedicated: bool) -> bool {
    _ = at
    mp := gd.node_get_multiplayer(wire.node)
    defer gd.release_ref(mp)

    if cast(rawptr)mp == nil {
        return false
    }

    peer := gd.new_offline_multiplayer_peer()
    gd.ref_counted_init_ref(peer)
    defer gd.release_ref(peer)
    gd.multiplayer_api_set_multiplayer_peer(mp, peer)
    ksess.session_host_start(wire.ses, name, token, dedicated)
    return true
}

// ---- WebRTC ----------------------------------------------------------------

WEBRTC := Transport {
    name       = "webrtc",
    rendezvous = .Web_Room,
    open_host  = web_open_host,
    open_join  = web_open_join,
    pump       = web_poll, // the signaling socket is ours; the data channel is the engine's
    close      = web_close,
    // link: the browser's RTCPeerConnection stats are not exposed through the
    // engine's peer, so this is nil and the netgraph leaves its link row blank
    // instead of showing a zero that looks like an ENet measurement.
    // address: a room code is the run's rendezvous, not a peer's. The announcement's
    // .Web_Room kind carries the reservation the host generated, and needs no
    // per-peer answer. (succession_announce's web arm never calls this.)
}

@(private = "file")
web_open_host :: proc(wire: ^Session_Wire, at: Endpoint, name: string, token: u64, dedicated: bool) -> bool {
    if !gd.webrtc_host(wire.node, at.addr, at.room) {
        return false
    }

    // A browser tab makes a poor always-on host; `dedicated` is accepted (the
    // signature is the same for every transport) and passed through, so a
    // WebRTC-hosted headless build gets the same infrastructure seat a native one would.
    ksess.session_host_start(wire.ses, name, token, dedicated)
    return true
}

@(private = "file")
web_open_join :: proc(wire: ^Session_Wire, at: Endpoint, name: string, token: u64, spectate: bool) -> bool {
    if !gd.webrtc_join(wire.node, at.addr, at.room) {
        return false
    }

    ksess.session_client_start(wire.ses, token, name, spectate)
    return true
}
