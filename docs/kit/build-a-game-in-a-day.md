# Build a multiplayer game in a day

This guided tour explains the co-op replication workflow by following the
structure of `examples/cavecrawl`. Its snippets are excerpts, not a complete
project. Start with the [session quickstart](quickstart.md) if you want the
smallest buildable example first; use the [glossary](glossary.md) for Kit
terminology.

The tutorial builds an invited-peer game in which one player hosts a small
co-op cave crawler. Cavecrawl is the complete reference implementation for the
features introduced below.

Generated wrappers apply the declared authority, prediction, rejection, and
presentation policies. The game implements target validation and mutation,
accepted cross-entity consequences, authority steps, and presentation hooks.

For a smaller game you can build entirely from the manual, follow [Implement a contested purchase](contested-shop.md).

<a id="0-the-one-struct"></a>

## 0. The main game script

Declare the session, communications, and Boot fields on the main game script.
Cavecrawl calls this script `CaveLobby`:

```odin
CaveLobby :: struct {
	owner:   gd.Node,
	ses:     ksess.Session,
	comms:   kcomms.Comms,
	boot:    kboot.Boot,
	session: kboot.Settings, // the Session group in the Inspector: lobby text, port, minimum players
	// ...your world: entity maps, UI handles, campaign state
}
```

Keep one session and one Boot on the script instead of in package globals.
The session retains network identity, entities, and stats for rehosting and
saved runs. Boot ([kit/boot](boot.md)) holds the Godot-facing lobby, chat,
scoreboard, stage/world containers, and transport wire. Its widgets are public
fields that the game can restyle or ignore. Game-specific campaign state will
need a separate save blob, described below.

## 1. Boot and lobby (15 minutes)

In `ready()`:

```odin
if !my_game_net_attach(self, kboot.Options{
	msg_kind = MSG_SESSION, // MSG_SESSION :: u8(0) — all kit/session traffic under one game byte
	env      = "MY", // MY_PORT/_NAME/_TOKEN identity + the MY_LATENCY shim
}, kboot.network_profile(.Friends_Coop)) {return}
```

The attach call creates the lobby title, status, player list, Host/Join/Start
buttons, chat, scoreboard, and session transport wire. The title, status line
and legend are rows of the Session group that the `session: kboot.Settings`
field adds to the Inspector, saved in the scene
([Session settings in the Inspector](boot.md#session-settings-in-the-inspector)).
The `boot: kboot.Boot`
field also generates four transport forwarders:
`on_packet`/`on_peer_left`/`on_net_up`/`on_net_down`. They report transport
changes to the session, which clears disconnected peers from the roster after
Alt-F4, a crash, or connection loss. A hand-written method with the same name
overrides a generated forwarder.

`.Friends_Coop` records that invited entity owners may author their streamed
movement. Choose `.Listen_Server_Action` when clients send validated inputs to
a player-hosted simulation, or `.Dedicated_Competitive` when that authority
runs on trusted infrastructure. See [Network profiles](profiles.md).

The lobby's Host, Join, Start and chat handlers are generated: the
[default session flow](boot.md#the-default-session-flow) hosts or joins on the
configured port, starts the game on Start (spawning each player's avatar when
the game declares one) and sends chat. Write a
procedure named `<game>_on_host`, `_on_join`, `_on_start` or `_on_chat` only to
replace that default. Cavecrawl replaces all four (`net.odin`, `world.odin`,
`input.odin`); its Host handler calls `kboot.boot_host(&self.boot, port, name)`
and its Join handler `kboot.boot_join(&self.boot, addr, port, token, name)`.

The join's `token` is the player identity (`kboot.boot_token(&self.boot)`,
persisted in `user://my_token`, overridable via `MY_TOKEN` so same-machine
tests pick distinct seats). Presenting the same token later (after a crash, a
quit, a resumed save) reclaims the same identity, stats, and entities. Persist
it; never regenerate it. See [session](session.md).

The attach call is generated from the shell's direct Boot, Session, and Comms
fields. It also installs generated entity/message/migration wiring. In
`process()`, one generated call pumps the wire, ticks the session, applies the
stock reactions, and dispatches your [event
hooks](session.md#event-hooks-and-generated-dispatch). A co-op authority step
remains an explicit game decision because it commonly runs only while playing:

```odin
frame := my_game_net_frame(self, delta, now_s())
```

Generated dispatch runs synchronously inside `my_game_net_frame`, applying
each hook's execution policy. For custom ordering, the component calls
`boot_attach`/`boot_pump`/`my_game_events` (plus `kboot.boot_emit_signals`
for a game with [session signals](boot.md#session-signals)) and underlying
`wire_attach`/`wire_pump`, `session_tick`/`session_poll` remain public.
See [boot](boot.md), [netgd](netgd.md), and [session](session.md).

## 2. Your first replicated entity (30 minutes)

An entity is a plain script struct with tagged fields:

```odin
//gd:extends Node2D
Chest :: struct {
	owner:  gd.Node2d,
	glyph:  gd.Label `gd:"onready=Glyph"`,
	net_id: knet.Net_Id,
	x, y:   f32 `gd:"replicate"`,
	slots:  [4]kitems.Slot `gd:"replicate"`,
}
```

Scriptgen generates serialization, dirty tracking, and a `Command_Set`.
`registry_insert` writes the registered id into `net_id`. Add an `entity=` tag
to the scene export to declare the scene's entity type and stable wire id:

```odin
// CaveLobby field: assign the scene in the Inspector and declare its entity type.
chest_scene: gd.Packed_Scene `gd:"entity=Chest:2"`,
```

The generated `cave_lobby_net_attach` installs `cave_lobby_entities`. On every
peer, including the host, that factory instantiates scenes under `boot.world`,
records each id and node, and frees the node on despawn. The tag also generates
typed lookup and iteration procedures, so the game does not need a parallel
entity map:

```odin
if chest, ok := chest_of(&self.boot, id); ok {
	inspect(chest)
}
for tracked in chest_all(&self.boot) {
	inspect(tracked.entity)
}
```

A custom shell may call the entity installer directly. Typed `_spawned` and
`_freed` hooks remain for game-specific indexes or bookkeeping, not for
recreating the registry.

On the host, call the generated `chest_spawn` helper. It returns a typed
`Chest` pointer and id; initialize its fields, then announce the spawn:

```odin
chest, id := chest_spawn(&self.boot)
chest.x, chest.y = 300, 180
kboot.boot_spawn_send(&self.boot, id)
```

After replication starts, the per-tick delta walk sends changes to registered
authority-written fields. Clients receive the current value; late joiners
receive it in their snapshot.

<a id="3-movement-that-feels-right-30-minutes"></a>

## 3. Owner-streamed movement (30 minutes)

Give players' avatars owner-streamed fields:

```odin
x, y: f32 `gd:"owner"`, // continuous owner fields interpolate by default
```

The entity owner writes these fields every frame. Kit sends their latest
values over the unreliable channel; remote peers interpolate about 3 ticks
in the past to absorb jitter and packet loss. Follow two rules:

- Only the entity owner writes its owner-streamed position. For respawns,
  level changes, and knockbacks, the authority replicates state that tells the
  owner how to move its avatar. For example, restored hp can trigger the
  owner's respawn positioning.
- Announce discontinuous position changes as teleports. On the frame of a
  level change, blink, or respawn, call the generated helper, such as
  `spelunker_teleport(&self.boot, self.me)`. Otherwise remote peers interpolate
  across the position jump and show the avatar sliding across the map.

<a id="4-verbs--the-intent-pipeline-1-hour"></a>

## 4. Commands and authority consequences (1 hour)

Cavecrawl uses a single [authority decision](net.md#authority-decisions) to move
items from a chest to the requesting player's bag. The immediate command takes
the game and issuing seat as framework-filled parameters. An expected chest
revision makes an old request harmless after another player takes the stack.
The prompt shows a pending action until the result arrives.

For a target-only prediction, such as spending stamina on a rock throw, write a
predicted command and put any authority-only follow-up in its
[consequence](net.md#command-consequences).

<a id="5-combat-that-never-feels-sloppy-1-2-hours"></a>

## 5. Predicted combat presentation (1-2 hours)

Cavecrawl's `rocks.odin` implements this projectile pattern in about 100 lines,
using kit/fx for presentation:

- The cast is a predicted command that checks its ability slot's cooldown and
  cost; see [combat](combat.md).
- At cast time, the shooter starts a local `kfx.Tracers` visual. It needs no
  replicated projectile entity or network message before appearing.
- The host simulates the projectile that applies damage and announces a
  `kcombat.Fire` through an app tag. Other peers start their visuals from the
  announcement, while the shooter skips the echo of its predicted cast.
- On local visual contact, `kcombat.predicted_hp_note_hit` reduces displayed hp through
  an overlay without changing the replicated field. An authoritative hp delta
  later consumes the overlay. If the host judges a miss, the overlay expires
  and displayed hp returns to its authoritative value.

Include the shooter's local origin in `Fire`. The host's owner-streamed copy
of the shooter is delayed and would launch along a different path, especially
while strafing. Bound the supplied origin on the host with `kcombat.leash`.

Test this behavior with injected latency: set
`Options.latency_env = "MY_LATENCY"` and run under `MY_LATENCY=120` (or call
`netgd.wire_set_latency(&self.boot.wire, 120)` directly).

## 6. Enemies (1 hour)

Use [ai](ai.md)'s helpers from a game-owned NPC update loop. A dweller is an
ordinary entity owned by the host player. The host writes its streamed position
and one replicated behavior byte; clients interpolate its motion and display
that behavior. `kai.Director` and `director_tick` schedule waves from data.
Private decision state lives in a host-side map keyed by net id and is rebuilt
from the game's save blob on resume.

<a id="7-levels-replicate-the-byte-not-the-scenery-1-hour"></a>

## 7. Loading levels from replicated state (1 hour)

Store the current floor in a `Level` entity's `depth: u8` field. When that
value changes, each peer loads `level_N.tscn` locally. Static geometry stays in
the scene files. The host reads Marker2D spawn points from its own scene and
creates the dynamic session entities; `.tres` resources hold wave plans.

To descend, despawn the old floor's entities, increment depth, and build the
next floor. New joiners and resumed saves receive the depth in the snapshot,
so they can load the corresponding local scene through the same path.

## 8. Runs end: match flow (1 hour)

Add `won: u8` to the Level entity. Clearing the last floor sets it, and peers
respond to the change by showing the scoreboard and status; the host's Start
button offers another run. Restart clears `won` and rebuilds floor 1 within
the same session. Seats, tokens, and cumulative stats remain in place while
deltas carry the new run state.

Keep replicated state changes visible across a network tick. A byte that
changes 1→0 within one tick produces no delta if its final value equals the
stored comparison value. Use an explicit [comms](comms.md) message or app tag
for one-shot events that must be delivered.

If strangers can join, add moderation and admission policy deliberately.
The tools are `session_kick(player, ban)`, `session_set_locked`, and
`Session_Config.max_players`, with `netgd.wire_drop` closing the kicked socket
after the "you were kicked" message flushes. Returning identities pass lock and
capacity checks when reclaiming their existing seats.

## 9. Quit and resume (30 minutes)

```odin
// The host: write the run to a file.
ok := kboot.boot_save(&self.boot, "user://run.save", GAME_VERSION)
// From the menu: host that file instead of a new run.
_, result := kboot.boot_default_resume(&self.boot, "user://run.save", GAME_VERSION)
```

The file carries session identity, stats, and entities, the same data used
for backup hosting. Private host state such as the wave director and AI
clocks goes with it when its fields are tagged `gd:"backup"`. When the file
cannot be used, the lobby's status line says why and `result` names the case.
Friends rejoin the resumed run with their persisted tokens through the normal
reconnect path. See [saving a run and hosting it again](boot.md#saving-a-run-and-hosting-it-again)
and [save](save.md).

## 9b. Carryable entities (30 minutes)

To carry an entity, give it owner-streamed position. A grab command's `_then`
calls `session_set_owner(ses, id, by)`. The game handles `Ev_Owner_Changed`
and lets the carrier update its position each frame, such as
`relic.x = me.x + 10`. Dropping assigns `PLAYER_ID_INVALID`, leaving the
entity at its last position. Mounts, possession, and dragging bodies use the
same ownership transfer and position update pattern.

Cavecrawl's revive rule validates the rescuer and downed episode. Setting
`revive_price` on the lobby transfers that number of gems on a successful
rescue. Both bags and the restored health settle in one reliable state update.

## 9c. Host migration (30 minutes)

Periodic authority backups let another player resume hosting after the host
disconnects. Tick **Host Migration** in the game node's Session group, and
tag what only the host knows `gd:"backup"`: those fields travel in every
backup and are back on the successor when it takes over. Then declare the
hooks the game needs, all optional; the generated attach installs their
table:

- `<game>_migrating` updates status for each migration step.
- `<game>_wiped` clears non-entity pools after Kit removes tracked entities.
- `<game>_took_over` runs on the successor once the tagged fields are back,
  for anything that has to be recomputed from them.
- `<game>_backup` writes bytes beyond the tagged fields into each backup.

Kit starts the handoff on `Ev_Backup_Target`. After dispatching session events,
it either takes over or reconnects to the successor, bounds retries, and
retains the timing state needed to manage the attempt. Act 4 of Cavecrawl's
acceptance test kills the host with `kill -9` and checks that handoff needs no
manual input. See [session.md](session.md#backup-hosting-and-resume) for setup.

## 9d. Shared-seed procgen (30 minutes)

Replicate a `seed: u32` field on the level entity and generate decoration
locally on each peer. Only the seed crosses the wire; generated scenery needs
zero additional wire bytes. Cavecrawl's `splitmix32` scatter uses integer math
throughout so peers derive the same result. Floating-point generation can vary
with FMA contraction, libm implementations, and fast-math flags; even a low-bit
difference can change the generated cave. Cavecrawl's acceptance test compares
checksums printed by both processes to verify matching decoration.

<a id="10-ship-it-on-steam-1-hour--a-friend"></a>

## 10. Connecting through Steam (1 hour + a friend)

Use [steamgd](steamgd.md) to connect the existing session through Steam lobby
and peer APIs:

```odin
if steamgd.available() && steamgd.init(APP_ID) {
	steamgd.listen(self.owner, "on_lobby_created", "on_lobby_joined", "on_join_requested")
}
// host: create_lobby -> lobby_created -> host_peer -> invite_overlay
// guest: overlay "Join Game" -> join_requested -> join_lobby -> client_peer
```

Session_Wire continues receiving SceneMultiplayer signals through the selected
MultiplayerPeer. Verify the Steam connection live with the Spacewar app id
(480), a `steam_appid.txt`, and one friend.

## 11. Headless acceptance tests

Cavecrawl's headless acceptance test starts two processes over ENet with
120ms injected latency. Its driver operates the scene tree and checks log
lines from each peer (`examples/cavecrawl/run.sh` + `cave_test.gd`). Reproduce
observed gameplay failures in a driver so its assertions can check the result
on both peers. A test script can call the same `@(gd_method)` procedures used
by gameplay input.

## 12. Moving contested state to the simulation lane

This tutorial uses peer-owned movement, which is appropriate when the host
trusts each owner to report its fast state. A duel, ranked game, or other
contested design should derive movement from admitted input on the authority.
Retag that state with `predict`, move its writes into `@(gd_tick)`, and attach
the simulation lane. Session identity, entities, commands, chat, and saves can
remain on their existing lanes. Read [Timelines](timelines.md) to choose a
model and [kit/sim](sim.md#promoting-a-coop-game) for the migration checklist.
