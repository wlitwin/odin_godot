package kit_xfer

// The album keeps the latest payload per (player, kind) and replays it.
//
// xfer ships one-shot transfers. A game that ships an identity payload (a spray tag,
// a custom skin, a voice line) would otherwise build the same three pieces around
// it by hand (scrapyard's spray wall is the worked example):
//
//   * your own copy, short-circuited locally, so your screen never waits for your
//     own upload to come back;
//   * everyone's latest payload cached by (player, kind), where a re-send replaces
//     the old one and consumers repaint when a landed event arrives;
//   * the late joiner's catch-up. Without it, whoever joins after a payload was
//     shipped never sees it, because the transfer is one-shot.
//
// The album provides all three:
//
//     kxfer.album_init(&self.album, &self.ses)         // once, by the session
//     kxfer.album_put(&self.album, SPRAY_ID, png)      // mine: cached and shipped
//     kxfer.album_pump(&self.album)                    // once per net tick
//     for from, id in kxfer.album_poll(&self.album) {  // landed: decode and repaint
//         bytes, _ := kxfer.album_get(&self.album, from, id)
//     }
//     // HOST, on Ev_Player_Joined (rejoin included, since their cache was lost
//     // with their process):
//     kxfer.album_welcome(&self.album, e.id)
//
// Decoded artifacts (textures, sounds) are cached by the game. The album keeps
// bytes, and album_poll reports exactly when to decode again.

import knet "godot:kit/net"
import ksess "godot:kit/session"

@(private = "file")
Fresh :: struct {
    from: knet.Player_Id,
    id:   u8,
}

// A queued catch-up shipment: one kept payload, sent again to a single peer with the
// same pacing as live sends. It owns its copy, because a replacement that arrives
// mid-catch-up must not change the bytes under it (the fresher payload arrives
// through the normal broadcast right after).
@(private = "file")
Replay :: struct {
    to:   ksess.Peer_Id,
    from: knet.Player_Id,
    id:   u8,
    data: []u8,
    seq:  int,
}

Album :: struct {
    x:       Xfer,
    blobs:   map[Xfer_Key][]u8, // (player, id) -> the latest bytes, owned
    fresh:   ksess.App_Queue(Fresh), // landed since the last poll; the shared session queue
    replays: [dynamic]Replay,
}

album_init :: proc(a: ^Album, ses: ^ksess.Session, tag := XFER_TAG) {
    xfer_init(&a.x, ses, tag)
}

album_destroy :: proc(a: ^Album) {
    xfer_destroy(&a.x)

    for _, bytes in a.blobs {
        delete(bytes)
    }

    delete(a.blobs)
    ksess.appq_destroy(&a.fresh)

    for r in a.replays {
        delete(r.data)
    }

    delete(a.replays)
    a^ = {}
}

// Publish my payload of `kind`. It is cached under (me, kind) immediately, so my own
// screen never waits, and shipped to everyone over the next pumps. Returns false on
// the same size limits as xfer_send.
album_put :: proc(a: ^Album, id: u8, bytes: []u8) -> bool {
    if !xfer_send(&a.x, id, bytes) {
        return false
    }

    album_keep(a, a.x.ses.me, id, bytes)
    ksess.appq_push(&a.fresh, Fresh{from = a.x.ses.me, id = id})
    return true
}

// The latest payload `player` published under `kind`; nil and false until one
// lands. The bytes are owned by the album and stay valid until that (player, kind)
// is replaced or the album is destroyed, so decode them rather than keeping them.
album_get :: proc(a: ^Album, player: knet.Player_Id, id: u8) -> ([]u8, bool) {
    bytes, has := a.blobs[key_of(player, id)]
    return bytes, has
}

// Ship and receive, once per net tick. Landed payloads move into the album and queue
// for album_poll; catch-up replays share the chunk budget, so a joiner's backlog
// never starves live traffic.
//
// The drain runs before replay_pump, and the order matters. A Started event for
// (from, id) means the publisher's re-send is already being relayed, so any queued
// catch-up of the old payload must be cancelled now. One more stale chunk shipped
// this tick could complete the joiner's restarted assembly with a mismatch (new
// head, old tail: the ordered channel makes it read as the next chunk, and a
// same-length re-send passes every total check). Cancelling only on Done (the
// re-send's last chunk) would leave that window open for the whole relay. The
// trade-off: an upload aborted after its first chunk leaves the joiner without that
// payload rather than with a stale one (the fresher copy arrives through the normal
// broadcast, and an aborted one never does).
album_pump :: proc(a: ^Album, budget := PUMP_CHUNKS) {
    xfer_pump(&a.x, budget)

    for {
        ev, ok := xfer_poll(&a.x)

        if !ok {
            break
        }

        switch e in ev {
        case Ev_Started:
            cancel_replays(a, e.from, e.id)
        case Ev_Done:
            album_keep(a, e.from, e.id, e.bytes)
            ksess.appq_push(&a.fresh, Fresh{from = e.from, id = e.id})
        }
    }

    replay_pump(a, budget)
}

// Landed payloads since the last poll (mine included, on the frame it was put). Use
// it to decode and repaint. Drain until ok = false.
album_poll :: proc(a: ^Album) -> (from: knet.Player_Id, id: u8, ok: bool) {
    f, has := ksess.appq_poll(&a.fresh)

    if !has {
        return knet.PLAYER_ID_INVALID, 0, false
    }

    return f.from, f.id, true
}

// Host only, on Ev_Player_Joined: queue every kept payload for the newcomer. This is
// the catch-up that makes a transfer behave like state for late joiners. (The
// newcomer's own entries are skipped; rejoiners put again, which also refreshes
// everyone else.) It does nothing off the host.
album_welcome :: proc(a: ^Album, player: knet.Player_Id) {
    ses := a.x.ses
    // The same assert as comms_welcome, for the identical join-time role on the
    // identical trigger: a silent no-op here would teach the wrong lesson, since
    // its sibling refuses loudly.
    assert(ses == nil || ses.is_host, "album_welcome is the HOST's half — call it from your _player_joined_then")

    if ses == nil || !ses.is_host || player == ses.me {
        return
    }

    p, ok := ksess.session_player(ses, player)

    if !ok || p.peer == ksess.NO_PEER {
        return
    }

    for k, bytes in a.blobs {
        if k.from == player {
            continue
        }

        queue_replay(a, p.peer, k.from, k.id, bytes)
    }
}

// ---- internals --------------------------------------------------------------

@(private = "file")
album_keep :: proc(a: ^Album, from: knet.Player_Id, id: u8, bytes: []u8) {
    k := key_of(from, id)

    if old, has := a.blobs[k]; has {
        delete(old)
    }

    kept := make([]u8, len(bytes))
    copy(kept, bytes)
    a.blobs[k] = kept
    cancel_replays(a, from, id)
}

// A fresher payload makes any in-flight catch-up of the old one obsolete:
// interleaving two chunk streams for one (from, id) would corrupt the receiver's
// assembly. It is called from album_keep (a landed payload, and the local short
// circuit of album_put) and from album_pump's Started case (the re-send's first
// relayed chunk; see the drain-order note there).
@(private = "file")
cancel_replays :: proc(a: ^Album, from: knet.Player_Id, id: u8) {
    for i := len(a.replays) - 1; i >= 0; i -= 1 {
        if a.replays[i].from == from && a.replays[i].id == id {
            delete(a.replays[i].data)
            ordered_remove(&a.replays, i)
        }
    }
}

@(private = "file")
queue_replay :: proc(a: ^Album, to: ksess.Peer_Id, from: knet.Player_Id, id: u8, bytes: []u8) {
    data := make([]u8, len(bytes))
    copy(data, bytes)
    append(&a.replays, Replay{to = to, from = from, id = id, data = data})
}

// The catch-up sender: it sends addressed to one peer, under the player who
// published the payload, with the same chunk size and budget as xfer_pump. An
// addressed send is never echoed, so the backlog cannot be received again into the
// host's own album on its way out.
@(private = "file")
replay_pump :: proc(a: ^Album, budget: int) {
    ses := a.x.ses

    if ses == nil || len(a.replays) == 0 {
        return
    }

    left := budget

    for left > 0 && len(a.replays) > 0 {
        r := &a.replays[0]

        if chunk_send(ksess.relay_begin_as(&a.x.relay, r.from), &a.x.relay, r.id, &r.seq, r.data, r.to) {
            delete(r.data)
            ordered_remove(&a.replays, 0)
        }

        left -= 1
    }
}
