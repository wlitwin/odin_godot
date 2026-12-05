//gd:extends Node
//gd:class CaveLobby
package cavecrawl_scripts

// ----------------------------------------------------------------------------
// Cavecrawl, Kit's co-op reference game: lobby, chat, a lootable world,
// predicted combat under latency, hostile dwellers, saves and host migration.
// This file holds the shared constants and types, the CaveLobby state, and
// ready/process. CaveLobby continues in net.odin (Host/Join), world.odin
// (spawning, prompt), input.odin, rocks.odin (rock visuals), host.odin
// (authority tick, AI), save.odin and queries.odin; each entity has a file.
// ----------------------------------------------------------------------------

import "core:fmt"
import gd "godot:godot"
import kai "godot:kit/ai"
import kboot "godot:kit/boot"
import kcombat "godot:kit/combat"
import kcomms "godot:kit/comms"
import kfx "godot:kit/fx"
import kitems "godot:kit/items"
import knet "godot:kit/net"
import netgd "godot:kit/netgd"
import ksess "godot:kit/session"
import steamgd "godot:kit/steamgd"
import kui "godot:kit/ui"

DEFAULT_PORT :: 4242
MSG_SESSION :: u8(0) // the message-kind byte that carries all kit/session traffic

// ---- the cave's vocabulary (shared by every script in this package) ----

REACH :: f32(40) // interaction reach in pixels — prompt AND host gate use it

GEM :: kitems.Item_Id(1)
TORCH :: kitems.Item_Id(2)

// SPELUNKER_TYPE through RELIC_TYPE are generated: each scene field below
// declares its entity type and stable wire number in its tag, and scriptgen
// emits the constants and the factory table. See world.odin's hooks.

WALK_SPEED :: f32(120) // px/s

// ---- combat ----

MAX_HP :: i32(100)
MAX_STAMINA :: i32(10)
ROCK_ABILITY :: kcombat.Ability_Def {
    name     = "rock",
    cooldown = 20,
    cost     = 3,
} // 1s at 20 Hz
HEAL_ABILITY :: kcombat.Ability_Def {
    name     = "bandage",
    cooldown = 60,
    cost     = 5,
} // 3s
HEAL_AMOUNT :: i32(25)
ROCK_DMG :: i32(35)
ROCK_SPEED :: f32(12) // px per net tick
ROCK_TTL :: u16(24) // ~288 px of flight
CAST_LEASH :: f32(64) // how far a claimed cast origin may differ from the host's lagged copy
BODY_RADIUS :: f32(14)
RESPAWN_TICKS :: 60 // 3s in the grave
CHILL :: u8(1) // rocks chill what they don't kill
REVIVE_HP :: i32(30) // where a revive leaves you: alive, not well
SPAWN_X :: f32(80)
SPAWN_Y :: f32(120)

// Command wire ids (SPELUNKER_CMD_THROW, CHEST_CMD_TAKE, ...) are GENERATED
// per class — stable name hashes, not positions; see the *.gen.odin files.

// kit/comms rides SES_APP tag 0; fire announcements ride tag 1.
TAG_FIRE :: u8(1)
FIRE_ROCK :: u8(1)

// ---- cave dwellers ----

DWELLER_HP :: i32(70) // two rocks
DWELLER_SPEED :: f32(4) // px per tick (players outrun them)
DWELLER_AGGRO :: f32(100) // sight radius (open cave: no LoS blocker)
BITE_RANGE :: f32(24)
BITE_DMG :: i32(10)
BITE_CD :: u16(30) // 1.5s between bites
FLEE_BELOW :: i32(35) // one rock in: it runs

// ---- the floors ----
//
// Each floor is a data asset: a CaveLevelDef .tres names the floor's scene
// (backdrop and spawn markers, loaded locally by every peer, since static
// scenery never needs the network) plus the chest stock and the wave plan.
// Descending despawns the old floor's entities, increments the replicated
// depth byte and builds the next floor from its def; the same replication
// that built floor 1 delivers floor 2 to every peer. Depths beyond the table
// reuse the deepest floor (the cave goes on).
MAX_WAVES :: 8


// The host-only part of a dweller's AI state (never replicated).
Dweller_Brain :: struct {
    home:    [3]f32,
    bite_cd: u16,
}

// One rock in the host's authoritative simulation; only these rocks deal damage.
Cave_Rock :: struct {
    p:       kcombat.Projectile,
    shooter: knet.Player_Id,
}

CaveLobby :: struct {
    owner:            gd.Node,
    ses:              ksess.Session,
    comms:            kcomms.Comms,
    boot:             kboot.Boot, // lobby/chat/score/legend/wire/stage/world — kit-built, game-owned
    // The Inspector's Session group: the lobby's title, status line and
    // control legend, and the other settings a designer tunes. cave.tscn
    // stores their values; cave_lobby_net_attach reads them.
    session:          kboot.Settings,
    revive_price:     gd.Int `gd:"export,range=0:99:1"`, // gems transferred on a successful rescue
    running:          bool, // hosting or joining (transport is up)

    // The authored entity scenes, assigned in cave.tscn's inspector. Each
    // `entity=Name:id` tag declares a factory entry: the struct the scene
    // belongs to and its stable wire number. Scriptgen generates the type
    // constants, the factory table and the typed hook dispatch from these,
    // and the generated attach in ready() installs them. Bodies, particles
    // and layout stay in the editor.
    spelunker_scene:  gd.Packed_Scene `gd:"entity=Spelunker:1"`,
    chest_scene:      gd.Packed_Scene `gd:"entity=Chest:2"`,
    door_scene:       gd.Packed_Scene `gd:"entity=Door:3"`,
    pickup_scene:     gd.Packed_Scene `gd:"entity=Pickup:4"`,
    dweller_scene:    gd.Packed_Scene `gd:"entity=Dweller:5"`,
    level_scene:      gd.Packed_Scene `gd:"entity=Level:6"`,
    relic_scene:      gd.Packed_Scene `gd:"entity=Relic:7"`,

    // The campaign: one CaveLevelDef data asset per floor (scene + loot +
    // waves), authored in the inspector.
    floor1_def:       gd.Resource `gd:"export,resource=CaveLevelDef"`,
    floor2_def:       gd.Resource `gd:"export,resource=CaveLevelDef"`,

    // The current floor, as loaded on THIS peer: the scene instance under
    // `stage`, plus the host-side caches read from its def + markers.
    scenery:          gd.Node, // the loaded level_N.tscn instance (nil pre-game)
    scenery_depth:    u8, // which depth `scenery` shows
    dens:             [2][3]f32, // host: den positions, from the floor's markers
    waves:            [MAX_WAVES]kai.Wave, // host: the floor's wave plan
    waves_n:          int,

    // ---- the world ----
    table:            kitems.Table,
    prompt:           kui.Prompt,
    inv:              kui.Inv,
    spelunkers:       map[knet.Net_Id]^Spelunker,
    chests:           map[knet.Net_Id]^Chest,
    doors:            map[knet.Net_Id]^Door,
    pickups:          map[knet.Net_Id]^Pickup,
    dwellers:         map[knet.Net_Id]^Dweller,
    avatar_of:        map[knet.Player_Id]knet.Net_Id,
    me_spel:          ^Spelunker, // my avatar (nil until spawned)
    level:            ^Level, // the run's depth marker (nil until spawned)
    floors_n:         int, // how deep the cave goes (CAVE_FLOORS env shrinks it for tests)
    kicked_out:       bool, // we were removed on purpose — mutes the host-left line that follows
    steam_on:         bool, // GodotSteam present + initialized (kit/steamgd)
    relic:            ^Relic, // the carryable (ownership-transfer demo); nil pre-world
    relic_id:         knet.Net_Id,
    steam_signals:    steamgd.Subscription,
    steam_lobby:      u64, // the Steam lobby we host or sit in (invite target)
    deny_reason:      int, // last Ev_Join_Denied reason (-1 = none); drivers read it
    started:          bool, // the world is live
    walking:          bool, // headless drivers steer via walk_to
    walk_target:      gd.Vector2,
    target_id:        knet.Net_Id, // what the prompt points at right now
    purchase_receipt: ksess.Action_Receipt,
    purchasing:       bool,
    refused_chest:    knet.Net_Id,
    refusal_until:    f64,
    target_kind:      int, // 0 none, 1 chest, 2 door, 3 pickup, 4 relic, 5 downed spelunker

    // ---- combat ----
    cols:             kcombat.Combat_Cols, // host: the auto-published ledger columns
    flying:           [dynamic]Cave_Rock, // host: the authoritative rock sim
    tracers:          kfx.Tracers, // every peer: the rocks on THIS screen (px/tick -> px/s, see rocks.odin)
    fires:            kcombat.Fire_Route, // the announcement listener's registration
    fx:               kfx.Bursts, // every peer: live particle bursts (fx.odin prints the test lines, kit/fx frees spent ones)
    respawn_at:       map[knet.Net_Id]int `gd:"backup"`, // host: resurrection clocks

    // ---- dwellers (host only) ----
    // Host-local campaign state that a takeover (and a save) must carry. The
    // fields are tagged gd:"backup", and scriptgen generates the versioned
    // cave_lobby_backup_write/_read pair over exactly these fields (see
    // save.odin). Maps are written whole.
    brains:           map[knet.Net_Id]Dweller_Brain `gd:"backup"`,
    director:         kai.Director `gd:"backup"`,
    slain_col:        ksess.Stat_Col, // the game's own scoreboard column
    // Deliberately not backed up: it only gates a log line and is not
    // campaign state. A new host after migration sets it again on its first
    // path with a corner (host.odin's CAVE_NAV_BENT line); backing it up would
    // only keep the new host from printing that line.
    nav_bent:         bool,
    dens_used:        int `gd:"backup"`, // round-robin den picker
    last_wave:        int `gd:"backup"`, // wave-announcement edge
    host_ticks:       int `gd:"backup"`, // host: game ticks elapsed
    hud_hp:           kui.Hp_Bar,
    hud_ab:           kui.Abilities_Bar,
    chat_sent:        bool, // the Enter that submitted a line must not also re-open chat
    host_gone:        bool, // polled by the test driver; Kit tracks the actual host-loss state itself
    greeted:          bool, // the one-time @(gd_message) greeting was sent (not repeated when migration welcomes us again)
    succ_seen:        int, // Ev_Succession count; the test driver polls it because host_gone clears again within a frame
    issue_at:         f64, // when my last command was sent (to measure confirmation latency)
}

now_s :: knet.now_s // Kit's monotonic clock, under a short name

refresh_hud :: proc(self: ^CaveLobby) {
    if self.me_spel == nil {
        return
    }

    kui.hp_refresh(&self.hud_hp, hp_view(self.me_spel), MAX_HP)
    defs := [?]kcombat.Ability_Def{ROCK_ABILITY, HEAL_ABILITY}
    kui.abilities_refresh(
        &self.hud_ab,
        defs[:],
        self.me_spel.cds[:],
        self.me_spel.stamina,
        ksess.session_tick_hz(&self.ses),
    )
    // Refresh the bag too: the host gets no state events, so repainting only
    // after its own commands would leave its grid showing loot that its death
    // had already spilled.
    kui.inv_refresh(&self.inv, self.me_spel.bag[:], &self.table)
}

cave_lobby_ready :: proc(self: ^CaveLobby) {
    // Item definitions are code: every peer declares the same table. World
    // hookups install now; entities exist only after Start.
    kitems.items_register(&self.table, GEM, "gem", 99)
    kitems.items_register(&self.table, TORCH, "torch", 5)
    kcombat.fire_listen(&self.fires, &self.ses, TAG_FIRE)

    // The wire fingerprint check is on by default (generated code registers
    // NET_FINGERPRINT as the session default when the library loads), but it
    // hashes the layout of the data, not the meaning of our item numbers.
    // GEM=1 and TORCH=2 are game constants that are never sent; a build that
    // reordered them keeps an identical Slot layout, passes the handshake, and
    // then reads a replicated `item=1` as the wrong item. Mixing the item
    // table's contract into the fingerprint makes the handshake refuse that
    // mismatch instead (see kitems.items_contract and session_mix_fingerprint).
    net_cfg := kboot.network_profile(.Friends_Coop)
    net_cfg.session.fingerprint = ksess.session_mix_fingerprint(0, kitems.items_contract(&self.table))

    // Kit's Boot provides the standard parts (lobby, chat and comms,
    // scoreboard, stage and world, transport, control legend); everything
    // below is specific to cavecrawl. The lobby text comes from the Session
    // group in cave.tscn.
    if !cave_lobby_net_attach(
        self,
        kboot.Options {
            msg_kind    = MSG_SESSION,
            env         = "CAVE", // the CAVE_* launch settings, including link simulation's _JITTER and _LOSS
            latency_env = "CAVE_LATENCY",
        },
        net_cfg,
    ) {
        return
    }
    // The generated factory (from the scene fields' entity= tags) creates and
    // frees entities under boot.world; the typed *_spawned and *_freed hooks
    // in world.odin keep the census maps. `self` is also the game parameter
    // every `<verb>_then` consequence receives.
    // Kit runs host migration itself: publishing the successor's address, the
    // takeover on the successor and reconnection everywhere else, clearing
    // the old world through the census, and the retry limits. The game
    // supplies four procedures found by name, _backup, _took_over, _wiped and
    // _migrating (save.odin, world.odin and net.odin), which provide data and
    // messages, not mechanics.
    // The generated attach also registers the @(gd_message) routes (the emote
    // greeting below); routes survive *_start, so once is enough.

    self.prompt = kui.prompt_make(self.owner)
    self.inv = kui.inv_make(self.owner, 6)
    kui.inv_show(&self.inv, false)
    self.hud_hp = kui.hp_make(self.owner)
    self.hud_ab = kui.abilities_make(self.owner, 2)
    // The LAYOUT is the game's call, not the kit's: status cluster stacked
    // in the top-left (kit widgets spawn at the anchor origin by default).
    gd.control_set_position(self.hud_hp.label, {8, 4}, false)
    gd.control_set_position(self.hud_ab.root, {8, 22}, false)
    gd.control_set_position(self.inv.root, {8, 40}, false)

    // STEAM, when the GodotSteam extension is in the project (and not
    // switched off for tests): one transport swap, zero session changes.
    if steamgd.available() && gd.env_int("CAVE_STEAM", 1) != 0 {
        self.steam_on = steamgd.init(gd.env_int("CAVE_APPID", steamgd.TEST_APP_ID))

        if self.steam_on {
            steamgd.listen(&self.steam_signals, self.owner, "on_lobby_created", "on_lobby_joined", "on_join_requested")
        }
    }

    gd.print(fmt.tprintf("CAVE_STEAM %s", self.steam_on ? "on" : "off"))
    self.floors_n = gd.env_int("CAVE_FLOORS", 2)
    self.deny_reason = -1
    install_controls()
    gd.print("CAVE_UI_READY")
}

// Both roles flip to game mode the same way (host at Start, client at spawn).
enter_the_cave :: proc(self: ^CaveLobby) {
    self.started = true
    gd.canvas_item_set_visible(self.boot.ui.root, false)
    gd.canvas_item_set_visible(self.boot.legend, true)
    kui.inv_show(&self.inv, true)

    if self.me_spel != nil {
        kui.inv_refresh(&self.inv, self.me_spel.bag[:], &self.table)
        refresh_hud(self)
    }
}


cave_lobby_process :: proc(self: ^CaveLobby, delta: f64) {
    if !self.running {
        return
    }

    // boot_pump runs Kit's standard event reactions and returns every event,
    // so the game's own handlers below still see all of them.
    events, marks, ticks := kboot.boot_pump(&self.boot, delta, now_s())

    if self.purchasing {
        if result, ready := ksess.session_action_poll(&self.ses, self.purchase_receipt); ready {
            self.purchasing = false
            gd.print(fmt.tprintf("CAVE_BUY_RESULT state=%v reason=%v", result.state, result.reason))

            if result.state == .Rejected {
                self.refusal_until = now_s() + 1
            }
        }
    }

    if self.started {
        // Rock visuals move first, on the frame clock (smooth at any refresh
        // rate). On the host, the impact you see is recorded before the
        // authority's tick deals the damage in the same frame, so the
        // predicted-hp display does not count the hit twice.
        cave_visual_frame(self, delta) // every peer moves the rocks on its own screen

        // Carrying: if I own the relic, it follows my avatar, and my writes to
        // its position stream to everyone just as my own position does.
        if self.relic != nil &&
           self.me_spel != nil &&
           ksess.session_owner_of(&self.ses, self.relic_id) == self.ses.me {
            self.relic.x = self.me_spel.x + 10
            self.relic.y = self.me_spel.y - 12
        }

        kfx.bursts_frame(&self.fx, delta) // reap spent particle bursts

        // Announced fires, read here on the game's own stack rather than in a
        // callback during the session pump.
        for {
            f, has := kcombat.fire_poll(&self.fires)

            if !has {
                break
            }

            cave_on_fire(self, f)
        }

        // Run the authority step once per network tick. The generated
        // cave_lobby_step does nothing on clients and runs session_run_edges
        // after the loop, so the hp edge that moves a respawned body runs
        // before the next network exchange.
        cave_lobby_step(self, ticks)
    }

    // The game's session event handlers are the procedures below, matched by
    // name. The generated cave_lobby_events dispatches each event and applies
    // the role checks.
    cave_lobby_events(self, events)

    for m in marks {
        // Markers are only printed; the game does not draw them.
        gd.print(fmt.tprintf("CAVE_MARK player=%d kind=%d x=%.1f", u64(m.player), m.kind, m.pos.x))
    }

    if self.started {
        poll_controls(self)
    }

    if self.started && self.me_spel != nil {
        if self.me_spel.hp > 0 {
            drive_spelunker(self, delta)
        }

        update_prompt(self)
        refresh_hud(self) // live bar + cooldown text (hosts get no state events)
    }
}

// ---- session event handlers -------------------------------------------------
// Declare a procedure for each session event the game cares about and skip
// the rest. The generated cave_lobby_events dispatches them by name and
// applies every role check (host-only `_then` consequences, and the
// client-only check that drops a stale event repeated after a takeover).

// Being seated means a host exists, so clear host_gone here, not only when a
// rejoin starts: the old connection's disconnect signals can arrive mid-rejoin
// (after cave_rejoin_to cleared the flag, before this welcome) and set it
// again while the new host is live, which would block every "are we back?"
// check from then on.
@(gd_hook)
cave_lobby_welcomed :: proc(self: ^CaveLobby, me: knet.Player_Id) {
    self.host_gone = false
    gd.print(fmt.tprintf("CAVE_SEATED me=%d", u64(me)))

    // A guest greets the host on arrival with a @(gd_message), the typed
    // app-message path: comms carries chat and broadcast pings, while this is
    // a directed plain-data payload, decoded for the handler, with the sender
    // resolved into `from`. The host replies to the guest's seat, so this one
    // arrival exercises both send procedures. It happens once, not when
    // migration welcomes us again: a greeting is a first hello, and the
    // takeover window should not carry extra traffic.
    if !self.ses.is_host && !self.greeted {
        self.greeted = true
        cave_lobby_emote_send(&self.ses, Emote{kind = GREET, spice = 41}, ksess.HOST_PEER)
    }
}

// ---- @(gd_message): a directed greeting using typed app messages -------------
// comms already carries chat and broadcast pings; this is the point-to-point
// typed path for messages that should reach only peers present when they are
// sent. One message type; `kind` tells a greeting from its acknowledgement, so
// the host's reply cannot trigger another reply.
Emote :: struct {
    spice:          u16, // an arbitrary value, echoed +1 in the ack — proves the payload decoded intact
    kind:           u8, // GREET (guest→host) or GREET_ACK (host→guest)
    _wire_reserved: u8, // explicit protocol byte; no compiler-owned tail padding
}

TAG_EMOTE :: u8(4) // a free SES_APP tag (kit holds comms 0, xfer 2, sim 3; the game's fire is 1)
GREET :: u8(7)
GREET_ACK :: u8(8)

@(gd_message = "TAG_EMOTE")
cave_lobby_emote :: proc(self: ^CaveLobby, from: knet.Player_Id, msg: Emote) {
    gd.print(fmt.tprintf("CAVE_WHISPER from=%d kind=%d spice=%d", u64(from), msg.kind, msg.spice))

    // The host answers a greeting with a directed, seat-addressed reply
    // (cave_lobby_emote_send_to → the authority resolves `from`'s peer). The ack
    // carries GREET_ACK, so the guest presents it and never greets back.
    if self.ses.is_host && msg.kind == GREET {
        cave_lobby_emote_send_to(&self.ses, from, Emote{kind = GREET_ACK, spice = msg.spice + 1})
    }
}

@(gd_hook)
cave_lobby_player_joined :: proc(self: ^CaveLobby, id: knet.Player_Id, rejoin: bool) {
    _ = id
    _ = rejoin
    gd.print(fmt.tprintf("CAVE_PLAYERS n=%d", ksess.session_count(&self.ses, connected_only = true)))
}

// The host writes the arrival line and comms sends it. comms_welcome sends
// the chat catch-up first, so a new joiner's replayed history does not repeat
// the join line the broadcast delivers right after.
@(gd_hook)
cave_lobby_player_joined_then :: proc(self: ^CaveLobby, id: knet.Player_Id, rejoin: bool) {
    if p, ok := ksess.session_player(&self.ses, id); ok {
        verb := rejoin ? "returned to" : "joined"
        kcomms.comms_welcome(&self.comms, id, rejoin, fmt.tprintf("%s %s the cave", p.name, verb))
    }
}

@(gd_hook)
cave_lobby_player_left :: proc(self: ^CaveLobby, id: knet.Player_Id) {
    _ = id
    gd.print(fmt.tprintf("CAVE_PLAYERS n=%d", ksess.session_count(&self.ses, connected_only = true)))
}

@(gd_hook)
cave_lobby_player_left_then :: proc(self: ^CaveLobby, id: knet.Player_Id) {
    if p, ok := ksess.session_player(&self.ses, id); ok {
        kcomms.comms_system(&self.comms, fmt.tprintf("%s wandered off", p.name))
    }
}

@(gd_hook)
cave_lobby_host_left :: proc(self: ^CaveLobby) {
    self.host_gone = true

    if !self.kicked_out {     // the kick already explained this teardown
        // The designated backup holder can become the new host; everyone
        // else rejoins whoever does (cave_lobby_succession and on_rejoin).
        _, _, held := ksess.session_backup_parts(&self.ses)
        kui.lobby_set_status(
            &self.boot.ui,
            held ? "The host left — you hold the backup. Resume?" : "The host left — this run is over",
        )
        gd.print("CAVE_HOST_LEFT")
    }
}

// Host migration, on the host: a log line only. The session chose the
// successor, and Kit's boot_migration computed its address and broadcast it
// before this runs. The line reads that handoff record back.
@(gd_hook)
cave_lobby_backup_target :: proc(self: ^CaveLobby, player: knet.Player_Id) {
    // The handoff record is binary, not a printable string: decode it with
    // succession_decode and format it with succession_describe.
    _, info := ksess.session_successor(&self.ses)
    rv, _ := netgd.succession_decode(info)
    gd.print(fmt.tprintf("CAVE_SUCCESSOR_NAMED player=%d addr=%s", u64(player), netgd.succession_describe(rv)))
}

// Host migration, on the other peers: bookkeeping only. Kit runs the takeover
// on the successor and the limited reconnect attempts everywhere else after
// this returns (at the end of the generated event dispatch), so this still
// sees the old world. The successor's own log line is in
// cave_lobby_migrating's .Taking_Over case (Kit drops the duplicate disconnect
// signal), and so are the reconnect lines.
@(gd_hook)
cave_lobby_succession :: proc(self: ^CaveLobby, successor: knet.Player_Id) {
    _ = successor
    self.succ_seen += 1
}

// We are the designated backup host from this moment on.
@(gd_hook)
cave_lobby_backup_received :: proc(self: ^CaveLobby, size: int) {
    gd.print(fmt.tprintf("CAVE_BACKUP size=%d", size))
}

@(gd_hook)
cave_lobby_kicked :: proc(self: ^CaveLobby) {
    self.kicked_out = true
    kui.lobby_set_status(&self.boot.ui, "You were shown the door")
    gd.print("CAVE_KICKED_ME")
}

@(gd_hook)
cave_lobby_join_denied :: proc(self: ^CaveLobby, reason: ksess.Deny_Reason) {
    line: string

    switch reason {
    case .Full:
        line = "The cave is full"
    case .Locked:
        line = "The cave is sealed"
    case .Banned:
        line = "You are not welcome here"
    case .Version:
        line = "Your build and the host's disagree — update one of them"
    }

    kui.lobby_set_status(&self.boot.ui, line)
    self.deny_reason = int(reason)
    gd.print(fmt.tprintf("CAVE_DENIED reason=%v", reason))
}

@(gd_hook)
cave_lobby_join_failed :: proc(self: ^CaveLobby) {
    gd.print("CAVE_JOIN_FAILED")
}

// Runs on every peer once an entity's spawn fields have arrived (the factory
// already made the node). For the level, apply its initial state here:
// scenery from the replicated seed, and the end screen for a joiner arriving
// after a win. Not in the level_spawned census hook, which runs before the
// spawn fields are applied, and not in the edge procedures, which do not fire
// for initial values.
@(gd_hook)
cave_lobby_entity_spawned :: proc(self: ^CaveLobby, id: knet.Net_Id, type: ksess.Entity_Type, owner: knet.Player_Id) {
    cave_place(self, id, type) // the node's FIRST placement — world.odin

    if !self.started {
        enter_the_cave(self)
    }

    if type == LEVEL_TYPE && self.level != nil {
        cave_load_scenery(self, int(self.level.depth))

        if self.level.won != 0 {
            cave_show_won(self)
        }
    }

    gd.print(fmt.tprintf("CAVE_SPAWN id=%d mine=%v", u32(id), owner == self.ses.me))
}

// The relic changed hands. Every peer hears it; the new carrier's process
// code starts moving it (no role branch and no carrier map: the entity's
// owner is the carrier).
@(gd_hook)
cave_lobby_owner_changed :: proc(self: ^CaveLobby, id: knet.Net_Id, owner: knet.Player_Id, prev: knet.Player_Id) {
    _ = prev

    if id == self.relic_id {
        gd.print(fmt.tprintf("CAVE_RELIC owner=%d", u64(owner)))
    }
}

// The host announces the handoff in every chat pane.
@(gd_hook)
cave_lobby_owner_changed_then :: proc(self: ^CaveLobby, id: knet.Net_Id, owner: knet.Player_Id, prev: knet.Player_Id) {
    _ = prev

    if id == self.relic_id {
        line := "the relic rests"

        if p, ok := ksess.session_player(&self.ses, owner); ok {
            line = fmt.tprintf("%s carries the relic", p.name)
        }

        kcomms.comms_system(&self.comms, line)
    }
}

// The floor's inscription (or any other blob): variable-length state that
// arrives with the change, the join snapshot or a resumed backup, and is read
// the same way on every path.
@(gd_hook)
cave_lobby_blob_changed :: proc(self: ^CaveLobby, id: knet.Net_Id, size: int) {
    _ = size

    if self.level != nil && id == self.level.net_id {
        gd.print(fmt.tprintf("CAVE_INSCRIPTION %s", string(ksess.session_blob(&self.ses, id))))
    }
}

@(gd_hook)
cave_lobby_state_applied :: proc(self: ^CaveLobby, entities: int) {
    _ = entities

    if self.me_spel != nil {
        kui.inv_refresh(&self.inv, self.me_spel.bag[:], &self.table)
        refresh_hud(self)
    }
}

@(gd_hook)
cave_lobby_command_executed :: proc(
    self: ^CaveLobby,
    player: knet.Player_Id,
    entity: knet.Net_Id,
    cmd: u16,
    reason: knet.Action_Reject_Reason,
    seq: knet.Intent_Seq,
    model: knet.Action_Model,
) {
    gd.print(
        fmt.tprintf(
            "CAVE_EXEC ok=%v reason=%v entity=%d cmd=%d by=%d seq=%d model=%v",
            reason == .None,
            reason,
            u32(entity),
            cmd,
            u64(player),
            u32(seq),
            model,
        ),
    )
}

@(gd_hook)
cave_lobby_command_confirmed :: proc(
    self: ^CaveLobby,
    seq: knet.Intent_Seq,
    entity: knet.Net_Id,
    cmd: u16,
    model: knet.Action_Model,
) {
    _, _, _, _ = seq, entity, cmd, model
    dt_ms := self.issue_at > 0 ? int((now_s() - self.issue_at) * 1000) : 0
    gd.print(fmt.tprintf("CAVE_CONFIRM dt_ms=%d", dt_ms))
}

@(gd_hook)
cave_lobby_command_rejected :: proc(
    self: ^CaveLobby,
    seq: knet.Intent_Seq,
    entity: knet.Net_Id,
    cmd: u16,
    reason: knet.Action_Reject_Reason,
    model: knet.Action_Model,
) {
    gd.print(
        fmt.tprintf(
            "CAVE_REJECT reason=%v entity=%d cmd=%d seq=%d model=%v",
            reason,
            u32(entity),
            cmd,
            u32(seq),
            model,
        ),
    )
}

// The descent: when the replicated depth changes, load the floor's scene
// locally (static scenery never needs the network) and move my avatar to the
// new floor's entrance; position is owner-streamed, so only I can move it.
// Initial values (a fresh start, a resumed save, a drop-in join) do not fire
// edges, so the first scenery load happens in cave_lobby_entity_spawned.
@(gd_hook)
level_depth_edge :: proc(g: ^CaveLobby, self: ^Level, old, new: u8) {
    cave_load_scenery(g, int(new))

    if g.me_spel != nil {
        g.me_spel.x = SPAWN_X + f32(u64(g.ses.me) % 4) * 40
        g.me_spel.y = SPAWN_Y
        g.walking = false
        // A jump, not a walk: remote screens snap instead of sliding my
        // avatar across the whole map.
        _ = spelunker_teleport(&g.boot, g.me_spel)
        gd.print(fmt.tprintf("CAVE_FLOOR depth=%d", new))
    }
}

// Match flow, both directions of one replicated byte: won changing to 1 shows
// the end screen (the host's Start button then starts another run), and won
// changing to 0 means the next run has started, so every peer clears its
// screen with the same update that rebuilt the floor. A late joiner during
// the end screen gets it from cave_lobby_entity_spawned, because initial
// values do not fire edges.
@(gd_hook)
level_won_edge :: proc(g: ^CaveLobby, self: ^Level, old, new: u8) {
    if new != 0 {
        cave_show_won(g)
        gd.print(fmt.tprintf("CAVE_WON depth=%d", self.depth))
    } else {
        kui.score_show(&g.boot.score, false)
        gd.canvas_item_set_visible(g.boot.ui.root, false)
        gd.print("CAVE_RESTARTED")
    }
}

cave_show_won :: proc(g: ^CaveLobby) {
    kui.score_show(&g.boot.score, true)
    gd.canvas_item_set_visible(g.boot.ui.root, true)
    kui.lobby_set_status(&g.boot.ui, "The cave is conquered!")
    kui.lobby_show_menu(&g.boot.ui, false, g.ses.is_host)
}

// Release the game's own listeners and state before the generated
// Session/Boot cleanup.
cave_lobby_finalize :: proc(self: ^CaveLobby) {
    steamgd.unlisten(&self.steam_signals)

    if self.steam_lobby != 0 {
        steamgd.leave_lobby(self.steam_lobby)
    }

    kcombat.fire_route_destroy(&self.fires)
    kitems.table_destroy(&self.table)
    kboot.retire_nodes(self.prompt.label, self.inv.root, self.hud_hp.label, self.hud_ab.root)
    kui.inv_destroy(&self.inv)
    kui.abilities_destroy(&self.hud_ab)
    kfx.bursts_destroy(&self.fx)
    kfx.tracers_destroy(&self.tracers)
    delete(self.flying)
    delete(self.spelunkers)
    delete(self.chests)
    delete(self.doors)
    delete(self.pickups)
    delete(self.dwellers)
    delete(self.avatar_of)
    delete(self.respawn_at)
    delete(self.brains)
}
