# Connect a Godot session

Use the Replay starter to run one game model offline or as a native host/client
pair. You will have a new project with a scene, device input, a pure gameplay
model, and a Session that owns simulation and networking.

Complete [the Replay tutorial](quickstart.md) first. The commands below run from
a repository checkout inside `nix develop`.

## 1. Copy the starter

The starter uses value-only gameplay and needs no Box3D backend. The optional
[Box3D integration](../box3d/multiplayer.md) adds its own backend setup when a
game uses complete native physics.

```sh
mkdir ../first-replay-game
cp -R build/template/replay/. ../first-replay-game/
cp examples/survivors/odin_godot.gdextension ../first-replay-game/
bash build/build_scripts.sh ../first-replay-game
"$GODOT" --editor --path ../first-replay-game
```

Wait for the initial editor import, then press **F6**. The default role is `solo`.
Arrow keys move; **Space** takes the center coin when you are close enough.
The coin disappears and the bag count changes.

The copied extension manifest connects the checkout build's core to Godot. An
installed addon already supplies its own manifest.

These instructions use a checkout. For an installed addon, copy its
`template/replay/` project and use the packaged build helpers with that addon
as `ODIN_GODOT_ROOT`. See [Distribution](../distribution.md).

## 2. Run two roles

Close the solo game. In separate terminals using the same toolchain shell:

```sh
REPLAY_STARTER_ROLE=host "$GODOT" --path ../first-replay-game
```

```sh
REPLAY_STARTER_ROLE=client "$GODOT" --path ../first-replay-game
```

Both windows should show the same players and bag counts after a pickup. An
optional third process uses `REPLAY_STARTER_ROLE=observer`.

| Setting | Default | Purpose |
| --- | --- | --- |
| `REPLAY_STARTER_ROLE` | `solo` | `solo`, `host`, `client`, or `observer` |
| `REPLAY_STARTER_PORT` | `49480` | Native ENet port |
| `REPLAY_STARTER_ADDRESS` | `127.0.0.1` | Client destination |

If the client waits, check that the host is running, both processes use the same
build and port, and the port is available. These are direct local connections;
Internet deployment needs its own reachability and admission configuration.

## 3. Find the responsibilities

| File in your project | Responsibility |
| --- | --- |
| `shared/game/game.odin` | World, initial state, controls, actions, occurrences, and step rules |
| `scripts/starter.odin` | Session lifecycle, input, actions and typed Godot display signals |
| `presentation.gd` | Player nodes, coin visibility and HUD text in the authored Godot scene |
| `scripts/effects.odin` | Typed pickup visual/audio routes, event identity, and checked presentation updates |
| `scripts/pickup_def.odin`, `data/pickup.tres` | Typed authoring Resource and shared checked extraction |
| `entities/pickup.tscn`, `dev/pickup_preview.tscn` | Authored entity and isolated preview |
| `effects/pickup.tscn`, `effects/pickup.wav` | Inspector-assigned flash scene and pickup sound. The flash’s GDScript paints its child. |
| `main.tscn` | Nodes that display the players, coin, and status |

In `replay_starter_ready`, the script copies `rgd.SESSION_OPTIONS`, chooses a
role, sets content identity, and calls `rgd.session_open`. Treat a failed open as
a setup error; do not enter the frame loop.

The starter shows the specific setup problem in its status label and Output.
For your own adapter:

```odin
if error := rgd.session_open(&self.session, initial, model, options); error != .None {
    gd.print_str(rgd.session_setup_message(&self.session))
    return
}
```

Examples include `network.max_prediction` with its permitted range,
`model.control_valid` for a missing callback, and `State.inventory.name` for an
unsupported schema field. The error enum remains available for programmatic
handling. `session_setup_report` returns a copy containing the path, message,
schema/frame cause and any pending cleanup error. It survives the cleanup
performed by a failed open; a subsequent attempt or explicit `session_close`
replaces it. Copy a report before closing if you want to retain it.

`net.config_check` and `rgd.session_options_check` check configuration without
opening a connection. `net.model_check` checks required callbacks and policy
declarations without invoking gameplay. Initialization additionally checks
schemas, ownership, and the authority's initial state/neutral input.

In `_process`, it samples controls, submits discrete actions, calls
`rgd.session_frame`, drains `rgd.session_changes`, and reads
one `rgd.session_render_sample` to position interacting nodes on a shared clock.
It uses the locally predicted bag to anticipate a reversible pickup. It forwards occurrence changes to the
pickup routes and advances the flash animation. The `finalize` hook closes the
Session and destroys the effects when the script instance is released.

## Change the game

Change a gameplay predicate in `shared/game/game.odin`, rebuild, and run both
roles from the same build. Keep scene effects and device access in the script.
Customize the pickup flash and sound using [the presentation guide](presentation.md).

## Next

Use [Networking](networking.md) to choose prediction and transport policies.
Add [Party and Room](recovery.md) when you need invitations, rejoin, or coordinated
authority recovery. A direct Session is sufficient for this starter.
