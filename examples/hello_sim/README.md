<a id="hello_sim--the-sim-quickstarts-living-copy"></a>

# hello_sim — server authority and client prediction

This version of `examples/hello_net` lets the server settle movement while clients
predict their own square locally. Kit's simulation lane schedules fixed ticks and
retains the history needed for correction. The conversion makes five changes, following the
[promotion checklist](../../docs/kit/sim.md#promoting-a-coop-game):

1. Retag simulated state from `owner` to `predict`.
2. Move frame-rate movement into a fixed-tick `@(gd_tick)` procedure.
3. Declare safe input ranges with `@(gd_input)`.
4. Sample device input with `@(gd_sample)`.
5. Attach the lane through the generated network facade.

See [docs/kit/quickstart-sim.md](../../docs/kit/quickstart-sim.md) for the walkthrough.

```sh
bash build/build_scripts.sh examples/hello_sim
$GODOT --path examples/hello_sim &                      # window 1: Host
HELLO_LATENCY=120 $GODOT --path examples/hello_sim      # window 2: Join and compare prediction
```

From the editor, **Debug > Customize Run Instances...** can start both windows
on **Run Project**: enable two instances and give them the Launch Arguments
`-- --role=host` and `-- --role=join --latency=120`.

Under the injected latency, your own square responds through local prediction.
The remote square is displayed from delayed authority history (the watched view).
`HELLO_ROLE=serve $GODOT --headless --path examples/hello_sim` runs the
dedicated, avatarless authority. The role selects
`.Dedicated_Competitive`; the normal Host path uses
`.Listen_Server_Action`, with the same simulation code. `bash
examples/hello_sim/run.sh` checks both
profiles headless through generated read-only probes.

The entity lives in `scripts/actors/`. Its game-specific birth callback stays
in `scripts/player_hooks.odin`, beside the game owner. This package split needs
no extra build configuration.

The game also demonstrates [scene variants](../../docs/kit/boot.md#scene-variants):
even-numbered seats use `player_diamond.tscn`, selected with `variant = .Diamond`.
Both scenes share the same Player script, wire type, movement and callbacks.
The host/guest test verifies that both screens instantiate one of each scene.
