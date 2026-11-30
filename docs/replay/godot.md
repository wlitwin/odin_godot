# Connect a Godot session

Use the Replay starter to run one game model offline or as a native host/client
pair. You will have a new project with a scene, device input, a pure gameplay
model, and a Session that owns simulation and networking.

Use the same compiler, Godot executable and SDK build for every peer. The [local Replay tutorial](quickstart.md) introduces frames, inputs and corrections. This page starts the same kind of rule inside a Godot game.

## 1. Copy and build the starter

**Installed addon.** Start in a fresh game directory containing `addons/odin_godot/`. Copy the template before opening the project. The copy supplies `project.godot`, the main scene, scripts and pickup assets. Use a writable project copy of the addon so Godot can create import sidecars.

```sh
cp -R addons/odin_godot/template/replay/. .
SKIP_CORE=1 bash addons/odin_godot/build/build_scripts.sh "$PWD"
```

**Source checkout.** Alternatively start at the SDK root in `nix develop`. Copy the starter into its own directory, copy the checkout manifest and build its libraries:

```sh
mkdir ../first-replay-game
cp -R build/template/replay/. ../first-replay-game/
cp examples/survivors/odin_godot.gdextension ../first-replay-game/
bash build/build_scripts.sh ../first-replay-game
cd ../first-replay-game
```

A successful build lists the compiled libraries. From the game directory, import assets and run the scene:

```sh
"$GODOT" --headless --editor --path . --import
"$GODOT" --path .
```

The default role is solo. Use the arrow keys to approach the center coin and press Space. The coin disappears and a bag gains one. This starter uses value-only gameplay. Complete native physics has its own [Box3D setup](../box3d/multiplayer.md).

## 2. Run two roles

Close the solo game. Start host and client in separate terminals, each in the game directory with `GODOT` set.

```sh
REPLAY_STARTER_ROLE=host "$GODOT" --path .
```

```sh
REPLAY_STARTER_ROLE=client "$GODOT" --path .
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

Each Replay generic the game uses is named once. `shared/game/game.odin`
declares `Model :: net.Model(World, Control, Action, Event, SEATS)` and
`Net_Event :: net.Net_Event(Event)` beside the types they combine. Headless
tools and tests import that package without Godot, so the Godot-facing
`Session :: rgd.Session(game.World, game.Control, game.Action, game.Event, game.SEATS)`
lives in `scripts/starter.odin`. Fields and procedures then say `Session`,
`game.Model` or `game.Net_Event`.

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

In `_process` the root samples controls, submits actions and advances the Session. It calls `scene.presentation_frame` to deliver changes to the visual and sound routes. The player nodes interpolate positions from an observed render bracket. The coin and both bags come from one `scene.present_values` call on the prediction clock. Receive-only observers use observed state. At finalization the script closes the Session and destroys its effects.

## Change the game

Change a gameplay predicate in `shared/game/game.odin`, rebuild, and run both
roles from the same build. Keep scene effects and device access in the script.
Customize the pickup flash and sound using [the presentation guide](presentation.md).

## Next

Use [Networking](networking.md) to choose prediction and transport policies.
Add [Party and Room](recovery.md) when you need invitations, rejoin, or coordinated
authority recovery. A direct Session is sufficient for this starter.

## Try a second mechanic

Use the [shared-key door exercise](https://github.com/wlitwin/odin_godot/blob/main/build/template/replay/dev/locked_door.md)
from the starter. It includes a three-peer acceptance check you can run against your own implementation. The [worked door guide](locked-door.md) shows every change to the model, controls, scene and effect filter.
