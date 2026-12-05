package kit_steamgd

// kit/steamgd is the Steam transport and invite flow, built on the GodotSteam
// GDExtension (the "GodotSteam MultiplayerPeer" build, which registers both the
// `Steam` singleton and the `SteamMultiplayerPeer` class).
//
// Everything here talks to GodotSteam by name (engine singleton lookup,
// dynamic calls, ClassDB instantiation), because Kit cannot link against
// classes that another extension may or may not register. That means:
//   * this package compiles and ships without GodotSteam installed;
//   * available() answers at runtime, and every proc safely does nothing
//     without it;
//   * a game keeps one code path: its Session_Wire never changes, because
//     SceneMultiplayer's signals (peer_packet, peer_disconnected,
//     connected_to_server, ...) fire identically over any MultiplayerPeer.
//     Swapping ENet for Steam means swapping gd.host and gd.join for the calls
//     below. Nothing else changes.
//
// The flow (invite through the Steam overlay):
//   host:  init(APP_ID) -> create_lobby(max) -> [signal lobby_created] ->
//          host_peer(node) -> session_host_start -> invite_overlay(lobby_id)
//   guest: a friend chooses "Join Game" in the Steam overlay ->
//          [signal join_requested(lobby_id, friend)] -> join_lobby(lobby_id) ->
//          [signal lobby_joined] -> client_peer(node, lobby_owner(lobby_id))
//          -> connected_to_server fires -> the wire's on_net_up joins the
//          session exactly as with ENet.
//
// Live verification (it cannot run headless; it needs the Steam client):
//   1. Put the GodotSteam MultiplayerPeer GDExtension into the project.
//   2. Put steam_appid.txt containing 480 (Spacewar, Valve's test app), or your
//      real app id, next to the binary.
//   3. Use two logged-in Steam accounts that are friends; run the host on one
//      and accept the overlay invite on the other.
//
// GodotSteam's names are isolated below, so API changes across GodotSteam
// versions land in one place.

import gd "godot:godot"
import "godot:gdext"
import "core:fmt"

@(private)
SINGLETON: cstring : "Steam"
@(private)
PEER_CLASS: cstring : "SteamMultiplayerPeer"

// Steam's ELobbyType: who can see and join the lobby.
Lobby_Type :: enum int {
    Private      = 0, // invite-only
    Friends_Only = 1, // friends can see and join (the usual choice for a private game)
    Public       = 2,
    Invisible    = 3,
}

// The Spacewar test app id. Every Steamworks account can develop against it.
TEST_APP_ID :: 480

// The Steam singleton, if the GodotSteam extension is present.
steam :: proc "contextless" () -> (s: gd.Object, ok: bool) {
    e := gd.singleton_engine()

    if !bool(gd.engine_has_singleton(e, gd.sname(SINGLETON))) {
        return {}, false
    }

    return gd.engine_get_singleton(e, gd.sname(SINGLETON)), true
}

// Is GodotSteam in this process at all? (The answer never changes mid-run.)
available :: proc "contextless" () -> bool {
    _, ok := steam()
    return ok
}

@(private)
vint :: proc "contextless" (v: i64) -> gd.Variant {
    v := gd.Int(v)
    return gd.variant_from_int(&v)
}

@(private)
vbool :: proc "contextless" (v: bool) -> gd.Variant {
    v := gd.Bool(v)
    return gd.variant_from_bool(&v)
}

@(private)
dict_int :: proc "contextless" (d: ^gd.Dictionary, key: cstring) -> i64 {
    ks := gd.new_string_cstring(key)
    k := gd.variant_from_string(&ks)
    defer gd.variant_destroy(&k)
    v := gd.dictionary_get(d, k, gd.Variant{})
    defer gd.variant_destroy(&v)
    return gd.variant_to_int(&v)
}

// Bring the Steamworks API up (steamInitEx, callbacks embedded in the engine
// loop). False = Steam is not running, there is no app id, or the extension is
// missing; show your non-Steam lobby instead. Call once, before any lobby work.
init :: proc(app_id := TEST_APP_ID) -> bool {
    s, ok := steam()

    if !ok {
        return false
    }

    a := vint(i64(app_id))
    defer gd.variant_destroy(&a)
    b := vbool(true)
    defer gd.variant_destroy(&b)
    ret := gd.object_call(s, gd.sname("steamInitEx"), a, b)
    defer gd.variant_destroy(&ret)
    d := gd.variant_to_dictionary(&ret)
    defer gd.free_dictionary(d)
    status := dict_int(&d, "status")

    if status != 0 {
        gd.print(
            fmt.tprintf("kit/steamgd: steamInitEx status=%d (is Steam running? steam_appid.txt present?)", status),
        )
    }

    return status == 0
}

// Connect GodotSteam's lobby signals to the game's @(gd_method)s (Godot
// signals must land on script methods — same contract as netgd.wire_listen).
// Empty names skip that signal.
//   on_lobby_created(result: int, lobby_id: int)   — result 1 = ok
//   on_lobby_joined(lobby_id: int, perms: int, locked: bool, response: int)
//   on_join_requested(lobby_id: int, friend_id: int) — overlay "Join Game"
// Explicit ownership allows script replacement while the Node survives.
Subscription :: struct {
    source:    u64,
    callbacks: [3]gd.Callable,
    owned:     [3]bool,
}

@(private)
LOBBY_SIGNALS := [3]cstring{"lobby_created", "lobby_joined", "join_requested"}

listen :: proc "contextless" (
    subscription: ^Subscription,
    node: gd.Node,
    on_lobby_created: cstring = "",
    on_lobby_joined: cstring = "",
    on_join_requested: cstring = "",
) -> bool {
    if subscription == nil || node == nil {
        return false
    }

    unlisten(subscription)
    source, ok := steam()

    if !ok {
        return false
    }

    subscription.source = u64(gd.object_get_instance_id(source))

    for method, index in ([3]cstring{on_lobby_created, on_lobby_joined, on_join_requested}) {
        if method == "" {
            continue
        }

        name := gd.new_string_name_cstring(method, false)
        callback := gd.new_callable_object_string_name(node, name)
        gd.free_string_name(name)
        signal := gd.sname(LOBBY_SIGNALS[index])

        if gd.object_is_connected(source, signal, callback) {
            gd.free_callable(callback)
            continue
        }

        if gd.object_connect(source, signal, callback, 0) != .Ok {
            gd.free_callable(callback)
            unlisten(subscription)
            return false
        }

        subscription.callbacks[index] = callback
        subscription.owned[index] = true
    }

    return true
}

unlisten :: proc "contextless" (subscription: ^Subscription) {
    if subscription == nil {
        return
    }

    source := gdext.object_get_instance_from_id(subscription.source)

    for owned, index in subscription.owned {
        if !owned {
            continue
        }

        callback := subscription.callbacks[index]
        signal := gd.sname(LOBBY_SIGNALS[index])

        if source != nil && gd.object_is_connected(cast(gd.Object)source, signal, callback) {
            gd.object_disconnect(cast(gd.Object)source, signal, callback)
        }

        gd.free_callable(callback)
    }

    subscription^ = {}
}

// Ask Steam for a lobby; the answer arrives on the lobby_created signal.
create_lobby :: proc(max_members := 4, type := Lobby_Type.Friends_Only) {
    s, ok := steam()

    if !ok {
        return
    }

    t := vint(i64(type))
    defer gd.variant_destroy(&t)
    m := vint(i64(max_members))
    defer gd.variant_destroy(&m)
    r := gd.object_call(s, gd.sname("createLobby"), t, m)
    gd.variant_destroy(&r)
}

// Enter a lobby (from join_requested, or an id a friend pasted); the answer
// arrives on the lobby_joined signal.
join_lobby :: proc(lobby_id: u64) {
    s, ok := steam()

    if !ok {
        return
    }

    l := vint(i64(lobby_id))
    defer gd.variant_destroy(&l)
    r := gd.object_call(s, gd.sname("joinLobby"), l)
    gd.variant_destroy(&r)
}

// Leave a lobby. This is the one piece of Steam state that outlives the
// multiplayer peer (a replaced peer drops the connection, but Steam keeps you
// in the lobby, still listed to your friends, until you leave it). Call it on
// the way back to the menu and before joining a different lobby; it is
// harmless if you are not in the lobby.
leave_lobby :: proc(lobby_id: u64) {
    s, ok := steam()

    if !ok {
        return
    }

    l := vint(i64(lobby_id))
    defer gd.variant_destroy(&l)
    r := gd.object_call(s, gd.sname("leaveLobby"), l)
    gd.variant_destroy(&r)
}

// Who hosts this lobby: the Steam id the client peer connects to.
lobby_owner :: proc(lobby_id: u64) -> u64 {
    s, ok := steam()

    if !ok {
        return 0
    }

    l := vint(i64(lobby_id))
    defer gd.variant_destroy(&l)
    r := gd.object_call(s, gd.sname("getLobbyOwner"), l)
    defer gd.variant_destroy(&r)
    return u64(gd.variant_to_int(&r))
}

my_steam_id :: proc() -> u64 {
    s, ok := steam()

    if !ok {
        return 0
    }

    r := gd.object_call(s, gd.sname("getSteamID"))
    defer gd.variant_destroy(&r)
    return u64(gd.variant_to_int(&r))
}

// This account's display name, a natural default for session names.
persona_name :: proc(allocator := context.temp_allocator) -> string {
    s, ok := steam()

    if !ok {
        return ""
    }

    r := gd.object_call(s, gd.sname("getPersonaName"))
    defer gd.variant_destroy(&r)
    gs := gd.variant_to_string(&r)
    defer gd.free_string(gs)
    buf: [128]u8
    n := gdext.string_to_utf8_chars(cast(gdext.StringPtr)&gs, cast(cstring)&buf[0], len(buf) - 1)

    if n <= 0 {
        return ""
    }

    out := make([]u8, min(int(n), len(buf) - 1), allocator)
    copy(out, buf[:len(out)])
    return string(out)
}

// Open the Steam overlay's invite dialog for the lobby, which is the whole
// "get your friends in" interface.
invite_overlay :: proc(lobby_id: u64) {
    s, ok := steam()

    if !ok {
        return
    }

    l := vint(i64(lobby_id))
    defer gd.variant_destroy(&l)
    r := gd.object_call(s, gd.sname("activateGameOverlayInviteDialog"), l)
    gd.variant_destroy(&r)
}

// Install a Steam HOST peer on the node's MultiplayerAPI (transport seat 1,
// like ENet hosting). From here the Session_Wire takes over unchanged.
host_peer :: proc(node: gd.Node) -> bool {
    return make_peer(node, "create_host", 0)
}

// Install a Steam client peer connected to `host_steam_id` (the lobby
// owner). connected_to_server fires when the handshake completes, and the
// wire's on_net_up forward joins the session exactly as with ENet.
client_peer :: proc(node: gd.Node, host_steam_id: u64) -> bool {
    return make_peer(node, "create_client", host_steam_id)
}

@(private)
make_peer :: proc(node: gd.Node, method: cstring, steam_id: u64) -> bool {
    if !available() {
        return false
    }

    db := gd.singleton_class_db()
    pv := gd.class_db_instantiate(db, gd.sname(PEER_CLASS))
    defer gd.variant_destroy(&pv)
    peer := gd.variant_to_object(&pv)

    if cast(rawptr)peer == nil {
        gd.print(
            "kit/steamgd: SteamMultiplayerPeer is not registered (install the MultiplayerPeer build of GodotSteam)",
        )
        return false
    }

    err: gd.Variant

    if steam_id != 0 {
        sid := vint(i64(steam_id))
        defer gd.variant_destroy(&sid)
        port := vint(0)
        defer gd.variant_destroy(&port)
        err = gd.object_call(peer, gd.sname(method), sid, port)
    } else {
        port := vint(0)
        defer gd.variant_destroy(&port)
        err = gd.object_call(peer, gd.sname(method), port)
    }

    defer gd.variant_destroy(&err)

    if gd.variant_to_int(&err) != 0 {
        gd.print(fmt.tprintf("kit/steamgd: %s failed (%d)", method, gd.variant_to_int(&err)))
        return false
    }

    mp := gd.node_get_multiplayer(node)
    defer gd.release_ref(mp)

    if cast(rawptr)mp == nil {
        return false
    }

    gd.multiplayer_api_set_multiplayer_peer(mp, cast(gd.Multiplayer_Peer)peer)
    return true
}
