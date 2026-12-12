# kit/boot: standard game integration

`kit/boot` connects the common Godot-facing parts of a Kit game. It creates the
stock lobby, chat, scoreboard, stage and world containers; attaches the
transport, session, and comms packages; installs generated entity support; and
provides the per-frame pump.

Use `Boot` when the standard menu → lobby → game lifecycle fits your project.
Every component remains accessible as a public field, so a game can restyle,
replace, reposition, or ignore individual widgets. Games with a custom shell
can instead use `kit/netgd` and `kit/session` directly.

## The generated game-network facade

Declare one direct `Boot`, `Session`, and `Comms` field on the game script.
A simulation game also declares one direct `Lane`. Scriptgen uses those fields
to generate `<game>_net_attach`, `<game>_net_pump`, `<game>_net_frame`, and
`<game>_net_detach` without an additional annotation.

```odin
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"

My_Game :: struct {
	owner:   gd.Node2d,
	boot:    kboot.Boot,
	ses:     ksess.Session,
	comms:   kcomms.Comms,
	session: kboot.Settings, // the Session group in the Inspector: lobby text, port, ...
	// lane: ksim.Lane, // add for a game with @(gd_tick)
}

// _ready
if !my_game_net_attach(self, kboot.Options{env = "GOLF"}) {return}

// _process
if kboot.boot_phase(&self.boot) != .Menu {
	frame := my_game_net_frame(self, delta, knet.now_s())
}
```

`my_game_net_attach` attaches Boot, installs the generated entity factory and
typed message routes, registers the class's `gd:"backup"` fields, turns host
migration on when the Host Migration setting asks for it, and
initializes/attaches the generated simulation lane when the class owns one. Its optional third
argument is a complete `kboot.Network_Config`; zero selects `.Friends_Coop`.
Start with `kboot.network_profile`, then override ordinary `session` or `lane`
fields. The whole pair is validated before either layer starts. See
[Network profiles](profiles.md).

The lobby's title, the port and the other settings a designer tunes are rows
of the `kboot.Settings` field's Session group in the Inspector. A game without
that field sets them in the `Options` literal (`title`, `status`, `legend`,
`port`, `min_players`); see
[Session settings in the Inspector](#session-settings-in-the-inspector).

Use `my_game_net_frame` for the standard frame loop. It pumps the network and
dispatches events, then runs the generated cooperative authority step and
same-frame field-change checks when declared. It returns a `kboot.Net_Frame`: `marks`
contains positional comms markers and `ticks` is the number of co-op network
ticks advanced this frame. The marker slice is temporary and must be consumed
this frame.

`my_game_step` exists when a co-op game declares an
`@(gd_step = "authority")` proc. A game with `kit/sim` attaches its lane with
the generated facade, and the pump advances that lane itself.

### Advanced: custom frame composition

`my_game_net_pump` advances the network stack and dispatches every declared
session-event hook without running the generated cooperative step. Use it with
`my_game_step` only when visuals or authority work must sit on a different side
of event dispatch.

The lower-level `boot_attach`, `<game>_entities`, `<game>_messages`,
`<game>_lane_init`, `boot_lane`, `boot_pump`, and `<game>_events` procedures
allow custom frame ordering. Use them when event dispatch or lane installation
must occur at a particular point outside `<game>_net_frame`. A game script
with multiple direct sessions or lanes must use these explicit APIs because
the generator cannot infer which components to connect. A game with
[session signals](#session-signals) that calls `boot_pump` itself calls
`kboot.boot_emit_signals` after its own event dispatch; the generated
`<game>_net_pump` already does.

## Session settings in the Inspector

Add one `kboot.Settings` field to the game script, and the settings a designer
tunes move out of code into the scene:

```odin
My_Game :: struct {
	owner:   gd.Node2d,
	boot:    kboot.Boot,
	ses:     ksess.Session,
	comms:   kcomms.Comms,
	session: kboot.Settings, // the Inspector's Session group
}

// _ready
if !my_game_net_attach(self, kboot.Options{env = "GOLF"}) {return}
```

Selecting the game node shows one collapsible **Session** group in the
Inspector. Its rows read **Role**, **Port**, **Title**, **Min Players** and so
on, and the scene file stores each under the field's name plus the setting's:
`session_role`, `session_port`, `session_title`, `session_min_players`. The
first three rows, Role, Port and Address, are
[`launch.Settings`](../libraries/launch.md#the-session-group), which a Replay
game's Session group shows under the same property names. Changing a row changes
the running game with no code edit. `examples/hello_net` and
`examples/hello_sim` keep their lobby text, minimum player count and profile
there; cavecrawl, quickdraw, claimball, speedball, slopball and slopball3d keep
their lobby text and minimum player count there and tune their network profile
in code.

| Row | Same as | Value on a new node |
| --- | --- | --- |
| **Role** | `Options.role` | Lobby: wait for the lobby's buttons; or Solo, Host, Join, Watch, Serve |
| **Port** | `Options.port` | 0, meaning `DEFAULT_PORT` (4242) |
| **Address** | `Options.address` | empty, meaning `DEFAULT_ADDRESS` (`127.0.0.1`) |
| **Title**, **Status**, **Legend** | `Options.title`, `status`, `legend` | empty: no title text, status line or legend |
| **Min Players** | `Options.min_players` | 2 |
| **Host Migration** | `Options.host_migration` | off: when the host is lost the other players return to the lobby. On: another player [takes over as host](#host-migration) |
| **Signaling** | `Options.signaling` | empty: no join codes |
| **Profile** | the profile of the attach's `Network_Config` | Friends Coop; or Listen Server Action, Dedicated Competitive |
| **Tick Rate** | `Network_Config.session.tick_hz` | 0: the profile's rate |
| **Max FPS**, **Keep V-Sync** | `Options.max_fps`, `keep_vsync` | 0 (a cap of 120), off |
| **Scenes**: **Lobby Scene**, **Chat Scene**, **Score Scene** | `Options.lobby_scene`, `chat_scene`, `score_scene` | empty: the stock widget |

**Role** and **Profile** are [enum exports](../authoring-guide.md#enum-exports):
the `role` field is a `launch.Role` and `profile` a
`kboot.Network_Profile`, so each dropdown lists that enum's members and the
scene stores the member's value (`session_role = 2` is Host).

The wiring a programmer sets, `env`, `msg_kind`, `methods`, `spatial` and
`latency_env`, stays in `Options`.

With one direct `Settings` field, the generated attach first passes its
arguments through `kboot.settings_merge`. Each value comes from the first of:

1. the launch setting of the same name (`role`, `port`, `address`, `signaling`),
   so `--port` or `GOLF_PORT` wins over **Port** and `--role` over **Role**;
2. a non-zero value in code: an `Options` field, or a `Network_Config` passed
   as the attach's third argument, which replaces **Profile** and **Tick Rate**
   together;
3. the value saved in the scene;
4. the framework default.

Zero means unset on both sides, so once the scene sets **Min Players** or
**Keep V-Sync**, code cannot force it back to zero or off. A class with two
`Settings` fields is a build error when its attach is generated. A game that
writes its own `<game>_net_attach` calls the same procedure before configuring
the network:

```odin
opts, net_cfg := kboot.settings_merge(&self.session, kboot.Options{env = "GOLF"}, {})
_ = kboot.network_configure(&self.ses, net_cfg)
if !kboot.boot_attach(&self.boot, self.owner, &self.ses, &self.comms, opts) {return}
```

`settings_merge` copies the scene's text into the temp allocator, which
outlasts the attach; `boot_attach` keeps its own copies of the address and
signaling URL. The scene slots are borrowed: the `Settings` field holds the engine's
reference to each scene while the node lives, so do not release the handles or
store them in another instance's exported field.
`kboot.settings_role(&self.session, env)` reads the role before attach, from
the launch setting or else the scene, for a game that chooses its network
profile by role (`examples/hello_sim` runs the dedicated profile for `serve`).

## Session signals

Add one `kboot.Session_Signals` field to the game script, and the game node
gets the session's lifecycle as Godot signals. A scene can connect them in the
editor's **Node** dock, and any script, Odin or GDScript, can connect to them
in code:

```odin
My_Game :: struct {
	owner:         gd.Node2d,
	boot:          kboot.Boot,
	ses:           ksess.Session,
	comms:         kcomms.Comms,
	using signals: kboot.Session_Signals, // the session's signals
}
```

| Signal | Payload | When it fires |
| --- | --- | --- |
| `seated` | `me`: this window's player id | This window took a seat: when hosting starts, or when the host accepts its join. |
| `player_joined` | `id`: the player's id | A player joined after this window was seated, or took back the seat they held before. The host hears every guest, but not itself. |
| `player_left` | `id`: the player's id | A player's connection ended. Their seat stays in the roster, and they may reconnect. |
| `started` | none | The game began on this window: `boot_phase` reached `.Playing`. |
| `phase_changed` | `phase`: 0 Menu, 1 Connecting, 2 Lobby, 3 Playing (`kboot.Boot_Phase`) | `boot_phase` differs from the phase it last reported. |

Through `using`, the signals keep their own names; a plain field named `net`
would register `net_started` and so on. A class declares at most one such
field. Only the framework emits them: each field is tagged
[`no_emit_helper`](../authoring-guide.md#signals), so the game script gets no
`<game>_emit_started` or similar helper to fire one by mistake.

The generated `<game>_net_pump`, and so `<game>_net_frame`, emits the signals
once per frame, after Boot's stock reactions and the game's own
[session-event handlers](session.md#event-hooks-and-generated-dispatch) have
run for that frame's events, so a `player_joined` listener on the host already
finds the late joiner's avatar. Nothing is emitted during `_ready`: a listener
connected in the scene file, or in code in any `_ready`, hears every signal.
A game that calls `boot_pump` itself calls
`kboot.boot_emit_signals(&self.boot, &self.signals, self.owner, events)`
after its own event dispatch; without that call the signals never fire.

Two behaviors surprise a listener:

- **A phase passed within one frame is not reported.** `phase_changed` reads
  the phase once per frame. A host whose role starts the game at once goes
  from Menu straight to Playing and reports only `phase_changed(3)`; a guest
  typically reports Connecting, then Playing. Listen to `started` for "play
  began" rather than for a particular sequence of phases.
- **A window gets `player_joined` only for players who join after it.** The
  players already seated when this window joins are not announced. Read the
  roster when `seated` fires, then follow `player_joined` and `player_left`:
  from GDScript with the node's `roster()` method (below), from Odin with
  `self.ses.players` or
  `ksess.session_count(&self.ses, connected_only = true, players_only = true)`.

The lobby methods are on the same node (see
[Standard signal methods](#standard-signal-methods)), so a scene can wire both
directions with no code. `examples/hello_net` declares the field, and its test
loads a copy of `hello.tscn` with one extra Button and these two connections:

```ini
[connection signal="pressed" from="JoinButton" to="." method="on_join"]
[connection signal="started" from="." to="JoinButton" method="hide"]
```

### The roster

A class with the standard stack gets a generated `roster()` method that returns
the session's roster as plain Godot data: an Array with one Dictionary per
seat, in player id (join) order, without a dedicated server's seat.

| Key | Type | Meaning |
| --- | --- | --- |
| `id` | int | the player's id, as `seated` and `player_joined` report it |
| `name` | String | the player's name |
| `connected` | bool | their connection is up; a seat stays in the roster after they leave |
| `host` | bool | the seat hosting the session |
| `me` | bool | this window's seat |
| `spectator` | bool | a watching seat, with no avatar |

It returns an empty Array before the session starts. A GDScript listener reads
it when `seated` fires, as `examples/hello_net`'s test does:

```gdscript
func _on_seated(me: int) -> void:
	for player in game.roster():
		print(player.id, " ", player.name, " host=", player.host, " me=", player.me)
```

A hand-written `@(gd_method)` named `<game>_roster` replaces it, and Odin code
calls `kboot.boot_roster(&self.boot)` for the same Array.

## Where the session can live

The script that holds the network stack (one direct `Boot`, `Session` and
`Comms`) gets the whole generated surface wherever its node sits: the attach
and frame, the default session flow, the Session group and entity slots in the
Inspector, the lobby methods, `roster()` and the session signals. Three
placements work.

**On the game's root, the default.** One script holds the stack and the game,
as in `examples/hello_net`. The other two placements differ from it as listed
below.

**On a child node.** Give the stack a script of its own that extends `Node`
and put it on a child of the level, here named `Session`. Selecting that node
shows the Session group and the entity slots. The level's script reaches it
through a typed pointer:

```odin
// scripts/session.odin, on the Session child
My_Session :: struct {
	owner:         gd.Node,
	boot:          kboot.Boot,
	ses:           ksess.Session,
	comms:         kcomms.Comms,
	session:       kboot.Settings,
	using signals: kboot.Session_Signals,
	player_scene:  gd.Packed_Scene `gd:"entity=actors.Player:1,avatar"`,
	spawns:        gd.Node2d `gd:"onready=%Spawns,spawn_points"`, // a unique name in the level
}

// scripts/game.odin, on the level's root
My_Game :: struct {
	owner:   gd.Node2d,
	session: ^My_Session `gd:"onready=Session"`,
}

// my_game_process: player, mine := player_mine(&self.session.boot)
```

What changes with a child node:

- **Typed procedures bind to the class that owns the stack.** `player_seated`,
  `player_born`, the session-event handlers, the `@(gd_tick)` follow-ups,
  field-change procedures, `@(gd_sample)` and `@(gd_step)` all take
  `^My_Session` as their first parameter, so the game state they use must live
  on the session's script or be reached through a pointer of your own. This
  placement suits a game whose gameplay is not in those procedures. In a
  simulation game the `Lane` and `@(gd_sample)` move with the stack, and the
  session's script becomes the game.
- **Ready order.** Godot readies children before parents. The session's
  `_ready` attaches and starts the launch role before the level's `_ready`
  runs and before the level's typed pointer is set: with `--role=host` and a
  Min Players of 1, the host spawns its own avatar, and `player_seated` and
  `player_born` run, inside the child's `_ready`. The signals are unaffected, because they fire
  from the frame.
- **Where the pump sits in the frame.** The session node pumps in its own
  `_process`, which Godot runs after its parent's, so the level's `_process`
  runs before this frame's network traffic. Give the session node a lower
  **Process Priority** than the level if the level must act on this frame's
  events.
- **Where the containers go.** `boot_attach` adds `BootUi`, `BootFx`, `Stage`
  and `World` as children of the node that attaches, here the session node.
  Under a plain `Node`, the `Stage` and `World` containers do not follow the
  level's transform or visibility; extend `Node2D` (or `Node3D`) instead if
  the level moves or hides. Entities appear at `Session/World` in the remote
  scene tree, and the generated test probes are methods of the session node.

**In a scene autoload.** Make the session's node the root of a scene of its
own, `session.tscn`, and register that scene under **Project Settings >
Globals > Autoload** (`Session="*res://session.tscn"` in `project.godot`).
Register the scene, not the script: only a scene saves the Session group's
values and the entity slots. The session then survives
`change_scene_to_file`: the seat, the connection, the lobby and the entities
carry on into the next level, which reaches the session at an absolute path:

```odin
session: ^My_Session `gd:"onready=/root/Session"`,
```

What changes with an autoload, beyond the child node's list:

- **Spawn points.** An autoload is ready before the first level is loaded, so
  its `onready` paths cannot reach a level. The spawn markers live in
  `session.tscn`, where `%Spawns` resolves, and every level shares them.
- **The launch role starts before any level exists.** The role starts in the
  autoload's `_ready`, so a host whose Min Players is 1 spawns its avatar
  before the first level is loaded.
- **The lobby and `World` live under `/root/Session`.** Entities outlive
  levels and draw over whichever level is current; a level cannot move or
  hide them.

`tests/kitboot/session_placement.sh` keeps both recipes working: it builds
copies of `examples/hello_net` with the stack on a child node and in a scene
autoload, and plays a host and a guest in each, with the guest changing scene
mid-game in the autoload copy.

## Standard signal methods

`Options.methods` identifies four UI methods (`on_host`, `on_join`, `on_start`,
and `on_chat`) and four transport-forwarding methods (`on_packet`,
`on_peer_left`, `on_net_up`, and `on_net_down`). Its zero value selects those
standard names.

Script generation supplies the four transport forwarders from the
`boot: kboot.Boot` field, and the four UI methods through the
[default session flow](#the-default-session-flow) when the class has the
standard stack. A hand-written method with the same name overrides the
generated one. Literal method names are checked at build time; use an empty
string only when intentionally skipping a signal.

The editor's **Connect** dialog offers what a designer can connect: the four UI
methods, `roster()` and the game's own methods. The transport forwards,
generated or hand-written, and the generated test probes are left out of the
script's method list, though the node still has them: the transport and the
test driver call them by name.

## The default session flow

A game script with the standard stack (one direct `Boot`, `Session`, and
`Comms`, plus one `Lane` for a simulation game) gets a generated default for
each lobby handler it does not write, an avatar spawn, late-join handling, the
`role` launch setting, and a lobby that follows the game's phase.
`examples/hello_net` writes none of the handlers.

### The handlers

| Handler | Default |
| --- | --- |
| `<game>_on_host` (Host button) | `kboot.boot_default_host`: only from `.Menu`, host on the default port under the `name` setting; with a signaling server configured, host with a join code (`boot_host_coded`). When it hosts and `Options.min_players` is 1, it then calls `<game>_on_start`; otherwise the host waits for **Start**, which the lobby shows once `min_players` players are connected. |
| `<game>_on_join` (Join button) | `kboot.boot_default_join`: only from `.Menu`. With a join code (the lobby's code field, else the `code` setting) and a signaling server configured, join by code (`boot_join_code`); otherwise join `boot_address` on the default port (`boot_join`). Both pass the `name` setting and `boot_token`. |
| `<game>_on_start` (Start button) | Only when `kboot.boot_can_start` (this instance is the authority and has not started replicating): call `<game>_spawn_avatar` for every seat in `kboot.boot_player_seats` (connected players; no spectators, no dedicated server seat; sorted by `Player_Id`), then `ksess.session_start_replicating`. Each avatar starts at its seat's [spawn point](#spawn-points) when the game declares them. |
| `<game>_on_chat` (chat box) | `kboot.boot_default_chat`: `boot_chat`, except from `.Menu`. |

The generated handlers are ordinary public procedures, so game code can call
them, for example `hello_net_on_start(self)`.

**In a browser.** A web build cannot listen on a port or dial an address, so
the same two defaults take the WebRTC path there (`gd.IS_WEB`):
`boot_default_host` opens a room on the signaling server (`boot_host_web`),
and `boot_default_join` joins the room whose code was typed
(`boot_join_web`). The room code reaches the host as described under
[web room codes](#web-room-codes-and-connection-retries).
`boot_default_resume` hosts a saved run as a room in the same way. Without a
signaling server a browser build cannot host or join, and without a code it
cannot join; the lobby's status line says which. The `watch` and `serve`
roles stay ENet-only. `tests/kitboot/web_default_flow.sh` runs
`examples/hello_net` this way in two headless browsers.

**Late join.** When the game declares no `<game>_player_joined_then` and an
avatar spawn exists, the generated event dispatch runs, on the authority, for
each joined player: if `kboot.boot_late_joiner(&self.boot, id, rejoin)` (the
game has started, the player is not reclaiming an earlier seat, and the seat
is a player), call `<game>_spawn_avatar(self, id)`.

**Role.** When `on_host` and `on_join` are both the defaults and the attach is
generated, `<game>_net_attach` ends by reading the `role` launch setting, else
`Options.role`, which the Session group's **Role** fills (`kboot.boot_role`):

| Role | What the attach does |
| --- | --- |
| `solo` | Plays alone with no network (`kboot.boot_default_solo`, which calls `boot_single`), then calls `<game>_on_start`. |
| `host` | Calls `<game>_on_host`, as the **Host** button does. |
| `join` | Calls `<game>_on_join`, as the **Join** button does. |
| `watch` | Takes a spectator seat (`kboot.boot_default_watch`, which calls `boot_spectate` with `boot_address`, the default port, the `name` setting and `boot_token`). A spectator receives the game and gets no avatar. Join codes do not apply to `watch`. |
| `serve` | Runs a dedicated authority (`kboot.boot_default_serve`, which calls `boot_serve` on the default port), then calls `<game>_on_start`. |

With neither set, the lobby waits for its buttons; any other launch setting
logs a warning that lists the five roles. The role starts before attach
returns, so set up any game state the start depends on before calling attach.
A game that reads `role` before attach, for example to pick a network profile
for `serve`, uses `launch.role(env)`, or
`kboot.settings_role(&self.session, env)` to fall back to the scene's
**Role**.

**Lobby.** When any of the four handlers is generated, the attach calls
`kboot.boot_default_flow(&self.boot)`. It sets `Boot.lobby_follows`, so
`boot_pump` hides the lobby when the phase reaches `.Playing` and shows it
again when the phase returns to `.Menu` (a failed or refused join, a kick).
The rule acts on phase changes only; a game may still show or hide the lobby
in between. While the lobby is hidden, a join code minted for this host is
posted to chat. `boot_default_flow` also shows the lobby's join-code field
when a signaling server is configured. Any game can set `self.boot.lobby_follows = true`
after attach to get the same lobby behavior.

**A run that cannot continue.** With `Boot.lobby_follows` set, Boot ends a
client's run by itself in two cases: the connection to the host ends and
[host migration](#host-migration) is off, or the host removes this player. The event sets the lobby's status line (`Lost the connection to the
host`, `Removed from the room`) and reaches the game's `<game>_host_left` or
`<game>_kicked` hook, which may replace the line. At the start of the next
`boot_pump`, Boot removes the run's entities (each `<kind>_freed` hook runs),
closes the transport, resets the session's run as `session_reset` does, and
shows the lobby with **Host** and **Join**. The phase reads `.Menu`, the Boot
stays attached, and the chat keeps its lines, so a later host or join starts
from an empty world in the same process.

A simulation lane does not reset with its session: a client's lane that
followed one host cannot follow the next. The generated attach therefore
hands `boot_lane` a rebuild procedure, the generated `<game>_lane_init` with
the same configuration, and Boot destroys the lane and sets it up again as
part of ending the run. A guest of a simulation game returns to the lobby
like any other, and can join or host again in the same process.

Boot leaves three kinds of game alone, and they end the run in
`<game>_host_left` with `<game>_net_detach` followed by `<game>_net_attach`
on the next frame: a game without `lobby_follows`, which runs its own flow; a
game that calls `boot_lane` by hand without a rebuild procedure; and a game
whose lane has a physics world attached, because that attachment is not part
of the lane's generated setup.

### The avatar

Tag the scene of the kind each player controls `avatar`:

```odin
player_scene: gd.Packed_Scene `gd:"entity=actors.Player:1,avatar"`,
```

With exactly one avatar kind, scriptgen generates
`<game>_spawn_avatar(self: ^Game, seat: knet.Player_Id) -> bool`. On the
authority, when `kboot.boot_needs_avatar` reports that the seat is a connected
player with no avatar of that kind, it creates the avatar owned by `seat`,
places it at the seat's [spawn point](#spawn-points) when the game declares
them, calls the kind's optional procedures, and sends the spawn. It returns
whether it spawned one. Two optional `@(gd_hook)` procedures customize it:

```odin
// After creation and placement, before the spawn is sent: set spawn-time fields.
@(gd_hook)
player_seated :: proc(game: ^My_Game, self: ^actors.Player, seat: knet.Player_Id) {
	self.team = u8(u64(seat) % 2)
}

// Before creation, for a kind with scene variants: choose the scene.
@(gd_hook)
player_variant :: proc(game: ^My_Game, seat: knet.Player_Id) -> Player_Variant {
	return u64(seat) % 2 == 0 ? .Diamond : .Default
}
```

Both run on the authority only. Without `<kind>_seated`, an avatar keeps its
scene's default field values; without `<kind>_variant`, it uses the default
scene. The name follows the kind's entity helpers (`player_spawned`,
`player_born`, `player_freed`): `_seated` is the moment an avatar is given to
its seat. It is a different procedure from the game's `<game>_seated` session
event hook, which reports that this instance holds a seat.

With no avatar kind, there is no spawn procedure and no late-join handling,
and the default start only starts replicating. With two or more avatar kinds,
write `<game>_spawn_avatar` yourself to choose; the default start and late join
then call it.

### Spawn points

Place the spawn points in the game scene: a Node2D with one Marker2D child per
spawn point (for a 3D game, a Node3D with Marker3D children). Then wire that
node to the game script with `spawn_points` after its `onready=` path:

```odin
My_Game :: struct {
	// ... the standard stack and the avatar's entity tag ...
	spawns: gd.Node2d `gd:"onready=Spawns,spawn_points"`,
}
```

The generated `<game>_spawn_avatar` then copies the seat's spawn point into
the avatar's `position` field (see
[`position`](../authoring-guide.md#node-position)) before
`<kind>_seated` runs and before the spawn is sent, so every window receives the
avatar already in place, and `<kind>_seated` remains free for other spawn-time
fields (it may still adjust the position).

| Rule | Behavior |
| --- | --- |
| Which point | The seat's place among the connected player seats (`boot_player_seats` order, lowest `Player_Id` first) picks the child, in scene-tree order: at the start the first player gets the first marker, the second player the second. A player who joins later takes the marker after the players seated before it. |
| More players than points | The count wraps: with two markers, the third player shares the first marker. |
| Which children | Every Node2D child (Node3D for a 3D avatar) of the node counts; Marker2D is the usual choice because the editor draws it. Other children are skipped. |
| No points | When the node is missing or has no such child, the avatar keeps its scene's position, exactly as without `spawn_points`. |
| Coordinates | The marker's global position is converted to Kit's entity container (`Boot.world`), the space every entity's `position` field uses. |

Scriptgen checks the declaration: the game needs the standard stack, one
avatar kind, and a `position` field on that kind; the node's type must match
the avatar's (Node2D or a class derived from it for a 2D position, Node3D for a
3D one); and a hand-written `<game>_spawn_avatar` replaces the use of
`spawn_points`, so it is a build error to declare both. A hand-written spawn
procedure places its avatar with the same Kit procedure:

```odin
if at, ok := kboot.boot_spawn_point(&self.boot, self.spawns, seat); ok {
	player.x, player.y = at.x, at.y
}
```

### Level nodes

Spawn points are one kind of level data. Read the other places and areas your
rules use, such as a kickoff spot, goal zones or a team's starting markers, from
the scene the same way: name the group node with an `onready=` field and read
its children, in scene-tree order, with `godot:authoring` in `<game>_ready`.
The game keeps the values and uses only them during play, so moving a marker or
resizing a zone in the editor changes the game with no code edit, and no number
is typed both in the scene and in code.

| Node in the scene | Read with | Values |
| --- | --- | --- |
| A Marker2D (any Node2D counts) | `authoring.level_point(node)` for one node; `authoring.level_points(group, out[:])` for a group's children | `position` |
| A CollisionShape2D holding a RectangleShape2D | `authoring.level_rects(group, out[:])` | `position` (the center), `min` and `max` |

A rectangle is the node a Godot developer already uses for a wall or a trigger
zone, and the editor draws it with resize handles. Make the group the body that
owns the shapes (a StaticBody2D for walls, an Area2D for zones), or give the
group one StaticBody2D or Area2D child per rectangle, each holding one
CollisionShape2D. A rectangle may be moved, resized and turned by quarter turns;
it must stay axis-aligned. Put the shape's visual, a Polygon2D or Sprite2D,
under the shape so it moves with it.

Each value is an `authoring.Level_Node` that also carries the node's name, so the
game can tell the left goal from the right: `authoring.level_find(nodes, "Left")`
returns the node of that name, `authoring.level_name(&node)` reads a name, and
`authoring.level_contains(node, point)` tests a point against a rectangle.
Values are in the coordinates of the parent of the node passed in: for a group
directly under the scene's root, the coordinates the editor shows. Each read
returns an `authoring.Report` that names the node it refuses: a missing node, a
child of the wrong type, a rectangle that is turned at an angle or has no area,
or more children than the array holds.

`examples/slopball` reads its whole pitch this way in `scripts/pitch.odin`: the
`Kickoff` marker, the `Goals` area's `Left` and `Right` rectangles and the
`LeftSpawns` and `RightSpawns` markers.

```odin
Slopball :: struct {
	// ... the standard stack and the entity scenes ...
	kickoff:     gd.Node2d `gd:"onready=Kickoff"`, // a Marker2D
	goals:       gd.Node2d `gd:"onready=Goals"`, // an Area2D with Left and Right shapes
	left_spawns: gd.Node2d `gd:"onready=LeftSpawns"`, // Marker2D children
	pitch:       Pitch, // the values the game plays with
}

// In slopball_ready, before the session starts:
kickoff, report := authoring.level_point(self.kickoff, "Kickoff")
goals: [2]authoring.Level_Node
count: int
count, report = authoring.level_rects(self.goals, goals[:], "Goals")
left, found := authoring.level_find(goals[:count], "Left")
```

Its host scores a goal when the ball's center is inside a goal zone, places the
ball on the kickoff spot after each goal and starts each kicker at its team's
next marker. Every peer reads its own copy of the scene, so ship the same scene
to every peer. `tests/level_data/slopball.sh` moves the `Kickoff` marker and a
spawn marker in a copy of `slopball.tscn` and checks that the ball and the
kicker start at the new places.

### Replacing a default

Hand-written code always wins, name by name:

- Write `@(gd_method) <game>_on_host` (or `_on_join`, `_on_start`,
  `_on_chat`) to replace that handler alone. A procedure with one of these
  names but without `@(gd_method)` is a build error, because the lobby calls
  handlers by name.
- Writing `on_host` or `on_join` turns off the `role` handling; the game then
  reads `role` itself if it wants one.
- Writing `on_start` while an avatar spawn exists requires declaring
  `<game>_player_joined_then` as well, so the game decides what happens to
  players who join mid-game. To keep the default behavior there, call
  `<game>_spawn_avatar(self, id)` when `kboot.boot_late_joiner` is true.
- Write `<game>_spawn_avatar(self, seat)` to replace the spawn; the default
  start and late join call yours, and `<kind>_seated`, `<kind>_variant` and
  `spawn_points` are then build errors because nothing would use them.
- Writing all four handlers turns off the lobby behavior and the `role`
  handling. With an avatar kind, `<game>_spawn_avatar` is still generated for
  your handlers to call.
- A hand-written `<game>_net_attach` gets neither the lobby behavior nor the
  `role` handling nor the Session group; call `kboot.settings_merge`,
  `kboot.boot_default_flow` and switch on `kboot.boot_role` in it.

A replacement can call the same Kit procedures as the generated code:

| Procedure | Use |
| --- | --- |
| `boot_default_host(b) -> bool` | Host as the default does; true when hosting started. |
| `boot_default_join(b) -> bool` | Join by code or address as the default does; true when the join started. |
| `boot_default_solo(b) -> bool` | Play alone with no network (`boot_single`) under the `name` setting. |
| `boot_default_watch(b) -> bool` | Take a spectator seat at `boot_address` on the default port; true when the join started. |
| `boot_default_serve(b) -> bool` | Run a dedicated authority on the default port. |
| `boot_default_chat(b, text)` | Send chat outside the menu. |
| `boot_can_start(b) -> bool` | True on the authority before replication starts. |
| `boot_player_seats(b) -> []knet.Player_Id` | Connected player seats, sorted; temp-allocated. |
| `boot_needs_avatar(b, type, seat) -> bool` | The seat is a connected player with no entity of `type`. |
| `boot_spawn_point(b, points, seat) -> (at, ok)` | The seat's spawn point among the Node2D (or Node3D) children of `points`, in entity coordinates; `ok` is false when there is none. |
| `boot_spawn_index(b, seat, count) -> int` | Which of `count` spawn points the seat takes (the rule in [Spawn points](#spawn-points)). |
| `boot_late_joiner(b, id, rejoin) -> bool` | A new player joined after the game started. |
| `boot_default_flow(b)` | The lobby behavior above. |
| `boot_role(b)`, `launch.role(env)`, `settings_role(s, env)` | The `role` setting as a [`launch.Role`](../libraries/launch.md#launch-roles) (`.Lobby`, `.Solo`, `.Host`, `.Join`, `.Watch`, `.Serve`); `boot_role` falls back to `Options.role` and `settings_role` to the scene's **Role**. |

### Connection settings

The defaults read the [launch settings](#launch-settings) `role`, `port`,
`name`, `token`, `address`, `signaling`, and `code`, so they need `Options.env`.
Four `Options` fields, which the [Session group](#session-settings-in-the-inspector)
fills from the scene, set the values used when a setting is unset:

| Option | Used when | Zero value |
| --- | --- | --- |
| `Options.port` | `port` is unset | `kboot.DEFAULT_PORT` (4242) |
| `Options.address` | `address` is unset | `kboot.DEFAULT_ADDRESS` (`127.0.0.1`) |
| `Options.signaling` | `signaling` is unset | no signaling server, so no join codes |
| `Options.role` | `role` is unset | `.Lobby`: the lobby waits for its buttons |

`boot_attach` copies the strings it keeps, so these may be temporary.

`boot_default_port(b)`, `boot_address(b)`, `boot_signaling(b)`, and `boot_code(b)`
return the values the defaults use.

## Count time in net ticks, not frames

Gameplay timers that must agree across peers should not count rendered frames.
For a co-op authority loop, use the fixed network ticks returned by the
generated network pump. Presentation animations can continue to use frame
`delta`.

Declare the authority pass with `@(gd_step = "authority")`. The generated
procedure checks the role and calls the pass once per advanced network tick:

```odin
@(gd_step = "authority")
my_game_tick :: proc(self: ^My_Game) { /* decrement authority timers */ }

// process():
frame := my_game_net_frame(self, delta, now_s())
```

## Widgets and containers

Every widget is a public field on `Boot`: `boot.ui`, `boot.chat`, `boot.score`,
`boot.legend`, `boot.wire`, `boot.stage`, and `boot.world`. Reposition,
restyle, or ignore any of them. `stage` and `world` are `Node2D` containers, so
screen shake ([kfx.Shake](fx.md)) can nudge them both as one. A 3D game sets
`Options.spatial = true` to get `Node3D` containers instead (see
`examples/slopball3d`).

### Adopting your own scenes

Set `Options.lobby_scene` / `chat_scene` / `score_scene`, or the Session
group's **Scenes** slots, to use a game-authored scene; `nil` builds the stock
widget. Boot finds the nodes it controls by name
and connects the standard widget behavior. The game controls the rest of the
scene's layout and appearance. Required node names are listed in
[godot:ui's scene requirements](../libraries/ui.md#adopting-your-own-scenes).

## The generated event loop

`<game>_net_frame` is the normal loop: it runs the generated pump, passes its
event slice to `<game>_events`, and then runs any generated cooperative
authority step and same-frame edge pass. Boot applies stock reactions before
the game's declared [event hooks](session.md#event-hooks-and-generated-dispatch).
The lower-level `<game>_net_pump` and `boot_pump` remain available when a custom
frame graph must choose exactly where dispatch or stepping occurs.

### The forwarding table

The forwarding table refreshes roster and score widgets, controls the host's
Start button from `min_players`, forwards ownership changes to an attached
simulation lane, advances host succession, updates the world-seen latch, and
restores the menu after failed, denied, or ended sessions. The switch is
exhaustive, so adding a new `ksess.Event` requires an explicit Boot decision at
compile time.

## Lifecycle: boot_phase

`boot_phase(b)` reports the coarse lifecycle as a `Boot_Phase`:

- `.Menu`: the player has no seat or pending connection; Host/Join controls
  are visible.
- `.Connecting`: a join is pending, including join-code lookup or an attempt to
  reconnect after host migration.
- `.Lobby`: the player holds a seat, including when hosting.
- `.Playing`: this peer has received world state through a first spawn, state
  update, or resync.

The phase is derived from the session's run, join, and timeout state plus Boot's
join-code rendezvous. Boot stores only whether replicated world state has
reached this screen. A failed or denied join and a kick return to `.Menu`. A
host disconnect remains in the current phase while succession attempts to
re-seat the player; with the default session flow and no migration it
[returns to `.Menu`](#the-default-session-flow) on the next frame.

`boot_phase` is current state, not an event. To run work once when the world
arrives, read the phase before `<game>_net_frame` and compare it with the phase
after the frame call. The default session flow's lobby rule works this way
inside `boot_pump`.

## Teardown

Call the generated `<game>_net_detach(self)` when returning to a menu and later
re-attaching in the same process. It destroys the simulation lane and comms
routes first, releases Boot's wire/UI/entity state, then resets the session's
live run and registry. Pre-start session wiring and configuration survive, so a
fresh `<game>_net_attach` plus Host/Join starts from a clean run without losing
the game's settings. The operation is idempotent.

Standard Boot/Session/Comms stacks now receive automatic final cleanup. Freeing
the Node or removing/replacing its script releases the lane, comms, Boot state
and retained Session wiring. HelloNet and HelloSim need no teardown callback.

Ordinary tree removal or reparenting preserves the same stack and does not
repeat `_ready`. It is not a network pause: reliable transport ingress may still
arrive. Use explicit detach when intentionally ending the run.

For game-owned riders, define `<game>_finalize(self)`. It runs before the
standard cleanup, with exported Resources and child nodes still alive; its
owner may already be outside the tree. You can call generated detach within
that hook when your own cleanup needs a particular order. The automatic tail
is idempotent. Do not free or reassign the owner from its finalizer.

A custom owner can opt out with `//gd:kit_cleanup manual` in the script header.
This suppresses automatic Kit cleanup, not an authored finalizer. The marker
requires a recognized standard stack and does not change `gd:"manual"` tick
behavior. Manual owners must close every owner explicitly.

At the lower level, `boot_net_detach(b)` performs the same full ordered
teardown using the session/comms/lane pointers retained by `Boot`.
`boot_detach(b)` releases only the state created by `boot_attach` and Boot's
connection helpers. The caller must destroy its lane, comms, and session with
their corresponding procedures. All three forms are idempotent.

Boot lives as long as its node. Each lower layer destroys the resources it
initializes, while the scene owns node trees. `boot_detach` removes Boot's
container nodes from live scene paths immediately, then queues them (`ui_layer` / `stage` / `world`) for deletion. Their widget,
legend, and entity children are freed with the subtree. The
[gui `*_destroy`](../libraries/ui.md) calls release only Odin tracking arrays;
`netgd.wire_detach` releases the wire's gauge and shim containers. Connection
helpers close the peer they installed and leave externally installed peers
alone. A raw `wire_attach` borrows its peer, so its caller closes that peer
separately. These ownership rules prevent duplicate frees.

## Desktop unthrottle

In development builds on desktop, Boot disables vsync and caps rendering at 120
fps. This prevents an occluded local test window from having its whole main loop
paced by the compositor while two peers run on one machine.

This setting applies only to development builds, identified by the absence of
`-disable-assert`. Boot leaves rendering policy unchanged in headless, web,
and release builds, so it does not impose a 120 fps cap on a 240 Hz display in
release. Set `Options.keep_vsync = true` (the Session group's **Keep V-Sync**)
to retain the engine's normal vsync policy in development, or use
`Options.max_fps` (**Max FPS**) for a different development cap.

<a id="connecting-the-doors"></a>

## Starting connections

`boot_host(b, port, name)` and `boot_join(b, addr, port, token, name)` do
transport setup, session start, and menu/status/chat updates. They call
`netgd.begin_host` / `netgd.begin_join`, which remain available for custom
lifecycle ordering.

Both call transport-independent helpers that accept a transport and endpoint:

```odin
boot_open_host(b, t: ^netgd.Transport, at: netgd.Endpoint, name, token = 0, dedicated = false) -> bool
boot_open_join(b, t: ^netgd.Transport, at: netgd.Endpoint, name, token, spectate = false, status = "Joining...") -> bool
```

Named host/join entry points use these helpers for lifecycle setup, reconnect
identity, [host-migration](netgd.md#swapping-transports) configuration, phase,
menu, chat, roster, and status updates. Transport-specific migration settings
come from the `netgd.Transport` record. Implementing that record lets a new
transport reuse the shared setup. Steam provides it as `ksteam.TRANSPORT`,
documented in [steamgd.md](steamgd.md).

<a id="single-player-the-solo-door"></a>

### Single player

`boot_single(b, name)` starts an authority session over `netgd.OFFLINE`.
An `OfflineMultiplayerPeer` assigns the player host id 1, and per-tick
broadcasts have no remote recipients. That peer is still required; without
it, `send_bytes` reports "peer isn't set" every tick. Authority simulation
and `boot_open_host` setup work as in multiplayer, on both native and web.
Host succession is disabled because there is no successor.

### Dedicated server

`boot_serve(b, port, name)` starts a dedicated server on the same transport.
Its authority holds an infrastructure seat with no avatar or roster row. The
seat does not count toward player gates, and host migration is disabled; see
[session.md](session.md). Start the world automatically when
`session_count(players_only = true)` reaches the game's threshold, as the
`serve` role in `examples/slopball` does. With the default session flow, the
`serve` role starts the world at once and players get avatars as they join
(`examples/hello_sim`).

### Spectator

`boot_spectate(b, addr, port, token, name)` joins as a spectator. The seat
receives the game state, can join a full room, does not count toward player
gates, and is receive-only after admission. See
[session.md's spectator rules](session.md). Skip spectators in avatar spawn
loops with `!p.spectator`, just as those loops exclude `dedicated` seats;
`boot_player_seats` and the default session flow already do.

### Saving a run and hosting it again

`boot_save` writes the host's run to a file in [`kit/save`](save.md)'s format,
and `boot_resume` hosts that file, as `boot_host` hosts a new run:

```odin
boot_save(b, path, game_version, game_blob: []u8 = nil) -> bool
boot_resume(b, path, game_version, port, name, max_peers = 32, token = 0) -> (game_blob: []u8, result: Resume_Result)
boot_open_resume(b, t: ^netgd.Transport, at: netgd.Endpoint, name, path, game_version, token = 0) -> (game_blob: []u8, result: Resume_Result)
boot_default_resume(b, path, game_version) -> (game_blob: []u8, result: Resume_Result)
```

`boot_save` returns false when this instance is not hosting a run or the file
cannot be written. The file holds every entity, the roster with its
identities, the scores, and the game class's `gd:"backup"` fields: the
generated attach registers the generated `<class>_backup_write` and `_read`
with Boot (`boot_backup_fields`), so state that only the host keeps is saved
and loaded without code at the call site. A game that serializes its own
state passes the bytes as `game_blob`, which are then stored in place of the
fields, or registers its own pair with `boot_backup_fields`.

Call a resume procedure from the menu. It reads the file and checks its
envelope and `game_version` before anything opens, so a missing or
incompatible file costs no socket. It then opens the transport with `boot_open_host`, which
gives the resumed host the same setup as any other, and loads the saved run
into the session: the caller is its host under the identity that saved it,
every entity is created again through the factory, and the other players'
seats wait for them to rejoin with their tokens. The `gd:"backup"` fields are
read back last. A save that turns out unusable after the transport opened is
taken down again, entities included, and the menu is as it was.

`boot_open_resume` is the generic form over any transport, including
`netgd.OFFLINE` for a single-player save. `boot_resume` is the ENet form.
`boot_default_resume` belongs to the
[default session flow](#the-default-session-flow): it hosts on the default
port under the `name` setting and registers a join code when a signaling
server is configured, as `boot_default_host` does. The loaded run was already
started when it was saved, so no `<game>_on_start` follows.

| `Resume_Result` | Status line | Meaning |
| --- | --- | --- |
| `.Ok` | `Hosting the saved game on :<port>` (`boot_resume`) | The run is loaded and hosted. |
| `.Busy` | unchanged | A run is already open on this Boot. |
| `.No_File` | `There is no saved game` | Nothing is saved at `path`. |
| `.Bad_Envelope` | `The saved game is from another version` | Not a save file this version of Kit reads. |
| `.Wrong_Version` | `The saved game is from another version` | Saved with another `game_version`, or with another set of `gd:"backup"` fields. |
| `.Corrupt` | `The saved game cannot be read` | The saved session does not parse. |
| `.Not_Hosted` | `Could not host (port taken?)` (`boot_resume`) | The transport refused. `boot_open_resume` leaves the wording to its caller. |

Every result but `.Ok` leaves the menu as it was. A game that wants its own
words sets the status line after the call.

The first return value is for a game that passed its own `game_blob` to
`boot_save`: those bytes, allocated with the temp allocator, to be read at
once. A game that relies on `gd:"backup"` fields ignores it.

## Transport forwards

The four transport forwards, `on_packet`, `on_peer_left`, `on_net_up`, and
`on_net_down`, are generated from the `boot: kboot.Boot` field on your script
struct. They route through the boot's own wire and session pointers, dispatch by
name (so they survive hot reload), and can be overridden by hand-writing a
same-named `@(gd_method)`. `Options.methods` still names these methods, and
scriptgen checks those names at build time.

## Launch settings

A launch setting is a value chosen when an instance starts, such as its port,
its player name, or the latency to simulate. Two instances on one machine use
them to take different seats. `Options.env = "MY"` names the prefix of Boot's
settings:

| Setting | Read by | Environment variable | Command-line argument |
| --- | --- | --- | --- |
| port | `boot_port(b, def)`, `boot_default_port(b)` | `MY_PORT` | `--port` |
| player name | `boot_name(b, def)` | `MY_NAME` | `--name` |
| identity token | `boot_token(b)` | `MY_TOKEN` | `--token` |
| role: `solo`, `host`, `join`, `watch`, or `serve` | `boot_role(b)`, `launch.role(env)`, `settings_role(s, env)` | `MY_ROLE` | `--role` |
| host address to join | `boot_address(b)` | `MY_ADDRESS` | `--address` |
| signaling server's URL, for join codes | `boot_signaling(b)` | `MY_SIGNALING` | `--signaling` |
| join code | `boot_code(b)` | `MY_CODE` | `--code` |
| [link simulation](netgd.md#link-simulation): latency and jitter in milliseconds, loss in percent, burst in packets, bandwidth in bytes per second | `boot_attach` ([`launch.link`](../libraries/launch.md#link-simulation)) | `MY_LATENCY`, `MY_JITTER`, `MY_LOSS`, `MY_BURST`, `MY_BANDWIDTH` | `--latency`, `--jitter`, `--loss`, `--burst`, `--bandwidth` |

The [default session flow](#the-default-session-flow) starts `role` when the
game is attached, joins or watches `address` (default `Options.address`, else
`127.0.0.1`), hosts and joins with join codes through the signaling server at
`signaling` (default `Options.signaling`), and joins by `code` when no code was typed in the lobby.
`boot_code` returns the code typed into the lobby's code field before the
`code` setting.

Each setting comes from the first of these sources that gives it a non-empty
value:

1. the environment variable;
2. the command-line argument, written `--port=4243` or `--port 4243`. Arguments
   after Godot's `--` separator are searched first, then the arguments before
   it that Godot itself did not consume. When an argument repeats, the last
   one wins;
3. in a web build, the same name in the page URL's query string (`?name=Ann`);
4. the default passed by the caller or set in `Options` or the scene's
   [Session group](#session-settings-in-the-inspector) (no link simulation, a
   token persisted in `user://my_token`, and the lobby when no role is given).

A game reads its own settings with the same lookup through
[`launch.setting(env, name, fallback)`](../libraries/launch.md#launch-settings)
and `launch.setting_int`, or `gd.launch_param(env_key, query_key, fallback)`
for a variable name of its own; `gd.cmdline_string(key)`
reads only the command line. With `Options.env` empty, Boot reads none of its
settings, including `role`; `Options.latency_env` then names the only latency
variable.

`examples/hello_net` sets `Options.env = "HELLO"`. The same join, from the
environment (test harnesses and launch scripts):

```sh
HELLO_ROLE=join HELLO_NAME=Ann HELLO_LATENCY=120 $GODOT --path examples/hello_net
```

and from the command line, which is also what a **Launch Arguments** entry in
the editor's **Debug > Customize Run Instances...** dialog adds:

```sh
$GODOT --path examples/hello_net -- --role=join --name=Ann --latency=120
```

A web export also reads the page URL. Opened at this address, a game with
`Options.env = "MY"` gets `Ann` from `boot_name` and simulates a 120 ms link:

```text
https://example.com/my_game/index.html?name=Ann&latency=120
```

Put game arguments after `--`. Godot also keeps unrecognized arguments that
come before it, and the lookup reads them as a fallback, but Godot's
documentation warns that the engine may discard or modify them.

## Identity and tokens

`boot_token` hashes the `token` launch setting when one is given, so
`MY_TOKEN=ann` and `--token=ann` name the same player. Without one it returns
the token persisted in `user://<env>_token` through [`ksave.token`](save.md).
Instances on one machine share that file. The session seats a second live
instance that presents the same token as a new player, but give each instance
its own `--token` when a test depends on which seat reconnects. A link that
carries `?token=` gives everyone who opens it the same identity, so leave it
out of links you share. See [`ksave.token`](save.md) for the per-instance
option when a game composes its own identity.

## Chat, keys, and net stats

Use `boot_chat(b, text)` as the `text_submitted` handler. It submits the
message and releases focus through [gui.chat_submit](../libraries/ui.md), which
also marks the chat box so the Enter key that submitted it cannot reopen chat.

Call `boot_keys_frame(b, "talk", "board", "esc")` once per frame to refresh
and display the scoreboard while its key is held, open chat with Enter outside
the menu, and release chat focus with Escape. It runs the shared widgets'
[keys](../libraries/ui.md#keys), `gui.chat_keys` and `gui.score_keys`, which a
Replay game uses too. It returns whether chat has the keyboard this frame; use
that result to suppress gameplay hotkeys. For a direct focus query, call
`gui.chat_typing(&b.chat)`.

`boot_net_stats(b)` returns [`khud.Net_Stats`](hud.md#netgraph) with link quality,
packet/byte rates, malformed/policy/rate drops, and bytes-by-kind. If
`boot_lane` installed a simulation lane, the same call also fills lead/gaps,
ack age, rewind/clamps, replay ticks/cost, command pressure, snapshot mix, and
AOI pressure. Pass it directly to `netgraph_refresh`.

<a id="the-album-payload-catch-up-registered"></a>

## Registering payload catch-up

Register a [kit/xfer album](xfer.md), such as one holding sprays or skins,
with `boot_album(b, &album)` after `album_init`. `boot_pump` then advances it
once per network tick and calls `album_welcome` on every `Ev_Player_Joined`
to send retained payloads to the new player. No separate player-joined handler
is required for those payloads.

<a id="the-web-room-surfaced"></a>

## Web room codes and connection retries

During `process()`, `boot_pump` advances WebRTC rendezvous through
`boot_web_pulse`, as it does join-code lookup. When the signaling server assigns a room code, Boot logs
`BOOT_ROOM_CODE <code>` and displays it in lobby status before play or in chat
during a run. A room created during play belongs to a host takeover. If the
signaling handshake fails, Boot displays the reason and restores connection
controls. `boot_room_code(b)` returns the code for either connection method.

Before binding a new transport, the connection helpers call `transport_close`
on the previous one. Retries and manual rejoins therefore release the old
signaling socket.

## The entity factory

Tag each exported entity scene with its script type and stable wire ID. The
generated network attach installs the factory automatically; `<game>_entities`
is the lower-level installer for a custom shell:

```odin
// Game struct: assign this PackedScene in the Inspector.
mob_scene: gd.Packed_Scene `gd:"entity=Mob:3"`,

// custom _ready, after boot_attach:
scrapyard_entities(self, &self.boot)

// Optional bookkeeping hook. Spawn fields have not been applied yet.
@(gd_hook)
mob_spawned :: proc(game: ^Scrapyard, self: ^Mob, id: knet.Net_Id, owner: knet.Player_Id) {
	game.mobs[id] = self
}

// Optional presentation hook. Spawn fields are now available.
@(gd_hook)
mob_born :: proc(game: ^Scrapyard, self: ^Mob, id: knet.Net_Id, owner: knet.Player_Id) {
	gd.canvas_item_set_modulate(cast(gd.Canvas_Item)self.owner, game.palette[self.tier])
}

// Optional teardown hook. The struct and node are still alive here.
@(gd_hook)
mob_freed :: proc(game: ^Scrapyard, self: ^Mob, id: knet.Net_Id) {
	delete_key(&game.mobs, id)
}
```

The tag generates the factory table, entity type constant, typed spawn and query
procedures, node map, and hook dispatch. The numeric ID (`3` above) is part of
the wire and save formats. Keep it stable across compatible builds. Script
generation rejects duplicate IDs, unknown structs, and invalid hook signatures.
Gameplay type IDs remain explicit rather than path/name-hashed: a scene or type rename must
not silently change save identity, and a visible small number keeps protocol
migrations deliberate.

Entity-specific options follow the type declaration in the same tag:

```odin
mob_scene:    gd.Packed_Scene `gd:"entity=Mob:3,stream_hz=30"`, // interpolated NPC position updates
runner_scene: gd.Packed_Scene `gd:"entity=Runner:2,avatar"`,    // marks the player avatar for succession
```

- `stream_hz=N` sets the default owner-stream rate for every entity of this
  type. `session_set_stream_hz` can still override an individual entity later.
- `avatar` marks a player's body. During host succession, an absent host's NPCs
  may move to the successor, while its avatar remains assigned to the absent
  player's reclaimable seat.

### Scene variants

Several authored scenes can use the same gameplay script and wire type. Keep
one default scene and give each additional scene a stable variant name:

```odin
mob_scene:         gd.Packed_Scene `gd:"entity=actors.Mob:3,stream_hz=30"`,
armored_scene:     gd.Packed_Scene `gd:"entity=actors.Mob:3,variant=Armored"`,
```

Both scenes must have `actors.Mob` on their root. They share its replicated
fields, commands, callbacks and typed census. The generator emits one entity
kind plus `Mob_Variant`, and adds an optional argument to its spawn helper:

```odin
mob, id := mob_spawn(&self.boot, owner = player, variant = .Armored)
mob.hp = 100
kboot.boot_spawn_send(&self.boot, id)
```

Omit `variant` for `.Default`. A one-scene game keeps its existing declaration
and calls. Declare type options such as `avatar` and `stream_hz` only on the
default scene; every variant inherits them.

Variant names produce stable 32-bit IDs, with collisions rejected during
generation. Reordering or renaming Inspector fields, moving scene files, and
renaming import aliases do not change those IDs. Keep variant names stable
across compatible builds. The chosen variant travels with the spawn through
late joins, interest resyncs, saves, host recovery and prediction matching.
It is immutable for that entity's lifetime; despawn and spawn again to select
a different authored scene. If command correction changes the choice of an
unmatched predicted spawn, Boot cancels that prediction and creates its
replacement. An entity already matched to the authority keeps its identity.

`kboot.boot_entity_variant(&self.boot, id)` reads the choice for committed or
predicted entities, including rekeyed references. `ksess.session_scene_variant`
provides the same query for committed Session entities. Unknown variants never
fall back to the default scene.

See `examples/hello_sim`: alternate players use `player.tscn` and
`player_diamond.tscn` with the same `actors.Player` script.

### Spawn timing and initial presentation

The generated `<entity>_spawned` hook runs when the factory creates and indexes
the entity, before received spawn fields are applied. Use it for bookkeeping
that only needs the ID and owner.

The generated `<entity>_born` hook is dispatched from `Ev_Spawned` after fields
are available. Use it for the tint, nameplate, and other presentation derived
from replicated state. Godot may not call `_process` on a node added during the
current process pass, so relying on `_process` alone can display one frame at
the scene's default transform. A field tagged
[`position`](../authoring-guide.md#node-position) avoids that without a hook:
the same dispatch sets the node's position from it before `<entity>_born`
runs.

On the authority, `boot_spawn_send` dispatches the born event synchronously
before returning. On clients it is dispatched as the ordered spawn record is
applied. In both cases the typed born hook sees initialized fields. The
authority's synchronous event is not repeated in the next `boot_pump` event
slice.

A predicted client-side spawn has no authoritative `Ev_Spawned` until it is
matched and rekeyed. Initialize its presentation at the prediction site or keep
the scene hidden until the first authoritative presentation. Its `position`
field reaches the node from its first `_process`, not at the prediction site.

`boot_node(b, id)` looks up an entity's node (the `nodes[id]` map).
`boot_entities_wipe(b)` removes entities when returning to the lobby or taking
over as host. It enumerates live entities and calls each `_freed` hook before
freeing its node, allowing per-type game maps to clear through their usual
teardown code. The factory reads the scene field at spawn time, preserving
Inspector wiring and hot reload. Use `session_set_factory` for custom creation.

## Entity queries

Each gameplay entity type generates typed queries that read the registry's entity and
owner records and Boot's per-type index. Use them instead of maintaining a
parallel `map[Net_Id]^T`, owner map, or `avatar_of` lookup:

```odin
mob, ok := mob_of(&self.boot, id)          // the entity behind an id
mine, ok := mob_mine(&self.boot)           // this player's singular mob
theirs, ok := mob_owned_by(&self.boot, pid)
ref := mob_ref(id)                         // knet.Net_Ref(Mob), not a raw pointer
mob, ok = mob_of(&self.boot, ref)          // same lookup, type checked
for tracked in mob_all(&self.boot) {       // one-pass, temp-allocated
	tracked.entity.think()
	remember(tracked.ref)
	_ = tracked.id
	_ = tracked.owner
}
owner := kboot.boot_entity_owner(&self.boot, id) // the owner_pid map
_ = mob_teleport(&self.boot, mob)          // owner-stream jump; ptr/ref/id overloads
_ = mob_despawn(&self.boot, mob)           // authority lifecycle; exact-kind checked
```

`Net_Ref(T)` contains the stable `Net_Id`, not an entity pointer. Different
entity types are different Odin types, and `*_of` checks the live type again
when it resolves; a despawned or wrong-kind reference returns `(nil, false)`.
This is the value to retain across frames or store as a replicated POD relation.
The pointer in `Net_Entity(T)` is frame-local: retain `tracked.ref`, not
`tracked.entity`, across a despawn boundary.

The per-type index is sorted by `Net_Id`, so a query walks only that entity
kind and cross-entity simulation passes have the same order on every peer.
Enumerate with `*_all` to resolve each entity's pointer, stable reference, ID,
and current owner together in one pass.
Client-predicted entities are included while they live under provisional IDs;
Boot carries the provisional-to-authoritative alias when a predicted spawn is
rekeyed, so a reference retained at fire time continues resolving. The alias is
retired with the entity; the reference then resolves false like any despawn.

`*_mine` and `*_owned_by` are deliberately singular: zero matches returns
false, one returns the entity, and multiple matches assert in development and
return false in release instead of selecting an arbitrary first row. Filter
`*_all` when a player may own several entities of that kind. All generated
queries use the `<type>_*` prefix so they appear together in autocomplete.

Every registered kind also generates `<type>_despawn` with pointer (when the
struct has `net_id`), typed `Net_Ref`, and raw-id overloads; all verify the live
concrete kind before mutating it. Kinds with owner-streamed state additionally
generate `<type>_teleport`. The lower-level session procedures remain useful
for deliberately mixed-kind batches.

## Host migration

Turn it on with the Session group's **Host Migration**, or
`Options.host_migration` in code. The host already sends the player who has
been there longest a backup of the run every few seconds; with the setting
on, that player takes over as host when the host is lost and the others
reconnect to them. Boot coordinates backup transfer, takeover or reconnect,
entity cleanup, retries, and UI state. With the setting off, the other
players [return to the lobby](#the-default-session-flow).

State that only the host keeps needs no code: Boot writes the game class's
`gd:"backup"` fields at the head of every backup and reads them back on the
successor (the generated attach registers them, see
[saving a run](#saving-a-run-and-hosting-it-again)).

Four name-paired hooks are optional: `<game>_migrating(self, step, target,
try)` reports each step so the game can tell the player; `<game>_wiped(self)`
clears pools the game keeps outside entities; `<game>_backup(self, w)` and
`<game>_took_over(self, r)` write and read bytes beyond the tagged fields,
and `_took_over` is also where a successor recomputes what follows from them.

The generated attach hands the setting and the hooks to
`kboot.boot_migration_setting`. It warns once in two cases that would
otherwise pass in silence: a game that declares hooks while the setting is
off, and a game with a simulation lane that turns the setting on. A game that
writes its own attach calls `kboot.boot_migration` when it wants migration:

```odin
kboot.boot_migration(&self.boot, self, <snake>_succ_hooks)
```

`boot_take_over` and `boot_reconnect` remain available for a manual
Resume flow, and a game that creates its own transports calls `boot_succ_config`
once. The detailed hook contract is in
[session.md](session.md#backup-hosting-and-resume).

Host migration is available for the session-replication model. A simulation
lane authority restarts; it does not migrate its live rollback state.
