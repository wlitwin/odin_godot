# Replay starter

This starter uses a value-only World and needs no Box3D backend. The installed
addon and Odin compiler are sufficient. See the
[Session setup](https://wlitwin.github.io/odin_godot/replay/godot.html) for the
checkout workflow; native physics has its own optional backend setup.

This is a separate optional starter for the experimental `godot:replay` library.
It does not replace the addon's ordinary Hello template or the Kit framework.
Copy this directory's contents into a **new** project root containing the installed
`addons/odin_godot` folder. The project includes its scene and pure gameplay model.

You can open the copied installed starter before its first build. Its authoring
dock is included and lists its actions at once. Build through
**Project → Tools → Build Odin Scripts**, or with the packaged helpers:

```sh
SKIP_CORE=1 bash addons/odin_godot/build/build_scripts.sh .
```

On Windows, from a "x64 Native Tools Command Prompt for VS":

```powershell
powershell -ExecutionPolicy Bypass -File addons\odin_godot\build\build_scripts.ps1 `
  -Root addons\odin_godot -Project . -SkipCore
```

Open the project in Godot and run `main.tscn`. Arrows move; Space takes the center
coin when close enough. The coin and both bags belong to one World, the value
that holds mutable simulation state. A step transfers the coin atomically.
The same model runs offline or with a server. To play a host and a joining
player from the editor over native ENet on the same machine:

1. Choose **Debug > Customize Run Instances...**.
2. Check **Enable Multiple Instances** and set the instance count beside it
   to `2` (or `3` to add a spectator).
3. Set the first row's **Launch Arguments** to `-- --role=host`, the second
   row's to `-- --role=join` and an optional third row's to
   `-- --role=watch`.
4. Close the dialog and press **Run Project**.

The leading `--` ends Godot's own options and passes the rest to the game. The
editor remembers these settings, so later runs only need **Run Project**.
Alternatively, start each role from its own terminal:

```sh
godot --path . -- --role=host
godot --path . -- --role=join
godot --path . -- --role=watch
```

`godot` above is your Godot executable. Each setting is read from its
environment variable first, then from its argument, then from the **Session**
group of the root `ReplayStarter` node in the Inspector:

| Environment variable | Argument | Inspector (Session group) | Initial value |
| --- | --- | --- | --- |
| `REPLAY_STARTER_ROLE` | `--role` | **Role** | Solo (or Host, Join, Watch, Serve) |
| `REPLAY_STARTER_PORT` | `--port` | **Port** | `49480` |
| `REPLAY_STARTER_ADDRESS` | `--address` | **Address** | `127.0.0.1` |

The Inspector values are saved in `main.tscn` as `session_role`,
`session_port` and `session_address`, the names a Kit game's Session group
uses, so they decide what a plain
**Run Project** does: set **Role** to Host, for example, and pressing Play
hosts with no Launch Arguments. A launch setting still wins, which is how the
two-instance run above gives each window its own role. To use another port,
change **Port**, or give every instance the same argument, for example
`-- --role=host --port=49481` and `-- --role=join --port=49481`. The dialog
splits Launch Arguments at spaces, so values cannot contain spaces. An unknown
role or an invalid port stops the starter, and the status label and Output
name the rejected value and where it came from. `scripts/starter.odin` reads
all three with one call, `rgd.settings_options`. These commands are a local networking example, not a public
matchmaking/NAT solution. Browser exports run the default offline model;
networked browser deployment requires an RTC/Party configuration supplied by
your game.

Edit `data/pickup.tres` in the Inspector to change pickup reach. The **Replay**
dock offers **Save & Validate Pickup** and **Open Pickup Preview**. Run the
preview scene with F6; its reach guide updates when you refresh the saved
definition, and invalid edits leave the last valid preview visible. Validation
builds the scripts with the same helper as above, so it works as soon as the
editor can find the Odin compiler: on PATH, or recorded by one build from your
toolchain shell. Until then the dock shows the build's setup message. The dock
runs inside the editor with Godot's own process APIs and starts no Python and
no project-specific worker on any operating system. (On macOS and Linux the
`build_scripts.sh` helper itself uses the Python 3 that its first run found.)
Checkout-based projects install the dock through the normal build. To validate
from a terminal or CI, run
`godot --headless --path . --script res://addons/replay_authoring/run_action.gd -- --action validate`.
See `addons/odin_godot/replay/editor/README.md` for the dock's contract.

`entities/pickup.tscn` is the authored coin. Its `PickupDef` Resource is checked
by one extractor in `scripts/pickup_def.odin`, shared by preview, validation and
game startup. Where the coin stands is the Coin node's place in `main.tscn`:
move it in the editor and the game follows, with no number to change in code.
Startup (`scripts/level.odin`) copies the checked reach and the Coin's x into
World before opening Session. Edits do not change a running match; a new run
admits the new values. The content fingerprint includes the rules and the
coin's place, so peers with different ones are refused. A larger level reads a
group node's children the same way, Marker2D points with `scene.bake_points`
and CollisionShape2D rectangles with `scene.bake_rects`.

Edit `shared/game/game.odin` for simulation rules. It has no Godot objects or I/O.
Its first line, `//gd:replay_model`, lets the build write
`shared/game/replay_model.gen.odin`: the validators for received controls, actions
and states, from the `replay:"range=…"` field tags and the `world_invariant` and
`action_invariant` procedures, the content identity of the `replay:"content"` pickup rules
and level, and the `model()` table. Do not edit the generated file; rebuild after changing the model.
Seats count from 0: `step` receives the seats that joined and left as `r.Seats`
sets, and `action` receives the acting `r.Seat`, always one of the game's seats,
so it indexes per-seat arrays directly. The status label counts players from 1
with `r.seat_number`.
`scripts/starter.odin` owns Session, samples input, and emits typed display signals. The sibling
`Presentation` node uses `presentation.gd` for player transforms, coin visibility
and HUD text. The coin and both bags come from one discrete presentation group. Players use local prediction and observers use observed state. Edit node references in the Inspector.
`scripts/effects.odin` turns the pickup occurrence into a short colored flash and
a sound. The visual follows the journal and can be canceled. The sound waits for
confirmation. Both routes keep the original occurrence identity, so correction
does not play the same event twice. Assign **Pickup Flash** and **Pickup Sound** on the root in the Inspector.
**Flash Seconds** sets the effect’s lifetime.
The flash scene’s `present_pickup(seat, progress)` method paints its child
using the age supplied by Replay. Edit its exported colors, rise and scale
or replace the scene. Those visual edits take effect without recompiling Odin. Routes and the audio stream are released by the
script's `finalize` hook.
If startup fails, the status label and Output include the configuration field,
missing model callback, or schema path to fix. Read `session_setup_message` in
your own startup error handler; the underlying error enum is still returned.
See the [pickup recipe](https://wlitwin.github.io/odin_godot/replay/presentation.html)
for projection, animation, cancellation, and safe retirement of consumed IDs.

Build artifacts and generated scripts remain in your project, not in the addon.
The installed `addons/odin_godot/docs/replay.md` guide describes the model,
supported configurations and more advanced components. The project is intentionally
small; it does not claim host migration, persistence or competitive rollback merely
because those library packages are present.

Try [adding a shared-key door](dev/locked_door.md) to practice a second mechanic
with two players. The packaged exercise includes a local multiplayer acceptance check.
