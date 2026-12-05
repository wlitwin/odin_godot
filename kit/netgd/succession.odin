package kit_netgd

// succession is the transport half of surviving a lost host: how the surviving
// players find the successor. The session does the session half (backups go to
// the eldest client, the successor announcement names the successor,
// session_host_resume makes the successor the host, and reconnect tokens reclaim
// seats); kit/boot owns the orchestration (the state machine, the retry policy,
// and the deferred steps, in boot/succession.odin). What lives here is the
// stateless mechanics for each transport:
//
//   - The rendezvous record: a typed successor address ([kind u8][payload])
//     instead of a string that callers must guess the format of. There is one
//     encoder and one decoder, and each transport can add a kind (a Steam lobby
//     id would be a new kind, not a format change).
//   - The succession steps: compute and broadcast the rendezvous (host), raise the
//     promised transport (successor), and dial it once (survivor; the retry
//     loop belongs to boot).
//
// The kinds available today:
//
//   .Native_Addr   [addr string][port u16]: the successor's address as the
//                  host observed it, and the port the successor will bind
//                  (derived from their seat, so it never collides with the
//                  previous host's). ENet only: a transport with no peer-address
//                  support cannot fill this record (succession_announce says
//                  so, once).
//   .Web_Room      [code string]: the signaling server honors reservations on
//                  create, so the host generates the next room code ahead of
//                  time and sends it in the rendezvous. The successor hosts
//                  under the reserved code and every survivor tries to join it,
//                  on boot's timer, because the successor needs a moment to
//                  open the room and a browser cannot block.
//
// Same-subnet limit: over raw ENet the address the host observed may not be
// reachable across NAT (room codes and Steam lobbies do not have this problem,
// because their rendezvous values are ids, not addresses).

import knet "godot:kit/net"
import ksess "godot:kit/session"
import "core:fmt"
import "core:strings"

// Easy to say aloud, like the signaling server's own codes.
@(private = "file")
SUCC_CODE_ALPHABET :: "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

// The reconnect policy constants. The state machine that applies them lives
// in kit/boot, but the numbers depend on the transport (how long a WebRTC room
// takes to open, how patient a join attempt should be), so they stay here.
SUCC_RECONNECT_TRIES :: 12 // about 30 s of attempts before the manual flow takes over
SUCC_RECONNECT_GAP :: 2.5
SUCC_RECONNECT_HEADSTART :: 1.5 // the successor's head start before the first attempt

// Which rendezvous kind a successor announcement carries. A new transport adds
// a kind and two switch arms (encode and dial), never a string format
// negotiation.
Rendezvous_Kind :: enum u8 {
    None        = 0, // no rendezvous, or an unparseable one: the manual flow is all there is
    Native_Addr = 1, // [addr string][port u16]
    Web_Room    = 2, // [code string]
    // A Steam peer id ([id u64]) is the reserved next kind. The Transport
    // record carries every handle it would need (transport.odin); what is
    // missing is one slot: kit/steamgd's `address`, a verified way to ask
    // GodotSteam which Steam id is behind a multiplayer peer. Filling that slot
    // makes this kind two switch arms. It is deliberately not the lobby id:
    // Steam promotes its own lobby owner, which is rarely the session's backup
    // target, and Kit keeps one successor story: the announcement names the successor.
}

// Which kinds a transport can announce is the transport's own answer
// (Transport.rendezvous); kboot.boot_succ_config reads it there, so a game
// never has to state it twice.

// A decoded rendezvous. String fields are views into the successor_info bytes.
// Copy them out before anything restarts the session (a raise or dial frees
// successor_info under the slice; the boot driver clones to temporary storage
// first).
Rendezvous :: struct {
    kind: Rendezvous_Kind,
    addr: string, // .Native_Addr
    port: int, // .Native_Addr
    code: string, // .Web_Room
}

Succession :: struct {
    // Configure once, before any announcement (all copied, never freed by Kit;
    // kboot.boot_succ_config fills it for games that use boot):
    kind:              Rendezvous_Kind, // the kind this run's announcement will carry
    signal_url:        string, // .Web_Room: the signaling server's URL
    base_port:         int, // .Native_Addr: the run's host port (the successor binds a seat-derived neighbor)
    token:             u64, // my reconnect identity (the reconnect rejoins with it)
    name:              string, // my display name (reconnect and successor hosting)

    // Host-side state:
    code:              string, // host: the minted web reservation, once per run ("" = not yet)
    warned_no_address: bool, // succession_announce already said once that this transport cannot
}

succession_destroy :: proc(sc: ^Succession) {
    delete(sc.code)
    sc.code = ""
}

// Parse a rendezvous. kind == .None (ok=false) covers both "nothing announced yet" and a
// foreign or corrupt one; callers treat those identically (the manual flow).
succession_decode :: proc(info: ksess.Successor_Info) -> (rv: Rendezvous, ok: bool) {
    if len(info.bytes) == 0 {
        return {}, false
    }

    r := knet.reader_make(info.bytes)
    kind := Rendezvous_Kind(knet.read_u8(&r))

    switch kind {
    case .Native_Addr:
        rv.addr = knet.read_string(&r)
        rv.port = int(knet.read_u16(&r))

        if r.err || rv.addr == "" || rv.port == 0 {
            return {}, false
        }
    case .Web_Room:
        rv.code = knet.read_string(&r)

        if r.err || rv.code == "" {
            return {}, false
        }
    case .None:
        return {}, false
    case:
        return {}, false // a kind from a newer build: this build cannot dial it
    }

    rv.kind = kind
    return rv, true
}

// A decoded rendezvous, written for a person: the log line every game writes
// when it hears where the successor will be ("127.0.0.1:4591", "room QK7MP").
// Converting the raw bytes with `string(info)` would compile but print
// garbage once the record is binary, so the raw form refuses to stringify
// (ksess.Successor_Info) and this procedure is the intended way. The result
// uses temporary storage: log it, do not keep it.
succession_describe :: proc(rv: Rendezvous, allocator := context.temp_allocator) -> string {
    switch rv.kind {
    case .Native_Addr:
        return fmt.aprintf("%s:%d", rv.addr, rv.port, allocator = allocator)
    case .Web_Room:
        return fmt.aprintf("room %s", rv.code, allocator = allocator)
    case .None:
    }

    return ""
}

// Is there a usable successor address to reconnect to? This only looks;
// nothing changes, so the game can show a message for the no-successor case (and leave its
// world standing) before wiping anything for a real reconnect.
succession_named :: proc(sc: ^Succession, wire: ^Session_Wire) -> bool {
    _, info := ksess.session_successor(wire.ses)
    _, ok := succession_decode(info)
    return ok
}

// Host, on Ev_Backup_Target: compute the rendezvous and broadcast it (the
// session re-broadcasts to every later joiner). Web reserves one code per run,
// stable across re-broadcasts. Returns a human-readable info string for the
// game's log; false = no rendezvous could be named (unseated target, no
// address, or a kind this transport cannot announce).
succession_announce :: proc(sc: ^Succession, wire: ^Session_Wire, target: knet.Player_Id) -> (info: string, ok: bool) {
    w := knet.writer_make(32, context.temp_allocator)

    switch sc.kind {
    case .Web_Room:
        if sc.code == "" {
            sc.code = succ_mint_code(sc.token)
        }

        knet.write_u8(&w, u8(Rendezvous_Kind.Web_Room))
        knet.write_string(&w, sc.code)
        info = fmt.tprintf("room %s", sc.code)
    case .Native_Addr:
        p, has := wire.ses.players[target]

        if !has {
            return "", false
        }

        // The transport's own address lookup (Transport.address): ENet answers
        // with the peer's remote address; a transport that leaves the slot nil
        // answers ok=false here.
        addr, aok := transport_address(wire, p.peer)

        if !aok {
            // A transport with no peer-address support can never fill the native
            // rendezvous, so migration would look armed but could not work. Say
            // so once, rather than losing the world to a lost host later.
            if !sc.warned_no_address {
                sc.warned_no_address = true

                // (Native only: the wasm fmt has no stdio, so printfln does not
                // exist there, and this line broke the whole web build.)
                when ODIN_OS != .Freestanding {
                    fmt.printfln(
                        "kit/netgd: no successor address — the %q transport fills no `address` slot, so it cannot name a successor and host migration cannot happen on it; use the web rendezvous (kind = .Web_Room + a signaling server), or fill that slot in its Transport record (kit/netgd/transport.odin)",
                        transport_of(wire).name,
                    )
                }
            }

            return "", false
        }

        port := succ_port(sc.base_port, target)
        knet.write_u8(&w, u8(Rendezvous_Kind.Native_Addr))
        knet.write_string(&w, addr)
        assert(port <= int(max(u16)))
        knet.write_u16(&w, u16(port))
        info = fmt.tprintf("%s:%d", addr, port)
    case .None:
        return "", false
    }

    ksess.session_set_successor_info(wire.ses, knet.writer_bytes(&w))
    return info, true
}

// The successor, from a succession naming this peer: raise the transport the
// rendezvous promised. Web hosts under the reserved room (the other players are
// trying to join that exact code right now); native binds the seat-derived port.
// False = the transport could not be raised (port taken, or the signaling
// server refused). The caller clears its census first and runs
// session_host_resume afterwards; this is only the transport. (On web,
// begin_host_web starts the session as host and the resume re-initializes it,
// in the same order the native arm runs through begin_host.)
succession_raise :: proc(sc: ^Succession, wire: ^Session_Wire) -> bool {
    // Raise according to the rendezvous's kind, not the config's: what the
    // survivors hold is what they will dial.
    _, sinfo := ksess.session_successor(wire.ses)
    rv, ok := succession_decode(sinfo)

    if !ok {
        return false
    }

    switch rv.kind {
    case .Web_Room:
        // Copy the reservation out before touching the transport: raising
        // re-initializes the session, which frees successor_info under the slice.
        room := strings.clone(rv.code, context.temp_allocator)
        web_close(wire)
        return begin_host_web(wire, sc.signal_url, sc.name, room = room)
    case .Native_Addr:
        return begin_host(wire, succ_port(sc.base_port, wire.ses.me), sc.name, 32)
    case .None:
    }

    return false
}

// A survivor: one dial at a decoded rendezvous, with no retry, timer or state.
// The reconnect policy (tries, gaps, the successor's head start, when to give
// up) is kit/boot's state machine; this is only the transport step it repeats.
// Web closes any previous attempt's socket first (the signaling server allows
// one at a time); false = the dial itself was refused (ENet create or signaling socket).
succession_dial :: proc(sc: ^Succession, wire: ^Session_Wire, rv: Rendezvous) -> bool {
    switch rv.kind {
    case .Web_Room:
        web_close(wire) // close the previous attempt (safe on a wire that was never used)
        return begin_join_web(wire, sc.signal_url, rv.code, sc.token, sc.name)
    case .Native_Addr:
        return begin_join(wire, rv.addr, rv.port, sc.token, sc.name)
    case .None:
    }

    return false
}

// Generate the reservation. Any randomness works (it is a host-local pick the
// rendezvous carries; the signaling server arbitrates collisions). Five
// characters keeps it out of the signaling server's four-character space and
// still easy to say aloud.
@(private = "file")
succ_mint_code :: proc(token: u64) -> string {
    h := token * 2654435761 ~ u64(knet.now_s() * 1000)
    alphabet := string(SUCC_CODE_ALPHABET) // constants cannot be indexed by a variable
    buf: [5]u8

    for i in 0 ..< 5 {
        h = h * 6364136223846793005 + 1442695040888963407
        buf[i] = alphabet[(h >> 33) % u64(len(alphabet))]
    }

    return strings.clone(string(buf[:]))
}

// The successor listens on a port derived from their seat. The host writes it
// into the rendezvous (peers decode it and never re-derive it).
@(private = "file")
succ_port :: proc(base: int, p: knet.Player_Id) -> int {
    return base + 1 + int(u64(p) % 512)
}
