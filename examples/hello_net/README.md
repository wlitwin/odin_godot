<a id="hello_net--the-co-op-quickstarts-living-copy"></a>

# hello_net — session replication example

This small Kit game opens two windows with one colored square per player; both
screens display both players' movement. `scripts/hello.odin` declares the game,
its network stack and how each player's square is set up, and
`scripts/actors/player.odin` defines the moving player entity. Two small
scenes provide their Godot nodes; `hello.tscn` also holds the Marker2D spawn
points where squares appear. The walkthrough is
[docs/kit/quickstart.md](../../docs/kit/quickstart.md); the server-authority
promotion of this exact game is `examples/hello_sim`.

```sh
bash build/build_scripts.sh examples/hello_net
$GODOT --path examples/hello_net -- --role=host &
$GODOT --path examples/hello_net -- --role=join
```

Without `--role`, press **Host** in one window and **Join** in the other. The
arrow keys move your square: they are the `move_left`, `move_right`, `move_up`
and `move_down` actions in **Project > Project Settings > Input Map**, which also
hold the D-pad and the left stick.

Select the root `HelloNet` node of `hello.tscn` to edit the session in the
Inspector's **Session** group: the lobby's title, status line and control
hints, **Min Players** (1, so the host starts at once), the port, the signaling server,
the network profile and what pressing Play does without `--role`. The values
are saved in `hello.tscn` and the game reads them through its
`session: kboot.Settings` field. A launch setting such as `--port` or `--role`
still wins over the Inspector's value.

The `using signals: kboot.Session_Signals` field gives the same node the
session's lifecycle as Godot signals: `seated(me)`, `player_joined(id)`,
`player_left(id)`, `started()` and `phase_changed(phase)`. Connect them in the
editor's **Node** dock or from a GDScript. The lobby's actions are methods of
the node too (`on_host`, `on_join`, `on_start`, `on_chat`), so a scene can wire
its own buttons and reactions to the session without code. See
[Session signals](../../docs/kit/boot.md#session-signals).

The game writes no lobby handlers: Kit's
[default session flow](../../docs/kit/boot.md#the-default-session-flow)
hosts, joins, starts the game, spawns one square per player (including players
who join later) at the scene's spawn points, and hides the lobby during play.
`player_seated` in `hello.odin` sets each new square's seat on the host, and
`player_born` colors it on every screen. The square's `x, y` fields carry
`position`, so its node shows them with no code in `player.odin`.

From the editor, **Debug > Customize Run Instances...** can start both windows
on **Run Project**: enable two instances and give them the Launch Arguments
`-- --role=host` and `-- --role=join`. `HELLO_LATENCY=120` (or `--latency=120`)
on either window injects 120ms of network latency. With `HELLO_SIGNALING` (or
`--signaling`) set to a signaling server's URL, hosting mints a join code and the lobby
shows a code field for joining with it.

`bash examples/hello_net/run.sh` is the same scenario headless: two processes
under latency, joining by address and by join code, observed through the
generated read-only test probes (`probe_phase`, `probe_me`, `probe_room_code`,
`probe_player_count`, `probe_my_player`, `probe_player_x`), with the driver
also listening to the session signals and reading the node's `roster()`. One act joins through a Button that a
copy of `hello.tscn` connects to `on_join` and hides on `started`. Two more run
copies of this game with its network stack on a child node and in a scene
autoload that survives a scene change, the placements described in
[Where the session can live](../../docs/kit/boot.md#where-the-session-can-live).
It demonstrates how to drive a game through the integration harness and
scriptgen's probes.

The scene's Session group selects the Friends Coop profile (`.Friends_Coop`):
each entity owner—the player allowed to write that entity's owner-controlled
fields—streams their movement.
The host controls shared state and validates Kit commands, the generated requests
that change entity state.

The entity lives in `scripts/actors/`. Its avatar and birth procedures take the
game as their first parameter, so they stay in `scripts/hello.odin`, beside the
game. This package split needs no extra build configuration.
