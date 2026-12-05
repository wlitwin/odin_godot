# Hello, multiplayer with session replication

This guide builds `examples/hello_net`: two Godot windows, one player-controlled
square per window, with both squares visible to both players. It introduces the
default Kit stack:

- a host-authoritative session and roster;
- generated entity spawning and lookup;
- owner-streamed movement with interpolation on remote peers, shown on the
  entity's node without code;
- reliable replicated fields for shared state; and
- the default session flow: the stock lobby's Host, Join, Start and chat
  handlers, one avatar per player at the spawn points placed in the scene, and
  the lobby hiding during play; and
- session settings, such as the lobby's title and the minimum player count,
  edited in the Inspector and saved in the scene.

The game is two files. The complete, buildable sources are
[`hello.odin`](https://github.com/wlitwin/odin_godot/blob/main/examples/hello_net/scripts/hello.odin)
and
[`actors/player.odin`](https://github.com/wlitwin/odin_godot/blob/main/examples/hello_net/scripts/actors/player.odin).

## Prerequisite

Complete [Getting Started](../getting-started.md) first. In this repository,
enter `nix develop` so that `odin` and `$GODOT` refer to the pinned tools. In an
installed addon, use `addons/odin_godot/build/build_scripts.sh` in place of the
repository build script shown below.

## Build and run the example

From the repository root, build the scripts and open the project in the editor:

```sh
bash build/build_scripts.sh examples/hello_net
"$GODOT" --editor --path examples/hello_net
```

### Run two instances from the editor

Godot can start several copies of the game when you press Play and give each
copy its own command-line arguments. Kit's default session flow reads a
`--role` argument, so one copy hosts and the other joins:

1. Choose **Debug > Customize Run Instances...**.
2. Check **Enable Multiple Instances** and set the instance count beside it
   to `2`.
3. The list below has one row per instance. Set the first row's **Launch
   Arguments** to `-- --role=host` and the second row's to `-- --role=join`.
4. Close the dialog and press **Run Project**.

The editor appends each instance's Launch Arguments to the command line it
starts the game with. The leading `--` ends Godot's own options: everything
after it reaches the game unchanged, where Kit's
[launch settings](boot.md#launch-settings) read it. The editor remembers the
dialog's settings for this project, so later runs only need **Run Project**.
Other settings can go on the same line, for example
`-- --role=join --name=Guest --latency=120`. The dialog splits arguments at
spaces, so values cannot contain spaces.

The squares start at the spawn points placed in `hello.tscn`. Arrow keys move
the square owned by the focused window. A remote square is deliberately
rendered slightly behind its owner so that Kit can interpolate between received
samples.

### Run two instances from a terminal

Alternatively, let the editor finish its initial import, then close it. This
lets a fresh project discover the extension and assets. Then start two game
processes:

```sh
$GODOT --path examples/hello_net -- --role=host &
$GODOT --path examples/hello_net -- --role=join
```

Without `--role`, select **Host** in the first window and **Join** in the
second. The **Role** in the game's Session group (section 3) decides what a
plain run without `--role` does.

If this checkpoint fails, check the build output first, then confirm that both
processes use the same build and that port `4242` is available.

## 1. Declare a replicated entity

`Player` is an ordinary Odin script struct in its own package,
`scripts/actors/player.odin`. The field tags select how each value is
replicated:

```odin
//gd:extends Node2D
//gd:class Player
package hello_net_entities

import gd "godot:godot"
import knet "godot:kit/net"

Player :: struct {
	owner:  gd.Node2d,
	skin:   gd.Polygon2d `gd:"onready=Skin"`,
	net_id: knet.Net_Id,
	x, y:   f32 `gd:"owner,wire=f16,position"`, // float owner streams interpolate by default
	pid:    u8 `gd:"replicate"`,
}
```

| Field | Meaning |
| --- | --- |
| `net_id` | Stable entity identifier assigned by the session. Generated entity helpers require this field. |
| `x`, `y` | The entity owner writes these values. Other peers receive the stream and interpolate it. `wire=f16` reduces their encoded size, and `position` makes the node show them. |
| `pid` | The host writes this value and sends changes reliably on the delta lane. |

`position` links the declaration to the node's `position` property, so the
script needs no procedure at all. The generated `_process` sets the node's
position from `x` and `y` every frame, on every window, and a new square is
placed before its first frame is drawn. For the owning player, `x` and `y` are
the values just written by local input. For every other player, Kit has
already replaced them with interpolated presentation values.

The field is the authority and the node only shows it. To move a square, write
`x` and `y`; a position written to the node directly is replaced on the next
frame. `position` changes nothing on the wire. It takes the axes declared
together in order, as here, or one vector field such as
`` pos: [2]f32 `gd:"owner,position"` ``; on a Node3D it takes three axes or a
`[3]f32`. A script that writes its own `player_process` keeps it, and the
position is shown after it runs.

## 2. Declare the game and its avatar

The game script, `scripts/hello.odin`, holds the network stack and exports the
scene each player's square is made from:

```odin
import actors "actors"

HelloNet :: struct {
	owner:         gd.Node2d,
	ses:           ksess.Session,
	comms:         kcomms.Comms,
	boot:          kboot.Boot,
	session:       kboot.Settings,
	using signals: kboot.Session_Signals,
	player_scene:  gd.Packed_Scene `gd:"entity=actors.Player:1,avatar"`,
	spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
}
```

The `entity=actors.Player:1` tag associates wire type `1` with the imported
`Player` and generates:

- `hello_net_entities`, which installs the entity factory;
- `player_spawn`, `player_of`, `player_owned_by`, and `player_mine`;
- typed `player_ref` handles and `player_all` iteration over live players;
- optional typed spawn, birth, and free hooks; and
- read-only probes used by the integration-test harness.

`avatar` marks `Player` as the body each player gets. Assign `player.tscn` to
`player_scene` in the Inspector. Entity type numbers are part of the wire
protocol, so keep them stable once compatible builds may meet.

`spawns` names the node that holds the spawn points: in `hello.tscn`, a Node2D
called `Spawns` with four Marker2D children. Move the markers in the editor to
change where squares appear, or add more of them; the code does not change.
`onready=Spawns` wires the node when the scene is ready, and `spawn_points`
tells the default session flow to place avatars there.

`session` holds the session settings a designer edits in the Inspector; the
next section covers them.

`signals` gives the game node the session's lifecycle as Godot signals
(`seated`, `player_joined`, `player_left`, `started` and `phase_changed`),
which a scene can connect in the editor and a GDScript in code; see
[Session signals](boot.md#session-signals).

Because the struct has exactly one direct `Session`, `Comms`, and `Boot`,
scriptgen also generates the game-network facade (`hello_net_attach`,
`hello_net_frame`, `hello_net_detach`) and the
[default session flow](boot.md#the-default-session-flow): the four lobby
handlers `hello_net_on_host`, `hello_net_on_join`, `hello_net_on_start`, and
`hello_net_on_chat`, plus `hello_net_spawn_avatar`. The game writes none of
them.

## 3. Attach the standard stack

Set up Kit from the game's `_ready` proc:

```odin
hello_net_ready :: proc(self: ^HelloNet) {
	if !hello_net_attach(self, kboot.Options{env = "HELLO"}) {
		return
	}
}
```

`hello_net_attach` creates the stock lobby and chat, initializes the Godot
transport adapter, wires session and chat, installs `hello_net_entities`, and
connects the lobby's buttons to the handlers. `Options.env = "HELLO"` turns on
the [launch settings](boot.md#launch-settings) and names their environment
variables: `HELLO_ROLE`, `HELLO_PORT`, `HELLO_NAME`, `HELLO_TOKEN`, and the link
simulator variables used later in this guide. Each is also accepted on the
command line as `--role`, `--port`, and so on. When `role` is set, or the
Session group's **Role** below names one, the attach starts that role before
it returns: `host` and `join` act exactly as pressing
the button would, `solo` plays alone with no network, `watch` takes a
spectator seat, and `serve` runs a dedicated server.

### Edit the session in the Inspector

The `session: kboot.Settings` field gives the root node a **Session** group in
the Inspector. Open `hello.tscn`, select the root `HelloNet` node, and expand
the group:

| Row | hello_net's value | Meaning |
| --- | --- | --- |
| **Title**, **Status**, **Legend** | `HELLO, MULTIPLAYER`, `Host a room, or join one at localhost`, `Arrows move · Enter chat` | The lobby's title, its first status line, and the control hints shown during play. |
| **Role** | Lobby | What pressing Play does without a `role` launch setting: Lobby shows the lobby; Solo, Host, Join, Watch and Serve start in that role. |
| **Min Players** | 1 | The player count at which the host's **Start** button appears. |
| **Port**, **Address**, **Signaling** | 0, empty, empty | Where hosting listens and a join dials (0 and empty mean 4242 and `127.0.0.1`), and the signaling server's URL for join codes. |
| **Profile**, **Tick Rate** | Friends Coop, 0 | The network profile, and its network ticks per second (0 keeps the profile's). |
| **Max FPS**, **Keep V-Sync** | 0, off | The development build's frame cap and vsync choice. |
| **Scenes** | empty | Editor-authored replacements for the stock lobby, chat and scoreboard. |

The values are saved in `hello.tscn` as `session_title`, `session_min_players`
and so on, and `hello_net_attach` reads them, so changing a row changes the
game with no code edit. A launch setting wins over the row of the same name:
`--port` (or `HELLO_PORT`) over **Port**, `--role` over **Role**. A field set
in code, such as `kboot.Options{env = "HELLO", min_players = 2}`, wins over the
Inspector too; see [Session settings in the Inspector](boot.md#session-settings-in-the-inspector).

**Min Players** of 1 lets the host start the game as soon as it hosts; players
who join later get their square when they arrive. With the default of 2, the
host waits in the lobby and presses **Start** once enough players have joined.

The **Profile** row's Friends Coop (`.Friends_Coop`) states the trust model:
players may author their owner-streamed movement, while the host owns reliable
shared state and validates commands. Read [Network profiles](profiles.md)
before promoting fast state to a server-authoritative simulation or deploying a
dedicated authority.

## 4. What the default session flow does

| Moment | Default behavior |
| --- | --- |
| **Host** | From the menu, host on the `port` setting (else the Session group's **Port**, else 4242) under the `name` setting, with a join code when a `signaling` server is configured, then start at once when **Min Players** is 1. |
| **Join** | From the menu, join by code when one was typed in the lobby (or given as the `code` setting) and a signaling server is configured; otherwise join the `address` setting (else **Address**, else 127.0.0.1) on the same port. |
| **Start** | Once, on the host: spawn one avatar for every connected player (not spectators, not a dedicated server), then start replicating. |
| **Chat** | Send the chat box's text, except from the menu. |
| A player joins mid-game | The host spawns their avatar unless they are reclaiming a seat they already had. |
| Play begins / ends | The lobby hides when the world reaches this window and comes back when the session returns to the menu. |

Each avatar is spawned by the generated `hello_net_spawn_avatar(self, seat)`,
which creates a `Player`, places it at its seat's spawn point, calls
`player_seated` (next section) to set its other spawn-time fields, and then
sends the spawn.

## 5. Set up each player's square

The spawn points are taken in seat order: the first player (lowest
`Player_Id`) gets the first Marker2D under `Spawns`, the second player the
second, and so on, wrapping to the first marker when there are more players
than markers. A player who joins later takes the marker after the players
seated before it. The spawn copies the marker's position into `x` and `y`.

`player_seated` runs on the host for each new square, after it is placed and
before its spawn is sent:

```odin
@(gd_hook)
player_seated :: proc(game: ^HelloNet, self: ^actors.Player, seat: knet.Player_Id) {
	self.pid = u8(seat)
}
```

`seat` is the player the square belongs to. Every window receives these values
together with the square. Without `player_seated`, an avatar keeps its scene's
default values apart from its position. `player_seated` may also change `x` and
`y`, for example to offset a team from its marker.

## 6. Present an initialized entity

`player_born` receives the typed player after its spawn fields have been
applied, on both the host and clients. The node already stands at `x`, `y`:
the `position` link places it just before `player_born` runs. Color it here so
its first rendered frame already shows the right player:

```odin
@(gd_hook)
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
	hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
	gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
}
```

Both procedures take the game as their first parameter, so they live in
`hello.odin` beside it rather than in the `actors` package, which needs no
import of its game.

On the host, `player_born` runs inside the spawn's send, before it returns. On
a client, it runs when the received spawn is dispatched. Godot `_ready` and the
optional `player_spawned` hook run earlier, while the node still has its scene
defaults; reserve them for work that does not depend on initialized spawn
fields.

Kit already tracks ownership and live entities. Use `player_mine(&self.boot)`
to find the local player's body instead of maintaining a `me` pointer and
spawn/free bookkeeping. Use `player_owned_by` for another seat, `player_of` for
an ID or typed reference, and `player_all` to iterate players.

## 7. Pump the session and move the local player

The generated network frame must run once per frame. It advances the
transport, session, replication clocks, chat, and any attached simulation lane,
then forwards declared session events to their typed hooks.

```odin
hello_net_process :: proc(self: ^HelloNet, delta: f64) {
	hello_net_frame(self, delta, knet.now_s())

	player, mine := player_mine(&self.boot)

	if !mine {
		return
	}

	move := gd.get_vector("move_left", "move_right", "move_up", "move_down") * SPEED * f32(delta)
	player.x = clamp(player.x + move.x, 8, 632)
	player.y = clamp(player.y + move.y, 8, 352)
}
```

Before the game starts, `player_mine` finds no square and the proc returns
after the network frame.

`hello_net_frame` returns a `kboot.Net_Frame` when you need comms markers or
the co-op fixed-step count. Use the lower-level `boot_pump` plus
`hello_net_events` only when event dispatch must occur at a custom point in the
frame, and then call `kboot.boot_emit_signals` after them so the session
signals still fire. `kboot.boot_phase(&self.boot)` reports where the session stands
(`.Menu`, `.Connecting`, `.Lobby`, `.Playing`) when game code needs it.

This movement model is intentionally owner-authoritative: a client writes its
own position directly. It is appropriate for cooperative play among invited
peers, but the host cannot use these coordinates as cheat-resistant truth. Use
the [simulation quickstart](quickstart-sim.md) when the authority must derive
movement from validated inputs.

### Declare the controls in the Input Map

`move_left`, `move_right`, `move_up` and `move_down` are the game's own input
actions. Open **Project > Project Settings > Input Map** to see them: each
holds an arrow key, the matching D-pad direction and the left stick, the same
events as Godot's built-in `ui_left` … `ui_down`, which stay for menus. The
editor saves the actions in the `[input]` section of `project.godot`, and the
script reads them only by name, so rebinding a control there needs no code
change.

To add an action in your own project, type its name in **Add New Action** and
press **Add**. Then press the **+** at the end of its row, press the key in the
**Event Configuration** dialog, and press **OK**. The dialog records the key's
physical position by default, so a key such as W stays in the same place on
other keyboard layouts.

## 8. Replace a default handler

Every default is replaced by writing a procedure of the same name. Suppose the
host should greet everyone in chat when the game starts. Write
`hello_net_on_start` yourself; the other handlers stay generated:

```odin
@(gd_method)
hello_net_on_start :: proc(self: ^HelloNet) {
	if !kboot.boot_can_start(&self.boot) {
		return
	}

	for seat in kboot.boot_player_seats(&self.boot) {
		hello_net_spawn_avatar(self, seat)
	}

	ksess.session_start_replicating(&self.ses)
	kcomms.comms_system(&self.comms, "Go!")
}

@(gd_hook)
hello_net_player_joined_then :: proc(self: ^HelloNet, id: knet.Player_Id, rejoin: bool) {
	if kboot.boot_late_joiner(&self.boot, id, rejoin) {
		hello_net_spawn_avatar(self, id)
	}
}
```

A replacement keeps whatever it needs from the default by calling the same
procedures the generated code calls: `boot_can_start` makes the handler run
once on the host, `boot_player_seats` lists the players, and
`hello_net_spawn_avatar` still places each square at its spawn point and calls
`player_seated`. Because this start is
your own, scriptgen asks you to say what happens to players who join mid-game:
the build fails until `hello_net_player_joined_then` is declared, and the
version above keeps the default behavior.

A replaced handler is a `@(gd_method)`, because the lobby's button calls it by
name. Writing `hello_net_on_host` or `hello_net_on_join` yourself also turns
off the automatic `role` handling; the [default session flow
reference](boot.md#the-default-session-flow) lists every rule.

<a id="8-release-the-stack-on-scene-exit"></a>

## 9. Let the standard stack clean up

The generated stack cleans up automatically when its script instance is
finished, including script removal or replacement. No `_exit_tree` boilerplate
is needed. Reparenting preserves the stack and does not rerun `_ready`.

Use `hello_net_detach(self)` for an explicit reset before attaching again.
Game-owned resources belong in `hello_net_finalize(self)`; it runs before the
standard Kit cleanup. See [ownership and teardown](boot.md).

## Test with latency and packet loss

`Options.env` enables the built-in link simulator:

```sh
HELLO_LATENCY=120 HELLO_JITTER=20 HELLO_LOSS=5 \
  $GODOT --path examples/hello_net -- --role=join
```

The values are one-way latency in milliseconds, jitter in milliseconds, and
loss as a percentage (decimals allowed: `HELLO_LOSS=0.5`). A Replay game reads
the same settings in the same units. From the editor, add the same settings to one
instance's Launch Arguments: `-- --role=join --latency=120 --jitter=20 --loss=5`.
Under latency, the local square should still respond immediately while the
remote square follows on its interpolation timeline.

The example's automated test launches real headless processes, verifies the
replicated state through generated probes, and joins by address and by join
code:

```sh
bash examples/hello_net/run.sh
```

See [Integration-test your game](testing.md) before adapting that harness.

## Next steps

- Read [kit/net](net.md) to add a host-validated `@(gd_command)` action or a
  replicated-field edge handler.
- Read [kit/session](session.md) for reconnect behavior, ownership transfer,
  late joins, moderation, backup hosts, and app messages.
- Use [`play.Puppet`](play.md#owner-simulated-physics-with-playpuppet)
  for a shared Godot `RigidBody2D` or `RigidBody3D` in the co-op model.
- Continue to [Server authority and client prediction](quickstart-sim.md) for
  `gd:"predict"`, fixed ticks, input validation, and reconciliation.
- Use [Build a multiplayer game](build-a-game-in-a-day.md) for a broader tour of
  chat, interaction, items, combat, AI, saves, and Steam.
