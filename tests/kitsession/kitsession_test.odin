package kit_session_test

// Standalone tests for kit/session — player identity, join/leave/reconnect,
// roster sync. No Godot runtime:
//
//   odin test tests/kitsession -collection:godot=$PWD
//
// Sessions are wired through an in-memory pipe (Peer_Box), so the full wire
// path — JOIN/WELCOME/UPSERT/LEFT bytes included — is exercised exactly as it
// runs over the real transport, minus the socket.

import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:testing"
import "core:time"
import kcombat "godot:kit/combat"
import knet "godot:kit/net"
import ksess "godot:kit/session"

// The default wire fingerprint, set ONCE at load — exactly the shape the
// generated guard file's @(init) gives a real game, and the only shape that
// is safe: tests run in PARALLEL threads over package globals, so a test
// that mutated this mid-run would race every concurrently-joining session
// into a .Version denial (three seat-count tests once failed exactly that
// way). Every fingerprint-less session in this binary now gates on 0xF00D
// (both ends match, so nothing changes for them); opting OUT is
// FINGERPRINT_NONE, the production story.
@(init)
_test_default_fingerprint :: proc "contextless" () {
    ksess.default_net_fingerprint = 0xF00D
}

Envelope :: struct {
    to:      ksess.Peer_Id,
    channel: ksess.Channel,
    data:    []u8,
}

Peer_Box :: struct {
    peer: ksess.Peer_Id,
    s:    ksess.Session,
    sent: int, // bytes this box handed the transport (the scale test's receipt)
    out:  [dynamic]Envelope,
    bots: map[knet.Net_Id]^Bot, // factory-created entities (clients)
    laps: map[knet.Net_Id]^Lapper, // the owner-lane edge probe's bodies
    made_variants: map[knet.Net_Id]ksess.Scene_Variant, // factory-observed scene choices
    freed:         int, // factory frees observed

    // the `<field>_edge` probe: what the hp edge hook saw on this peer
    edge_fires:    int,
    edge_old:      i32,
    edge_new:      i32,
    // the OWNER-lane edge probe (Lapper.lap, a discrete owner-streamed counter)
    lap_fires:     int,
    lap_old:       u8,
    lap_new:       u8,
}

Log_Probe :: struct {
    records: [dynamic]ksess.Production_Log_Record,
}

Net_Event_Log :: struct {
    fires:  int,
    mine:   bool,
    anchor: knet.Net_Id,
    code:   u8,
}

net_event_present :: proc(user: rawptr, s: ^ksess.Session, anchor: knet.Net_Id, mine: bool, args: []u8) {
    _ = s
    log := cast(^Net_Event_Log)user
    r := knet.reader_make(args)
    code := knet.read_u8(&r)

    if r.err {
        return
    }

    log.fires += 1
    log.mine = mine
    log.anchor = anchor
    log.code = code
}

NET_EVENT_ALL :: u16(101)
NET_EVENT_STATIC_OBSERVERS :: u16(102)
NET_EVENT_OWNER :: u16(103)

net_event_table := [?]ksess.Net_Event_Desc {
    {
        name = "all",
        id = NET_EVENT_ALL,
        audience = .Everyone,
        timing = .Anchored,
        anchored = true,
        present = net_event_present,
    },
    {
        name = "static-observers",
        id = NET_EVENT_STATIC_OBSERVERS,
        audience = .Observers,
        timing = .Immediate,
        present = net_event_present,
    },
    {
        name = "owner",
        id = NET_EVENT_OWNER,
        audience = .Owner,
        timing = .Anchored,
        anchored = true,
        present = net_event_present,
    },
}

log_probe :: proc(user: rawptr, record: ksess.Production_Log_Record) {
    p := cast(^Log_Probe)user
    append(&p.records, record)
}

box_send :: proc(user: rawptr, to_peer: ksess.Peer_Id, bytes: []u8, channel: ksess.Channel) {
    b := cast(^Peer_Box)user
    b.sent += len(bytes)
    cloned := make([]u8, len(bytes))
    copy(cloned, bytes)
    append(&b.out, Envelope{to = to_peer, channel = channel, data = cloned})
}

box_make :: proc(b: ^Peer_Box, peer: ksess.Peer_Id) {
    b.peer = peer
    b.s.send = box_send
    b.s.send_user = b
    ksess.session_set_factory(&b.s, b, box_make_entity, box_free_entity)
}

box_destroy :: proc(b: ^Peer_Box) {
    for e in b.out {
        delete(e.data)
    }

    delete(b.out)

    for _, bot in b.bots {
        free(bot)
    }

    delete(b.bots)

    for _, l in b.laps {
        free(l)
    }

    delete(b.laps)
    delete(b.made_variants)
    ksess.session_destroy(&b.s)
}

// Deliver every queued message (including ones queued by handling) until the
// network is quiet. `to == BROADCAST_PEER` reaches everyone but the sender,
// matching the transport's relay semantics.
pump :: proc(boxes: []^Peer_Box) {
    for progress := true; progress; {
        progress = false

        for b in boxes {
            for len(b.out) > 0 {
                e := b.out[0]
                ordered_remove(&b.out, 0)

                for dst in boxes {
                    if dst.peer == b.peer {
                        continue
                    }

                    if e.to == ksess.BROADCAST_PEER || dst.peer == e.to {
                        r := knet.reader_make(e.data)
                        ksess.session_handle_packet(&dst.s, b.peer, &r, e.channel)
                    }
                }

                delete(e.data)
                progress = true
            }
        }
    }
}

drain :: proc(s: ^ksess.Session) -> [dynamic]ksess.Event {
    evs := make([dynamic]ksess.Event, context.temp_allocator)

    for {
        ev, ok := ksess.session_poll(s)

        if !ok {
            break
        }

        append(&evs, ev)
    }

    return evs
}

TOKEN_ALICE :: u64(0xA11CE)
TOKEN_BOB :: u64(0xB0B)

@(test)
session_reset_clears_the_run_but_preserves_wiring :: proc(t: ^testing.T) {
    Loadout :: struct {
        color: u8,
    }

    host: Peer_Box
    box_make(&host, 1)
    defer box_destroy(&host)

    ksess.session_configure(&host.s, {max_players = 7, tick_hz = 30})
    ksess.session_profile_install(&host.s, Loadout)
    ksess.session_set_type_stream_hz(&host.s, BOT_TYPE, 12)
    ksess.session_host_start(&host.s, "first")
    testing.expect(t, host.s.ran)
    testing.expect_value(t, ksess.session_count(&host.s), 1)

    ksess.session_reset(&host.s)
    ksess.session_reset(&host.s) // the facade's detach is idempotent
    testing.expect(t, !host.s.ran)
    testing.expect_value(t, ksess.session_count(&host.s), 0)
    testing.expect_value(t, host.s.cfg.max_players, 7)
    testing.expect_value(t, host.s.cfg.tick_hz, 30)

    // A fresh start resolves the retained config and profile type. The type
    // stream row is pre-start wiring too; reaching the typed profile accessor
    // without an assertion proves session_destroy was not used by reset.
    ksess.session_host_start(&host.s, "second")
    testing.expect_value(t, ksess.session_tick_hz(&host.s), 30)
    mine := ksess.session_profile_mine(&host.s, Loadout)
    mine.color = 4
    got, ok := ksess.session_profile_of(&host.s, host.s.me, Loadout)
    testing.expect(t, ok)
    testing.expect_value(t, got.color, u8(4))
}

@(test)
join_builds_the_roster_everywhere :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    ksess.session_host_start(&host.s, "hosty")
    testing.expect_value(t, host.s.me, knet.Player_Id(1))
    testing.expect_value(t, ksess.session_count(&host.s), 1)

    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    testing.expect_value(t, alice.s.me, knet.Player_Id(2))
    testing.expect(t, alice.s.joined)
    testing.expect_value(t, ksess.session_count(&alice.s), 2) // host + self
    hp, _ := ksess.session_player(&alice.s, 1)
    testing.expect_value(t, hp.name, "hosty")
    // The welcome names the hosting seat, so a client's lobby can crown it.
    testing.expect_value(t, ksess.session_host(&alice.s), knet.Player_Id(1))
    testing.expect_value(t, ksess.session_host(&host.s), knet.Player_Id(1))

    aev := drain(&alice.s)
    testing.expect_value(t, len(aev), 3) // SEATED, WELCOME, then the join-time stats snapshot
    se, seated := aev[0].(ksess.Ev_Seated)
    testing.expect(t, seated && se.me == 2, "the seat comes first, every role's own moment")
    _, welcomed := aev[1].(ksess.Ev_Welcomed)
    testing.expect(t, welcomed)
    _, statsed := aev[2].(ksess.Ev_Stats_Updated)
    testing.expect(t, statsed, "the scoreboard rides along with the welcome")

    hev := drain(&host.s)
    testing.expect_value(t, len(hev), 2) // the host's own SEATED (from host_start), then alice's join
    hse, hseated := hev[0].(ksess.Ev_Seated)
    testing.expect(t, hseated && hse.me == 1, "the host is seated too — at host_start")
    j, joined := hev[1].(ksess.Ev_Player_Joined)
    testing.expect(t, joined && j.id == 2 && !j.rejoin)

    // Bob joins: alice must hear about him WITHOUT rejoining anything.
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)

    testing.expect_value(t, bob.s.me, knet.Player_Id(3))
    testing.expect_value(t, ksess.session_count(&bob.s), 3)
    testing.expect_value(t, ksess.session_count(&alice.s), 3)
    bp, _ := ksess.session_player(&alice.s, 3)
    testing.expect_value(t, bp.name, "bob")
    testing.expect(t, bp.connected)
    testing.expect_value(t, ksess.session_host(&bob.s), knet.Player_Id(1))

    aev2 := drain(&alice.s)
    testing.expect_value(t, len(aev2), 1)
    j2, _ := aev2[0].(ksess.Ev_Player_Joined)
    testing.expect(t, j2.id == 3 && !j2.rejoin)
}

@(test)
reconnect_reclaims_identity :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump([]^Peer_Box{&host, &alice, &bob})
    drain(&host.s)
    drain(&alice.s)
    drain(&bob.s)

    // Bob's transport drops. He stays in every roster, disconnected.
    ksess.session_peer_disconnected(&host.s, 200)
    pump([]^Peer_Box{&host, &alice})

    hleft := drain(&host.s)
    testing.expect_value(t, len(hleft), 1)
    l, _ := hleft[0].(ksess.Ev_Player_Left)
    testing.expect_value(t, l.id, knet.Player_Id(3))
    bp, still := ksess.session_player(&alice.s, 3)
    testing.expect(t, still, "departed players stay in the roster")
    testing.expect(t, !bp.connected)
    testing.expect_value(t, ksess.session_count(&host.s, connected_only = true), 2)
    drain(&alice.s)

    // Bob returns — NEW process, NEW transport peer, SAME persisted token.
    bob2: Peer_Box
    box_make(&bob2, 300)
    defer box_destroy(&bob2)
    ksess.session_client_start(&bob2.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob2.s)
    pump([]^Peer_Box{&host, &alice, &bob2})

    testing.expect_value(t, bob2.s.me, knet.Player_Id(3)) // identity reclaimed
    testing.expect_value(t, ksess.session_count(&host.s, connected_only = true), 3)

    hj := drain(&host.s)
    testing.expect_value(t, len(hj), 1)
    j, _ := hj[0].(ksess.Ev_Player_Joined)
    testing.expect(t, j.id == 3 && j.rejoin, "host must see a REJOIN, not a new player")
    aj := drain(&alice.s)
    testing.expect_value(t, len(aj), 1)
    ja, _ := aj[0].(ksess.Ev_Player_Joined)
    testing.expect(t, ja.id == 3 && ja.rejoin)
    rb, _ := ksess.session_player(&alice.s, 3)
    testing.expect(t, rb.connected)

    // The host never allocated a fourth id for the returning bob.
    testing.expect_value(t, host.s.next_player, knet.Player_Id(4))
}

@(test)
doppelganger_same_token_fresh_seat :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump([]^Peer_Box{&host, &alice})
    drain(&host.s)
    drain(&alice.s)

    // The same token arrives from a NEW peer while alice's seat is still
    // CONNECTED. The wire cannot tell a crashed-socket zombie from a LIVE
    // second instance sharing the identity file (same-origin storage hands
    // every browser tab the same token), so a live seat is never hijacked:
    // the newcomer is seated FRESH. The transport reaps real zombies within
    // seconds and a disconnected seat reclaims as ever.
    alice2: Peer_Box
    box_make(&alice2, 400)
    defer box_destroy(&alice2)
    ksess.session_client_start(&alice2.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice2.s)
    pump([]^Peer_Box{&host, &alice2})

    testing.expect_value(t, alice2.s.me, knet.Player_Id(3)) // a fresh seat, not alice's
    p, _ := ksess.session_player(&host.s, 2)
    testing.expect_value(t, p.peer, 100) // the live seat is untouched
    testing.expect(t, p.connected)
    hj := drain(&host.s)
    testing.expect_value(t, len(hj), 1)
    j, _ := hj[0].(ksess.Ev_Player_Joined)
    testing.expect(t, j.id == 3 && !j.rejoin, "the doppelganger is a NEW player, not a rejoin")

    // The zombie's eventual transport timeout reaps the OLD seat normally.
    ksess.session_peer_disconnected(&host.s, 100)
    p2, _ := ksess.session_player(&host.s, 2)
    testing.expect(t, !p2.connected, "the stale seat dies with its own peer")

    // The shared token now maps to the NEWEST seat: once the doppelganger
    // drops too, a reconnect reclaims id 3 — id 2 is abandoned for good.
    ksess.session_peer_disconnected(&host.s, 400)
    drain(&host.s)
    alice3: Peer_Box
    box_make(&alice3, 500)
    defer box_destroy(&alice3)
    ksess.session_client_start(&alice3.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice3.s)
    pump([]^Peer_Box{&host, &alice3})
    testing.expect_value(t, alice3.s.me, knet.Player_Id(3))
}

@(test)
graceful_bye_and_host_loss :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump([]^Peer_Box{&host, &alice})
    drain(&host.s)
    drain(&alice.s)

    // Polite exit: BYE lands as an immediate departure.
    ksess.session_client_leave(&alice.s)
    pump([]^Peer_Box{&host, &alice})
    hev := drain(&host.s)
    testing.expect_value(t, len(hev), 1)
    l, left := hev[0].(ksess.Ev_Player_Left)
    testing.expect(t, left && l.id == 2)

    // The later transport disconnect for the same peer is a no-op.
    ksess.session_peer_disconnected(&host.s, 100)
    testing.expect_value(t, len(drain(&host.s)), 0)

    // Client side: the host's peer dropping ends the run.
    ksess.session_peer_disconnected(&alice.s, ksess.HOST_PEER)
    aev := drain(&alice.s)
    testing.expect_value(t, len(aev), 1)
    _, over := aev[0].(ksess.Ev_Host_Left)
    testing.expect(t, over)
}

@(test)
rename_on_rejoin :: proc(t: ^testing.T) {
    host: Peer_Box
    box_make(&host, 1)
    defer box_destroy(&host)
    ksess.session_host_start(&host.s, "hosty")

    alice: Peer_Box
    box_make(&alice, 100)
    defer box_destroy(&alice)
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump([]^Peer_Box{&host, &alice})
    ksess.session_peer_disconnected(&host.s, 100)

    // Same identity, new display name: the token wins, the name refreshes.
    alice2: Peer_Box
    box_make(&alice2, 101)
    defer box_destroy(&alice2)
    ksess.session_client_start(&alice2.s, TOKEN_ALICE, "alicia")
    ksess.session_client_join(&alice2.s)
    pump([]^Peer_Box{&host, &alice2})

    testing.expect_value(t, alice2.s.me, knet.Player_Id(2))
    p, _ := ksess.session_player(&host.s, 2)
    testing.expect_value(t, p.name, "alicia")
}

// ---- the replicated world through the session ---------------------------------
//
// The session owns registry + command ctx + ticker (the three-peer test's node,
// promoted). One fixture entity exercises the whole loop: host deltas,
// predicted commands with confirm/reject events, owner streams, clock pings.

Bot :: struct {
    hp: i32,
    x:  f32,
}

bot_cmd_hit :: proc(entity: rawptr, r: ^knet.Reader, env: ^knet.Command_Env) -> bool {
    b := cast(^Bot)entity
    amount := knet.read_i32(r)

    if r.err {
        return false
    }

    if b.hp <= amount {
        return false
    } // can't drop to/below zero: reject

    b.hp -= amount
    return true
}

// File-scope like generated code: the registry and factories keep pointers.
bot_fields := [?]knet.Field_Desc {
    {offset = offset_of(Bot, hp), size = size_of(i32)},
    {offset = offset_of(Bot, x), size = size_of(f32), flags = {.Interp, .Owner_Stream}, lerp = .F32},
}
bot_desc := knet.Entity_Desc {
    fields = bot_fields[:],
}
BOT_HIT :: knet.Cmd_Id(0x6232) // hash-sized like a generated id — the suite rides the production shape
bot_cmds := [?]knet.Command_Desc {
    {name = "hit", id = BOT_HIT, policy = knet.ACTION_ANY_SEAT_PREDICTED, invoke = bot_cmd_hit},
}

// The hp edge hook, hand-built like generated code would be: cast, deref old,
// record. Living on the SHARED set means every kitsession scenario (spawns,
// reconnects, migration, interest) exercises the edge machinery incidentally.
bot_hp_edge_thunk :: proc(entity: rawptr, game: rawptr, old: rawptr) {
    b := cast(^Peer_Box)game // the factory user — the same `game` a _then receives
    b.edge_fires += 1
    b.edge_old = (cast(^i32)old)^
    b.edge_new = (cast(^Bot)entity).hp
}

bot_edges := [?]knet.Edge_Desc{{field = 0, fire = bot_hp_edge_thunk}}
bot_command_set := knet.Command_Set {
    entity_desc = &bot_desc,
    commands    = bot_cmds[:],
    edges       = bot_edges[:],
}

BOT_TYPE :: ksess.Entity_Type(7)
UNKNOWN_TYPE :: ksess.Entity_Type(99)

// The OWNER-LANE EDGE probe: a body whose `lap` is a DISCRETE owner-streamed
// counter (no interp — the one-shot idiom: dash, jump, emote; the owner bumps
// it, every screen edges on it) beside an interpolated owner-streamed `x`.
// scriptgen refuses an edge only on the INTERPOLATED owner field; this desc is
// what it generates for the discrete one.
Lapper :: struct {
    lap: u8,
    x:   f32,
}

lapper_fields := [?]knet.Field_Desc {
    {offset = offset_of(Lapper, lap), size = size_of(u8), flags = {.Owner_Stream}},
    // x ships as a HALF FLOAT (scrapyard's runners do): the wire bytes are not the
    // struct bytes, so any history that stores wire bytes in a struct-layout ring
    // trips here (the bounds trap the lance act caught).
    {offset = offset_of(Lapper, x), size = size_of(f32), flags = {.Interp, .Owner_Stream}, lerp = .F32, wire = .F16},
}
lapper_desc := knet.Entity_Desc {
    fields = lapper_fields[:],
}

lapper_lap_edge_thunk :: proc(entity: rawptr, game: rawptr, old: rawptr) {
    b := cast(^Peer_Box)game
    b.lap_fires += 1
    b.lap_old = (cast(^u8)old)^
    b.lap_new = (cast(^Lapper)entity).lap
}

lapper_edges := [?]knet.Edge_Desc{{field = 0, fire = lapper_lap_edge_thunk}}
lapper_command_set := knet.Command_Set {
    entity_desc = &lapper_desc,
    edges       = lapper_edges[:],
}
LAP_TYPE :: ksess.Entity_Type(11)

// The client-side factory: heap-allocate a Bot for BOT_TYPE, refuse the rest.
box_make_entity :: proc(
    user: rawptr,
    type: ksess.Entity_Type,
    id: knet.Net_Id,
    owner: knet.Player_Id,
    variant: ksess.Scene_Variant,
) -> (
    rawptr,
    ^knet.Command_Set,
) {
    if variant != ksess.DEFAULT_SCENE_VARIANT {
        return nil, nil
    }

    b := cast(^Peer_Box)user

    if type == LAP_TYPE {
        l := new(Lapper)
        b.laps[id] = l
        return l, &lapper_command_set
    }

    if type != BOT_TYPE {
        return nil, nil
    }

    bot := new(Bot)
    b.bots[id] = bot
    return bot, &bot_command_set
}

// The free half. `b.bots` is not a convenience index — it is the OWNERSHIP
// RECORD, and the `ok` is load-bearing: session_despawn runs this proc on the
// HOST too (symmetric teardown, so node/map cleanup is written once), and the
// host's entities in this suite are stack locals handed to session_spawn
// (`b1 := Bot{...}; session_spawn(&host.s, BOT_TYPE, &b1, ...)`). A blind
// `free(entity)` here freed a stack address and the test runner's tracking
// allocator said so — `bad free @ 0x16E61DB58`, a live diagnostic for as long
// as this suite has had a factory. Free only what THIS factory made; anything
// else belongs to whoever spawned it. Real games want the same shape: the
// lookup that tells you the entity is yours is the one that licenses the free.
box_free_entity :: proc(user: rawptr, id: knet.Net_Id, entity: rawptr) {
    b := cast(^Peer_Box)user
    delete_key(&b.made_variants, id)

    if l, is_lap := b.laps[id]; is_lap {
        assert(rawptr(l) == entity, "the factory's record and the session disagree about this id")
        delete_key(&b.laps, id)
        free(entity)
        b.freed += 1
        return
    }

    mine, ok := b.bots[id]

    if !ok {
        return // host-side session_spawn entity — the game owns that memory, not us
    }

    assert(rawptr(mine) == entity, "the factory's record and the session disagree about this id")
    delete_key(&b.bots, id)
    free(entity)
    b.freed += 1
}

// Advance both peers' sessions one net tick's worth and deliver the traffic.
step :: proc(boxes: []^Peer_Box, now: ^f64) {
    now^ += 0.05 // exactly one 20 Hz tick

    for b in boxes {
        _, _ = ksess.session_tick(&b.s, 0.05, now^)
    }

    pump(boxes)
}

@(test)
action_receipts_poll_authority_verdicts :: proc(t: ^testing.T) {
    box: Peer_Box
    box_make(&box, 1)
    defer box_destroy(&box)
    ksess.session_host_start(&box.s, "receipt-host")

    // Authority-local answers are already final and consume no watched slot.
    applied := ksess.session_action_receipt(&box.s, knet.action_outcome(.Applied))

    if verdict, ready := ksess.session_action_poll(&box.s, applied); testing.expect(t, ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Accepted)
        testing.expect_value(t, verdict.reason, knet.Action_Reject_Reason.None)
    }

    refused := ksess.session_action_receipt(&box.s, knet.action_outcome(.Rejected, .Access))

    if verdict, ready := ksess.session_action_poll(&box.s, refused); testing.expect(t, ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Rejected)
        testing.expect_value(t, verdict.reason, knet.Action_Reject_Reason.Access)
    }

    // Equal raw sequences on the two execution models are different asks.
    immediate := ksess.session_action_receipt(&box.s, knet.action_outcome(.Predicted, seq = 17, model = .Immediate))
    scheduled := ksess.session_action_receipt(&box.s, knet.action_outcome(.Predicted, seq = 17, model = .Scheduled))

    if verdict, ready := ksess.session_action_poll(&box.s, immediate); testing.expect(t, !ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Pending)
    }

    if verdict, ready := ksess.session_action_poll(&box.s, scheduled); testing.expect(t, !ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Pending)
    }

    ksess.session_action_resolved(&box.s, .Immediate, 17, 101, 7, .None)

    if verdict, ready := ksess.session_action_poll(&box.s, immediate); testing.expect(t, ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Accepted)
    }

    // Resolving Immediate 17 must not wake Scheduled 17.
    if verdict, ready := ksess.session_action_poll(&box.s, scheduled); testing.expect(t, !ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Pending)
    }

    ksess.session_action_resolved(&box.s, .Scheduled, 17, 101, 7, .Rate)

    if verdict, ready := ksess.session_action_poll(&box.s, scheduled); testing.expect(t, ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Rejected)
        testing.expect_value(t, verdict.reason, knet.Action_Reject_Reason.Rate)
    }

    // A result that lands before receipt registration is retained in the small
    // race cache, including its full rejection reason.
    ksess.session_action_resolved(&box.s, .Immediate, 22, 102, 8, .Timeout)
    race_closed := ksess.session_action_receipt(&box.s, knet.action_outcome(.Predicted, seq = 22, model = .Immediate))

    if verdict, ready := ksess.session_action_poll(&box.s, race_closed); testing.expect(t, ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Rejected)
        testing.expect_value(t, verdict.reason, knet.Action_Reject_Reason.Timeout)
    }

    // Receipt lifetime is explicit, and no receipt may cross the run reset.
    forgotten := ksess.session_action_receipt(&box.s, knet.action_outcome(.Predicted, seq = 30, model = .Immediate))
    ksess.session_action_forget(&box.s, forgotten)

    if verdict, ready := ksess.session_action_poll(&box.s, forgotten); testing.expect(t, ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Unavailable)
    }

    bounded: [ksess.MAX_ACTION_RECEIPTS]ksess.Action_Receipt

    for i in 0 ..< len(bounded) {
        bounded[i] = ksess.session_action_receipt(
            &box.s,
            knet.action_outcome(.Predicted, seq = u32(1000 + i), model = .Immediate),
        )
    }

    overflow := ksess.session_action_receipt(&box.s, knet.action_outcome(.Predicted, seq = 2000, model = .Immediate))

    if verdict, ready := ksess.session_action_poll(&box.s, overflow); testing.expect(t, ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Unavailable)
    }

    for receipt in bounded {
        ksess.session_action_forget(&box.s, receipt)
    }

    stale := ksess.session_action_receipt(&box.s, knet.action_outcome(.Predicted, seq = 31, model = .Immediate))
    ksess.session_reset(&box.s)

    if verdict, ready := ksess.session_action_poll(&box.s, stale); testing.expect(t, ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Unavailable)
    }
}

@(test)
unsent_spawn_draft_can_cancel_without_becoming_world_state :: proc(t: ^testing.T) {
    box: Peer_Box
    box_make(&box, 1)
    defer box_destroy(&box)
    ksess.session_host_start(&box.s, "draft-host")

    entity, id := ksess.session_spawn_make(&box.s, BOT_TYPE)
    testing.expect(t, entity != nil)
    testing.expect(t, ksess.session_spawn_pending(&box.s, id))
    testing.expect(t, box.bots[id] != nil)
    ksess.session_despawn(&box.s, id)
    testing.expect(t, !ksess.session_spawn_pending(&box.s, id))
    testing.expect(t, box.bots[id] == nil)
    testing.expect_value(t, box.freed, 1)
}

@(test)
canceling_a_live_draft_does_not_publish_lifecycle_events :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}
    probe := Born_Probe {
        s = &host.s,
    }
    defer delete(probe.got)
    ksess.session_set_born(&host.s, &probe, born_probe_hook)
    ksess.session_host_start(&host.s, "host")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    drain(&host.s)
    drain(&alice.s)

    before := host.sent
    draft, id := ksess.session_spawn_make(&host.s, BOT_TYPE, owner = alice.s.me)
    (cast(^Bot)draft).hp = 19
    ksess.session_set_owner(&host.s, id, host.s.me)
    ksess.session_set_blob(&host.s, id, transmute([]u8)string("draft"))
    testing.expect_value(t, len(probe.got), 0)
    ksess.session_despawn(&host.s, id)
    ksess.session_spawn_send(&host.s, id) // a canceled id cannot be published
    testing.expect(t, host.freed == 1, "cancel still runs the local factory cleanup")
    testing.expect(t, host.bots[id] == nil && !ksess.session_spawn_pending(&host.s, id))
    testing.expect(t, len(probe.got) == 0, "a canceled draft is never born")
    testing.expect(t, host.sent == before, "a canceled draft sends neither spawn nor despawn")
    testing.expect(t, len(drain(&host.s)) == 0, "host observers never see the draft")
    pump(boxes)
    testing.expect(t, len(drain(&alice.s)) == 0, "remote observers never see the draft")
    testing.expect_value(t, len(alice.bots), 0)
    testing.expect_value(t, alice.freed, 0)

    // A committed spawn still publishes its initialized state and normal
    // despawn on both peers. Cancellation must not suppress that lifecycle.
    made, committed := ksess.session_spawn_make(&host.s, BOT_TYPE, owner = alice.s.me)
    (cast(^Bot)made).hp = 23
    ksess.session_set_owner(&host.s, committed, host.s.me)
    ksess.session_set_blob(&host.s, committed, transmute([]u8)string("initial blob"))
    testing.expect_value(t, host.sent, before)
    testing.expect_value(t, len(drain(&host.s)), 0)
    ksess.session_spawn_send(&host.s, committed)
    sent := host.sent
    ksess.session_spawn_send(&host.s, committed)
    testing.expect_value(t, host.sent, sent)
    testing.expect_value(t, len(probe.got), 1)
    testing.expect_value(t, probe.hp_at_born, i32(23))
    pump(boxes)

    if remote, ok := alice.bots[committed]; testing.expect(t, ok) {
        testing.expect_value(t, remote.hp, i32(23))
    }

    testing.expect_value(t, ksess.session_owner_of(&alice.s, committed), host.s.me)
    testing.expect_value(t, string(ksess.session_blob(&alice.s, committed)), "initial blob")

    born := 0

    for ev in drain(&alice.s) {
        if spawn, ok := ev.(ksess.Ev_Spawned); ok && spawn.id == committed {
            born += 1
        }
    }

    testing.expect_value(t, born, 1)
    ksess.session_despawn(&host.s, committed)
    host_despawned := 0

    for ev in drain(&host.s) {
        if gone, ok := ev.(ksess.Ev_Despawned); ok && gone.id == committed {
            host_despawned += 1
        }
    }

    testing.expect_value(t, host_despawned, 1)
    pump(boxes)
    remote_despawned := 0

    for ev in drain(&alice.s) {
        if gone, ok := ev.(ksess.Ev_Despawned); ok && gone.id == committed {
            remote_despawned += 1
        }
    }

    testing.expect_value(t, remote_despawned, 1)
    testing.expect_value(t, alice.freed, 1)
    testing.expect(t, alice.bots[committed] == nil)
}

@(test)
drafts_are_omitted_from_initial_world_late_join_and_save :: proc(t: ^testing.T) {
    host, alice, bob, restored: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    box_make(&restored, 1)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    defer box_destroy(&restored)
    boxes := []^Peer_Box{&host, &alice, &bob}
    ksess.session_host_start(&host.s, "host")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    ready, live_id := ksess.session_spawn_make(&host.s, BOT_TYPE)
    (cast(^Bot)ready).hp = 11
    ksess.session_spawn_send(&host.s, live_id)
    draft, canceled_id := ksess.session_spawn_make(&host.s, BOT_TYPE)
    (cast(^Bot)draft).hp = 55
    later, later_id := ksess.session_spawn_make(&host.s, BOT_TYPE)
    (cast(^Bot)later).hp = 17
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    testing.expect_value(t, len(alice.bots), 1)
    testing.expect(t, alice.bots[live_id] != nil)
    testing.expect(t, alice.bots[canceled_id] == nil && alice.bots[later_id] == nil)

    snapshot := knet.writer_make()
    defer knet.writer_destroy(&snapshot)
    ksess.session_snapshot(&host.s, &snapshot)

    if testing.expect(t, ksess.session_host_resume(&restored.s, host.s.me, "host", knet.writer_bytes(&snapshot))) {
        testing.expect_value(t, len(restored.bots), 1)
        testing.expect(t, restored.bots[live_id] != nil)
        testing.expect(t, restored.bots[canceled_id] == nil && restored.bots[later_id] == nil)
        testing.expect(t, restored.s.reg.next_id > later_id)
    }

    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)
    testing.expect_value(t, len(bob.bots), 1)
    testing.expect(t, bob.bots[live_id] != nil)
    testing.expect(t, bob.bots[canceled_id] == nil && bob.bots[later_id] == nil)
    drain(&host.s)
    drain(&alice.s)
    drain(&bob.s)
    before := host.sent
    ksess.session_despawn(&host.s, canceled_id)
    testing.expect_value(t, host.sent, before)
    testing.expect_value(t, len(drain(&host.s)), 0)
    pump(boxes)
    testing.expect_value(t, len(drain(&alice.s)), 0)
    testing.expect_value(t, len(drain(&bob.s)), 0)
    ksess.session_spawn_send(&host.s, later_id)
    pump(boxes)

    for client in ([]^Peer_Box{&alice, &bob}) {
        testing.expect_value(t, len(client.bots), 2)

        if entity, ok := client.bots[later_id]; testing.expect(t, ok) {
            testing.expect_value(t, entity.hp, i32(17))
        }

        testing.expect(t, client.bots[canceled_id] == nil)
    }
}

@(test)
draft_pump_guard_preserves_privacy_with_assertions_disabled :: proc(t: ^testing.T) {
    when ODIN_DISABLE_ASSERT {
        host: Peer_Box
        box_make(&host, 1)
        defer box_destroy(&host)
        ksess.session_host_start(&host.s, "host")
        ksess.session_start_replicating(&host.s)
        draft, id := ksess.session_spawn_make(&host.s, BOT_TYPE, owner = host.s.me)
        (cast(^Bot)draft).hp = 9
        tick, now, before := host.s.ticker.tick, host.s.now, host.sent
        ticks, sampled := ksess.session_tick(&host.s, 1, 100)
        testing.expect_value(t, ticks, 0)
        testing.expect_value(t, sampled, 0)
        testing.expect_value(t, host.s.ticker.tick, tick)
        testing.expect_value(t, host.s.now, now)
        testing.expect_value(t, host.sent, before)
        ksess.session_despawn(&host.s, id)
        ticks, _ = ksess.session_tick(&host.s, 0.05, 100)
        testing.expect(t, ticks > 0)
    }
}

@(test)
net_events_route_audience_and_presentation_clock :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    host_log, alice_log: Net_Event_Log
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    ksess.session_set_net_events(&host.s, &host_log, net_event_table[:])
    ksess.session_set_net_events(&alice.s, &alice_log, net_event_table[:])
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "host")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    drain(&host.s)
    drain(&alice.s)

    body := Bot {
        hp = 10,
    }
    id := ksess.session_spawn(&host.s, BOT_TYPE, &body, &bot_command_set, owner = alice.s.me)
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    drain(&alice.s)

    // Establish both sessions' monotonic clock before announcements.
    _, _ = ksess.session_tick(&host.s, 0, 100)
    _, _ = ksess.session_tick(&alice.s, 0, 100)
    args := knet.writer_make()
    defer knet.writer_destroy(&args)

    // Everyone + anchored: Alice owns/draws the anchor live, so her received
    // copy fires at the next frame drain. The host watches her interpolated
    // stream and holds its local copy by interp_delay.
    knet.write_u8(&args, 1)
    testing.expect(t, ksess.session_net_event_emit(&host.s, NET_EVENT_ALL, id, knet.writer_bytes(&args)))
    pump(boxes)
    testing.expect_value(t, host_log.fires, 0)
    testing.expect_value(t, alice_log.fires, 0)
    _, _ = ksess.session_tick(&alice.s, 0, 100)
    testing.expect_value(t, alice_log.fires, 1)
    testing.expect(t, alice_log.mine)
    testing.expect_value(t, alice_log.anchor, id)
    _, _ = ksess.session_tick(&host.s, 0, 100.05)
    testing.expect_value(t, host_log.fires, 0)
    _, _ = ksess.session_tick(&host.s, 0, 100 + ksess.session_interp_delay(&host.s))
    testing.expect_value(t, host_log.fires, 1)
    testing.expect(t, !host_log.mine)

    // Owner audience sends only Alice. The host neither presents nor queues.
    knet.writer_reset(&args)
    knet.write_u8(&args, 2)
    testing.expect(t, ksess.session_net_event_emit(&host.s, NET_EVENT_OWNER, id, knet.writer_bytes(&args)))
    pump(boxes)
    _, _ = ksess.session_tick(&alice.s, 0, 101)
    testing.expect_value(t, alice_log.fires, 2)
    testing.expect_value(t, alice_log.code, u8(2))
    testing.expect_value(t, host_log.fires, 1)

    // Static observers excludes the announcing authority and reaches Alice
    // immediately on her next session frame. It is never join-replayed.
    knet.writer_reset(&args)
    knet.write_u8(&args, 3)
    testing.expect(
        t,
        ksess.session_net_event_emit(&host.s, NET_EVENT_STATIC_OBSERVERS, args = knet.writer_bytes(&args)),
    )
    pump(boxes)
    _, _ = ksess.session_tick(&alice.s, 0, 102)
    testing.expect_value(t, alice_log.fires, 3)
    testing.expect_value(t, alice_log.code, u8(3))
    testing.expect_value(t, alice_log.anchor, knet.NET_ID_INVALID)
    testing.expect_value(t, host_log.fires, 1)

    // A delayed occurrence belongs to this run. Reset drops it rather than
    // firing presentation into a replacement world.
    knet.writer_reset(&args)
    knet.write_u8(&args, 4)
    testing.expect(t, ksess.session_net_event_emit(&host.s, NET_EVENT_ALL, id, knet.writer_bytes(&args)))
    ksess.session_reset(&host.s)
    _, _ = ksess.session_tick(&host.s, 0, 200)
    testing.expect_value(t, host_log.fires, 1)
}

@(test)
world_over_the_session :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    drain(&host.s)
    drain(&alice.s)

    // World setup: the host spawns its own entity; going live ships SES_WORLD
    // and alice's FACTORY creates her copy. Alice owns the bot's streamed x.
    hbot := Bot {
        hp = 10,
        x  = 1,
    }
    id := ksess.session_spawn(&host.s, BOT_TYPE, &hbot, &bot_command_set, owner = alice.s.me)
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    abot := alice.bots[id]
    testing.expect(t, abot != nil, "the factory must have made alice's bot")
    testing.expect_value(t, abot.hp, i32(10))
    testing.expect_value(t, abot.x, f32(1))
    drain(&alice.s) // Ev_Spawned

    now := 100.0

    // HOST STATE: a host-side mutation deltas out on the next net tick.
    hbot.hp = 8
    step(boxes, &now)
    testing.expect_value(t, abot.hp, i32(8))
    aev := drain(&alice.s)
    found_state := false

    for ev in aev {
        if st, ok := ev.(ksess.Ev_State_Applied); ok && st.entities == 1 {
            found_state = true
        }
    }

    testing.expect(t, found_state, "client must see the state batch land")

    // PREDICTED COMMAND, CONFIRM: alice hits for 3 — instant locally, host
    // executes, confirm event drains the pending.
    knet.command_begin(&alice.s.ctx, id, BOT_HIT)
    knet.write_i32(&alice.s.ctx.msg, 3)
    confirm_issue := knet.command_issue(&alice.s.ctx, abot, &bot_command_set, BOT_HIT)
    testing.expect(t, confirm_issue.prediction_applied)
    confirm_receipt := ksess.session_action_receipt(
        &alice.s,
        knet.action_outcome(.Predicted, seq = u32(confirm_issue.seq)),
    )
    _, confirm_ready_early := ksess.session_action_poll(&alice.s, confirm_receipt)
    testing.expect(t, !confirm_ready_early)
    testing.expect_value(t, abot.hp, i32(5))
    pump(boxes)
    testing.expect_value(t, hbot.hp, i32(5))

    if verdict, ready := ksess.session_action_poll(&alice.s, confirm_receipt); testing.expect(t, ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Accepted)
    }

    hev := drain(&host.s)
    exec_ok := false

    for ev in hev {
        if ex, ok := ev.(ksess.Ev_Command_Executed); ok && ex.reason == .None {
            exec_ok = true
        }
    }

    testing.expect(t, exec_ok)
    aev2 := drain(&alice.s)
    confirmed := false

    for ev in aev2 {
        if _, ok := ev.(ksess.Ev_Command_Confirmed); ok {
            confirmed = true
        }
    }

    testing.expect(t, confirmed)
    testing.expect_value(t, knet.pending_count(&alice.s.ctx.pending), 0)

    // PREDICTED COMMAND, REJECT: hitting for 5 would kill (hp 5) — alice's
    // stale-free prediction also rejects locally, the host's reject + truth
    // still settles it (and the event names the entity).
    knet.command_begin(&alice.s.ctx, id, BOT_HIT)
    knet.write_i32(&alice.s.ctx.msg, 5)
    reject_issue := knet.command_issue(&alice.s.ctx, abot, &bot_command_set, BOT_HIT)
    testing.expect(t, reject_issue.sent)
    testing.expect(t, !reject_issue.prediction_applied)
    reject_receipt := ksess.session_action_receipt(
        &alice.s,
        knet.action_outcome(.Rejected, .Predicate, u32(reject_issue.seq)),
    )
    testing.expect_value(t, abot.hp, i32(5)) // local revert
    pump(boxes)
    testing.expect_value(t, hbot.hp, i32(5)) // host rejected too

    if verdict, ready := ksess.session_action_poll(&alice.s, reject_receipt); testing.expect(t, ready) {
        testing.expect_value(t, verdict.state, ksess.Action_Verdict_State.Rejected)
        testing.expect_value(t, verdict.reason, knet.Action_Reject_Reason.Predicate)
    }

    aev3 := drain(&alice.s)
    rejected := false

    for ev in aev3 {
        if rj, ok := ev.(ksess.Ev_Command_Rejected); ok && rj.entity == id {
            testing.expect_value(t, rj.reason, knet.Action_Reject_Reason.Predicate)
            testing.expect_value(t, rj.cmd, u16(BOT_HIT))
            testing.expect_value(t, rj.model, knet.Action_Model.Immediate)
            rejected = true
        }
    }

    testing.expect(t, rejected)
    drain(&host.s)

    // Flush the delta the command's hp mutation legitimately owes (it goes out
    // on the next net tick), so the stream section below can assert silence.
    step(boxes, &now)
    drain(&alice.s)

    // OWNER STREAM: alice owns x — she writes it, her session streams it, the
    // HOST samples it (the host is just another remote for owned fields).
    abot.x = 10
    step(boxes, &now) // stream snapshot t=now
    abot.x = 20
    step(boxes, &now) // second snapshot; host ring has a bracketing pair
    // Sample far enough past both snapshots to land on the newest.
    now += 1.0
    _, sampled := ksess.session_tick(&host.s, 0.0, now)
    testing.expect_value(t, sampled, 1)
    testing.expect_value(t, hbot.x, f32(20))
    // The host's OWN delta walk must never re-broadcast alice's stream.
    step(boxes, &now)
    aev4 := drain(&alice.s)

    for ev in aev4 {
        if _, ok := ev.(ksess.Ev_State_Applied); ok {
            testing.expect(t, false, "owner-streamed fields leaked into a host delta batch")
        }
    }

    // CLOCK: alice pings ~1/s once seated; the host answers; the estimate warms.
    for _ in 0 ..< 25 {     // > one ping interval of net ticks
        step(boxes, &now)
    }

    testing.expect(t, alice.s.pongs > 0, "ping/pong must feed the client clock")
    c := ksess.session_clock(&alice.s, ksess.HOST_PEER)
    testing.expect(t, c.initialized)
}

@(test)
commands_from_unseated_peers_are_dropped :: proc(t: ^testing.T) {
    host: Peer_Box
    box_make(&host, 1)
    defer box_destroy(&host)
    ksess.session_host_start(&host.s, "hosty")

    hbot := Bot {
        hp = 10,
    }
    id := ksess.session_spawn(&host.s, BOT_TYPE, &hbot, &bot_command_set)
    drain(&host.s) // the host hears its own spawn (Ev_Spawned = born, every peer)

    // A raw SES_CMD from a transport peer that never JOINed: dropped whole —
    // no execution, no result, no event.
    w := knet.writer_make()
    defer knet.writer_destroy(&w)
    knet.write_u8(&w, 6) // SES_CMD
    knet.write_net_id(&w, id)
    knet.write_u16(&w, 0)
    knet.write_u32(&w, 1)
    knet.write_i32(&w, 3)
    r := knet.reader_make(knet.writer_bytes(&w))
    ksess.session_handle_packet(&host.s, 666, &r)
    testing.expect_value(t, hbot.hp, i32(10))
    testing.expect_value(t, len(drain(&host.s)), 0)
}

// ---- spawn/despawn by type, drop-in join, reconnect reclaim --------------------

@(test)
spawn_and_despawn_via_factory :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    drain(&host.s)
    drain(&alice.s)

    // Pre-live spawn travels via SES_WORLD at go-live.
    b1 := Bot {
        hp = 30,
        x  = 3,
    }
    id1 := ksess.session_spawn(&host.s, BOT_TYPE, &b1, &bot_command_set)
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    testing.expect(t, alice.bots[id1] != nil)
    testing.expect_value(t, alice.bots[id1].hp, i32(30))

    // LIVE spawn: announced immediately (SES_SPAWN), snapshot included.
    b2 := Bot {
        hp = 55,
        x  = 5,
    }
    id2 := ksess.session_spawn(&host.s, BOT_TYPE, &b2, &bot_command_set)
    pump(boxes)
    testing.expect(t, alice.bots[id2] != nil)
    testing.expect_value(t, alice.bots[id2].hp, i32(55))
    spawned := 0

    for ev in drain(&alice.s) {
        if _, ok := ev.(ksess.Ev_Spawned); ok {
            spawned += 1
        }
    }

    testing.expect_value(t, spawned, 2)

    // Deltas reach the factory-made copy.
    now := 50.0
    b2.hp = 44
    step(boxes, &now)
    testing.expect_value(t, alice.bots[id2].hp, i32(44))

    // Despawn: removed everywhere, the factory's free runs, event fires.
    ksess.session_despawn(&host.s, id1)
    pump(boxes)
    testing.expect(t, alice.bots[id1] == nil)
    testing.expect_value(t, alice.freed, 1)
    despawned := false

    for ev in drain(&alice.s) {
        if d, ok := ev.(ksess.Ev_Despawned); ok && d.id == id1 {
            despawned = true
        }
    }

    testing.expect(t, despawned)
    testing.expect_value(t, knet.registry_count(&host.s.reg), 1)
    testing.expect_value(t, knet.registry_count(&alice.s.reg), 1)
}

@(test)
drop_in_join_gets_the_world :: proc(t: ^testing.T) {
    host: Peer_Box
    box_make(&host, 1)
    defer box_destroy(&host)
    ksess.session_host_start(&host.s, "hosty")

    // The run is ALREADY going: world spawned, live, and mutated — deltas have
    // been broadcast (to nobody) and shadows committed.
    b1 := Bot {
        hp = 30,
    }
    b2 := Bot {
        hp = 55,
    }
    id1 := ksess.session_spawn(&host.s, BOT_TYPE, &b1, &bot_command_set)
    id2 := ksess.session_spawn(&host.s, BOT_TYPE, &b2, &bot_command_set)
    ksess.session_start_replicating(&host.s)
    now := 50.0
    b1.hp = 25
    step([]^Peer_Box{&host}, &now)

    // Bob drops in mid-game: WELCOME, then the CURRENT world.
    bob: Peer_Box
    box_make(&bob, 200)
    defer box_destroy(&bob)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    boxes := []^Peer_Box{&host, &bob}
    pump(boxes)

    testing.expect(t, bob.s.joined)
    testing.expect(t, bob.bots[id1] != nil && bob.bots[id2] != nil)
    testing.expect_value(t, bob.bots[id1].hp, i32(25)) // post-mutation state
    testing.expect_value(t, bob.bots[id2].hp, i32(55))

    // And the ongoing delta stream just works for him.
    b2.hp = 40
    step(boxes, &now)
    testing.expect_value(t, bob.bots[id2].hp, i32(40))
}

@(test)
reconnect_reclaims_owned_entities :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    // Alice's pawn: host-spawned, owned by her — she streams its x.
    pawn := Bot {
        hp = 10,
        x  = 1,
    }
    id := ksess.session_spawn(&host.s, BOT_TYPE, &pawn, &bot_command_set, owner = alice.s.me)
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    now := 50.0
    alice.bots[id].x = 5
    step(boxes, &now)
    step(boxes, &now)
    now += 1.0
    _, _ = ksess.session_tick(&host.s, 0.0, now)
    testing.expect_value(t, pawn.x, f32(5)) // her stream reached the host

    // She vanishes; the world persists.
    ksess.session_peer_disconnected(&host.s, 100)

    // Fresh process, same token: seat reclaimed, WORLD recreates her pawn —
    // owned by HER id — and her stream authority resumes without ceremony.
    alice2: Peer_Box
    box_make(&alice2, 300)
    defer box_destroy(&alice2)
    ksess.session_client_start(&alice2.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice2.s)
    boxes2 := []^Peer_Box{&host, &alice2}
    pump(boxes2)

    testing.expect_value(t, alice2.s.me, knet.Player_Id(2))
    repawn := alice2.bots[id]
    testing.expect(t, repawn != nil, "the world snapshot must recreate her pawn")
    e, _ := knet.registry_get(&alice2.s.reg, id)
    testing.expect_value(t, e.owner, alice2.s.me)

    repawn.x = 77
    step(boxes2, &now)
    step(boxes2, &now)
    now += 1.0
    _, _ = ksess.session_tick(&host.s, 0.0, now)
    testing.expect_value(t, pawn.x, f32(77)) // authority reclaimed, stream flows
}

@(test)
unknown_entity_type_is_skipped :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    // One knowable bot, one type alice's factory refuses: the WORLD parse must
    // skip the stranger by length and still deliver the bot.
    known := Bot {
        hp = 30,
    }
    strange := Bot {
        hp = 66,
    }
    kid := ksess.session_spawn(&host.s, BOT_TYPE, &known, &bot_command_set)
    _ = ksess.session_spawn(&host.s, UNKNOWN_TYPE, &strange, &bot_command_set)
    ksess.session_start_replicating(&host.s)
    pump(boxes)

    testing.expect(t, alice.bots[kid] != nil, "known entity survives an unknown neighbor")
    testing.expect_value(t, alice.bots[kid].hp, i32(30))
    testing.expect_value(t, knet.registry_count(&alice.s.reg), 1)
}

// ---- the stat registry ---------------------------------------------------------

@(test)
stats_declare_accumulate_replicate :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    drain(&host.s)
    drain(&alice.s)

    kills := ksess.session_stat_column(&host.s, "kills")
    testing.expect_value(t, ksess.session_stat_column(&host.s, "kills"), kills) // idempotent
    testing.expect_value(t, kills, ksess.Stat_Col(2)) // handles are 1-based; handle 1 is always ping
    // Reading a player with no row yet (nil/missing map entry) is all zeros —
    // the three-peer test's crash reporter caught a compiler fault on the plain index.
    testing.expect_value(t, ksess.session_stat(&host.s, alice.s.me, kills), i64(0))

    ksess.session_start_replicating(&host.s)
    ksess.session_stat_add(&host.s, alice.s.me, kills, 2)
    ksess.session_stat_add(&host.s, host.s.me, kills, 1)

    // Stats ship on the low-rate tick (every 10 net ticks when dirty).
    now := 50.0

    for _ in 0 ..< 10 {
        step(boxes, &now)
    }

    akills, found := ksess.session_stat_find(&alice.s, "kills")
    testing.expect(t, found, "the schema must reach the client")
    testing.expect_value(t, ksess.session_stat(&alice.s, alice.s.me, akills), i64(2))
    testing.expect_value(t, ksess.session_stat(&alice.s, host.s.me, akills), i64(1))
    updated := false

    for ev in drain(&alice.s) {
        if _, ok := ev.(ksess.Ev_Stats_Updated); ok {
            updated = true
        }
    }

    testing.expect(t, updated)

    // Mid-run column declaration: the schema grows on the client too.
    deaths := ksess.session_stat_column(&host.s, "deaths")
    ksess.session_stat_set(&host.s, alice.s.me, deaths, 7)

    for _ in 0 ..< 10 {
        step(boxes, &now)
    }

    adeaths, dfound := ksess.session_stat_find(&alice.s, "deaths")
    testing.expect(t, dfound)
    testing.expect_value(t, ksess.session_stat(&alice.s, alice.s.me, adeaths), i64(7))
    testing.expect_value(t, ksess.session_stat(&alice.s, alice.s.me, akills), i64(2)) // untouched
}

@(test)
ping_stat_auto_feeds :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    ksess.session_start_replicating(&host.s)

    // Walk the host up to its ping tick, HOLD the traffic for 300ms of host
    // time (simulated latency), then deliver — the measured rtt must be the
    // gap the pong actually took on the host's clock.
    now := 50.0

    for _ in 0 ..< 5 {     // host ticks 1..5; ping goes out at tick 5
        now += 0.05
        _, _ = ksess.session_tick(&host.s, 0.05, now)
    }

    now += 0.3
    _, _ = ksess.session_tick(&host.s, 0.05, now) // host clock advances; ping still queued
    pump(boxes) // alice answers; host applies the pong at its CURRENT now

    c := ksess.session_clock(&host.s, 100)
    testing.expect(t, c.initialized, "host must measure its clients")
    testing.expect(t, c.rtt >= 0.29, "rtt must reflect the held round trip")

    // The next low-rate stats tick feeds the ping column and ships it.
    for _ in 0 ..< 10 {
        step(boxes, &now)
    }

    ping, found := ksess.session_stat_find(&alice.s, "ping")
    testing.expect(t, found)
    testing.expect(t, ksess.session_stat(&alice.s, alice.s.me, ping) >= 290, "alice sees her own measured ping")
}

@(test)
stats_survive_reconnect :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump([]^Peer_Box{&host, &alice})
    ksess.session_start_replicating(&host.s)

    kills := ksess.session_stat_column(&host.s, "kills")
    ksess.session_stat_set(&host.s, alice.s.me, kills, 5)

    // She drops; her stats stay on her PLAYER record, not her connection.
    ksess.session_peer_disconnected(&host.s, 100)
    testing.expect_value(t, ksess.session_stat(&host.s, 2, kills), i64(5))

    // Fresh process, same token: the join-time stats snapshot restores her
    // scoreboard row under the reclaimed identity.
    alice2: Peer_Box
    box_make(&alice2, 300)
    defer box_destroy(&alice2)
    ksess.session_client_start(&alice2.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice2.s)
    pump([]^Peer_Box{&host, &alice2})

    akills, found := ksess.session_stat_find(&alice2.s, "kills")
    testing.expect(t, found, "join-time stats snapshot must carry the schema")
    testing.expect_value(t, ksess.session_stat(&alice2.s, alice2.s.me, akills), i64(5))
}

// ---- backup hosting: the snapshot ships, and it is genuinely re-hostable -------

@(test)
backup_ships_to_the_eldest_client :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)
    ksess.session_start_replicating(&host.s)

    // The target-change trigger fires on the next low-rate tick — no waiting
    // out the full refresh interval for the FIRST backup.
    now := 50.0

    for _ in 0 ..< 10 {
        step(boxes, &now)
    }

    testing.expect(t, len(alice.s.backup) > 0, "the eldest client holds the blob")
    testing.expect_value(t, len(bob.s.backup), 0)
    got_ev := false

    for ev in drain(&alice.s) {
        if b, ok := ev.(ksess.Ev_Backup_Received); ok && b.size > 0 {
            got_ev = true
        }
    }

    testing.expect(t, got_ev)

    // The eldest leaves: the duty (and the blob) moves to the next client.
    ksess.session_peer_disconnected(&host.s, 100)

    for _ in 0 ..< 10 {
        step([]^Peer_Box{&host, &bob}, &now)
    }

    testing.expect(t, len(bob.s.backup) > 0, "the duty must move when the target leaves")
}

// ---- dedicated server: an infrastructure seat, and succession never arms -------

@(test)
dedicated_server_seat :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    ksess.session_host_start(&host.s, "tower", dedicated = true)
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)

    // The flag crossed the wire: a CLIENT sees the server's seat as
    // infrastructure (the welcome roster carried it), and itself as a person.
    sp, sok := ksess.session_player(&alice.s, host.s.me)
    testing.expect(t, sok, "the server seat is on the client roster")
    testing.expect(t, sp.dedicated, "the welcome carried the dedicated flag")
    ap, aok := ksess.session_player(&alice.s, alice.s.me)
    testing.expect(t, aok && !ap.dedicated, "a joiner is a person")

    // Player gates skip it: three seats on the wire, two players in the game
    // (the wire's view now spells players_only=false; the bare call IS the gate).
    testing.expect_value(t, ksess.session_count(&host.s, connected_only = true, players_only = false), 3)
    testing.expect_value(t, ksess.session_count(&host.s), 2)

    // SUCCESSION NEVER ARMS: replicate and run well past the first backup
    // window — no successor is named, no blob ships to anyone. (A dead
    // server restarts; migration answers a PLAYER-host leaving.)
    ksess.session_start_replicating(&host.s)
    now := 50.0

    for _ in 0 ..< 20 {
        step(boxes, &now)
    }

    testing.expect_value(t, len(alice.s.backup), 0)
    testing.expect_value(t, len(bob.s.backup), 0)

    for ev in drain(&host.s) {
        _, is_bt := ev.(ksess.Ev_Backup_Target)
        testing.expect(t, !is_bt, "a dedicated authority names no successor")
    }
}

@(test)
resume_run_from_backup :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    // A real run: two entities (one owned by bob), stats on the board.
    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)

    world_bot := Bot {
        hp = 30,
        x  = 3,
    }
    wid := ksess.session_spawn(&host.s, BOT_TYPE, &world_bot, &bot_command_set)
    pawn := Bot {
        hp = 10,
        x  = 1,
    }
    pid := ksess.session_spawn(&host.s, BOT_TYPE, &pawn, &bot_command_set, owner = bob.s.me)
    ksess.session_start_replicating(&host.s)

    kills := ksess.session_stat_column(&host.s, "kills")
    ksess.session_stat_set(&host.s, bob.s.me, kills, 9)
    world_bot.hp = 21 // post-spawn mutation: the backup must carry CURRENT state
    // The game's own campaign state rides every backup (the kit/save split).
    ksess.session_set_backup_blob(&host.s, nil, proc(user: rawptr, w: ^knet.Writer) {
        knet.write_u64(w, 0xCAFE)
    })

    now := 50.0

    for _ in 0 ..< 10 {
        step(boxes, &now)
    }

    testing.expect(t, len(alice.s.backup) > 0)

    // THE HOST DIES. Alice's game splits the backup into the campaign blob
    // and the snapshot, and resumes the run as the new host.
    game_blob, snap, pok := ksess.session_backup_parts(&alice.s) // copies — safe across the re-init
    testing.expect(t, pok, "the backup payload must split")
    br := knet.reader_make(game_blob)
    testing.expect_value(t, knet.read_u64(&br), u64(0xCAFE)) // the game's bytes round-trip
    old_me := alice.s.me

    host2: Peer_Box
    box_make(&host2, 1)
    defer box_destroy(&host2)
    testing.expect(t, ksess.session_host_resume(&host2.s, old_me, "alice", snap))

    // The roster survived: 3 players, only alice connected; identity table
    // intact for everyone who ever JOINed (the dead host has no token — v1).
    testing.expect_value(t, ksess.session_count(&host2.s, connected_only = false, players_only = false), 3)
    testing.expect_value(t, ksess.session_count(&host2.s, connected_only = true), 1)
    me, _ := ksess.session_player(&host2.s, old_me)
    testing.expect(t, me.connected && me.peer == ksess.HOST_PEER)

    // The world survived, through HER factory, with post-mutation values.
    rebot := host2.bots[wid]
    testing.expect(t, rebot != nil, "resume must recreate entities")
    testing.expect_value(t, rebot.hp, i32(21))
    k2, kfound := ksess.session_stat_find(&host2.s, "kills")
    testing.expect(t, kfound)
    testing.expect_value(t, ksess.session_stat(&host2.s, bob.s.me, k2), i64(9))

    // Bob rejoins the RESUMED run with his old token: same id, his stats, and
    // his OWNED pawn back under his authority — streams flow again.
    bob2: Peer_Box
    box_make(&bob2, 500)
    defer box_destroy(&bob2)
    ksess.session_client_start(&bob2.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob2.s)
    boxes2 := []^Peer_Box{&host2, &bob2}
    pump(boxes2)

    testing.expect_value(t, bob2.s.me, bob.s.me) // identity reclaimed across HOSTS
    repawn := bob2.bots[pid]
    testing.expect(t, repawn != nil)
    e, _ := knet.registry_get(&bob2.s.reg, pid)
    testing.expect_value(t, e.owner, bob2.s.me)
    bk, _ := ksess.session_stat_find(&bob2.s, "kills")
    testing.expect_value(t, ksess.session_stat(&bob2.s, bob2.s.me, bk), i64(9))

    repawn.x = 42
    step(boxes2, &now)
    step(boxes2, &now)
    now += 1.0
    _, _ = ksess.session_tick(&host2.s, 0.0, now)
    rpawn := host2.bots[pid]
    testing.expect(t, rpawn != nil)
    testing.expect_value(t, rpawn.x, f32(42)) // owner streams flow to the NEW host

    // Allocation cursors came through: nothing collides.
    fresh := Bot {
        hp = 1,
    }
    nid := ksess.session_spawn(&host2.s, BOT_TYPE, &fresh, &bot_command_set)
    testing.expect(t, nid != wid && nid != pid)
    testing.expect(t, host2.s.next_player > bob.s.me)
}

// The ORPHAN RE-OWN: an entity the dead host was STREAMING under its own player
// id (a wanderer, a mob, a carried prop — anything a game spawned `owner =
// ses.me` on the host) has no one to stream it once the host dies. The heir
// takes the leash automatically now, or it freezes on every screen forever —
// the silent bug every game hand-rolled a re-own loop to dodge. TEETH: without
// the re-own in session_host_resume, `pet`'s owner stays the dead host's id.
@(test)
resume_reowns_the_dead_hosts_entities :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    // Three owners, the three cases the re-own must tell apart:
    world := Bot {
        hp = 5,
    } // PLAYER_ID_INVALID: host-authoritative, survives via is_host
    world_id := ksess.session_spawn(&host.s, BOT_TYPE, &world, &bot_command_set)
    pet := Bot {
        hp = 7,
    } // owned by the HOST's player id: the freeze case
    pet_id := ksess.session_spawn(&host.s, BOT_TYPE, &pet, &bot_command_set, owner = host.s.me)
    mine := Bot {
        hp = 9,
    } // owned by alice (the heir): already hers, must not move
    mine_id := ksess.session_spawn(&host.s, BOT_TYPE, &mine, &bot_command_set, owner = alice.s.me)
    ksess.session_start_replicating(&host.s)

    old_host_id := host.s.me
    now := 50.0

    for _ in 0 ..< 10 {
        step(boxes, &now)
    }

    testing.expect(t, len(alice.s.backup) > 0)

    _, snap, pok := ksess.session_backup_parts(&alice.s)
    testing.expect(t, pok)
    old_me := alice.s.me

    host2: Peer_Box
    box_make(&host2, 1)
    defer box_destroy(&host2)
    testing.expect(t, ksess.session_host_resume(&host2.s, old_me, "alice", snap))

    // The dead host's streamed entity is now the HEIR's — not frozen under a
    // player who will never return.
    pe, _ := knet.registry_get(&host2.s.reg, pet_id)
    testing.expect_value(t, pe.owner, old_me)
    testing.expect(t, pe.owner != old_host_id, "the pet must not still be owned by the dead host")
    // The heir's game hears it as an ownership change, so a game gluing an
    // entity to its owner adopts the pet here.
    saw_adopt := false

    for ev in drain(&host2.s) {
        if oc, ok := ev.(ksess.Ev_Owner_Changed); ok && oc.id == pet_id && oc.owner == old_me {
            saw_adopt = true
        }
    }

    testing.expect(t, saw_adopt, "re-own must fire Ev_Owner_Changed so the heir adopts it")

    // The controls: host-authoritative world state stays nobody's (is_host runs
    // it), and the heir's own entity was already hers — neither moves.
    we, _ := knet.registry_get(&host2.s.reg, world_id)
    testing.expect_value(t, we.owner, knet.PLAYER_ID_INVALID)
    mine_e, _ := knet.registry_get(&host2.s.reg, mine_id)
    testing.expect_value(t, mine_e.owner, old_me)
}

// THE PARKED AVATAR: the dead host was a PLAYER too, and its body is a seat's
// body, not an NPC. The re-own sweep adopts the dead host's NPCs (the pet
// above) but PARKS an entity of a declared avatar KIND — owner left as the
// departed seat, exactly like a disconnected client's body — so the former
// host dialing back in under its token reseats and re-embodies it. The kind
// is declared once (`entity=Runner:2,avatar` → session_set_avatar_type); the
// sweep needs nothing else. TEETH: without the type check the avatar moves to
// the heir and the returning host's "my avatar = what I own" finds nothing —
// the regression scrapyard's succ_fixups re-owned back by hand from a
// spawn-time owner map.
@(test)
resume_parks_avatars_with_their_seat :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}
    // The declaration, pre-start on every peer (kboot does it from the kind table).
    ksess.session_set_avatar_type(&host.s, LAP_TYPE, true)
    ksess.session_set_avatar_type(&alice.s, LAP_TYPE, true)

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    pet := Bot {
        hp = 7,
    } // the host's NPC: adopted by the heir
    pet_id := ksess.session_spawn(&host.s, BOT_TYPE, &pet, &bot_command_set, owner = host.s.me)
    _, body_id := ksess.session_spawn_make(&host.s, LAP_TYPE, host.s.me) // the host's BODY: parked
    ksess.session_spawn_send(&host.s, body_id)
    ksess.session_start_replicating(&host.s)

    old_host_id := host.s.me
    now := 50.0

    for _ in 0 ..< 10 {
        step(boxes, &now)
    }

    _, snap, pok := ksess.session_backup_parts(&alice.s)
    testing.expect(t, pok)
    old_me := alice.s.me

    host2: Peer_Box
    box_make(&host2, 1)
    defer box_destroy(&host2)
    ksess.session_set_avatar_type(&host2.s, LAP_TYPE, true) // the heir's wiring carries the declaration
    testing.expect(t, ksess.session_host_resume(&host2.s, old_me, "alice", snap))

    pe, _ := knet.registry_get(&host2.s.reg, pet_id)
    testing.expect_value(t, pe.owner, old_me) // the NPC is the heir's now
    be, bok := knet.registry_get(&host2.s.reg, body_id)
    testing.expect(t, bok, "the dead host's body survived the takeover")
    testing.expect_value(t, be.owner, old_host_id) // PARKED with its seat — reclaimable
    adopted_body := false

    for ev in drain(&host2.s) {
        if oc, ok := ev.(ksess.Ev_Owner_Changed); ok && oc.id == body_id {
            adopted_body = true
        }
    }

    testing.expect(t, !adopted_body, "a parked avatar fires no Ev_Owner_Changed — nothing moved")
}

// The DECLARED stream rate: `session_set_type_stream_hz` is pre-start wiring
// (kboot installs it from the `entity=Mob:3,stream_hz=30` tag), so EVERY
// insert of the type carries the tier — the host's own spawn, a client's wire
// spawn, and the heir's resume rebuild. The per-id hint it replaces was a
// send-side chore the game re-applied by hand at each spawn site and FORGOT
// after a takeover (the heir streamed mobs at full rate — scrapyard's latent
// bug). TEETH: without apply_type_stream_hz at the three insert sites, the
// tiers below read 0 on one peer or another.
@(test)
type_stream_hz_rides_every_insert :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    // Declared BEFORE start on every peer (kboot's boot_entities runs in ready):
    // 10 Hz at the default 20 Hz tick = every other tick, tier 2.
    ksess.session_set_type_stream_hz(&host.s, BOT_TYPE, 10)
    ksess.session_set_type_stream_hz(&alice.s, BOT_TYPE, 10)

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    pet := Bot {
        hp = 7,
    }
    pet_id := ksess.session_spawn(&host.s, BOT_TYPE, &pet, &bot_command_set, owner = host.s.me)
    ksess.session_start_replicating(&host.s)
    now := 50.0

    for _ in 0 ..< 10 {
        step(boxes, &now)
    }

    // The host's own spawn and alice's wire spawn both carry the tier.
    he, _ := knet.registry_get(&host.s.reg, pet_id)
    testing.expect_value(t, he.tier, u8(2))
    ae, aok := knet.registry_get(&alice.s.reg, pet_id)
    testing.expect(t, aok, "alice has the pet")
    testing.expect_value(t, ae.tier, u8(2))

    // A per-id hint still wins by being later (a one-off boss at 5 Hz = tier 4).
    ksess.session_set_stream_hz(&host.s, pet_id, 5)
    he2, _ := knet.registry_get(&host.s.reg, pet_id)
    testing.expect_value(t, he2.tier, u8(4))

    // The heir's resume rebuild re-applies the DECLARATION (its wiring carries
    // it; the dead host's per-id one-off does not ride the snapshot) — the
    // case the imperative hint silently lost.
    _, snap, pok := ksess.session_backup_parts(&alice.s)
    testing.expect(t, pok)
    host2: Peer_Box
    box_make(&host2, 1)
    defer box_destroy(&host2)
    ksess.session_set_type_stream_hz(&host2.s, BOT_TYPE, 10)
    testing.expect(t, ksess.session_host_resume(&host2.s, alice.s.me, "alice", snap))
    re, rok := knet.registry_get(&host2.s.reg, pet_id)
    testing.expect(t, rok, "the heir rebuilt the pet")
    testing.expect_value(t, re.tier, u8(2))

    // Undeclared (0) clears: a fresh spawn streams at full rate again.
    ksess.session_set_type_stream_hz(&host.s, BOT_TYPE, 0)
    full := Bot {
        hp = 1,
    }
    full_id := ksess.session_spawn(&host.s, BOT_TYPE, &full, &bot_command_set, owner = host.s.me)
    fe, _ := knet.registry_get(&host.s.reg, full_id)
    testing.expect(t, fe.tier <= 1, "an undeclared type streams every tick")
}

// The STATE HASH: two peers agreeing on the replicated world compute the SAME
// number; a single diverged byte parts them. The cheapest desync forensic, and
// the seed a replay uses to prove it reproduced a run. Covers the DELTA lane
// ONLY — hp is host-authoritative (both peers apply the same bytes) while x is
// owner-streamed and interpolated (divergent by design), which the hash must
// exclude or two honest peers read as desynced.
@(test)
state_hash_parts_on_a_delta_divergence :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    hbot := Bot {
        hp = 10,
        x  = 3,
    }
    id := ksess.session_spawn(&host.s, BOT_TYPE, &hbot, &bot_command_set)
    ksess.session_start_replicating(&host.s)
    now := 50.0

    for _ in 0 ..< 8 {
        step(boxes, &now)
    }

    // Synced: the delta-lane truth (hp) is identical, so the hashes agree.
    testing.expect(t, alice.bots[id] != nil, "the client received the entity")
    testing.expect_value(t, alice.bots[id].hp, i32(10))
    testing.expect_value(t, ksess.session_state_hash(&alice.s), ksess.session_state_hash(&host.s))

    // An owner-streamed / interpolated field diverging does NOT part them — it is
    // excluded from the hash by construction (or every frame would read desynced).
    alice.bots[id].x = 999
    testing.expect_value(t, ksess.session_state_hash(&alice.s), ksess.session_state_hash(&host.s))

    // A DELTA field diverging DOES part them — the desync the probe exists to see.
    alice.bots[id].hp = 99
    testing.expect(
        t,
        ksess.session_state_hash(&alice.s) != ksess.session_state_hash(&host.s),
        "a delta-lane divergence must change the hash",
    )
}

// session_rewound — coop lag comp at the session layer. It derives the rewind
// time from the shooter's latency (rtt + interp_delay — the full round trip)
// and winds owner-streamed targets there. With an absent shooter's rtt at 0,
// the time is now - interp_delay, which this test makes land exactly on a
// known sample.
Rewound_Session_Probe :: struct {
    target: ^Bot,
    saw_x:  f32,
}

@(test)
session_rewound_judges_at_the_shooter_view :: proc(t: ^testing.T) {
    host: Peer_Box
    box_make(&host, 1)
    defer box_destroy(&host)
    ksess.session_host_start(&host.s, "hosty")

    // A target owned by another player, with stream history x=0 @1s, x=10 @2s.
    target := Bot {
        hp = 50,
        x  = 10,
    }
    tid := ksess.session_spawn(&host.s, BOT_TYPE, &target, &bot_command_set, owner = knet.Player_Id(5))
    te, _ := knet.registry_get(&host.s.reg, tid)
    w := knet.writer_make()
    defer knet.writer_destroy(&w)
    target.x = 0
    knet.stream_write(&w, &target, &bot_desc)
    knet.stream_ring_push(&te.stream, 1.0, knet.writer_bytes(&w))
    target.x = 10
    knet.writer_reset(&w)
    knet.stream_write(&w, &target, &bot_desc)
    knet.stream_ring_push(&te.stream, 2.0, knet.writer_bytes(&w))
    target.x = 10 // live

    // Set now directly (NOT via session_tick, which would present the streams and
    // pre-move the target to now-interp_delay) so now - interp_delay = 1.5; the
    // shooter isn't a real peer, so its rtt is 0.
    host.s.now = 1.5 + ksess.session_interp_delay(&host.s)

    probe := Rewound_Session_Probe {
        target = &target,
    }
    ksess.session_rewound(&host.s, knet.Player_Id(7), &probe, proc(user: rawptr) {
        p := cast(^Rewound_Session_Probe)user
        p.saw_x = p.target.x
    })
    testing.expect_value(t, probe.saw_x, f32(5)) // judged where the shooter saw it
    testing.expect_value(t, target.x, f32(10)) // the live world returns
}


// The authority's OWN streamed bodies rewind too — and the rewind is the FULL
// round trip plus interp. A host-brained mob (owner = the host) streams from
// the host; before, its ring was empty on the host (the author receives no
// stream of its own) and session_rewound judged it LIVE for a lagged shooter —
// the hole scrapyard's view_rewind + play.Trail ledger filled by hand. Now
// registry_write_streams (keep_history, the host's flag) pushes every shipped
// snapshot into the ring, and session_rewound winds the body back rtt +
// interp: the stream's trip down to the shooter AND the shot's trip back up.
// TEETH: without keep_history the probe reads the live x; with the old
// rtt/2 formula it reads 2 ticks too recent.
@(test)
session_rewound_covers_host_owned_streams_at_full_rtt :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}
    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    // A host-OWNED streamed body (a mob), marching one unit per tick.
    mob := Bot {
        hp = 9,
        x  = 0,
    }
    mid := ksess.session_spawn(&host.s, BOT_TYPE, &mob, &bot_command_set, owner = host.s.me)
    ksess.session_start_replicating(&host.s)
    now := 10.0

    for i in 1 ..= 12 {
        mob.x = f32(i)
        step(boxes, &now) // the host's tick ships x=i stamped now, and keeps it
    }

    me_e, _ := knet.registry_get(&host.s.reg, mid)
    testing.expect(t, me_e.stream.count > 0, "the authority keeps a history of its own stream")

    // Alice's measured round trip: 2 ticks (0.1 s). interp_delay is 3 ticks.
    ap, _ := ksess.session_player(&host.s, alice.s.me)
    host.s.clocks[ap.peer] = knet.Clock_Sync {
        rtt         = 0.1,
        initialized = true,
    }
    secs := ksess.session_rewind_secs(&host.s, alice.s.me)
    testing.expect(
        t,
        abs(secs - (0.1 + ksess.session_interp_delay(&host.s))) < 1e-9,
        "rewind = RTT + interp, the full round trip",
    )

    // Judged as alice saw it: 5 ticks ago (2 RTT + 3 interp) → x = 12 - 5 = 7.
    probe := Rewound_Session_Probe {
        target = &mob,
    }
    ksess.session_rewound(&host.s, alice.s.me, &probe, proc(user: rawptr) {
        p := cast(^Rewound_Session_Probe)user
        p.saw_x = p.target.x
    })
    testing.expect_value(t, probe.saw_x, f32(7))
    testing.expect_value(t, mob.x, f32(12)) // the live world returns

    // The host's own shot judges live, and the rewind reads 0.
    testing.expect_value(t, ksess.session_rewind_secs(&host.s, host.s.me), 0)
    probe.saw_x = -1
    ksess.session_rewound(&host.s, host.s.me, &probe, proc(user: rawptr) {
        p := cast(^Rewound_Session_Probe)user
        p.saw_x = p.target.x
    })
    testing.expect_value(t, probe.saw_x, f32(12))

    // A WIRE-ENCODED host-owned body (Lapper.x ships as f16 — scrapyard's
    // runners do): the history the host keeps must be the STRUCT-layout
    // snapshot the ring expects, not the wire bytes (a bounds trap otherwise).
    body, bid := ksess.session_spawn_make(&host.s, LAP_TYPE, host.s.me)
    ksess.session_spawn_send(&host.s, bid)
    lp := cast(^Lapper)body

    for i in 1 ..= 12 {
        lp.x = f32(100 + i) // exact in f16
        step(boxes, &now)
    }

    Lap_Probe :: struct {
        target: ^Lapper,
        saw_x:  f32,
    }

    lprobe := Lap_Probe {
        target = lp,
    }
    ksess.session_rewound(&host.s, alice.s.me, &lprobe, proc(user: rawptr) {
        p := cast(^Lap_Probe)user
        p.saw_x = p.target.x
    })
    testing.expect_value(t, lprobe.saw_x, f32(107)) // 5 ticks back, through the f16 history
    testing.expect_value(t, lp.x, f32(112))
}

// THE FIRE LANE reaches every screen — the HOST'S OWN included (the loopback
// in fire_announce), under one skip rule: a PREDICTED fire (its shooter's
// screen drew it at cast) skips only that shooter's echo; a host-authored
// instant (predicted=false) draws on EVERY screen under its causer's honest
// name — no more `shooter = host` spoof to reach the caster, no more
// `if player != me { draw }` at the announce site. `arg` carries the id-ish
// payload the games used to float-pack into vel.z. TEETH: without the
// loopback the host's queue stays empty; with the old shooter==me drop the
// unpredicted nova never reaches its own caster.
@(test)
fire_lane_reaches_every_screen_once :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}
    routes: [3]kcombat.Fire_Route

    defer for &fr in routes {
        kcombat.fire_route_destroy(&fr)
    }

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)
    kcombat.fire_listen(&routes[0], &host.s)
    kcombat.fire_listen(&routes[1], &alice.s)
    kcombat.fire_listen(&routes[2], &bob.s)

    drain_fires :: proc(fr: ^kcombat.Fire_Route) -> (got: [dynamic]kcombat.Fire) {
        got = make([dynamic]kcombat.Fire, context.temp_allocator)

        for {
            f, ok := kcombat.fire_poll(fr)

            if !ok {
                break
            }

            append(&got, f)
        }

        return
    }

    // ALICE's predicted rock (her screen drew it at cast): the host confirms
    // and announces. Everyone but alice draws it — the host from its own
    // loopback, bob from the wire — and the ability id rides `arg`, not vel.
    kcombat.fire_announce(&host.s, kcombat.Fire{shooter = alice.s.me, kind = 1, arg = 7, predicted = true})
    pump(boxes)
    hf := drain_fires(&routes[0])
    testing.expect_value(t, len(hf), 1) // the loopback: the host's screen draws from the SAME drain
    testing.expect_value(t, hf[0].shooter, alice.s.me)
    testing.expect_value(t, hf[0].arg, u16(7))
    testing.expect_value(t, len(drain_fires(&routes[2])), 1) // bob, over the wire
    testing.expect_value(t, len(drain_fires(&routes[1])), 0) // alice drew at cast — her echo skips

    // A host-authored INSTANT centered on alice (a nova, a reaction):
    // predicted=false, shooter stays HONEST — and alice's screen draws it too
    // (the old lane forced `shooter = host` to get the ring onto her screen).
    kcombat.fire_announce(&host.s, kcombat.Fire{shooter = alice.s.me, kind = 9, predicted = false})
    pump(boxes)
    af := drain_fires(&routes[1])
    testing.expect_value(t, len(af), 1)
    testing.expect_value(t, af[0].shooter, alice.s.me) // attribution survives the wire
    testing.expect_value(t, len(drain_fires(&routes[0])), 1) // the host's screen too
    testing.expect_value(t, len(drain_fires(&routes[2])), 1)

    // The HOST's own predicted shot: its screen drew at launch — the loopback
    // skips it, the clients draw it.
    kcombat.fire_announce(&host.s, kcombat.Fire{shooter = host.s.me, kind = 2, predicted = true})
    pump(boxes)
    testing.expect_value(t, len(drain_fires(&routes[0])), 0)
    testing.expect_value(t, len(drain_fires(&routes[1])), 1)
    testing.expect_value(t, len(drain_fires(&routes[2])), 1)
}

// ---- moderation: kick / ban / the door -----------------------------------------

@(test)
kick_with_ban_refuses_rejoin :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)
    drain(&host.s)
    drain(&alice.s)
    drain(&bob.s)

    // Kick bob WITH a ban: he learns it was deliberate, alice sees an
    // ordinary departure, and the host gets the seat back to sever.
    was, ok := ksess.session_kick(&host.s, 3, ban = true)
    testing.expect(t, ok)
    testing.expect_value(t, was, ksess.Peer_Id(200))
    pump(boxes)

    bev := drain(&bob.s)
    testing.expect_value(t, len(bev), 1)
    _, kicked := bev[0].(ksess.Ev_Kicked)
    testing.expect(t, kicked, "the target hears a deliberate removal, not a mystery")

    if kicked_ev, yes := bev[0].(ksess.Ev_Kicked); yes {
        testing.expect_value(t, kicked_ev.reason, ksess.Disconnect_Reason.Banned)
    }

    testing.expect(t, !bob.s.joined)

    aev := drain(&alice.s)
    testing.expect_value(t, len(aev), 1)
    l, _ := aev[0].(ksess.Ev_Player_Left)
    testing.expect_value(t, l.id, knet.Player_Id(3))
    testing.expect_value(t, l.reason, ksess.Disconnect_Reason.Banned)
    testing.expect_value(t, ksess.session_count(&host.s, connected_only = true), 2)

    // The banned token bounces — NEW process, NEW peer, same identity.
    bob2: Peer_Box
    box_make(&bob2, 300)
    defer box_destroy(&bob2)
    ksess.session_client_start(&bob2.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob2.s)
    pump([]^Peer_Box{&host, &alice, &bob2})

    dev := drain(&bob2.s)
    testing.expect_value(t, len(dev), 1)
    d, denied := dev[0].(ksess.Ev_Join_Denied)
    testing.expect(t, denied)
    testing.expect_value(t, d.reason, ksess.Deny_Reason.Banned)
    testing.expect(t, !bob2.s.joined)
    testing.expect_value(t, bob2.s.join_waited, -1) // a deliberate no disarms the timeout
    testing.expect_value(t, ksess.session_count(&host.s, connected_only = true), 2)

    // Kicking the departed (or yourself) is a no, not a crash.
    _, again := ksess.session_kick(&host.s, 3)
    testing.expect(t, !again)
    _, self_kick := ksess.session_kick(&host.s, 1)
    testing.expect(t, !self_kick)
}

@(test)
production_log_records_are_structured_and_rate_bounded :: proc(t: ^testing.T) {
    host: Peer_Box
    box_make(&host, 1)
    defer box_destroy(&host)
    probe: Log_Probe
    defer delete(probe.records)
    ksess.session_set_production_log_hook(&host.s, &probe, log_probe)
    ksess.session_host_start(&host.s, "hosty")

    // Same session time window: only the fixed cap reaches the sink. The rest
    // becomes a bounded counter and no attacker-controlled string exists.
    for i in 0 ..< ksess.PRODUCTION_LOG_EVENTS_PER_SECOND + 7 {
        r := knet.reader_make([]u8{})
        ksess.session_handle_packet(&host.s, ksess.Peer_Id(100 + i), &r)
    }

    testing.expect_value(t, len(probe.records), ksess.PRODUCTION_LOG_EVENTS_PER_SECOND)
    testing.expect_value(t, ksess.session_production_log_dropped(&host.s), u64(7))

    for record in probe.records {
        testing.expect_value(t, record.kind, ksess.Production_Log_Kind.Malformed_Packet)
        testing.expect_value(t, record.bytes, u32(0))
    }
}

// The DOOR survives a takeover: bans and the lock ride the re-hostable
// snapshot. Without them, a kicked-with-ban player just waited for the host
// to die and walked back into the resumed run.
@(test)
ban_and_lock_survive_resume :: proc(t: ^testing.T) {
    host, bob: Peer_Box
    box_make(&host, 1)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &bob}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)

    _, kicked := ksess.session_kick(&host.s, 2, ban = true)
    testing.expect(t, kicked)
    pump(boxes)
    ksess.session_set_locked(&host.s, true)

    w := knet.writer_make()
    defer knet.writer_destroy(&w)
    ksess.session_snapshot(&host.s, &w)

    host2: Peer_Box
    box_make(&host2, 1)
    defer box_destroy(&host2)
    testing.expect(t, ksess.session_host_resume(&host2.s, 1, "hosty", knet.writer_bytes(&w)))
    testing.expect(t, host2.s.locked, "the lock rode the snapshot")

    // The banned token bounces off the RESUMED host.
    bob2: Peer_Box
    box_make(&bob2, 300)
    defer box_destroy(&bob2)
    ksess.session_client_start(&bob2.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob2.s)
    pump([]^Peer_Box{&host2, &bob2})
    dev := drain(&bob2.s)
    testing.expect_value(t, len(dev), 1)
    d, denied := dev[0].(ksess.Ev_Join_Denied)
    testing.expect(t, denied)
    testing.expect_value(t, d.reason, ksess.Deny_Reason.Banned)

    // A stranger hits the surviving lock (bans check first; the lock is next).
    carol: Peer_Box
    box_make(&carol, 400)
    defer box_destroy(&carol)
    ksess.session_client_start(&carol.s, u64(0xCA401), "carol")
    ksess.session_client_join(&carol.s)
    pump([]^Peer_Box{&host2, &carol})
    cev := drain(&carol.s)
    testing.expect_value(t, len(cev), 1)
    c, cden := cev[0].(ksess.Ev_Join_Denied)
    testing.expect(t, cden)
    testing.expect_value(t, c.reason, ksess.Deny_Reason.Locked)
}

@(test)
locked_and_full_rooms_spare_returning_seats :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)

    ksess.session_configure(&host.s, {max_players = 2})
    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump([]^Peer_Box{&host, &alice})
    drain(&host.s)
    drain(&alice.s)

    // Room for 2, 2 seated: bob bounces off .Full.
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump([]^Peer_Box{&host, &alice, &bob})
    bev := drain(&bob.s)
    testing.expect_value(t, len(bev), 1)
    d, _ := bev[0].(ksess.Ev_Join_Denied)
    testing.expect_value(t, d.reason, ksess.Deny_Reason.Full)

    // The host locks the door; even a freed seat refuses NEW identities...
    ksess.session_peer_disconnected(&host.s, 100)
    ksess.session_set_locked(&host.s, true)
    pump([]^Peer_Box{&host})
    drain(&host.s)
    carol: Peer_Box
    box_make(&carol, 300)
    defer box_destroy(&carol)
    ksess.session_client_start(&carol.s, u64(0xCA401), "carol")
    ksess.session_client_join(&carol.s)
    pump([]^Peer_Box{&host, &carol})
    cev := drain(&carol.s)
    testing.expect_value(t, len(cev), 1)
    dl, _ := cev[0].(ksess.Ev_Join_Denied)
    testing.expect_value(t, dl.reason, ksess.Deny_Reason.Locked)

    // ...but alice's RETURN passes the lock — her seat is her own.
    alice2: Peer_Box
    box_make(&alice2, 400)
    defer box_destroy(&alice2)
    ksess.session_client_start(&alice2.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice2.s)
    pump([]^Peer_Box{&host, &alice2})
    testing.expect(t, alice2.s.joined, "a rejoin passes the locked door")
    testing.expect_value(t, alice2.s.me, knet.Player_Id(2))
}


// ---- ownership transfer ---------------------------------------------------------

@(test)
ownership_transfer_hands_the_stream_over :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)
    drain(&host.s)
    drain(&alice.s)
    drain(&bob.s)

    hbot := Bot {
        hp = 10,
        x  = 1,
    }
    id := ksess.session_spawn(&host.s, BOT_TYPE, &hbot, &bot_command_set, owner = alice.s.me)
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    abot := alice.bots[id]
    bbot := bob.bots[id]
    drain(&host.s)
    drain(&alice.s)
    drain(&bob.s)
    now := 100.0

    // Bob forges a well-shaped owner stream for Alice's entity. The host has
    // the authoritative peer→seat and entity→owner maps, so the whole batch is
    // refused before its ring changes; Alice also refuses Bob's direct packet
    // because clients accept owner state only after the host gateway relays it.
    forged_value := Bot {
        x = 999,
    }
    blob := knet.writer_make(32, context.temp_allocator)
    knet.stream_write(&blob, &forged_value, &bot_desc)
    fw := knet.writer_make(64, context.temp_allocator)
    knet.write_u8(&fw, ksess.SES_STREAM)
    knet.write_f64(&fw, now)
    knet.write_u16(&fw, 1)
    knet.write_net_id(&fw, id)
    knet.write_u8(&fw, 0)
    knet.write_u16(&fw, u16(len(knet.writer_bytes(&blob))))
    append(&fw.buf, ..knet.writer_bytes(&blob))
    host_bad_before := ksess.session_malformed(&host.s)
    hr := knet.reader_make(knet.writer_bytes(&fw))
    ksess.session_handle_packet(&host.s, bob.peer, &hr)
    testing.expect_value(t, ksess.session_malformed(&host.s), host_bad_before + 1)
    testing.expect_value(t, host.s.reg.entries[id].stream.count, 0)
    ar := knet.reader_make(knet.writer_bytes(&fw))
    ksess.session_handle_packet(&alice.s, bob.peer, &ar)
    testing.expect(t, !ar.err, "direct peer stream is a policy drop, not malformed bytes")
    testing.expect_value(t, alice.s.reg.entries[id].stream.count, 0)

    // Alice owns the streamed x: her writes reach the host AND bob.
    abot.x = 10
    step(boxes, &now)
    abot.x = 20
    step(boxes, &now)
    now += 1.0
    _, _ = ksess.session_tick(&host.s, 0.0, now)
    _, _ = ksess.session_tick(&bob.s, 0.0, now)
    testing.expect_value(t, hbot.x, f32(20))
    testing.expect_value(t, bbot.x, f32(20))

    // THE HANDOFF: bob carries it now. Every peer hears the same transfer.
    ksess.session_set_owner(&host.s, id, bob.s.me)
    pump(boxes)

    for b in boxes {
        evs := drain(&b.s)
        changed := false

        for ev in evs {
            if oc, ok := ev.(ksess.Ev_Owner_Changed); ok {
                changed = oc.id == id && oc.owner == bob.s.me && oc.prev == alice.s.me
            }
        }

        testing.expect(t, changed, "every peer must hear the handoff")
    }

    testing.expect_value(t, ksess.session_owner_of(&alice.s, id), bob.s.me)

    // The OLD owner's writes now go nowhere — she no longer streams it.
    abot.x = 55
    step(boxes, &now)
    step(boxes, &now)
    now += 1.0
    _, _ = ksess.session_tick(&host.s, 0.0, now)
    testing.expect_value(t, hbot.x, f32(20))

    // The NEW owner's writes drive every other screen — the host's, and the
    // old owner's own copy (she samples now, like any remote).
    bbot.x = 77
    step(boxes, &now)
    bbot.x = 78
    step(boxes, &now)
    now += 1.0
    _, _ = ksess.session_tick(&host.s, 0.0, now)
    _, _ = ksess.session_tick(&alice.s, 0.0, now)
    testing.expect_value(t, hbot.x, f32(78))
    testing.expect_value(t, abot.x, f32(78))

    // And back to NOBODY. Bob has moved it since his last sample went out, and
    // alice's copy is whatever she last showed. Nobody streams an unowned
    // entity, so the release carries the host's values and every screen rests
    // on them, bob's included: his unsent write does not survive as a private
    // position that only his window shows.
    bbot.x = 91
    abot.x = 60
    ksess.session_set_owner(&host.s, id, knet.PLAYER_ID_INVALID)
    pump(boxes)
    testing.expect_value(t, hbot.x, f32(78))
    testing.expect_value(t, bbot.x, f32(78))
    testing.expect_value(t, abot.x, f32(78))

    // It stays there: a former owner's later writes go nowhere, and ticking
    // every peer moves nobody's copy.
    step(boxes, &now)
    now += 1.0

    for b in boxes {
        _, _ = ksess.session_tick(&b.s, 0.0, now)
    }

    testing.expect_value(t, hbot.x, f32(78))
    testing.expect_value(t, bbot.x, f32(78))
    testing.expect_value(t, abot.x, f32(78))

    // A release that claims values for a new owner, or values of the wrong
    // size for this entity, is malformed and changes nothing.
    for shape in ([2]struct {
            owner: knet.Player_Id,
            bytes: int,
        } {
            {alice.s.me, knet.stream_wire_size(&bot_desc)},
            {knet.PLAYER_ID_INVALID, knet.stream_wire_size(&bot_desc) + 1},
        }) {
        bw := knet.writer_make(64, context.temp_allocator)
        knet.write_u8(&bw, 19) // SES_SETOWNER
        knet.write_net_id(&bw, id)
        knet.write_player_id(&bw, shape.owner)
        knet.write_u16(&bw, u16(shape.bytes))

        for _ in 0 ..< shape.bytes {
            knet.write_u8(&bw, 0x7f)
        }

        bad_before := ksess.session_malformed(&bob.s)
        br := knet.reader_make(knet.writer_bytes(&bw))
        ksess.session_handle_packet(&bob.s, ksess.HOST_PEER, &br)
        testing.expect_value(t, ksess.session_malformed(&bob.s), bad_before + 1)
        testing.expect_value(t, ksess.session_owner_of(&bob.s, id), knet.PLAYER_ID_INVALID)
        testing.expect_value(t, bbot.x, f32(78))
    }
}


@(test)
succession_names_the_successor_ahead_of_need :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)

    hbot := Bot {
        hp = 10,
    }
    _ = ksess.session_spawn(&host.s, BOT_TYPE, &hbot, &bot_command_set)
    ksess.session_start_replicating(&host.s)
    now := 50.0

    for _ in 0 ..< 12 {     // let a backup ship and the target event fire
        step(boxes, &now)
    }

    // The host learns WHO holds the backup, computes the rendezvous, names it.
    named := knet.PLAYER_ID_INVALID

    for ev in drain(&host.s) {
        if bt, ok := ev.(ksess.Ev_Backup_Target); ok {
            named = bt.player
        }
    }

    testing.expect_value(t, named, alice.s.me) // the eldest client
    ksess.session_set_successor_info(&host.s, {1, 2, 7})
    pump(boxes)

    // EVERY peer holds the answer before the host goes away.
    for b in ([]^Peer_Box{&alice, &bob}) {
        succ, info := ksess.session_successor(&b.s)
        testing.expect_value(t, succ, alice.s.me)
        // .bytes, not the value itself: Successor_Info is a struct precisely so
        // the successor record cannot be stringified (or indexed) by accident — reaching
        // for the bytes is allowed, it just has to be meant.
        testing.expect_value(t, len(info.bytes), 3)
        testing.expect_value(t, info.bytes[2], u8(7))
    }

    drain(&alice.s)
    drain(&bob.s)

    // The host dies. Both clients hear the succession alongside host-left.
    ksess.session_peer_disconnected(&alice.s, ksess.HOST_PEER)
    ksess.session_peer_disconnected(&bob.s, ksess.HOST_PEER)

    for b in ([]^Peer_Box{&alice, &bob}) {
        evs := drain(&b.s)
        heard := false

        for ev in evs {
            if sc, ok := ev.(ksess.Ev_Succession); ok {
                heard = sc.successor == alice.s.me
            }
        }

        testing.expect(t, heard, "the succession must fire with the host-left")
    }
}


@(test)
change_events_name_the_dirty_entity :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    // Opt in on BOTH roles (pre-start wiring, like everything).
    ksess.session_configure(&host.s, {change_events = true})
    ksess.session_configure(&alice.s, {change_events = true})
    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    hbot := Bot {
        hp = 10,
    }
    quiet := Bot {
        hp = 5,
    }
    id := ksess.session_spawn(&host.s, BOT_TYPE, &hbot, &bot_command_set)
    _ = ksess.session_spawn(&host.s, BOT_TYPE, &quiet, &bot_command_set)
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    drain(&host.s)
    drain(&alice.s)
    now := 50.0

    // One entity changes; BOTH roles hear exactly that one, by id.
    hbot.hp = 9
    step(boxes, &now)

    for b in boxes {
        evs := drain(&b.s)
        hits := 0

        for ev in evs {
            if ch, ok := ev.(ksess.Ev_Entity_Changed); ok {
                testing.expect_value(t, ch.id, id)
                hits += 1
            }
        }

        testing.expect_value(t, hits, 1)
    }

    // A quiet tick emits none.
    step(boxes, &now)

    for b in boxes {
        for ev in drain(&b.s) {
            if _, ok := ev.(ksess.Ev_Entity_Changed); ok {
                testing.expect(t, false, "no change, no event")
            }
        }
    }
}

@(test)
world_time_is_the_hosts_clock_everywhere :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    now := 100.0

    for _ in 0 ..< 30 {     // let pings and pongs flow both ways
        step(boxes, &now)
    }

    testing.expect(t, alice.s.pongs > 0, "the clock must be warm")
    testing.expect_value(t, ksess.session_world_time(&host.s), host.s.now)
    // In-box transport has zero latency: the shared timeline agrees tightly.
    dt := ksess.session_world_time(&alice.s) - host.s.now
    testing.expect(t, abs(dt) < 0.01, "world time must track the host's clock")
}

// ---- entity blobs: variable-length state that new observers must see -----------

@(test)
entity_blobs_ride_change_join_and_backup :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    hbot := Bot {
        hp = 10,
    }
    id := ksess.session_spawn(&host.s, BOT_TYPE, &hbot, &bot_command_set)

    // Set before the world goes live: the host hears its own event...
    ksess.session_set_blob(&host.s, id, transmute([]u8)string("rune-1"))
    saw := false

    for ev in drain(&host.s) {
        if b, ok := ev.(ksess.Ev_Blob_Changed); ok && b.id == id && b.size == 6 {
            saw = true
        }
    }

    testing.expect(t, saw, "the host reacts to its own blob like any peer")

    // ...and a client that has never seen the entity gets the blob WITH the
    // world — spawn first, then the blob event, no catch-up code anywhere.
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    spawn_at, blob_at := -1, -1

    for ev, i in drain(&alice.s) {
        #partial switch e in ev {
        case ksess.Ev_Spawned:
            if e.id == id {
                spawn_at = i
            }
        case ksess.Ev_Blob_Changed:
            if e.id == id {
                blob_at = i
            }
        }
    }

    testing.expect(t, spawn_at >= 0 && blob_at > spawn_at, "join carry: blob event lands after the spawn")
    testing.expect_value(t, string(ksess.session_blob(&alice.s, id)), "rune-1")

    // A mid-run change ships reliably on its own.
    ksess.session_set_blob(&host.s, id, transmute([]u8)string("rune-2 with more to say"))
    pump(boxes)
    saw = false

    for ev in drain(&alice.s) {
        if b, ok := ev.(ksess.Ev_Blob_Changed); ok && b.id == id {
            saw = true
        }
    }

    testing.expect(t, saw)
    testing.expect_value(t, string(ksess.session_blob(&alice.s, id)), "rune-2 with more to say")

    // The blob rides the backup: a resumed host holds it without any game code.
    now := 50.0

    for _ in 0 ..< 10 {
        step(boxes, &now)
    }

    testing.expect(t, len(alice.s.backup) > 0)
    _, snap, pok := ksess.session_backup_parts(&alice.s)
    testing.expect(t, pok)
    host2: Peer_Box
    box_make(&host2, 1)
    defer box_destroy(&host2)
    testing.expect(t, ksess.session_host_resume(&host2.s, alice.s.me, "alice", snap))
    testing.expect_value(t, string(ksess.session_blob(&host2.s, id)), "rune-2 with more to say")
}

// ---- session_present: the two-timelines discipline in one call -----------------

@(private = "file")
Present_Log :: struct {
    shown: [dynamic]u64,
}

@(private = "file")
present_show :: proc(user: rawptr, id: knet.Net_Id, a: u64) {
    l := cast(^Present_Log)user
    append(&l.shown, a)
}

@(test)
present_now_for_mine_render_delayed_for_theirs :: proc(t: ^testing.T) {
    host: Peer_Box
    box_make(&host, 1)
    defer box_destroy(&host)
    ksess.session_host_start(&host.s, "hosty")

    log: Present_Log
    defer delete(log.shown)

    now := 100.0
    _, _ = ksess.session_tick(&host.s, 0.05, now)

    // MY simulation caused it: shown synchronously, nothing queued.
    ksess.session_present(&host.s, true, &log, present_show, a = 1)
    testing.expect_value(t, len(log.shown), 1)

    // Someone else's: queued for the render timeline (now + interp_delay).
    ksess.session_present(&host.s, false, &log, present_show, a = 2)
    testing.expect_value(t, len(log.shown), 1)

    // A tick just BEFORE the render clock arrives: still pending.
    now += host.s.interp_delay - 0.01
    _, _ = ksess.session_tick(&host.s, 0.0, now)
    testing.expect_value(t, len(log.shown), 1)

    // ...and on it: shown by the session's own drain.
    now += 0.02
    _, _ = ksess.session_tick(&host.s, 0.0, now)
    testing.expect_value(t, len(log.shown), 2)
    testing.expect_value(t, log.shown[1], u64(2))

    // `extra` stacks on top — the authority's lingering despawn.
    ksess.session_present(&host.s, false, &log, present_show, a = 3, extra = 1.0)
    now += host.s.interp_delay + 0.5
    _, _ = ksess.session_tick(&host.s, 0.0, now)
    testing.expect_value(t, len(log.shown), 2) // interp alone is not enough
    now += 0.6
    _, _ = ksess.session_tick(&host.s, 0.0, now)
    testing.expect_value(t, len(log.shown), 3)

    // A restart drops pending presentations (they were the old run's world).
    ksess.session_present(&host.s, false, &log, present_show, a = 4)
    ksess.session_host_start(&host.s, "hosty2")
    now += 10
    _, _ = ksess.session_tick(&host.s, 0.0, now)
    testing.expect_value(t, len(log.shown), 3)
}

// ---- interest management (interest.odin) ---------------------------------------
//
// "Existence global, freshness local": spawns reach everyone; per-tick state
// only reaches peers whose FOCUS is near. The locator lends the session eyes
// (Bot.x doubles as the position).

bot_locate :: proc(user: rawptr, id: knet.Net_Id, entity: rawptr) -> (x, y, z: f32, always: bool) {
    b := cast(^Bot)entity
    return b.x, 0, 0, false
}

@(test)
interest_filters_deltas_and_resyncs_on_entry :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}
    now := f64(1000)

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_set_interest(&host.s, 300, 50, nil, bot_locate)
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    ksess.session_start_replicating(&host.s)

    near := Bot {
        hp = 10,
        x  = 100,
    }
    far := Bot {
        hp = 20,
        x  = 1000,
    }
    idn := ksess.session_spawn(&host.s, BOT_TYPE, &near, &bot_command_set)
    idf := ksess.session_spawn(&host.s, BOT_TYPE, &far, &bot_command_set)
    pump(boxes)

    // EXISTENCE is global: alice materialized both, fields intact.
    testing.expect_value(t, len(alice.bots), 2)
    testing.expect_value(t, alice.bots[idf].hp, i32(20))

    // Alice stands by the near bot; the far one goes quiet for her.
    ksess.session_set_focus(&host.s, 2, 100, 0)
    step(boxes, &now)
    near.hp = 11
    far.hp = 21
    step(boxes, &now)
    testing.expect_value(t, alice.bots[idn].hp, i32(11)) // fresh: in interest
    testing.expect_value(t, alice.bots[idf].hp, i32(20)) // STALE: filtered

    // She walks over to the far one: the ENTER resync delivers everything
    // she missed — the delta that was never sent is not lost truth. The
    // catch-up announces itself as Ev_Resynced (NOT a second Ev_Spawned:
    // the entity was never gone here) — the game's cue to re-seed edge
    // scratch, or the missed wounds present as fresh hits.
    drain(&alice.s)
    ksess.session_set_focus(&host.s, 2, 1000, 0)
    step(boxes, &now)
    testing.expect_value(t, alice.bots[idf].hp, i32(21)) // caught up whole
    resynced, respawned := false, false

    for ev in drain(&alice.s) {
        if r, is_r := ev.(ksess.Ev_Resynced); is_r && r.id == idf {
            resynced = true
        }

        if sp, is_s := ev.(ksess.Ev_Spawned); is_s && sp.id == idf {
            respawned = true
        }
    }

    testing.expect(t, resynced, "re-entry must announce itself as Ev_Resynced")
    testing.expect(t, !respawned, "re-entry must not re-fire Ev_Spawned")
    near.hp = 12
    step(boxes, &now)
    testing.expect_value(t, alice.bots[idn].hp, i32(11)) // now THIS one is stale

    // Hysteresis: standing at the edge, the set doesn't flicker. The far bot
    // sits at x=1000 and alice at 1000-320: outside enter radius (300), so a
    // FRESH peer wouldn't see it — but alice is IN (from the visit) and 320 <
    // 300+50 keeps her in.
    ksess.session_set_focus(&host.s, 2, 680, 0)
    far.hp = 22
    step(boxes, &now)
    testing.expect_value(t, alice.bots[idf].hp, i32(22)) // exit edge holds her in
}

// Flipping interest ON mid-run re-declares host filtering to clients seated
// before the flip. Streams already use the authority gateway in both modes.
@(test)
aoi_flip_mid_run_rewires_streams :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    testing.expect(t, !alice.s.aoi_client, "no interest at join: host uses whole-batch fanout")

    ksess.session_set_interest(&host.s, 300, 50, nil, bot_locate)
    pump(boxes)
    testing.expect(t, alice.s.aoi_client, "the mid-run flip re-declared routing")

    ksess.session_set_interest(&host.s, 0, 0, nil, nil)
    pump(boxes)
    testing.expect(t, !alice.s.aoi_client, "and the flip back re-declares again")
}

@(test)
interest_streams_route_via_host_and_filter :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}
    now := f64(1000)

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_set_interest(&host.s, 300, 50, nil, bot_locate)
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)
    testing.expect(t, alice.s.aoi_client, "the welcome routes alice's streams via the host")
    ksess.session_start_replicating(&host.s)

    // Alice owns a streaming bot at the origin; bob watches from far away.
    pawn := Bot {
        hp = 5,
        x  = 0,
    }
    id := ksess.session_spawn(&host.s, BOT_TYPE, &pawn, &bot_command_set, owner = alice.s.me)
    pump(boxes)
    abot := alice.bots[id]
    bbot := bob.bots[id]
    ksess.session_set_focus(&host.s, 2, 0, 0) // alice: near her own pawn
    ksess.session_set_focus(&host.s, 3, 5000, 0) // bob: far away
    step(boxes, &now)

    // Alice strolls; her samples reach the HOST (it owns the routing) but
    // never bob — his copy of the stream field stays exactly at spawn.
    for _ in 0 ..< 10 {
        abot.x += 3
        step(boxes, &now)
    }

    testing.expect(
        t,
        host.s.reg.entries[id].entity != nil && (cast(^Bot)host.s.reg.entries[id].entity).x > 0,
        "the host heard the stream",
    )
    testing.expect_value(t, bbot.x, f32(0)) // filtered: not one sample

    // Bob wanders over: the resync snaps the pawn to truth and the stream
    // starts flowing (absolute samples — no special stream catch-up needed).
    ksess.session_set_focus(&host.s, 3, abot.x, 0)
    before := abot.x

    for _ in 0 ..< 8 {
        abot.x += 3
        step(boxes, &now)
    }

    testing.expect(t, bbot.x >= before, "bob's copy moves again after re-entry")
}

// ---- per-type hook routing -------------------------------------------------------

Hook_Log :: struct {
    calls: [dynamic]u64, // (entity << 16 | cmd) per firing — order preserved; cmd is a full hash-sized u16
}

log_hook :: proc(user: rawptr, player: knet.Player_Id, entity: knet.Net_Id, cmd: u16, ok: bool) {
    l := cast(^Hook_Log)user

    if ok {
        append(&l.calls, u64(entity) << 16 | u64(cmd))
    }
}

@(test)
type_hooks_route_and_catch_all_falls_back :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}
    now := f64(1000)

    typed, general: Hook_Log
    defer delete(typed.calls)
    defer delete(general.calls)
    ksess.session_set_command_hook(&host.s, &general, log_hook)
    ksess.session_set_type_hook(&host.s, BOT_TYPE, &typed, log_hook)

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    ksess.session_start_replicating(&host.s)

    bot := Bot {
        hp = 10,
    }
    id := ksess.session_spawn(&host.s, BOT_TYPE, &bot, &bot_command_set)
    stranger := Bot {
        hp = 10,
    }
    sid := ksess.session_spawn(&host.s, UNKNOWN_TYPE, &stranger, &bot_command_set)
    pump(boxes)

    // A CLIENT's command on the routed type fires the TYPE hook, not the
    // catch-all — the wrong-classification bug is structurally impossible.
    abot := alice.bots[id]
    knet.command_begin(&alice.s.ctx, id, BOT_HIT)
    knet.write_i32(&alice.s.ctx.msg, 3)
    testing.expect(t, knet.command_issue(&alice.s.ctx, abot, &bot_command_set, BOT_HIT).prediction_applied)
    step(boxes, &now)
    testing.expect_value(t, len(typed.calls), 1)
    testing.expect_value(t, typed.calls[0], u64(id) << 16 | u64(u16(BOT_HIT)))
    testing.expect_value(t, len(general.calls), 0)

    // The HOST's own local issue routes identically (one dispatcher).
    hbot := cast(^Bot)host.s.reg.entries[id].entity
    _ = hbot
    // (games use the generated wrapper; the raw authority path is invoke+hook)
    r := knet.reader_make([]u8{3, 0, 0, 0})
    env := knet.Command_Env {
        authority = true,
        by        = host.s.me,
    }
    _ = bot_cmd_hit(host.s.reg.entries[id].entity, &r, &env)
    knet.command_hook_local(&host.s.ctx, id, BOT_HIT, true)
    testing.expect_value(t, len(typed.calls), 2)

    // An UNROUTED type falls back to the catch-all.
    if e, ok := host.s.reg.entries[sid]; ok {
        _ = e
        knet.command_hook_local(&host.s.ctx, sid, BOT_HIT, true)
    }

    testing.expect_value(t, len(general.calls), 1)
    testing.expect_value(t, general.calls[0], u64(sid) << 16 | u64(u16(BOT_HIT)))
}

// ---- kcombat fire routing over SES_APP -------------------------------------------

@(test)
fire_listen_routes_to_other_screens_only :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    TAG :: u8(7)
    hroute, aroute, broute: kcombat.Fire_Route
    defer kcombat.fire_route_destroy(&hroute)
    defer kcombat.fire_route_destroy(&aroute)
    defer kcombat.fire_route_destroy(&broute)
    kcombat.fire_listen(&hroute, &host.s, TAG)
    kcombat.fire_listen(&aroute, &alice.s, TAG)
    kcombat.fire_listen(&broute, &bob.s, TAG)

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)

    // The host confirms alice's PREDICTED cast and announces it: BOB polls it
    // out (payload intact); ALICE skips her own echo (she drew at cast time —
    // `predicted` says so); the HOST draws it from its own loopback, the same
    // drain every peer uses. Nothing fires mid-pump — the queue holds until
    // each game's own drain.
    f := kcombat.Fire {
        shooter   = 2,
        origin    = {10, 20, 0},
        vel       = {3, 0, 0},
        ttl       = 30,
        kind      = 1,
        predicted = true,
    }
    kcombat.fire_announce(&host.s, f, TAG)
    pump(boxes)
    bf, drew := kcombat.fire_poll(&broute)
    testing.expect(t, drew, "bob draws the announced fire")
    testing.expect_value(t, bf.shooter, knet.Player_Id(2))
    testing.expect_value(t, bf.ttl, u16(30))
    testing.expect_value(t, bf.origin.x, f32(10))
    _, extra := kcombat.fire_poll(&broute)
    testing.expect(t, !extra, "one announcement, one fire")
    _, aecho := kcombat.fire_poll(&aroute)
    testing.expect(t, !aecho, "alice skips her own echo (predicted)")
    hf, hdrew := kcombat.fire_poll(&hroute)
    testing.expect(t, hdrew, "the host draws alice's rock from its own loopback")
    testing.expect_value(t, hf.shooter, knet.Player_Id(2))
    _, hextra := kcombat.fire_poll(&hroute)
    testing.expect(t, !hextra, "the loopback delivers exactly once")

    // A CLIENT trying to author a fire reaches no other screen. The
    // announce wrapper asserts against the attempt now, so the spoof takes
    // the RAW path a real cheater would — hand-framed bytes on the tag —
    // and the receiver guard (the security boundary) drops it everywhere.
    w := ksess.session_app_begin(&alice.s, TAG)
    kcombat.fire_write(w, f)
    ksess.session_app_flush(&alice.s, ksess.BROADCAST_PEER)
    pump(boxes)
    _, spoofed := kcombat.fire_poll(&broute)
    testing.expect(t, !spoofed, "a client's announcement is dropped by every receiver")
    _, hspoof := kcombat.fire_poll(&hroute)
    testing.expect(t, !hspoof)

    // The session's tick clock is the ticker's own count, exposed.
    before := ksess.session_tick_no(&host.s)
    now := f64(1000)
    step(boxes, &now)
    testing.expect(t, ksess.session_tick_no(&host.s) > before, "the tick clock advances")
}

// fire_announce_to sends to ONE peer, not the room — the addressed replay a game
// uses to catch a joiner up without re-broadcasting and making every other screen
// dedupe the echo.
@(test)
fire_announce_to_addresses_one_peer :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    TAG :: u8(7)
    aroute, broute: kcombat.Fire_Route
    defer kcombat.fire_route_destroy(&aroute)
    defer kcombat.fire_route_destroy(&broute)
    kcombat.fire_listen(&aroute, &alice.s, TAG)
    kcombat.fire_listen(&broute, &bob.s, TAG)

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)

    // Catch ONLY bob up on a standing event (shooter = host, so no caster-drop
    // muddies the point). Alice, the other peer, must never hear it.
    bp, _ := ksess.session_player(&host.s, bob.s.me)
    f := kcombat.Fire {
        shooter = 1,
        origin  = {5, 5, 0},
        ttl     = 10,
        kind    = 2,
    }
    kcombat.fire_announce_to(&host.s, bp.peer, f, TAG)
    pump(boxes)

    bf, drew := kcombat.fire_poll(&broute)
    testing.expect(t, drew, "the addressed peer receives it")
    testing.expect_value(t, bf.kind, u8(2))
    _, aheard := kcombat.fire_poll(&aroute)
    testing.expect(t, !aheard, "the OTHER peer must not — addressed, not broadcast")
}

// ---------------------------------------------------------------------------
// The VERSION door: Session_Config.fingerprint rides SES_JOIN, and the host
// refuses a build whose wire contract disagrees — with a sentence (.Version),
// not garbage-field deltas. Unchecked (0) opts out on either end.

@(test)
version_skew_is_denied_on_join :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)

    ksess.session_configure(&host.s, {fingerprint = 0xF00D})
    ksess.session_host_start(&host.s, "hosty")

    // The same build: welcomed like any other day.
    ksess.session_configure(&alice.s, {fingerprint = 0xF00D})
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump([]^Peer_Box{&host, &alice})
    testing.expect(t, alice.s.joined, "a matching fingerprint joins as ever")

    // A skewed build: denied with the reason, join timeout disarmed.
    ksess.session_configure(&bob.s, {fingerprint = 0xBAD})
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump([]^Peer_Box{&host, &alice, &bob})
    bev := drain(&bob.s)
    testing.expect_value(t, len(bev), 1)
    d, denied := bev[0].(ksess.Ev_Join_Denied)
    testing.expect(t, denied)
    testing.expect_value(t, d.reason, ksess.Deny_Reason.Version)
    testing.expect(t, !bob.s.joined)
    testing.expect_value(t, bob.s.join_waited, -1)

    // A PRE-FINGERPRINT build (its JOIN ends at the name): the checked host
    // reads the missing tail as "no fingerprint" and refuses it the same way.
    carol: Peer_Box
    box_make(&carol, 300)
    defer box_destroy(&carol)
    ksess.session_client_start(&carol.s, u64(0xCA401), "carol")

    {
        w := knet.writer_make(64, context.temp_allocator)
        knet.write_u8(&w, 0) // SES_JOIN — the kind's wire value, pinned
        knet.write_u64(&w, u64(0xCA401))
        knet.write_string(&w, "carol")
        r := knet.reader_make(knet.writer_bytes(&w))
        ksess.session_handle_packet(&host.s, 300, &r)
    }

    pump([]^Peer_Box{&host, &carol})
    cev := drain(&carol.s)
    testing.expect_value(t, len(cev), 1)
    dl, _ := cev[0].(ksess.Ev_Join_Denied)
    testing.expect_value(t, dl.reason, ksess.Deny_Reason.Version)

    // The roster never grew past the matching build.
    testing.expect_value(t, ksess.session_count(&host.s), 2)
}

// Values pinned by tests/wireabi's generated guard: the first is the canonical
// 12-byte nested fixture, the second changes its raw u32 stamp to u64. This
// closes the generator-to-session loop: equal generated contracts seat; an ABI
// drift reaches the real JOIN packet and is refused as .Version.
@(test)
canonical_wire_abi_fingerprint_gates_the_handshake :: proc(t: ^testing.T) {
    WIRE_FIXTURE_FINGERPRINT :: u64(0xe3f298604ea6f896)
    WIRE_FIXTURE_U64_FINGERPRINT :: u64(0xb961f027c4dd84fb)

    host, same, drifted: Peer_Box
    box_make(&host, 1)
    box_make(&same, 100)
    box_make(&drifted, 200)
    defer box_destroy(&host)
    defer box_destroy(&same)
    defer box_destroy(&drifted)

    ksess.session_configure(&host.s, {fingerprint = WIRE_FIXTURE_FINGERPRINT})
    ksess.session_host_start(&host.s, "hosty")
    ksess.session_configure(&same.s, {fingerprint = WIRE_FIXTURE_FINGERPRINT})
    ksess.session_client_start(&same.s, TOKEN_ALICE, "same")
    ksess.session_client_join(&same.s)
    pump([]^Peer_Box{&host, &same})
    testing.expect(t, same.s.joined, "equal canonical wire fingerprints must seat")

    ksess.session_configure(&drifted.s, {fingerprint = WIRE_FIXTURE_U64_FINGERPRINT})
    ksess.session_client_start(&drifted.s, TOKEN_BOB, "drifted")
    ksess.session_client_join(&drifted.s)
    pump([]^Peer_Box{&host, &same, &drifted})
    events := drain(&drifted.s)
    testing.expect_value(t, len(events), 1)
    denied, ok := events[0].(ksess.Ev_Join_Denied)
    testing.expect(t, ok)
    testing.expect_value(t, denied.reason, ksess.Deny_Reason.Version)
    testing.expect(t, !drifted.s.joined)
}

@(test)
unchecked_fingerprint_opts_out :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)

    // Host opts OUT on purpose (FINGERPRINT_NONE — with a generated default
    // registered, 0 means "use it", so the deliberate no-gate needs the
    // sentinel): a checked client still seats — the authority owns the door,
    // and an unchecked authority holds it open.
    ksess.session_configure(&host.s, {fingerprint = ksess.FINGERPRINT_NONE})
    ksess.session_host_start(&host.s, "hosty")
    ksess.session_configure(&alice.s, {fingerprint = 0xBEEF})
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump([]^Peer_Box{&host, &alice})
    testing.expect(t, alice.s.joined, "an unchecked host accepts any build")
}

@(test)
default_fingerprint_gates_without_wiring :: proc(t: ^testing.T) {
    // The generated guard file registers NET_FINGERPRINT as the session
    // default at load — games wire nothing and the version door is closed.
    // Pin the fallthrough: cfg 0 means "use the default" (the package @(init)
    // above set 0xF00D, load-time like production), an explicit value still
    // overrides, and FINGERPRINT_NONE opts out on purpose.
    host, alice, bob, carol: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    box_make(&carol, 300)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    defer box_destroy(&carol)

    ksess.session_host_start(&host.s, "hosty") // cfg 0: gates on the default
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice") // cfg 0: same build
    ksess.session_client_join(&alice.s)
    pump([]^Peer_Box{&host, &alice})
    testing.expect(t, alice.s.joined, "two default-fingerprint builds seat with zero wiring")

    ksess.session_configure(&bob.s, {fingerprint = 0xBAD}) // an override still overrides
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump([]^Peer_Box{&host, &bob})
    bev := drain(&bob.s)
    testing.expect_value(t, len(bev), 1)
    d, denied := bev[0].(ksess.Ev_Join_Denied)
    testing.expect(t, denied)
    testing.expect_value(t, d.reason, ksess.Deny_Reason.Version)

    // FINGERPRINT_NONE: the client OPTS OUT — and the checked host refuses a
    // fingerprint-less build the same way it always has.
    ksess.session_configure(&carol.s, {fingerprint = ksess.FINGERPRINT_NONE})
    ksess.session_client_start(&carol.s, u64(0xCA401), "carol")
    ksess.session_client_join(&carol.s)
    pump([]^Peer_Box{&host, &carol})
    cev := drain(&carol.s)
    testing.expect_value(t, len(cev), 1)
    dc, _ := cev[0].(ksess.Ev_Join_Denied)
    testing.expect_value(t, dc.reason, ksess.Deny_Reason.Version)
}

@(test)
profiles_declare_echo_and_catchup :: proc(t: ^testing.T) {
    // The typed per-player PROFILE (profile.odin): my row echoes locally this
    // instant, the auto-declare ships it, the host relays the table, and a
    // late joiner catches the lot behind her welcome — the lobby machinery
    // every game rebuilt on stat columns, as one POD struct per seat.
    Pick :: struct {
        look:  u8,
        ready: bool,
    }

    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    ksess.session_profile_install(&host.s, Pick)
    ksess.session_profile_install(&alice.s, Pick)
    ksess.session_profile_install(&bob.s, Pick)

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)
    drain(&host.s)
    drain(&alice.s)
    drain(&bob.s)
    now := 100.0

    // LOCAL ECHO: my write reads back this instant — no round trip, no cadence.
    mine := ksess.session_profile_mine(&alice.s, Pick)
    mine.look = 3
    mine.ready = true
    got, gok := ksess.session_profile_of(&alice.s, alice.s.me, Pick)
    testing.expect(t, gok, "my row exists the moment I write it")
    testing.expect_value(t, got.look, u8(3))

    // The auto-declare ships on the next net tick; the relay rides the
    // low-rate (stats-cadence) block — give it half a second of ticks.
    for _ in 0 ..< 12 {
        step(boxes, &now)
    }

    hv, hok := ksess.session_profile_of(&host.s, alice.s.me, Pick)
    testing.expect(t, hok, "the declare landed on the host")
    testing.expect_value(t, hv.look, u8(3))
    testing.expect(t, hv.ready, "the whole row rode one declare")
    heard := false

    for ev in drain(&host.s) {
        if pc, k := ev.(ksess.Ev_Profile_Changed); k && pc.player == alice.s.me {
            heard = true
        }
    }

    testing.expect(t, heard, "the host heard the view change")
    bv, bok := ksess.session_profile_of(&bob.s, alice.s.me, Pick)
    testing.expect(t, bok, "the relay reached the third screen")
    testing.expect_value(t, bv.look, u8(3))

    // The HOST's own row rides the same lane (its word IS the relay).
    ksess.session_profile_mine(&host.s, Pick).look = 7

    for _ in 0 ..< 12 {
        step(boxes, &now)
    }

    av, aok := ksess.session_profile_of(&alice.s, host.s.me, Pick)
    testing.expect(t, aok, "the host's row reached the clients")
    testing.expect_value(t, av.look, u8(7))

    // LATE JOINER: the whole table rides behind her welcome, no cadence wait.
    carol: Peer_Box
    box_make(&carol, 300)
    defer box_destroy(&carol)
    ksess.session_profile_install(&carol.s, Pick)
    ksess.session_client_start(&carol.s, u64(0xCA401), "carol")
    ksess.session_client_join(&carol.s)
    all := []^Peer_Box{&host, &alice, &bob, &carol}
    pump(all)
    cv, cok := ksess.session_profile_of(&carol.s, alice.s.me, Pick)
    testing.expect(t, cok, "the joiner caught the table behind her welcome")
    testing.expect_value(t, cv.look, u8(3))
    testing.expect(t, cv.ready)
}

// THE SEATED MOMENT, every role, and the PRE-SEAT row. Ev_Seated fires for
// the host at host_start and for a client at its welcome (beside the client's
// Ev_Welcomed) — one role-free hook for per-seat declares. And a profile row
// written BEFORE any seat exists (a lobby pick ahead of hosting/joining) is a
// PENDING row that lands under the seat the moment it is taken and ships from
// there: no "am I joined yet" guard, no re-declare on seat. TEETH: without the
// host's append the host's `_seated` hook never runs; without prof_seat a
// pre-seat write sits under seat 0 forever (prof_tick skips me == 0) and the
// peers see a zero row.
@(test)
seated_fires_every_role_and_preseat_rows_land :: proc(t: ^testing.T) {
    Pick :: struct {
        look:  u8,
        ready: bool,
    }

    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}
    ksess.session_profile_install(&host.s, Pick)
    ksess.session_profile_install(&alice.s, Pick)
    ksess.session_profile_install(&bob.s, Pick)

    // Pre-seat writes: the host picks before hosting, alice before joining.
    ksess.session_profile_mine(&host.s, Pick).look = 4
    ksess.session_profile_mine(&alice.s, Pick).look = 9
    testing.expect_value(t, ksess.session_profile_mine(&host.s, Pick).look, u8(4)) // the local echo holds pre-seat too

    ksess.session_host_start(&host.s, "hosty")
    // The HOST is seated: its `_seated` hook runs, with its id.
    host_seated := false

    for ev in drain(&host.s) {
        if se, ok := ev.(ksess.Ev_Seated); ok && se.me == host.s.me {
            host_seated = true
        }
    }

    testing.expect(t, host_seated, "the host hears Ev_Seated at host_start")
    testing.expect_value(t, ksess.session_profile_mine(&host.s, Pick).look, u8(4)) // the pending row is now MY row

    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)
    // A client hears Ev_Seated BEFORE Ev_Welcomed, with its id.
    seated_at, welcomed_at := -1, -1

    for ev, i in drain(&alice.s) {
        #partial switch e in ev {
        case ksess.Ev_Seated:
            if e.me == alice.s.me {
                seated_at = i
            }
        case ksess.Ev_Welcomed:
            welcomed_at = i
        }
    }

    testing.expect(t, seated_at >= 0, "a client hears Ev_Seated at its welcome")
    testing.expect(t, welcomed_at > seated_at, "Ev_Seated comes first, Ev_Welcomed right behind it")
    testing.expect_value(t, ksess.session_profile_mine(&alice.s, Pick).look, u8(9))

    // THE ROW RODE THE HELLO: the host holds alice's word the instant it seated
    // her — no net tick has run, yet her row is there, filed BEFORE her
    // Ev_Player_Joined (a host that spawns at the seat reads her loadout, not
    // a zero row her declare would overwrite a tick later — the spawn/declare
    // race drop-in lobbies used to gate by hand).
    ha0, ha0ok := ksess.session_profile_of(&host.s, alice.s.me, Pick)
    testing.expect(t, ha0ok && ha0.look == 9, "the pre-seat row arrived with the join hello")
    joined_after_row := false
    saw_row := false

    for ev in drain(&host.s) {
        #partial switch e in ev {
        case ksess.Ev_Profile_Changed:
            if e.player == alice.s.me {
                saw_row = true
            }
        case ksess.Ev_Player_Joined:
            if e.id == alice.s.me && saw_row {
                joined_after_row = true
            }
        }
    }

    testing.expect(t, joined_after_row, "the host's profile_changed for the joiner precedes its player_joined")

    // Both pre-seat rows SHIP from under their seats: bob sees them.
    now := 100.0

    for _ in 0 ..< 12 {
        step(boxes, &now)
    }

    hv, hok := ksess.session_profile_of(&bob.s, host.s.me, Pick)
    testing.expect(t, hok && hv.look == 4, "the host's pre-seat pick reached a client")
    av, aok := ksess.session_profile_of(&bob.s, alice.s.me, Pick)
    testing.expect(t, aok && av.look == 9, "alice's pre-seat pick reached a client")
    // And the host holds alice's word (the declare landed, not a zero row).
    ha, haok := ksess.session_profile_of(&host.s, alice.s.me, Pick)
    testing.expect(t, haok && ha.look == 9)
}

@(test)
profile_table_scopes_to_the_run :: proc(t: ^testing.T) {
    // The rehost/re-declare hole: profile rows are RUN state. A back-to-lobby
    // rehost must not relay the dead run's rows under recycled seats, and a
    // client whose row is UNCHANGED since the last run must still re-declare
    // to a NEW host — the declare shadow dies with the run (and again at
    // every join), or the diff eats the declare and the row stays invisible
    // all session. host_resume is the one keeper (the heir swaps its table
    // around the re-init); a rejoin re-declares anyway, so even a
    // fresh-session resume repopulates.
    Pick :: struct {
        look:  u8,
        ready: bool,
    }

    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_profile_install(&host.s, Pick)
    ksess.session_profile_install(&alice.s, Pick)

    // Run one: alice declares.
    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    now := 100.0
    ksess.session_profile_mine(&alice.s, Pick).look = 3

    for _ in 0 ..< 12 {
        step(boxes, &now)
    }

    hv, hok := ksess.session_profile_of(&host.s, alice.s.me, Pick)
    testing.expect(t, hok, "run one: the declare landed")
    testing.expect_value(t, hv.look, u8(3))
    old_seat := alice.s.me

    // Back to lobby, RE-HOST: the dead run's rows are gone — a fresh player
    // seated on the recycled id inherits nothing.
    ksess.session_host_start(&host.s, "hosty")
    _, stale := ksess.session_profile_of(&host.s, old_seat, Pick)
    testing.expect(t, !stale, "a rehost relays no dead run's rows")

    // Alice rejoins and writes the SAME row bytes as last run — unchanged
    // state must still reach the new host (a surviving shadow would eat it).
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    ksess.session_profile_mine(&alice.s, Pick).look = 3

    for _ in 0 ..< 12 {
        step(boxes, &now)
    }

    hv2, hok2 := ksess.session_profile_of(&host.s, alice.s.me, Pick)
    testing.expect(t, hok2, "an unchanged row re-declares to a NEW host")
    testing.expect_value(t, hv2.look, u8(3))
}

@(test)
write_guard_names_a_client_rogue_write :: proc(t: ^testing.T) {
    // THE canonical co-op bug: a client assigns to a host-lane field —
    // compiles, looks right locally, never replicates. The accepted-writes
    // invariant turns it into a named finding within one net tick; legal
    // writes (host deltas, coop speculation while pending, owner streams)
    // stay silent. The walk is called directly here — the session turns a
    // finding into the teaching assert, and a pin shouldn't die on it.
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    hbot := Bot {
        hp = 10,
        x  = 1,
    }
    id := ksess.session_spawn(&host.s, BOT_TYPE, &hbot, &bot_command_set, owner = alice.s.me)
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    abot := alice.bots[id]
    testing.expect(t, abot != nil, "the factory must have made alice's bot")
    now := 100.0

    // Clean after a legit host delta.
    hbot.hp = 8
    step(boxes, &now)
    _, _, _, dirty := knet.registry_write_guard(&alice.s.reg, &alice.s.ctx)
    testing.expect(t, !dirty, "a host delta is accepted into the shadow — nothing to flag")

    // Coop speculation is exempt while pending, accepted once it settles.
    knet.command_begin(&alice.s.ctx, id, BOT_HIT)
    knet.write_i32(&alice.s.ctx.msg, 3)
    testing.expect(t, knet.command_issue(&alice.s.ctx, abot, &bot_command_set, BOT_HIT).prediction_applied)
    _, _, _, dirty = knet.registry_write_guard(&alice.s.reg, &alice.s.ctx)
    testing.expect(t, !dirty, "an in-flight prediction is legal divergence")
    pump(boxes) // the confirm lands and accepts the speculative bytes
    _, _, _, dirty = knet.registry_write_guard(&alice.s.reg, &alice.s.ctx)
    testing.expect(t, !dirty, "a confirmed prediction is accepted on retire")

    // The rogue write: found, naming entity and field.
    abot.hp += 5
    _, field, fid, found := knet.registry_write_guard(&alice.s.reg, &alice.s.ctx)
    testing.expect(t, found, "a client-side host-lane write is a finding")
    testing.expect_value(t, fid, id)
    testing.expect_value(t, field, "field #0") // hand-built desc carries no names

    // Owner-stream fields on the OWNER are never the guard's business.
    abot.hp -= 5 // undo the rogue write
    abot.x = 42 // alice owns the stream
    _, _, _, dirty = knet.registry_write_guard(&alice.s.reg, &alice.s.ctx)
    testing.expect(t, !dirty, "owner-stream fields are the owner's to write")
}

// ---------------------------------------------------------------------------
// The `<field>_edge` hooks: NET delta-lane change per frame, on every peer —
// the machinery that replaces hand-rolled seen_* mirrors. Spawn seeds
// silently, coalesced writes fire once, cancelled pulses never fire, and a
// resync (the caught-up spawn tuple) re-seeds without firing.

@(test)
edge_hooks_fire_on_net_change :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    hbot := Bot {
        hp = 10,
    }
    id := ksess.session_spawn(&host.s, BOT_TYPE, &hbot, &bot_command_set)
    ksess.session_start_replicating(&host.s)
    now := 0.0
    step(boxes, &now)
    step(boxes, &now)

    // Spawn values are a baseline, not an edge — on both screens.
    testing.expect_value(t, host.edge_fires, 0)
    testing.expect_value(t, alice.edge_fires, 0)

    // Two writes inside one frame: ONE net edge, old 10 -> new 6, host and
    // client alike (the host's own mutations edge — zero role branches).
    hbot.hp = 8
    hbot.hp = 6
    step(boxes, &now)
    testing.expect_value(t, host.edge_fires, 1)
    testing.expect_value(t, host.edge_old, i32(10))
    testing.expect_value(t, host.edge_new, i32(6))
    step(boxes, &now) // alice's delta landed last step; her pass has run by now
    testing.expect_value(t, alice.edge_fires, 1)
    testing.expect_value(t, alice.edge_old, i32(10))
    testing.expect_value(t, alice.edge_new, i32(6))

    // A pulse that cancels within the frame is not a change — and it never
    // even ships (the wire's own shadow agrees).
    hbot.hp = 1
    hbot.hp = 6
    step(boxes, &now)
    step(boxes, &now)
    testing.expect_value(t, host.edge_fires, 1)
    testing.expect_value(t, alice.edge_fires, 1)

    // RESYNC IS SILENT: mutate and send the current world before any
    // net tick ships the delta — alice catches up wholesale (Ev_Resynced),
    // her mirror re-seeds, and her hook stays quiet. The HOST's own screen
    // still edges (its mutation was real gameplay there).
    drain(&alice.s)
    hbot.hp = 3
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    resynced := false

    for ev in drain(&alice.s) {
        if _, is := ev.(ksess.Ev_Resynced); is {
            resynced = true
        }
    }

    testing.expect(t, resynced, "the redundant tuple lands as a resync")
    step(boxes, &now)
    step(boxes, &now)
    testing.expect_value(t, host.edge_fires, 2) // the host's screen flashed
    testing.expect_value(t, host.edge_new, i32(3))
    testing.expect_value(t, alice.edge_fires, 1) // the catch-up presented NOTHING
}

// The OWNER-LANE edge: a DISCRETE owner-streamed field (Lapper.lap — the
// owner bumps it; dash/jump/emote) edges on every screen exactly like a delta
// field: first sight seeds silently, the owner's own bump edges on its screen,
// the host's applied stream edges on the host, the rebroadcast edges on the
// watcher — (old, new) intact, once per bump, no hand shadow and no hand
// first-sight seed. (Only an INTERPOLATED owner field is refused, at build
// time: the render sampler rewrites it every frame.) TEETH: the machinery is
// the registry's byte diff after stream sampling — if sampling ever moved
// behind the edge pass, or the edge pass grew a lane filter, this goes dark.
@(test)
owner_lane_discrete_field_edges :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 101)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)

    // Alice's body, through the factory on every peer (she owns it — she streams it).
    _, id := ksess.session_spawn_make(&host.s, LAP_TYPE, alice.s.me)
    ksess.session_spawn_send(&host.s, id)
    ksess.session_start_replicating(&host.s)
    now := 0.0

    for _ in 0 ..< 4 {
        step(boxes, &now)
    }

    mine, has := alice.laps[id]
    testing.expect(t, has, "alice's factory made her body")
    testing.expect_value(t, host.lap_fires, 0) // spawn values seed, never edge
    testing.expect_value(t, alice.lap_fires, 0)
    testing.expect_value(t, bob.lap_fires, 0)

    // The owner's bump: her screen edges now; the host's applied stream edges
    // there; the rebroadcast edges on bob — each once, old 0 -> new 1.
    mine.lap += 1

    for _ in 0 ..< 4 {
        step(boxes, &now)
    }

    testing.expect_value(t, alice.lap_fires, 1)
    testing.expect_value(t, alice.lap_old, u8(0))
    testing.expect_value(t, alice.lap_new, u8(1))
    testing.expect_value(t, host.lap_fires, 1)
    testing.expect_value(t, host.lap_old, u8(0))
    testing.expect_value(t, host.lap_new, u8(1))
    testing.expect_value(t, bob.lap_fires, 1)
    testing.expect_value(t, bob.lap_old, u8(0))
    testing.expect_value(t, bob.lap_new, u8(1))

    // Steady state never re-fires; the next bump fires exactly once more everywhere.
    for _ in 0 ..< 4 {
        step(boxes, &now)
    }

    testing.expect_value(t, host.lap_fires, 1)
    mine.lap += 1

    for _ in 0 ..< 4 {
        step(boxes, &now)
    }

    testing.expect_value(t, alice.lap_fires, 2)
    testing.expect_value(t, host.lap_fires, 2)
    testing.expect_value(t, bob.lap_fires, 2)
    testing.expect_value(t, bob.lap_new, u8(2))
}

// session_run_edges: the authority's SAME-FRAME pass — a game tick that
// mutates after the frame's session_tick calls it and the hooks fire NOW,
// not next frame; the pass is idempotent, so the automatic one that follows
// re-fires nothing.
@(test)
edge_pass_is_idempotent_and_callable :: proc(t: ^testing.T) {
    host: Peer_Box
    box_make(&host, 1)
    defer box_destroy(&host)

    ksess.session_host_start(&host.s, "hosty")
    hbot := Bot {
        hp = 10,
    }
    _ = ksess.session_spawn(&host.s, BOT_TYPE, &hbot, &bot_command_set)
    ksess.session_start_replicating(&host.s)
    ksess.session_run_edges(&host.s) // first sight: seeds silently
    testing.expect_value(t, host.edge_fires, 0)

    // The "post-pump game tick" mutation: fires the SAME frame via the
    // explicit pass, before any session_tick has run.
    hbot.hp = 7
    ksess.session_run_edges(&host.s)
    testing.expect_value(t, host.edge_fires, 1)
    testing.expect_value(t, host.edge_old, i32(10))
    testing.expect_value(t, host.edge_new, i32(7))

    // Idempotent: the automatic pass (or a second call) re-fires nothing.
    ksess.session_run_edges(&host.s)
    now := 0.0
    step([]^Peer_Box{&host}, &now)
    testing.expect_value(t, host.edge_fires, 1)
}

// ---- THE SCALE PROOF, unit tier -------------------------------------------------
//
// 32 in-process sessions through the box transport — a join storm, a
// replicated world under interest, and steady-state worst-case delta fanout,
// at 4x the framework's stated table size. This proves the session MACHINERY
// at scale (no engine processes, no load sensitivity — the real-process tier
// lives in the harness, gated, for a quiet box); the timings and byte counts
// print as receipts and never assert — machines differ, the trend is the pin.
@(test)
scale_32_seats :: proc(t: ^testing.T) {
    N :: 32 // host + 31 clients
    boxes_store: [N]Peer_Box
    boxes: [N]^Peer_Box

    for i in 0 ..< N {
        boxes[i] = &boxes_store[i]
        box_make(boxes[i], ksess.Peer_Id(i + 1))
    }

    defer for b in boxes {
        box_destroy(b)
    }

    // An unbounded lobby is a DECLARATION now — this test is the declaring
    // consumer (the default caps at 8 and would deny seat 9's join).
    ksess.session_configure(&boxes[0].s, {max_players = -1})
    ksess.session_host_start(&boxes[0].s, "hosty")

    join_start := time.tick_now()

    for i in 1 ..< N {
        ksess.session_client_start(&boxes[i].s, u64(0x5CA1E000 + i), fmt.tprintf("p%d", i))
        ksess.session_client_join(&boxes[i].s)
    }

    pump(boxes[:])
    join_ms := time.duration_milliseconds(time.tick_since(join_start))

    // Everyone seated, on every roster — the bare count is present people.
    for b in boxes {
        testing.expect_value(t, ksess.session_count(&b.s), N)
    }

    // One bot per seat, spread along x; interest filters freshness around a
    // 150-unit focus but EXISTENCE is global — all 32 exist on all 32 screens.
    ksess.session_set_interest(&boxes[0].s, 150, 30, nil, bot_locate)
    ids: [N]knet.Net_Id

    for i in 0 ..< N {
        bot := new(Bot)
        bot.hp = 10
        bot.x = f32(i * 100)
        ids[i] = ksess.session_spawn(&boxes[0].s, BOT_TYPE, bot, &bot_command_set)
        boxes[0].bots[ids[i]] = bot
    }

    ksess.session_start_replicating(&boxes[0].s)

    for i in 1 ..< N {
        ksess.session_set_focus(&boxes[0].s, boxes[i].s.me, f32(i * 100), 0)
    }

    world_start := time.tick_now()
    pump(boxes[:])
    world_ms := time.duration_milliseconds(time.tick_since(world_start))

    for b in boxes {
        testing.expect_value(t, len(b.bots), N) // existence global, everywhere
    }

    // Steady state, worst case: every bot dirty every tick, 20 ticks — the
    // full delta fanout under per-peer interest collection.
    base_sent := boxes[0].sent
    now := f64(1000)
    steady_start := time.tick_now()
    TICKS :: 20

    for tick in 0 ..< TICKS {
        for id in ids {
            boxes[0].bots[id].hp += 1
        }

        step(boxes[:], &now)
    }

    steady := time.tick_since(steady_start)
    host_bytes := boxes[0].sent - base_sent

    // The world stayed coherent under the storm: spot-check a near pair on a
    // far client (interest still delivered ITS bot's freshness) and zero
    // malformed drops anywhere.
    for b in boxes {
        testing.expect_value(t, ksess.session_malformed(&b.s), u64(0))
    }

    testing.expect_value(t, boxes[N - 1].bots[ids[N - 1]].hp, i32(10 + TICKS))

    fmt.printf(
        "SCALE32 join_ms=%.1f world_ms=%.1f steady_ms=%.2f per_tick_us=%.0f host_tx_bytes=%d per_tick_per_peer_bytes=%d\n",
        join_ms,
        world_ms,
        time.duration_milliseconds(steady),
        time.duration_microseconds(steady) / TICKS,
        host_bytes,
        host_bytes / (TICKS * (N - 1)),
    )
}

// The WATCHING seat, end to end: joins a full room, counts toward nothing,
// sees the whole world, can never become the successor, and the host refuses its
// verbs — receive-only past the join, marked spectator on every roster.
@(test)
spectator_watches_and_is_nobody :: proc(t: ^testing.T) {
    host, watcher, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&watcher, 100)
    box_make(&alice, 200)
    box_make(&bob, 300)
    defer box_destroy(&host)
    defer box_destroy(&watcher)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &watcher, &alice, &bob}

    ksess.session_configure(&host.s, {max_players = 2}) // host + one player fill it
    ksess.session_host_start(&host.s, "hosty")

    // The watcher seats FIRST (lowest client id — the successor test below needs
    // it to be the tempting-but-wrong heir) and never eats a player slot.
    ksess.session_client_start(&watcher.s, u64(0xCA3E7A), "cam", spectate = true)
    ksess.session_client_join(&watcher.s)
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    testing.expect(t, watcher.s.joined, "the watcher seated")
    testing.expect(t, alice.s.joined, "the watcher's seat cost alice nothing")

    // A THIRD person is a player and the room is genuinely full for players.
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)
    dev := drain(&bob.s)
    testing.expect_value(t, len(dev), 1)
    d, denied := dev[0].(ksess.Ev_Join_Denied)
    testing.expect(t, denied)
    testing.expect_value(t, d.reason, ksess.Deny_Reason.Full)

    // Counts: present PEOPLE is 2 everywhere; the roster holds 3 seats.
    testing.expect_value(t, ksess.session_count(&host.s), 2)
    testing.expect_value(t, ksess.session_count(&host.s, connected_only = false, players_only = false), 3)
    wp, has := ksess.session_player(&alice.s, watcher.s.me)
    testing.expect(t, has && wp.spectator, "every roster reads the watching flag")

    // The whole world reaches the watcher — existence and freshness alike.
    abot := new(Bot)
    abot.hp = 10
    id := ksess.session_spawn(&host.s, BOT_TYPE, abot, &bot_command_set)
    host.bots[id] = abot
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    testing.expect(t, watcher.bots[id] != nil, "the watcher got the world")
    now := f64(1000)
    abot.hp = 42
    step(boxes, &now)
    testing.expect_value(t, watcher.bots[id].hp, i32(42))

    // The watcher's verb dies at the host's door: the authoritative copy
    // never moves (the local optimistic run is its own delusion, reverted by
    // the expiry like any lost command).
    knet.command_begin(&watcher.s.ctx, id, BOT_HIT)
    knet.write_i32(&watcher.s.ctx.msg, 3)
    _ = knet.command_issue(&watcher.s.ctx, watcher.bots[id], &bot_command_set, BOT_HIT)
    pump(boxes)
    testing.expect_value(t, abot.hp, i32(42))

    // The succession skips the watcher: past the backup cadence the designated
    // heir is ALICE (id 3), never the lower-seated watching seat (id 2).
    for _ in 0 ..< 110 {
        step(boxes, &now)
    }

    testing.expect_value(t, host.s.backup_target, alice.s.me)
}

// ---- the host relay + the rider queue (relay.odin / appq.odin) --------------------
//
// The shape kit/comms and kit/xfer hand-rolled twice, tested once, on its own:
// the stamp a client cannot forge, the spoof drop, both arms of the echo flag,
// and the addressed cast that must NOT come back around.

Relay_Note :: struct {
    author: knet.Player_Id,
    n:      u32,
}

Relay_Probe :: struct {
    relay: ksess.Host_Relay,
    got:   ksess.App_Queue(Relay_Note),
}

relay_probe_deliver :: proc(user: rawptr, author: knet.Player_Id, r: ^knet.Reader) {
    p := cast(^Relay_Probe)user
    n := knet.read_u32(r)

    if r.err {
        return
    }

    ksess.appq_push(&p.got, Relay_Note{author = author, n = n})
}

// A second deliver proc so the echoing and non-echoing probes are distinct
// subsystems in relay_route's eyes (which is how tag collisions stay loud).
relay_probe_deliver_quiet :: proc(user: rawptr, author: knet.Player_Id, r: ^knet.Reader) {
    relay_probe_deliver(user, author, r)
}

relay_probe_say :: proc(p: ^Relay_Probe, n: u32) {
    w := ksess.relay_begin(&p.relay)
    knet.write_u32(w, n)
    ksess.relay_flush(&p.relay)
}

relay_probe_destroy :: proc(p: ^Relay_Probe) {
    ksess.relay_unroute(&p.relay)
    ksess.appq_destroy(&p.got)
}

// Drain the probe: what landed, in order.
relay_probe_drain :: proc(p: ^Relay_Probe, allocator := context.temp_allocator) -> []Relay_Note {
    out := make([dynamic]Relay_Note, allocator)

    for {
        note, ok := ksess.appq_poll(&p.got)

        if !ok {
            break
        }

        append(&out, note)
    }

    return out[:]
}

@(test)
host_relay_stamps_spoof_drops_and_echoes :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    LOUD :: u8(5) // echo = true  (kit/comms' policy)
    QUIET :: u8(6) // echo = false (kit/xfer's)
    hl, al, bl: Relay_Probe // the loud relay, one per peer
    hq, aq, bq: Relay_Probe // the quiet one
    defer relay_probe_destroy(&hl)
    defer relay_probe_destroy(&al)
    defer relay_probe_destroy(&bl)
    defer relay_probe_destroy(&hq)
    defer relay_probe_destroy(&aq)
    defer relay_probe_destroy(&bq)

    for pair in ([]struct {
            p:   ^Relay_Probe,
            ses: ^ksess.Session,
        }{{&hl, &host.s}, {&al, &alice.s}, {&bl, &bob.s}}) {
        ksess.relay_route(&pair.p.relay, pair.ses, LOUD, pair.p, relay_probe_deliver, echo = true)
    }

    for pair in ([]struct {
            p:   ^Relay_Probe,
            ses: ^ksess.Session,
        }{{&hq, &host.s}, {&aq, &alice.s}, {&bq, &bob.s}}) {
        ksess.relay_route(&pair.p.relay, pair.ses, QUIET, pair.p, relay_probe_deliver_quiet, echo = false)
    }

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)

    // THE STAMP. A client's word rides up unsigned; the host writes the id it
    // already resolved from the peer, so every screen — the author's included,
    // because this relay echoes — reads the same author.
    relay_probe_say(&al, 111)
    pump(boxes)

    for got in ([][]Relay_Note{relay_probe_drain(&hl), relay_probe_drain(&al), relay_probe_drain(&bl)}) {
        testing.expect_value(t, len(got), 1)

        if len(got) == 1 {
            testing.expect_value(t, got[0].author, alice.s.me)
            testing.expect_value(t, got[0].n, u32(111))
        }
    }

    // The HOST's own word: broadcast, and delivered locally by the same flag —
    // one code path per side, not a role branch per package.
    relay_probe_say(&hl, 222)
    pump(boxes)

    for got in ([][]Relay_Note{relay_probe_drain(&hl), relay_probe_drain(&al), relay_probe_drain(&bl)}) {
        testing.expect_value(t, len(got), 1)

        if len(got) == 1 {
            testing.expect_value(t, got[0].author, host.s.me)
        }
    }

    // ECHO = FALSE, both arms: the client's own upload coming back around is
    // dropped on arrival, and the host's own broadcast never lands locally.
    relay_probe_say(&aq, 333)
    pump(boxes)
    testing.expect_value(t, len(relay_probe_drain(&aq)), 0) // my own, dropped
    testing.expect_value(t, len(relay_probe_drain(&hq)), 1) // the relay's own copy
    testing.expect_value(t, len(relay_probe_drain(&bq)), 1)
    relay_probe_say(&hq, 444)
    pump(boxes)
    testing.expect_value(t, len(relay_probe_drain(&hq)), 0) // authored here, not heard here
    testing.expect_value(t, len(relay_probe_drain(&aq)), 1)
    testing.expect_value(t, len(relay_probe_drain(&bq)), 1)

    // THE SPOOF. Every transport relays peer to peer, so a client can hand-frame
    // a cast with somebody else's id on it. It reaches no rider: not bob's (it
    // didn't come from HOST_PEER) and not the host's (casts never land on the
    // authority). RELAY_CAST is 1, and the author is the byte a cheater wants.
    w := ksess.session_app_begin(&alice.s, LOUD)
    knet.write_u8(w, 1)
    knet.write_player_id(w, host.s.me) // "the host said this"
    knet.write_u32(w, 999)
    ksess.session_app_flush(&alice.s, ksess.BROADCAST_PEER)
    pump(boxes)
    testing.expect_value(t, len(relay_probe_drain(&bl)), 0)
    testing.expect_value(t, len(relay_probe_drain(&hl)), 0)
    testing.expect_value(t, len(relay_probe_drain(&al)), 0)

    // THE ADDRESSED CAST, under another player's name — comms' catch-up replay
    // and the album's joiner backlog in miniature. It reaches exactly that peer,
    // and it does NOT echo on the host even though this relay echoes: replaying
    // history to one joiner must not re-file it into the authority's own log.
    ap, seated := ksess.session_player(&host.s, alice.s.me)
    testing.expect(t, seated)
    rw := ksess.relay_begin_as(&hl.relay, bob.s.me)
    knet.write_u32(rw, 777)
    ksess.relay_flush(&hl.relay, ap.peer)
    pump(boxes)
    testing.expect_value(t, len(relay_probe_drain(&hl)), 0)
    testing.expect_value(t, len(relay_probe_drain(&bl)), 0)
    only_alice := relay_probe_drain(&al)
    testing.expect_value(t, len(only_alice), 1)

    if len(only_alice) == 1 {
        testing.expect_value(t, only_alice[0].author, bob.s.me)
        testing.expect_value(t, only_alice[0].n, u32(777))
    }
}

// ---- the allocator pin -------------------------------------------------------
//
// kit/session is allocator TIER B (docs/kit/session.md, "The allocator tiers"):
// it STORES an allocator on Session_Wiring and reinstalls it — `context
// .allocator = ses_allocator(s)` — at the top of every ROOT that allocates or
// frees. Until this test existed, that discipline was verified by INSPECTION:
// someone read every root once and counted. An inventory is a snapshot, not a
// guarantee — the next root added to session.odin is not covered by a list
// somebody wrote last month, and the omission is SILENT (the session still
// runs; it just spends memory it does not own).
//
// This is the machine that checks. Two allocators, two different jobs:
//
//   OWNED   — a tracking allocator handed to the session as s.allocator before
//             the first *_start. At teardown it must report no bad frees and
//             nothing still live: the session frees what it allocates, under
//             the allocator that allocated it.
//   FOREIGN — a WATCHING allocator installed as the ambient context.allocator
//             around the entire lifecycle. The session must never touch it.
//             Every allocation that reaches it is recorded with its
//             #caller_location, so a violation names its own call site.
//
// The FOREIGN assertion is the real content. The owned one only says the
// session is internally consistent with itself; the foreign one says every
// allocating root actually REBOUND. Delete a single `context.allocator =
// ses_allocator(s)` from any allocating root in session.odin and this test
// prints the file and line that spent the ambient. That is the failure a hand
// inventory cannot see, and it is the one that bites in production, where the
// ambient at packet time is not the ambient at destroy time — the exact
// assumption kit/sim's Lane had to abandon (a handler-side alloc and its
// teardown free rode different allocators).
//
// What is NOT a violation, and what this pin is careful never to count:
// EXPLICIT allocator arguments. `make(..., context.temp_allocator)` and
// kit/net's `_make(allocator)` procs name their allocator and are unaffected
// by the rebind. Likewise dynamic arrays and maps SELF-CARRY their creation
// allocator, so they are safe by construction. The hazards this actually
// watches are the ones that capture context.allocator at the call site:
// strings.clone (roster names, stat column names), make([]u8, ...) (profile
// rows, backup blobs), and the registry's per-entity shadow/blob/ring slices.

Foreign_Hit :: struct {
    mode: mem.Allocator_Mode,
    loc:  runtime.Source_Code_Location,
}

// The ambient allocator for the pin's lifecycle. It FORWARDS everything to the
// backing allocator — a cheating session still runs correctly, so nothing else
// in the suite changes shape — and records where the cheat came from. A
// tracking allocator was not enough here: it forgets an allocation the moment
// something frees it, and a root that allocates AND frees on the ambient is
// still a root that never rebound. This one never forgets.
Foreign_Watch :: struct {
    backing: mem.Allocator,
    hits:    [dynamic]Foreign_Hit, // allocator set EXPLICITLY — this array must never ride the ambient it watches
}

foreign_watch_proc :: proc(
    data: rawptr,
    mode: mem.Allocator_Mode,
    size, alignment: int,
    old_memory: rawptr,
    old_size: int,
    loc := #caller_location,
) -> (
    []byte,
    mem.Allocator_Error,
) {
    w := cast(^Foreign_Watch)data

    #partial switch mode {
    case .Alloc, .Alloc_Non_Zeroed, .Resize, .Resize_Non_Zeroed:
        append(&w.hits, Foreign_Hit{mode = mode, loc = loc})
    case .Free:
        // A free routed here is the mirror bug: a root that rebound on the
        // allocating path and forgot on the freeing one. Worth naming too.
        if old_memory != nil {
            append(&w.hits, Foreign_Hit{mode = mode, loc = loc})
        }
    }

    return w.backing.procedure(w.backing.data, mode, size, alignment, old_memory, old_size, loc)
}

foreign_watch :: proc(w: ^Foreign_Watch) -> mem.Allocator {
    return mem.Allocator{procedure = foreign_watch_proc, data = w}
}

// The pin's own wire. It cannot reuse Peer_Box: that harness clones envelopes
// and news up Bots from the AMBIENT allocator, and under this test the ambient
// is the thing being watched — every box_send clone would read as a session
// violation and drown the signal. Here every scaffolding allocation names its
// allocator EXPLICITLY, so the only code that can possibly reach the watch is
// kit/session itself.
Pin_Peer :: struct {
    peer:    ksess.Peer_Id,
    s:       ksess.Session,
    out:     [dynamic]Envelope,
    bots:    map[knet.Net_Id]^Bot,
    harness: mem.Allocator,
}

Pin_Loadout :: struct {
    look:  u8,
    ready: bool,
}

pin_send :: proc(user: rawptr, to_peer: ksess.Peer_Id, bytes: []u8, channel: ksess.Channel) {
    p := cast(^Pin_Peer)user
    cloned := make([]u8, len(bytes), p.harness)
    copy(cloned, bytes)
    append(&p.out, Envelope{to = to_peer, data = cloned})
}

pin_make_entity :: proc(
    user: rawptr,
    type: ksess.Entity_Type,
    id: knet.Net_Id,
    owner: knet.Player_Id,
    variant: ksess.Scene_Variant,
) -> (
    rawptr,
    ^knet.Command_Set,
) {
    if variant != ksess.DEFAULT_SCENE_VARIANT {
        return nil, nil
    }

    p := cast(^Pin_Peer)user

    if type != BOT_TYPE {
        return nil, nil
    }

    bot := new(Bot, p.harness)
    p.bots[id] = bot
    return bot, &bot_command_set
}

pin_free_entity :: proc(user: rawptr, id: knet.Net_Id, entity: rawptr) {
    p := cast(^Pin_Peer)user
    mine, ok := p.bots[id]

    if !ok {
        return // a host-side session_spawn entity — the game owns that memory (see box_free_entity)
    }

    delete_key(&p.bots, id)
    free(mine, p.harness)
}

pin_peer_make :: proc(p: ^Pin_Peer, peer: ksess.Peer_Id, harness, owned: mem.Allocator) {
    p.peer = peer
    p.harness = harness
    p.out = make([dynamic]Envelope, 0, 8, harness)
    p.bots = make(map[knet.Net_Id]^Bot, 8, harness)
    p.s.send = pin_send
    p.s.send_user = p
    ksess.session_set_factory(&p.s, p, pin_make_entity, pin_free_entity)
    // TIER B, the wiring half: hand the session its allocator BEFORE the first
    // *_start. A zero here would make session_init adopt the ambient — which is
    // the watch — and the pin would pass vacuously with EVERYTHING foreign and
    // nothing to compare it against.
    p.s.allocator = owned
}

pin_destroy :: proc(p: ^Pin_Peer) {
    for e in p.out {
        delete(e.data, p.harness)
    }

    delete(p.out)

    for _, bot in p.bots {
        free(bot, p.harness)
    }

    delete(p.bots)
    ksess.session_destroy(&p.s)
}

pin_pump :: proc(peers: []^Pin_Peer) {
    for progress := true; progress; {
        progress = false

        for p in peers {
            for len(p.out) > 0 {
                e := p.out[0]
                ordered_remove(&p.out, 0)

                for dst in peers {
                    if dst.peer == p.peer {
                        continue
                    }

                    if e.to == ksess.BROADCAST_PEER || dst.peer == e.to {
                        r := knet.reader_make(e.data)
                        ksess.session_handle_packet(&dst.s, p.peer, &r)
                    }
                }

                delete(e.data, p.harness)
                progress = true
            }
        }
    }
}

pin_step :: proc(peers: []^Pin_Peer, now: ^f64) {
    now^ += 0.05

    for p in peers {
        _, _ = ksess.session_tick(&p.s, 0.05, now^)
    }

    pin_pump(peers)
}

// A do-nothing type hook: the pin installs one only to make the wiring root
// that creates s.type_hooks run inside the watch. It is never fired.
pin_type_hook :: proc(user: rawptr, player: knet.Player_Id, entity: knet.Net_Id, cmd: u16, ok: bool) {
}

@(test)
the_session_never_spends_the_ambient_allocator :: proc(t: ^testing.T) {
    harness := context.allocator // the runner's own; the pin's scaffolding rides this EXPLICITLY

    owned: mem.Tracking_Allocator
    mem.tracking_allocator_init(&owned, harness, harness)
    defer mem.tracking_allocator_destroy(&owned)
    // Collect bad frees instead of panicking on the first: the verdict below
    // wants to REPORT them all, and a panic raised inside a session root would
    // take the rest of the teardown with it.
    owned.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array

    watch := Foreign_Watch {
        backing = harness,
    }
    watch.hits = make([dynamic]Foreign_Hit, 0, 16, harness)
    defer delete(watch.hits)

    host, alice, bob: Pin_Peer
    pin_peer_make(&host, 1, harness, mem.tracking_allocator(&owned))
    pin_peer_make(&alice, 100, harness, mem.tracking_allocator(&owned))
    pin_peer_make(&bob, 200, harness, mem.tracking_allocator(&owned))
    peers := []^Pin_Peer{&host, &alice, &bob}

    // ---- everything from here to the restore runs with the WATCH as ambient --
    // The session may not touch it: not at start, not in a packet handler, not
    // on a tick, not at a re-init, not at destroy.
    prev := context.allocator
    context.allocator = foreign_watch(&watch)

    ksess.session_configure(&host.s, {max_players = 4})
    // A WIRING root, inside the watch on purpose. type_hooks is the same
    // zero-map class as focus/stats — a map's first insert decides where the
    // whole table lives — but it is wiring, so it is freed at session_destroy
    // under the session's own allocator. Created on a caller's ambient and
    // freed on the session's is precisely the cross-allocator pairing this pin
    // exists to refuse, and nothing else in this lifecycle reaches it.
    ksess.session_set_type_hook(&host.s, 7, &host, pin_type_hook)
    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pin_pump(peers)

    // Both creation paths: one entity built BY HAND (the game owns the memory,
    // the session owns only the registry shadow) and one through the factory
    // pair. They allocate different things and rebind at different roots.
    b1 := Bot {
        hp = 30,
        x  = 3,
    }
    id1 := ksess.session_spawn(&host.s, BOT_TYPE, &b1, &bot_command_set)
    ksess.session_start_replicating(&host.s)
    pin_pump(peers)

    made, id2 := ksess.session_spawn_make(&host.s, BOT_TYPE, owner = alice.s.me)
    (cast(^Bot)made).hp = 55
    (cast(^Bot)made).x = 9
    ksess.session_spawn_send(&host.s, id2)
    pin_pump(peers)

    // Blobs and interest: registry-internal slices that capture context
    // .allocator at their call site, and the SES_AOI re-declare's writer.
    ksess.session_set_blob(&host.s, id1, transmute([]u8)string("rune-1"))
    ksess.session_set_interest(&host.s, 300, 50, nil, bot_locate)
    ksess.session_set_focus(&host.s, alice.s.me, 0, 0)

    // Stat columns (strings.clone) and profile rows (make([]u8, size)) — both
    // allocated from one entry point and freed in run_destroy, which is the
    // pairing Tier B exists to protect.
    kills := ksess.session_stat_column(&host.s, "kills")
    ksess.session_stat_set(&host.s, alice.s.me, kills, 5)
    ksess.session_profile_install(&host.s, Pin_Loadout)
    ksess.session_profile_install(&alice.s, Pin_Loadout)
    mine := ksess.session_profile_mine(&alice.s, Pin_Loadout)
    mine.look = 3
    mine.ready = true

    // Ticks: the delta walk, stream rings, the stats cadence, the profile
    // relay, the edge pass, and the host's periodic backup snapshot.
    now := 100.0

    for _ in 0 ..< 24 {
        pin_step(peers, &now)
    }

    // The departure roots, all three shapes — each one allocates a writer, and
    // each one is reached from a different place in a real game (a moderation
    // call, a transport callback, the player's own quit button).
    ksess.session_despawn(&host.s, id1)
    pin_pump(peers)
    ksess.session_kick(&host.s, bob.s.me, ban = true)
    pin_pump(peers)
    ksess.session_client_leave(&alice.s)
    pin_pump(peers)
    ksess.session_peer_disconnected(&host.s, alice.peer)
    pin_pump(peers)

    // RE-INIT: back to lobby, rehost. session_init's re-entrant teardown frees
    // the DEAD run — and must free it under the allocator that built it, not
    // under whatever ambient the rehost happens to run in. This one is a
    // deliberately hostile ambient, which is the only way to tell.
    ksess.session_host_start(&host.s, "hosty-again")
    ksess.session_stat_column(&host.s, "kills")
    pin_pump(peers)

    pin_destroy(&host)
    pin_destroy(&alice)
    pin_destroy(&bob)

    context.allocator = prev
    // ---- the verdicts --------------------------------------------------------

    // THE ONE THAT IS THE POINT. Every hit is a root that reached memory
    // without rebinding, and the location IS the root.
    for h in watch.hits {
        testing.expectf(
            t,
            false,
            "kit/session spent the AMBIENT allocator (%v) at %s:%d:%d — a root missing `context.allocator = ses_allocator(s)`",
            h.mode,
            h.loc.file_path,
            h.loc.line,
            h.loc.column,
        )
    }

    testing.expect_value(t, len(watch.hits), 0)

    // A pin that only asserts "no foreign allocations" is satisfied for free by
    // a session that allocated nothing at all — a lifecycle that quietly stopped
    // doing work would read as proof. This is the floor that says the run
    // happened (227 at the time of writing; the floor is loose on purpose, it
    // guards against ZERO, not against drift).
    testing.expectf(
        t,
        owned.total_allocation_count > 150,
        "the lifecycle must actually exercise the session (%d allocations) — a silent run would satisfy the foreign assertion vacuously",
        owned.total_allocation_count,
    )

    for b in owned.bad_free_array {
        testing.expectf(
            t,
            false,
            "kit/session bad free @ %p at %s:%d",
            b.memory,
            b.location.file_path,
            b.location.line,
        )
    }

    testing.expect_value(t, len(owned.bad_free_array), 0)

    for _, e in owned.allocation_map {
        testing.expectf(
            t,
            false,
            "kit/session leaked %d bytes from %s:%d",
            e.size,
            e.location.file_path,
            e.location.line,
        )
    }

    testing.expect_value(t, len(owned.allocation_map), 0)
}

// REPLAY: record the packets a client receives, then rebuild a fresh client from
// that tape ALONE and prove — via the state hash — it reconstructs the exact
// world the recorded client saw. The wire-tap + state_hash desync-forensics answer.
@(test)
replay_reconstructs_the_recorded_world :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_record_start(&alice.s) // capture from BEFORE the welcome
    ksess.session_client_join(&alice.s)
    pump(boxes) // welcome + world land in the tape

    // A run: two entities (one alice's), host state mutated into deltas.
    b1 := Bot {
        hp = 30,
        x  = 3,
    }
    id1 := ksess.session_spawn(&host.s, BOT_TYPE, &b1, &bot_command_set)
    b2 := Bot {
        hp = 10,
    }
    id2 := ksess.session_spawn(&host.s, BOT_TYPE, &b2, &bot_command_set, owner = alice.s.me)
    ksess.session_start_replicating(&host.s)
    now := 50.0

    for _ in 0 ..< 8 {
        b1.hp -= 1 // host-authoritative change -> a delta to alice
        step(boxes, &now)
    }

    // Copy the tape (a slice into alice's buffer), then rebuild from it alone.
    src := ksess.session_recording(&alice.s)
    testing.expect(t, len(src) > 0, "alice recorded packets")
    rec := make([]u8, len(src))
    defer delete(rec)
    copy(rec, src)

    replay: Peer_Box
    box_make(&replay, 500)
    defer box_destroy(&replay)
    ksess.session_client_start(&replay.s, TOKEN_ALICE, "alice") // client mode; the tape seats it
    fed := ksess.session_replay(&replay.s, rec)
    testing.expect(t, fed > 0, "packets replayed")

    // Byte-for-byte the same world — the state hash is the proof.
    testing.expect_value(t, ksess.session_state_hash(&replay.s), ksess.session_state_hash(&alice.s))
    testing.expect(t, replay.bots[id1] != nil && replay.bots[id2] != nil, "entities rebuilt from the tape")
    testing.expect_value(t, replay.bots[id1].hp, i32(22)) // 30 - 8, through the replayed deltas

    // Teeth: half the tape rebuilds less, so the hashes must part.
    replay2: Peer_Box
    box_make(&replay2, 600)
    defer box_destroy(&replay2)
    ksess.session_client_start(&replay2.s, TOKEN_ALICE, "alice")
    ksess.session_replay(&replay2.s, rec[:len(rec) / 2])
    testing.expect(
        t,
        ksess.session_state_hash(&replay2.s) != ksess.session_state_hash(&alice.s),
        "a partial replay is not the full world",
    )
}

// BANDWIDTH BUDGET: a per-peer stream cap sends only the highest-priority updates
// that fit — stalest first, so the send is bounded AND nothing starves. Every
// entity gets its turn within the rotation.
@(test)
stream_budget_bounds_and_rotates :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}
    now := f64(1000)

    // A tight per-peer stream budget; interest ON (the budget needs the per-peer
    // routing it turns on) with a wide radius so every entity stays in the set.
    ksess.session_configure(&host.s, ksess.Session_Config{stream_budget = 24})
    ksess.session_host_start(&host.s, "hosty")
    ksess.session_set_interest(&host.s, 5000, 0, nil, bot_locate)
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    ksess.session_set_focus(&host.s, alice.s.me, 100, 0)
    ksess.session_start_replicating(&host.s)

    // N host-streamed entities (owner = the host's own id, so they stream),
    // clustered near alice's focus so all are in her interest.
    N :: 8
    bots: [N]Bot
    ids: [N]knet.Net_Id

    for i in 0 ..< N {
        bots[i] = Bot {
            hp = 1,
            x  = f32(100 + i),
        }
        ids[i] = ksess.session_spawn(&host.s, BOT_TYPE, &bots[i], &bot_command_set, owner = host.s.me)
    }

    // One tick: the budget sends SOME but not ALL — bounded below the full set.
    step(boxes, &now)
    tk := ksess.session_tick_no(&host.s)
    this_tick := 0

    for key, sent in host.s.stream_sent {
        if key.player == alice.s.me && sent == tk {
            this_tick += 1
        }
    }

    testing.expect(t, this_tick >= 1, "the budget still makes progress")
    testing.expect(t, this_tick < N, "the budget bounds a tick below the full set")

    // Over many ticks EVERY entity gets its turn (nothing starves) and none waits
    // longer than the rotation — the stalest-first order guarantees both.
    for _ in 0 ..< 30 {
        step(boxes, &now)
    }

    tk = ksess.session_tick_no(&host.s)
    seen := 0
    max_stale := u64(0)

    for i in 0 ..< N {
        if sent, ok := host.s.stream_sent[{alice.s.me, ids[i]}]; ok {
            seen += 1

            if tk - sent > max_stale {
                max_stale = tk - sent
            }
        }
    }

    testing.expect_value(t, seen, N) // all rotated through — no starvation
    testing.expect(t, max_stale < u64(N), "no entity waits longer than the rotation")
}

// TYPED app routes: session_app_send_typed frames a POD payload and
// session_app_listen hands it back DECODED — no rawptr read loop.
Ping_Msg :: struct {
    a: i32,
    b: f32,
}

Ping_Probe :: struct {
    got:   Ping_Msg,
    calls: int,
}

@(test)
typed_app_route_decodes_the_payload :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    TAG :: u8(5)
    route: ksess.Typed_Route(Ping_Msg)
    probe: Ping_Probe
    ksess.session_app_listen(&alice.s, TAG, &route, &probe, proc(user: rawptr, from: knet.Player_Id, msg: Ping_Msg) {
        p := cast(^Ping_Probe)user
        p.got = msg
        p.calls += 1
    })

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    ap, _ := ksess.session_player(&host.s, alice.s.me)

    // The host sends a typed payload; alice's handler gets it decoded.
    ksess.session_app_send_typed(&host.s, TAG, Ping_Msg{a = 42, b = 3.5}, ap.peer)
    pump(boxes)
    testing.expect_value(t, probe.calls, 1)
    testing.expect_value(t, probe.got.a, i32(42))
    testing.expect_value(t, probe.got.b, f32(3.5))

    // Teeth: a short payload never reaches the handler (the dispatch bounds-checks).
    w := ksess.session_app_begin(&host.s, TAG)
    knet.write_u8(w, 1) // 1 byte, < size_of(Ping_Msg)
    ksess.session_app_flush(&host.s, ap.peer)
    pump(boxes)
    testing.expect_value(t, probe.calls, 1) // still 1 — the short one was dropped
}

Traffic_Probe :: struct {
    calls:      int,
    violations: int,
    last:       ksess.Traffic_Violation,
    response:   ksess.Traffic_Response,
}

traffic_probe_message :: proc(user: rawptr, from: knet.Player_Id, from_peer: ksess.Peer_Id, r: ^knet.Reader) {
    (cast(^Traffic_Probe)user).calls += 1
}

traffic_probe_hook :: proc(user: rawptr, violation: ksess.Traffic_Violation) -> ksess.Traffic_Response {
    p := cast(^Traffic_Probe)user
    p.violations += 1
    p.last = violation
    return p.response
}

@(test)
traffic_budgets_are_channel_specific_and_refill :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_configure(
        &host.s,
        {
            traffic = {
                reliable = {packets_per_second = 2, bytes_per_second = 8, burst_seconds = 1},
                stream = {packets_per_second = 1, bytes_per_second = 4, burst_seconds = 1},
            },
        },
    )
    reliable, stream: Traffic_Probe
    ksess.session_app_route(&host.s, 4, &reliable, traffic_probe_message)
    ksess.session_app_route(&host.s, 5, &stream, traffic_probe_message)
    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    // Each frame is four session bytes: [SES_APP][tag][u16 payload]. The
    // reliable bucket admits exactly two; the stream bucket exactly one.
    for _ in 0 ..< 3 {
        w := ksess.session_app_begin(&alice.s, 4)
        knet.write_u16(w, 7)
        ksess.session_app_flush(&alice.s, ksess.HOST_PEER)
    }

    for _ in 0 ..< 2 {
        w := ksess.session_app_begin(&alice.s, 5)
        knet.write_u16(w, 9)
        ksess.session_app_flush(&alice.s, ksess.HOST_PEER, .Stream)
    }

    pump(boxes)
    testing.expect_value(t, reliable.calls, 2)
    testing.expect_value(t, stream.calls, 1)

    stats, ok := ksess.session_traffic_stats(&host.s, alice.s.me)
    testing.expect(t, ok)
    testing.expect_value(t, stats.reliable.packets, u64(2))
    testing.expect_value(t, stats.reliable.bytes, u64(8))
    testing.expect_value(t, stats.reliable.dropped, u64(1))
    testing.expect_value(t, stats.stream.packets, u64(1))
    testing.expect_value(t, stats.stream.bytes, u64(4))
    testing.expect_value(t, stats.stream.dropped, u64(1))
    testing.expect_value(t, ksess.session_traffic_dropped(&host.s), u64(2))

    // One second restores one full bucket; the two channels refill independently.
    _, _ = ksess.session_tick(&host.s, 1.0, 1.0)
    w := ksess.session_app_begin(&alice.s, 4)
    knet.write_u16(w, 7)
    ksess.session_app_flush(&alice.s, ksess.HOST_PEER)
    w = ksess.session_app_begin(&alice.s, 5)
    knet.write_u16(w, 9)
    ksess.session_app_flush(&alice.s, ksess.HOST_PEER, .Stream)
    pump(boxes)
    testing.expect_value(t, reliable.calls, 3)
    testing.expect_value(t, stream.calls, 2)
}

@(test)
authority_action_ingress_is_one_ordered_pipeline_for_both_models :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)

    base := ksess.Authority_Action_Request {
        player        = alice.s.me,
        peer          = alice.peer,
        seq           = 1,
        entity        = 44,
        action        = 7,
        packet_bytes  = 24,
        payload_valid = true,
        target_exists = true,
        action_exists = true,
        owner         = alice.s.me,
        policy        = knet.ACTION_OWNER,
        args_valid    = true,
    }

    immediate := ksess.session_authority_action_admit(&host.s, base)
    testing.expect(t, immediate.admitted && immediate.reason == .None)

    duplicate := ksess.session_authority_action_admit(&host.s, base)
    testing.expect(t, !duplicate.admitted && !duplicate.respond)
    testing.expect_value(t, duplicate.stage, ksess.Authority_Ingress_Stage.Dedup)

    // Sequence spaces are model-qualified: a scheduled action may carry the
    // same raw sequence without aliasing the immediate action above.
    scheduled := base
    scheduled.model = .Scheduled
    scheduled.has_tick = true
    scheduled.tick = 11
    scheduled.authority_tick = 10
    scheduled.max_future_tick = 2
    scheduled_decision := ksess.session_authority_action_admit(&host.s, scheduled)
    testing.expect(t, scheduled_decision.admitted)

    future := scheduled
    future.seq = 2
    future.tick = 13
    future_decision := ksess.session_authority_action_admit(&host.s, future)
    testing.expect_value(t, future_decision.reason, knet.Action_Reject_Reason.Stale)
    testing.expect_value(t, future_decision.stage, ksess.Authority_Ingress_Stage.Tick)

    bad_args := base
    bad_args.seq = 2
    bad_args.args_valid = false
    bad_args_decision := ksess.session_authority_action_admit(&host.s, bad_args)
    testing.expect_value(t, bad_args_decision.reason, knet.Action_Reject_Reason.Malformed)
    testing.expect_value(t, bad_args_decision.stage, ksess.Authority_Ingress_Stage.Arguments)

    seat, _ := ksess.session_player(&host.s, alice.s.me)
    seat.spectator = true
    host.s.players[alice.s.me] = seat
    spectator := base
    spectator.seq = 3
    spectator_decision := ksess.session_authority_action_admit(&host.s, spectator)
    testing.expect_value(t, spectator_decision.reason, knet.Action_Reject_Reason.Access)
    testing.expect_value(t, spectator_decision.stage, ksess.Authority_Ingress_Stage.Seat)

    stats := ksess.session_authority_ingress_stats(&host.s)
    testing.expect_value(t, stats.admitted, u64(2))
    testing.expect_value(t, stats.rejected, u64(4))
    testing.expect_value(t, stats.duplicate, u64(1))
    testing.expect_value(t, stats.by_model[int(knet.Action_Model.Immediate)], u64(1))
    testing.expect_value(t, stats.by_model[int(knet.Action_Model.Scheduled)], u64(1))
}

@(test)
traffic_hook_can_escalate_a_drop_to_a_run_ban :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    ksess.session_configure(
        &host.s,
        {traffic = {reliable = {packets_per_second = 1, bytes_per_second = 1024, burst_seconds = 1}}},
    )
    probe := Traffic_Probe {
        response = .Ban,
    }
    ksess.session_app_route(&host.s, 4, &probe, traffic_probe_message)
    ksess.session_set_traffic_hook(&host.s, &probe, traffic_probe_hook)
    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    drain(&host.s)
    drain(&alice.s)

    // First packet spends the token; the next is refused before its handler and
    // the hook turns that typed violation into the ordinary kick+ban lifecycle.
    for _ in 0 ..< 2 {
        ksess.session_app_send(&alice.s, ksess.HOST_PEER, 4, {})
    }

    pump(boxes)
    testing.expect_value(t, probe.calls, 1)
    testing.expect_value(t, probe.violations, 1)
    testing.expect_value(t, probe.last.player, alice.s.me)
    testing.expect_value(t, probe.last.peer, alice.peer)
    testing.expect_value(t, probe.last.class, ksess.Traffic_Class.Reliable)
    testing.expect_value(t, probe.last.strikes, u64(1))
    p, seated := ksess.session_player(&host.s, alice.s.me)
    testing.expect(t, seated)
    testing.expect(t, !p.connected, "automatic escalation revokes the seat")
    kicked := false

    for ev in drain(&alice.s) {
        if _, ok := ev.(ksess.Ev_Kicked); ok {
            kicked = true
        }
    }

    testing.expect(t, kicked, "the target receives the deliberate kick reason")

    // Ban is the existing run-scoped token denial, not a second moderation path.
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    denied := false

    for ev in drain(&alice.s) {
        if e, ok := ev.(ksess.Ev_Join_Denied); ok && e.reason == .Banned {
            denied = true
        }
    }

    testing.expect(t, denied)
}

// The ready-up lobby decision — who's ready, and whether the host may
// start. The ready bit is the game's (a test map here); the kit owns the gate.
ready_up_flags: map[knet.Player_Id]bool

ready_up_is_ready :: proc(s: ^ksess.Session, pid: knet.Player_Id) -> bool {
    return ready_up_flags[pid]
}

@(test)
ready_up_gates_start_on_everyone_ready :: proc(t: ^testing.T) {
    host, alice, bob: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    box_make(&bob, 200)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    defer box_destroy(&bob)
    boxes := []^Peer_Box{&host, &alice, &bob}

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    ksess.session_client_start(&bob.s, TOKEN_BOB, "bob")
    ksess.session_client_join(&bob.s)
    pump(boxes)

    defer delete(ready_up_flags)

    // Nobody ready: 0/3, and the host cannot start.
    tal := ksess.ready_tally(&host.s, ready_up_is_ready)
    testing.expect_value(t, tal.present, 3)
    testing.expect_value(t, tal.ready, 0)
    testing.expect(t, !ksess.ready_can_start(&host.s, 2, ready_up_is_ready), "no start with nobody ready")

    // Two of three ready: still gated (all present must be ready).
    ready_up_flags[host.s.me] = true
    ready_up_flags[alice.s.me] = true
    tal = ksess.ready_tally(&host.s, ready_up_is_ready)
    testing.expect_value(t, tal.ready, 2)
    testing.expect(t, !ksess.ready_can_start(&host.s, 2, ready_up_is_ready), "not everyone ready yet")

    // All three ready and >= min: the host may start.
    ready_up_flags[bob.s.me] = true
    testing.expect(t, ksess.ready_can_start(&host.s, 2, ready_up_is_ready), "all ready, min met")

    // A CLIENT never gets to start, no matter the room.
    testing.expect(t, !ksess.ready_can_start(&alice.s, 2, ready_up_is_ready), "starting is the host's")
}

// ── adaptive interp delay (interp.odin) ──────────────────────────────────────
// A PURE controller: it carries no Session or clock, so it is pinned directly
// with synthetic (need, dt) sequences. The whole design is the asymmetry — grow
// promptly for correctness headroom, shrink slowly + hysteretically so it never
// shrinks into a spike. `want` here is the raw link need (rtt/2 + 2*jitter); the
// controller adds INTERP_MARGIN (10ms) on top.

@(test)
interp_adapt_reset_and_no_op :: proc(t: ^testing.T) {
    a: ksess.Interp_Adapt
    ksess.interp_adapt_reset(&a, 0.15, 0.60)
    testing.expect_value(t, a.delay, 0.15) // starts AT the floor
    testing.expect_value(t, a.min, 0.15)
    testing.expect_value(t, a.max, 0.60)
    // dt <= 0 never moves the value (pure, resume-safe).
    testing.expect_value(t, ksess.interp_adapt_update(&a, 1.0, 0), 0.15)
    testing.expect_value(t, ksess.interp_adapt_update(&a, 1.0, -0.1), 0.15)
    // A ceiling below the floor collapses to the floor (never renders fresher).
    b: ksess.Interp_Adapt
    ksess.interp_adapt_reset(&b, 0.15, 0.05)
    testing.expect_value(t, b.max, 0.15)
    testing.expect_value(t, b.delay, 0.15)
}

@(test)
interp_adapt_grows_promptly_to_target :: proc(t: ^testing.T) {
    a: ksess.Interp_Adapt
    ksess.interp_adapt_reset(&a, 0.05, 0.60) // 50ms floor
    want := 0.12 * 0.5 + 0.02 * 2.0 // a 120ms link, jitter 20ms -> 0.10
    target := want + ksess.INTERP_MARGIN // 0.11
    dt := 1.0 / 60.0
    steps := 0

    for a.delay < target - 1e-9 && steps < 240 {
        ksess.interp_adapt_update(&a, want, dt)
        steps += 1
    }

    testing.expect(t, abs(a.delay - target) < 1e-6, "grew all the way to the target")
    testing.expect(t, f64(steps) * dt < 1.0, "grew in under a second (0.06 / 0.25 = 0.24s)")

    // Held at target: another second of the same need does not overshoot.
    for _ in 0 ..< 60 {
        ksess.interp_adapt_update(&a, want, dt)
    }

    testing.expect(t, abs(a.delay - target) < 1e-6, "holds at the target, no overshoot")
}

@(test)
interp_adapt_shrinks_slow_and_hysteretic :: proc(t: ^testing.T) {
    a: ksess.Interp_Adapt
    ksess.interp_adapt_reset(&a, 0.05, 0.60)
    dt := 1.0 / 60.0

    // Converge high first (want 0.30 -> target 0.31).
    for _ in 0 ..< 300 {
        ksess.interp_adapt_update(&a, 0.30, dt)
    }

    high := a.delay
    testing.expect(t, abs(high - (0.30 + ksess.INTERP_MARGIN)) < 1e-6, "converged to the high target")

    // The link improves (want 0.05). For nearly SHRINK_HOLD seconds: nothing.
    held := 0.0

    for held < ksess.SHRINK_HOLD - 0.1 {
        ksess.interp_adapt_update(&a, 0.05, dt)
        held += dt
    }

    testing.expect(t, abs(a.delay - high) < 1e-6, "no shrink until the hold elapses (hysteresis)")

    // Past the hold it begins to shrink — but SLOWLY (~0.02/s, not a snap).
    for _ in 0 ..< 60 {
        ksess.interp_adapt_update(&a, 0.05, dt)
    } // ~1s past the hold

    dropped := high - a.delay
    testing.expect(t, dropped > 0, "shrinks once the hold has elapsed")
    testing.expect(t, dropped < 0.05, "and shrinks slowly — ~0.02/s, far under the 0.25/s grow")
}

@(test)
interp_adapt_clamps_to_the_ceiling :: proc(t: ^testing.T) {
    a: ksess.Interp_Adapt
    ksess.interp_adapt_reset(&a, 0.05, 0.20) // 200ms ceiling
    dt := 1.0 / 60.0

    for _ in 0 ..< 600 {
        ksess.interp_adapt_update(&a, 0.50, dt)
    } // a brutal link wants 0.5s

    testing.expect(t, a.delay <= 0.20 + 1e-9, "never exceeds the ceiling")
    testing.expect(t, abs(a.delay - 0.20) < 1e-6, "pins at the ceiling under a brutal link")
    testing.expect(t, abs(a.target - 0.20) < 1e-6, "the target is clamped too")
}

// ---- born at the send: the authority's own Ev_Spawned, synchronously ----------

Born_Probe :: struct {
    s:          ^ksess.Session,
    got:        [dynamic]ksess.Ev_Spawned,
    hp_at_born: i32, // the entity's FIELDS as the hook sees them (set before the send = dressed)
    known:      bool, // the registry knows the id inside the hook
}

born_probe_hook :: proc(user: rawptr, ev: ksess.Ev_Spawned) {
    p := cast(^Born_Probe)user
    append(&p.got, ev)

    if e, ok := knet.registry_get(&p.s.reg, ev.id); ok {
        p.known = true
        p.hp_at_born = (cast(^Bot)e.entity).hp
    }
}

@(test)
born_hook_delivers_the_hosts_own_spawns_at_the_send :: proc(t: ^testing.T) {
    host, alice: Peer_Box
    box_make(&host, 1)
    box_make(&alice, 100)
    defer box_destroy(&host)
    defer box_destroy(&alice)
    boxes := []^Peer_Box{&host, &alice}

    probe := Born_Probe {
        s = &host.s,
    }
    defer delete(probe.got)
    ksess.session_set_born(&host.s, &probe, born_probe_hook) // pre-start wiring: survives the start

    ksess.session_host_start(&host.s, "hosty")
    ksess.session_client_start(&alice.s, TOKEN_ALICE, "alice")
    ksess.session_client_join(&alice.s)
    pump(boxes)
    drain(&host.s)
    drain(&alice.s)
    ksess.session_start_replicating(&host.s)
    pump(boxes)
    drain(&alice.s)

    // The factory pair: MAKE is not born (fields unset) — SEND is, and it fires
    // before session_spawn_send returns, with the registry row and the fields
    // already in place.
    made, id := ksess.session_spawn_make(&host.s, BOT_TYPE, owner = alice.s.me)
    testing.expect_value(t, len(probe.got), 0)
    (cast(^Bot)made).hp = 7
    ksess.session_spawn_send(&host.s, id)
    testing.expect_value(t, len(probe.got), 1)
    testing.expect_value(t, probe.got[0].id, id)
    testing.expect_value(t, probe.got[0].type, BOT_TYPE)
    testing.expect_value(t, probe.got[0].owner, alice.s.me)
    testing.expect(t, probe.known, "the registry knows the entity inside the born hook")
    testing.expect_value(t, probe.hp_at_born, i32(7))

    // And the host's queue carries NOTHING for it — a poll loop never sees a
    // born-delivered spawn twice.
    for ev in drain(&host.s) {
        _, is_spawn := ev.(ksess.Ev_Spawned)
        testing.expect(t, !is_spawn, "host queue must not carry a born-delivered spawn")
    }

    // The by-hand door (session_spawn, pre-filled entity) is born at the call.
    hand := Bot {
        hp = 3,
    }
    id2 := ksess.session_spawn(&host.s, BOT_TYPE, &hand, &bot_command_set)
    testing.expect_value(t, len(probe.got), 2)
    testing.expect_value(t, probe.got[1].id, id2)
    testing.expect_value(t, probe.hp_at_born, i32(3))
    testing.expect_value(t, len(drain(&host.s)), 0)

    // The CLIENT path is untouched: alice hears both from her queue, in order.
    pump(boxes)
    seen := make([dynamic]knet.Net_Id, context.temp_allocator)

    for ev in drain(&alice.s) {
        if sp, ok := ev.(ksess.Ev_Spawned); ok {
            append(&seen, sp.id)
        }
    }

    testing.expect_value(t, len(seen), 2)

    if len(seen) == 2 {
        testing.expect_value(t, seen[0], id)
        testing.expect_value(t, seen[1], id2)
    }

    // nil restores the queue: the host's next spawn is polled like before.
    ksess.session_set_born(&host.s, nil, nil)
    late := Bot {
        hp = 1,
    }
    id3 := ksess.session_spawn(&host.s, BOT_TYPE, &late, &bot_command_set)
    testing.expect_value(t, len(probe.got), 2)
    polled := false

    for ev in drain(&host.s) {
        if sp, ok := ev.(ksess.Ev_Spawned); ok && sp.id == id3 {
            polled = true
        }
    }

    testing.expect(t, polled, "without a born hook the host's own spawn is polled as before")
}
