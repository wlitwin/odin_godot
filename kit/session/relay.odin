package kit_session

// relay is the app channel's host-relay pattern, implemented once.
//
// kit/comms and kit/xfer share the same state machine over session_app_route,
// and further packages (voice lines, emotes, a drawing board) can reuse it
// instead of writing it again. The machine:
//
//     [SES_APP][tag][RELAY_UP][payload]                     client -> host
//     [SES_APP][tag][RELAY_CAST][author u64][payload]       host -> all / one
//
// and with it four rules:
//
//   * Stamp. The author never travels upward on the wire. The host writes the
//     Player_Id the session already resolved from the sending peer, so a
//     client cannot speak as somebody else, and the package above never sees an
//     unverified id.
//   * Spoof check. A cast that did not arrive from HOST_PEER, or that arrives
//     on the authority at all, is dropped. Every transport can relay peer to
//     peer, so "only the host casts" has to be checked, not assumed.
//   * Echo. One flag answers "does the machine that authored a message also
//     receive it?" for both roles at once: the host's own broadcast delivers
//     locally, and a client's cast coming back around with `author == me`
//     delivers if and only if `echo` is set. kit/comms echoes (the
//     authoritative order matters more than a few milliseconds: what you see is
//     what everyone sees); kit/xfer does not (you already hold the bytes you
//     sent), and neither does the fire lane.
//   * Addressed casts. A cast aimed at one peer (comms' catch-up replay, the
//     album's late-joiner backlog) is for that peer, so it never echoes
//     locally. Otherwise replaying history to a joiner would add it to the
//     host's own log again.
//
// What sits above is only a payload codec: kit/comms writes [kind][text],
// kit/xfer writes [id][seq][chunks][total][bytes], and neither carries a
// direction byte, an author, or a role branch at its send call. The receive
// side is the queue in appq.odin; the two files are the send and receive ends
// of one pattern, and a package that uses both needs no other plumbing.

import knet "godot:kit/net"

// The relay's own framing byte, first inside the SES_APP payload.
@(private = "file")
RELAY_UP :: u8(0)
@(private = "file")
RELAY_CAST :: u8(1)

// What a rider gets: the payload, positioned, and the author the relay
// verified. It files (an appq_push) and returns. It must not author on the same
// relay, which would reset the session's scratch writer under the payload it is
// holding. This is the same files-events-not-callbacks rule that the queue
// exists to enforce, stated where it matters.
Relay_Proc :: proc(user: rawptr, author: knet.Player_Id, r: ^knet.Reader)

Host_Relay :: struct {
    ses:     ^Session,
    tag:     u8,
    user:    rawptr,
    deliver: Relay_Proc,
    echo:    bool,
    // Set by begin and used by flush: who this message is from, whether it is
    // going up (an upload carries no stamp), and where its payload starts inside
    // the session's app writer. The local echo reads it back from there
    // instead of copying it a second time.
    author:  knet.Player_Id,
    up:      bool,
    body:    int,
}

// Bind the relay to a session under `tag` (host or client, before or after
// start; routes survive re-initialization like every pre-start hookup). `echo`
// is the author's-own-copy policy described above.
relay_route :: proc(hr: ^Host_Relay, s: ^Session, tag: u8, user: rawptr, deliver: Relay_Proc, echo := true) {
    // A tag collision is still reported loudly: session_app_route identifies a
    // subsystem by its handler, and every relay registers the same one, so the
    // deliver proc has to carry that identity instead. Without this check, two
    // riders on one tag would silently take each other's packets.
    prev := s.app[tag]

    if prev.handler == relay_handle {
        old := cast(^Host_Relay)prev.user
        assert(
            old.deliver == deliver,
            "relay_route: tag already relayed by a different subsystem — pick distinct tag bytes (comms 0, combat's fires 1, xfer 2, kit/sim 3)",
        )
    }

    hr^ = Host_Relay {
        ses     = s,
        tag     = tag,
        user    = user,
        deliver = deliver,
        echo    = echo,
    }
    session_app_route(s, tag, hr, relay_handle)
}

// Unroute and forget the session (the rider's destroy calls this before it
// frees the state `deliver` writes into).
relay_unroute :: proc(hr: ^Host_Relay) {
    if hr.ses != nil {
        session_app_route(hr.ses, hr.tag, nil, nil)
    }

    hr^ = {}
}

// Author a message as this player: the one send entry point both roles call.
// On the host it comes back framed as a stamped cast; on a client as an upload
// the host will stamp. Write the payload straight into the returned writer (the
// session's scratch, so payload bytes are written exactly once), then call
// relay_flush. The `is_host ? broadcast : upload` branch lives here, once,
// instead of in every rider's send path.
relay_begin :: proc(hr: ^Host_Relay) -> ^knet.Writer {
    return relay_frame(hr, hr.ses.me, !hr.ses.is_host)
}

// Host only: cast under someone else's name. Three cases use it: a line the
// authority authored with no speaker (comms' SYSTEM_LINE), history replayed
// under its original speaker (comms_catchup), and a kept payload re-cast under
// the player who published it (the album's welcome backlog). None of them
// travels upward on the wire, so none of them can be spoofed.
relay_begin_as :: proc(hr: ^Host_Relay, author: knet.Player_Id) -> ^knet.Writer {
    assert(hr.ses.is_host, "only the authority can send as another player; a client uses relay_begin")
    return relay_frame(hr, author, false)
}

@(private = "file")
relay_frame :: proc(hr: ^Host_Relay, author: knet.Player_Id, up: bool) -> ^knet.Writer {
    w := session_app_begin(hr.ses, hr.tag)

    if up {
        knet.write_u8(w, RELAY_UP)
    } else {
        knet.write_u8(w, RELAY_CAST)
        knet.write_player_id(w, author)
    }

    hr.author = author
    hr.up = up
    hr.body = len(w.buf)
    return w
}

// Send the message begun above. `to` is the host's choice of audience:
// BROADCAST_PEER (the usual) or one seated peer for an addressed catch-up. A
// client's message always goes to the authority; passing a peer there is a
// bug, not a route.
relay_flush :: proc(hr: ^Host_Relay, to: Peer_Id = BROADCAST_PEER) {
    assert(
        !hr.up || to == BROADCAST_PEER,
        "a client's message always goes to the authority; only the host can address a single peer",
    )
    session_app_flush(hr.ses, hr.up ? HOST_PEER : to)

    if hr.up || !hr.echo || to != BROADCAST_PEER {
        return
    }

    // The author's own copy, on the machine that wrote it. A client's arrives
    // with the broadcast instead (the CAST arm below): same bytes, same
    // position in the host's order, one delivery path per side.
    r := knet.reader_make(knet.writer_bytes(&hr.ses.app_w)[hr.body:])
    hr.deliver(hr.user, hr.author, &r)
}

@(private = "file")
relay_handle :: proc(user: rawptr, from: knet.Player_Id, from_peer: Peer_Id, r: ^knet.Reader) {
    hr := cast(^Host_Relay)user
    kind := knet.read_u8(r)

    if r.err {
        return
    }

    switch kind {
    case RELAY_UP:
        // Uploads are addressed to the authority, which has already resolved
        // `from` to a seated player (an unseated peer never reached the
        // route). A client receiving one means a transport is relaying it.
        if !hr.ses.is_host {
            return
        }

        body := r.off
        w := relay_begin_as(hr, from)
        append(&w.buf, ..r.data[body:])
        // Relay first, stamped, so every peer hears it from the one machine
        // that can vouch for the author, then keep our own copy. This uses the
        // raw flush on purpose: relay_flush's echo arm would deliver the copy,
        // and the original frame is right here, already positioned.
        session_app_flush(hr.ses, BROADCAST_PEER)
        hr.deliver(hr.user, from, r)
    case RELAY_CAST:
        if hr.ses.is_host || from_peer != HOST_PEER {
            return
        }

        author := knet.read_player_id(r)

        if r.err {
            return
        }

        if author == hr.ses.me && !hr.echo {
            return // my own upload, come back around — I already have it
        }

        hr.deliver(hr.user, author, r)
    }
}
