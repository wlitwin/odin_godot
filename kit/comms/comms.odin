package kit_comms

// kit/comms carries text chat, positional pings (markers), and system lines
// ("alice joined the cave") between players.
//
// Routing: everything goes through the host, which stamps the speaker and
// rebroadcasts, so every peer sees the same lines in the same order (the
// host's order) on any transport. Your own chat line comes back with the
// broadcast instead of being echoed locally: the authoritative order matters
// more than a few milliseconds, and it means what you see is what everyone
// sees. Markers travel the same way but are transient events, not log lines.
//
// The routing itself is `ksess.Host_Relay` (speaker stamp, spoof dropping, echo
// policy, addressed replay), which kit/comms and kit/xfer share. This file is
// the payload codec over an event queue: two message kinds and a bounded log.
// comms_say writes the same bytes on both roles and the relay picks the
// broadcast or upload path, so there is no `if c.ses.is_host` at each send.
//
// It uses the session's SES_APP extension point and needs no extra game wiring:
//
//     kcomms.comms_init(&self.comms, &self.ses)      // once, next to the session
//     kcomms.comms_say(&self.comms, "found a torch") // anyone
//     kcomms.comms_ping(&self.comms, MARK_LOOT, pos) // anyone
//     kcomms.comms_system(&self.comms, "...")        // host only (flavor text:
//                                                    // the game writes its own
//                                                    // join/leave lines)
//     for ev in comms_poll(...) { ... }              // repaint chat, spawn markers
//
// Chat lines live in a bounded log that the UI repaints from (godot:ui's chat
// box); markers are poll-once events the game turns into world visuals. Late
// joiners see the history when the host calls comms_catchup on their join event.

import knet "godot:kit/net"
import ksess "godot:kit/session"
import "core:strings"

// The default SES_APP tag; pass another to comms_init if the game claims 0.
COMMS_TAG :: u8(0)

// One chat message's byte budget (clipped at a rune boundary, both ends).
MAX_SAY :: 240

// The log keeps this many lines; older ones evict.
LOG_MAX :: 64

// A player-id sentinel for system lines (real ids start at 1).
SYSTEM_LINE :: knet.Player_Id(0)

Line :: struct {
    player: knet.Player_Id, // SYSTEM_LINE for system text
    text:   string, // owned by the log
}

Ev_Line :: struct {
    player: knet.Player_Id,
    text:   string, // points into the log — copy it if you keep it past a frame
}

Ev_Marker :: struct {
    player: knet.Player_Id,
    kind:   u8, // game-defined (loot here! / danger / come here / ...)
    pos:    [3]f32, // games in 2D leave z zero
}

Event :: union {
    Ev_Line,
    Ev_Marker,
}

Comms :: struct {
    ses:    ^ksess.Session,
    relay:  ksess.Host_Relay,
    log:    [dynamic]Line,
    events: ksess.App_Queue(Event),
}

// ---- wire (the payload inside the relay's envelope) ---------------------------
//
// Two kinds: the relay's [RELAY_UP|RELAY_CAST][author] envelope carries the
// direction and the speaker, so a message needs no separate unstamped and
// stamped forms.

@(private)
CO_SAY :: u8(0) // [text string]
@(private)
CO_MARK :: u8(1) // [kind u8][x f32][y f32][z f32]

// Bind to a session (host or client, before or after it starts). The comms
// must outlive the session's traffic, so destroy it before the session.
comms_init :: proc(c: ^Comms, ses: ^ksess.Session, tag := COMMS_TAG) {
    c.ses = ses
    // echo = true: your own line lands in your log the same way it lands in
    // everyone else's, through the host's broadcast, in the host's order.
    ksess.relay_route(&c.relay, ses, tag, c, comms_deliver, echo = true)
}

comms_destroy :: proc(c: ^Comms) {
    ksess.relay_unroute(&c.relay)

    for line in c.log {
        delete(line.text)
    }

    delete(c.log)
    ksess.appq_destroy(&c.events)
    c^ = {}
}

// Clip to `max_bytes` without splitting a UTF-8 rune (back off continuation
// bytes). Never empties a non-empty string at sensible budgets.
@(private = "file")
clip :: proc(text: string, max_bytes: int) -> string {
    if len(text) <= max_bytes {
        return text
    }

    n := max_bytes

    for n > 0 && (text[n] & 0xC0) == 0x80 {
        n -= 1
    }

    return text[:n]
}

// Say something. Role-free at the call site and in here: the host's own line
// broadcasts and lands locally, and a client's goes up and comes back with the
// broadcast. It is one set of bytes, and the relay picks the path.
comms_say :: proc(c: ^Comms, text: string) {
    said := clip(text, MAX_SAY)

    if said == "" {
        return
    }

    w := ksess.relay_begin(&c.relay)
    knet.write_u8(w, CO_SAY)
    knet.write_string(w, said)
    ksess.relay_flush(&c.relay)
}

// A system line: host-authored text with no speaker ("bob joined the cave",
// "the door opened"). The game writes their text; comms only sends them.
comms_system :: proc(c: ^Comms, text: string) {
    assert(c.ses.is_host, "system lines come from the authority")
    w := ksess.relay_begin_as(&c.relay, SYSTEM_LINE)
    knet.write_u8(w, CO_SAY)
    knet.write_string(w, clip(text, MAX_SAY))
    ksess.relay_flush(&c.relay)
}

// Drop a positional marker everyone sees (poll Ev_Marker to visualize it).
comms_ping :: proc(c: ^Comms, kind: u8, pos: [3]f32) {
    w := ksess.relay_begin(&c.relay)
    knet.write_u8(w, CO_MARK)
    knet.write_u8(w, kind)
    knet.write_f32(w, pos.x)
    knet.write_f32(w, pos.y)
    knet.write_f32(w, pos.z)
    ksess.relay_flush(&c.relay)
}

// The complete drop-in sequence, in the one order that works: replay the log to
// the joiner first (skipped on rejoin, since they may still hold this run's
// log), then create the join line, so the replay cannot duplicate the line the
// joiner is about to receive from the broadcast. The game supplies the line (""
// = say nothing). Call from Ev_Player_Joined; no other ordering is needed.
comms_welcome :: proc(c: ^Comms, player: knet.Player_Id, rejoin: bool, line: string) {
    assert(c.ses.is_host)

    if !rejoin {
        comms_catchup(c, player)
    }

    if line != "" {
        comms_system(c, line)
    }
}

// Host: replay the whole log to one player. Call on Ev_Player_Joined so a
// drop-in joiner sees what they missed. Skip it when `rejoin` is true if the
// player might still hold this run's log (a same-session reconnect would duplicate lines).
comms_catchup :: proc(c: ^Comms, player: knet.Player_Id) {
    assert(c.ses.is_host)
    p, ok := ksess.session_player(c.ses, player)

    if !ok || !p.connected || p.id == c.ses.me {
        return
    }

    for line in c.log {
        // Each line is re-cast under its original speaker, addressed to the one
        // joiner: an addressed cast never echoes, so replaying history cannot
        // add it to the host's own log again.
        w := ksess.relay_begin_as(&c.relay, line.player)
        knet.write_u8(w, CO_SAY)
        knet.write_string(w, line.text)
        ksess.relay_flush(&c.relay, p.peer)
    }
}

// Drain one queued event (call until ok=false each frame).
comms_poll :: proc(c: ^Comms) -> (ev: Event, ok: bool) {
    return ksess.appq_poll(&c.events)
}

// The log, oldest first — what a chat box repaints from.
comms_lines :: proc(c: ^Comms) -> []Line {
    return c.log[:]
}

// Who said a line, for display ("" for system lines; departed players stay
// in the roster, so names stay resolvable).
comms_line_name :: proc(c: ^Comms, line: Line) -> string {
    if line.player == SYSTEM_LINE {
        return ""
    }

    if p, ok := ksess.session_player(c.ses, line.player); ok {
        return p.name
    }

    return "???"
}

// ---- internals -----------------------------------------------------------------

@(private = "file")
deliver_line :: proc(c: ^Comms, player: knet.Player_Id, text: string) {
    if len(c.log) >= LOG_MAX {
        delete(c.log[0].text)
        ordered_remove(&c.log, 0)
    }

    owned := strings.clone(text)
    append(&c.log, Line{player = player, text = owned})
    ksess.appq_push(&c.events, Event(Ev_Line{player = player, text = owned}))
}

// The whole receive side, for both roles: the relay already resolved `author`
// (the host's stamp on a client's message, or the host's own name) and already
// dropped spoofed messages. This proc only files them; the game drains them
// with comms_poll.
@(private = "file")
comms_deliver :: proc(user: rawptr, author: knet.Player_Id, r: ^knet.Reader) {
    c := cast(^Comms)user
    kind := knet.read_u8(r)

    if r.err {
        return
    }

    switch kind {
    case CO_SAY:
        said := clip(knet.read_string(r), MAX_SAY) // clip again: trust boundary

        if r.err || said == "" {
            return
        }

        deliver_line(c, author, said)
    case CO_MARK:
        kind_byte := knet.read_u8(r)
        pos := [3]f32{knet.read_f32(r), knet.read_f32(r), knet.read_f32(r)}

        if r.err {
            return
        }

        ksess.appq_push(&c.events, Event(Ev_Marker{player = author, kind = kind_byte, pos = pos}))
    }
}
