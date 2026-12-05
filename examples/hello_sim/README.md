<a id="hello_sim--the-sim-quickstarts-living-copy"></a>

# hello_sim — server authority and client prediction

This version of `examples/hello_net` lets the server settle movement while clients
predict their own square locally. Kit's simulation lane schedules fixed ticks and
retains the history needed for correction. The conversion makes five changes, following the
[promotion checklist](../../docs/kit/sim.md#promoting-a-coop-game):

1. Retag simulated state from `owner` to `predict`.
2. Move frame-rate movement into a fixed-tick `@(gd_tick)` procedure.
3. Declare safe input ranges with `@(gd_input)`.
4. Sample device input with `@(gd_sample)`, from the same `move_*` Input Map
   actions as hello_net.
5. Attach the lane through the generated network facade.

The lobby handlers, the per-player spawn and late joins come from Kit's
[default session flow](../../docs/kit/boot.md#the-default-session-flow), as in
hello_net. See [docs/kit/quickstart-sim.md](../../docs/kit/quickstart-sim.md)
for the walkthrough.

```sh
bash build/build_scripts.sh examples/hello_sim
$GODOT --path examples/hello_sim -- --role=host &
$GODOT --path examples/hello_sim -- --role=join --latency=120
```

From the editor, **Debug > Customize Run Instances...** can start both windows
on **Run Project**: enable two instances and give them the Launch Arguments
`-- --role=host` and `-- --role=join --latency=120`.

Under the injected latency, your own square responds through local prediction.
The remote square is displayed from delayed authority history (the watched view).
`$GODOT --headless --path examples/hello_sim -- --role=serve` runs the
dedicated, avatarless authority. That role selects `.Dedicated_Competitive`
(`hello_sim_ready` reads it with `kboot.settings_role` before attaching); the
other roles use the profile chosen in the Inspector's **Session** group,
Listen-server action, with the same simulation code. The group also holds the
lobby text and **Min Players**; `hello.tscn` stores their values.
`--role=solo` plays alone with no network, and `--role=watch` joins as a
spectator who sees the game but has no square.
`bash examples/hello_sim/run.sh` checks these headless through generated
read-only probes: a host with a guest, a dedicated server with two players and
a spectator, and a solo game. In both networked acts the windows that joined
quit first and the host or server plays on after them, so an engine error
caused by a departing player fails the check.

The entity lives in `scripts/actors/`. Its avatar and birth procedures take the
game as their first parameter, so they stay in `scripts/hello.odin`, beside the
game. This package split needs no extra build configuration.

The game also demonstrates [scene variants](../../docs/kit/boot.md#scene-variants):
`player_variant` gives even-numbered players `player_diamond.tscn`. Both scenes
share the same Player script, wire type, movement and callbacks. The host/guest
test verifies that both screens instantiate one of each scene.
