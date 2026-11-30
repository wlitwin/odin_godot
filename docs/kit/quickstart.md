# Hello, multiplayer with session replication

This guide builds `examples/hello_net`: two Godot windows, one player-controlled
square per window, with both squares visible to both players. It introduces the
default Kit stack:

- a host-authoritative session and roster;
- generated entity spawning and lookup;
- owner-streamed movement with interpolation on remote peers;
- reliable replicated fields for shared state; and
- the stock lobby, chat, transport, and reconnect flow.

The guide uses focused excerpts. The complete, buildable sources are
[`hello.odin`](https://github.com/wlitwin/odin_godot/blob/main/examples/hello_net/scripts/hello.odin),
[`actors/player.odin`](https://github.com/wlitwin/odin_godot/blob/main/examples/hello_net/scripts/actors/player.odin), and
[`player_hooks.odin`](https://github.com/wlitwin/odin_godot/blob/main/examples/hello_net/scripts/player_hooks.odin).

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
copy its own command-line arguments. The example reads its role from a
`--role` argument, so one copy hosts and the other joins:

1. Choose **Debug > Customize Run Instances...**.
2. Check **Enable Multiple Instances** and set the instance count beside it
   to `2`.
3. The list below has one row per instance. Set the first row's **Launch
   Arguments** to `-- --role=host` and the second row's to `-- --role=join`.
4. Close the dialog and press **Run Project**.

The editor appends each instance's Launch Arguments to the command line it
starts the game with. The leading `--` ends Godot's own options: everything
after it reaches the game unchanged, where `gd.launch_param` and Kit's
[launch settings](boot.md#launch-settings) read it. The editor remembers the
dialog's settings for this project, so later runs only need **Run Project**.
Other settings can go on the same line, for example
`-- --role=join --name=Guest --latency=120`. The dialog splits arguments at
spaces, so values cannot contain spaces.

Arrow keys move the square owned by the focused window. A remote square is
deliberately rendered slightly behind its owner so that Kit can interpolate
between received samples.

### Run two instances from a terminal

Alternatively, let the editor finish its initial import, then close it. This
lets a fresh project discover the extension and assets. Then start two game
processes:

```sh
$GODOT --path examples/hello_net &
$GODOT --path examples/hello_net
```

Select **Host** in the first window and **Join** in the second, or pass the
role on the command line as the editor does:
`$GODOT --path examples/hello_net -- --role=host`.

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
	x, y:   f32 `gd:"owner,wire=f16"`, // float owner streams interpolate by default
	pid:    u8 `gd:"replicate"`,
}
```

| Field | Meaning |
| --- | --- |
| `net_id` | Stable entity identifier assigned by the session. Generated entity helpers require this field. |
| `x`, `y` | The entity owner writes these values. Other peers receive the stream and interpolate it. `wire=f16` reduces their encoded size. |
| `pid` | The host writes this value and sends changes reliably on the delta lane. |

The script renders the current presentation values each frame. The same proc
runs for local and remote entities:

```odin
player_process :: proc(self: ^Player, delta: f64) {
	_ = delta
	gd.node2d_set_position(cast(gd.Node2d)self.owner, {self.x, self.y})
}
```

For the owning player, `x` and `y` are the values just written by local input.
For every other player, Kit has already replaced them with interpolated
presentation values before `_process` reads them.

## 2. Register the entity scene

The game script owns the session components and exports the scene used to create
players:

```odin
import actors "actors"

HelloNet :: struct {
	owner: gd.Node2d,
	ses:   ksess.Session,
	comms: kcomms.Comms,
	boot:  kboot.Boot,

	player_scene: ^gd.Resource `gd:"entity=actors.Player:1"`,
}
```

The `entity=actors.Player:1` tag associates wire type `1` with the imported `Player` and generates:

- `hello_net_entities`, which installs the entity factory;
- `player_spawn`, `player_of`, `player_owned_by`, and `player_mine`;
- typed `player_ref` handles and `player_all` iteration over live players;
- optional typed spawn, birth, and free hooks; and
- scalar probes used by the integration-test harness.

Assign `player.tscn` to `player_scene` in the Inspector. Entity type numbers are
part of the wire protocol, so keep them stable once compatible builds may meet.

## 3. Attach the standard stack

Set up Kit from the game's `_ready` proc:

```odin
hello_net_ready :: proc(self: ^HelloNet) {
	if !hello_net_attach(
		self,
		kboot.Options{
			title = "HELLO, MULTIPLAYER",
			status = "Host a room, or join one at localhost",
			legend = "Arrows move · Enter chat",
			env = "HELLO",
			min_players = 1,
		},
		kboot.network_profile(.Friends_Coop),
	) {return}
}
```

Because the struct has one direct `Boot`, `Session`, and `Comms`, scriptgen
creates this game-network facade automatically. `hello_net_attach` creates
the stock UI, initializes the Godot transport adapter, wires session and chat,
installs `hello_net_entities`, and connects the standard signal methods.
`Options.env = "HELLO"` also defines the prefix for launch settings such as
`HELLO_PORT`, `HELLO_NAME`, `HELLO_TOKEN`, and the link simulator variables used
later in this guide; each is also accepted on the command line as `--port`,
`--name`, `--token`, and so on (see [Launch settings](boot.md#launch-settings)). `.Friends_Coop` states the trust model: players may author
their owner-streamed movement, while the host owns reliable shared state and
validates commands. Omitting the third argument selects the same profile, but
naming it makes the game's intent visible.

The individual `boot_attach` and `hello_net_entities` calls remain available
for a custom shell, but the common path does not need to order them by hand.
Read [Network profiles](profiles.md) before promoting fast state to a
server-authoritative simulation or deploying a dedicated authority.

## 4. Host, join, and start

The stock lobby calls these `@(gd_method)` procedures. Authority-specific
lifecycle work remains explicit: only the host creates the initial entities and
starts replication.

```odin
@(gd_method)
hello_net_on_host :: proc(self: ^HelloNet) {
	if kboot.boot_phase(&self.boot) != .Menu {return}
	if !kboot.boot_host(
		&self.boot,
		kboot.boot_port(&self.boot, 4242),
		kboot.boot_name(&self.boot, "player"),
	) {return}
	hello_net_on_start(self)
}

@(gd_method)
hello_net_on_join :: proc(self: ^HelloNet) {
	if kboot.boot_phase(&self.boot) != .Menu {return}
	kboot.boot_join(
		&self.boot,
		"127.0.0.1",
		kboot.boot_port(&self.boot, 4242),
		kboot.boot_token(&self.boot),
		kboot.boot_name(&self.boot, "player"),
	)
}

@(gd_method)
hello_net_on_start :: proc(self: ^HelloNet) {
	if !self.ses.is_host || kboot.boot_phase(&self.boot) == .Playing {return}
	for _, player in self.ses.players {
		if player.connected {spawn_player(self, player.id)}
	}
	ksess.session_start_replicating(&self.ses)
}
```

The full example also supports relay-backed join codes. Address-based hosting is
enough for the first run; see [Native ENet join codes](netgd.md#native-enet-join-codes)
when you need the relay flow.

## 5. Spawn one player entity per seat

Spawning has two stages: create and initialize the entity locally, then send its
spawn record.

```odin
spawn_player :: proc(self: ^HelloNet, pid: knet.Player_Id) {
	if _, exists := player_owned_by(&self.boot, pid); exists {return}
	p, id := player_spawn(&self.boot, owner = pid)
	p.pid = u8(pid)
	p.x = 120 + f32(u64(pid) % 8) * 56
	p.y = 180
	kboot.boot_spawn_send(&self.boot, id)
}
```

`player_spawn` uses the generated factory and returns a typed pointer.
`boot_spawn_send` serializes the initialized fields. Call it only after all
spawn-time values have been assigned.

Finish this transaction in the same frame, before pumping the session. If initialization cannot finish,
call `kboot.boot_spawn_cancel(&self.boot, id)` before returning. Cancellation
releases the draft locally without announcing an entity or firing its born
hook. It cannot cancel an already announced authoritative entity; use
`player_despawn` for that. The explicit pair also lets a game configure values
from several sources before committing them together. World catch-up and save
snapshots omit unfinished drafts; their initial ownership and blob data travel
with the committed spawn.

When a player joins after the game has started, an authority-only generated
event half creates that player's entity:

```odin
@(gd_half)
hello_net_player_joined_then :: proc(
	self: ^HelloNet,
	id: knet.Player_Id,
	rejoin: bool,
) {
	if kboot.boot_phase(&self.boot) == .Playing && !rejoin {
		spawn_player(self, id)
	}
}
```

The `_then` suffix is significant: script generation routes this consequence on
the authority. The proc still contains the game-specific decision about whether
this event needs a new entity.

## 6. Present an initialized entity

`player_born` receives the typed player after its spawn fields have been applied,
on both the host and clients. Place and color the node here so its first
rendered frame already shows the right player:

Put this callback in `scripts/player_hooks.odin`, beside the game, and import
`actors "actors"`. The reusable entity package then needs no import of its game.

```odin
@(gd_half)
player_born :: proc(
	game: ^HelloNet,
	self: ^actors.Player,
	id: knet.Net_Id,
	owner: knet.Player_Id,
) {
	_ = id
	_ = owner
	hues := [4]gd.Color{
		{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1},
		{0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1},
	}
	gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
	gd.node2d_set_position(cast(gd.Node2d)self.owner, {self.x, self.y})
	gd.set_bool(cast(gd.Object)game.boot.ui.root, "visible", false)
}
```

On the host, this hook runs inside `boot_spawn_send`, before it returns. On a
client, it runs when the received spawn is dispatched. Godot `_ready` and the
optional `player_spawned` hook run earlier, while the node still has its scene
defaults; reserve them for work that does not depend on initialized spawn fields.

Kit already tracks ownership and live entities. Use `player_mine(&self.boot)`
to find the local player's body instead of maintaining a `me` pointer and
spawn/free bookkeeping. Use `player_owned_by` for another seat, `player_of` for
an ID or typed reference, and `player_all` to iterate players.

## 7. Pump the session and move the local player

The generated network pump must run once per active frame. It advances the
transport, session, replication clocks, chat, and any attached simulation lane,
then forwards declared session events to their typed halves.

```odin
hello_net_process :: proc(self: ^HelloNet, delta: f64) {
	was := kboot.boot_phase(&self.boot)
	if was == .Menu {return}

	_ = hello_net_frame(self, delta, knet.now_s())
	if player, ok := player_mine(&self.boot); ok {
		dx, dy: f32
		if gd.is_action_pressed("ui_right") {dx += 1}
		if gd.is_action_pressed("ui_left")  {dx -= 1}
		if gd.is_action_pressed("ui_down")  {dy += 1}
		if gd.is_action_pressed("ui_up")    {dy -= 1}
		player.x = clamp(player.x + dx * 160 * f32(delta), 8, 632)
		player.y = clamp(player.y + dy * 160 * f32(delta), 8, 352)
	}
	if was != .Playing && kboot.boot_phase(&self.boot) == .Playing {
		gd.print_str("HELLO_STARTED")
	}
}
```

`boot_phase` is derived from session state. Read it before and after the pump
when you need the frame on which a phase changes; do not maintain a second
`started` flag for the same state.

`hello_net_frame` returns a `kboot.Net_Frame` when you need comms markers or
the co-op fixed-step count. Use the lower-level `boot_pump` plus
`hello_net_events` only when event dispatch must occur at a custom point in the
frame.

This movement model is intentionally owner-authoritative: a client writes its
own position directly. It is appropriate for cooperative play among invited
peers, but the host cannot use these coordinates as cheat-resistant truth. Use
the [simulation quickstart](quickstart-sim.md) when the authority must derive
movement from validated inputs.

<a id="8-release-the-stack-on-scene-exit"></a>

## 8. Let the standard stack clean up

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
  $GODOT --path examples/hello_net
```

The values are one-way latency in milliseconds, jitter in milliseconds, and
loss as a percentage. From the editor, add the same settings to one
instance's Launch Arguments: `-- --role=join --latency=120 --jitter=20 --loss=5`.
Under latency, the local square should still respond immediately while the
remote square follows on its interpolation timeline.

The example's automated test launches real headless processes, verifies the
replicated state, and exercises join codes:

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
