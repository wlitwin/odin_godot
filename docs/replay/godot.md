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

<a id="run-two-roles"></a>

## 2. Run two roles

Close the solo game. The starter reads its role from a `--role` argument, so
the editor can start a host and a joining player together:

1. Open the project in the editor (`"$GODOT" --editor --path .`).
2. Choose **Debug > Customize Run Instances...**.
3. Check **Enable Multiple Instances** and set the instance count beside it
   to `2`.
4. The list below has one row per instance. Set the first row's **Launch
   Arguments** to `-- --role=host` and the second row's to `-- --role=join`.
5. Close the dialog and press **Run Project**.

The editor appends each instance's Launch Arguments to the command line it
starts the game with. The leading `--` ends Godot's own options: everything
after it reaches the game unchanged, where `gd.launch_param` reads it. The
editor remembers the dialog's settings for this project, so later runs only
need **Run Project**. For an optional spectator, set the instance count to `3`
and the third row's Launch Arguments to `-- --role=watch`. Other settings
from the table below go on the same line; to use another port, give every row
the same one, for example `-- --role=host --port=49481` and
`-- --role=join --port=49481`. The dialog splits arguments at spaces, so
values cannot contain spaces.

Arrow keys and Space act in the focused window. Both windows should show the
same players and bag counts after a pickup.

Alternatively, start each role from its own terminal in the game directory with
`GODOT` set, passing the same arguments after `--`:

```sh
"$GODOT" --path . -- --role=host
```

```sh
"$GODOT" --path . -- --role=join
```

Each setting can also come from an environment variable, which takes precedence
over the argument, for example `REPLAY_STARTER_ROLE=host "$GODOT" --path .`.
When neither is set, the starter uses the **Session** group of the root
`ReplayStarter` node, which you edit in the Inspector and which is saved in
`main.tscn` as `session_role`, `session_port` and `session_address`, the
property names a Kit game's [Session group](../libraries/launch.md#the-session-group)
uses:

| Environment variable | Argument | Inspector (Session group) | Initial value | Purpose |
| --- | --- | --- | --- | --- |
| `REPLAY_STARTER_ROLE` | `--role` | **Role** | Solo | `solo` (play alone), `host` (play and accept players), `join` (connect as a player), `watch` (connect as a spectator) or `serve` (a dedicated authority with no local player) |
| `REPLAY_STARTER_PORT` | `--port` | **Port** | `49480` | Native ENet port |
| `REPLAY_STARTER_ADDRESS` | `--address` | **Address** | `127.0.0.1` | Client destination |

The Inspector values decide what **Run Project** does without Launch
Arguments: set **Role** to Host and pressing Play hosts. A launch setting
wins over the Inspector, so the two-instance run above still gives each
window its own role.

An unknown role or a port that is not a number from 1 to 65535 stops the
starter before it opens a Session; the status label and Output name the
rejected value and where it came from. If the client waits, check that the host is running, both
processes use the same build and port, and the port is available. These are
direct local connections; Internet deployment needs its own reachability and
admission configuration.

## 3. Find the responsibilities

| File in your project | Responsibility |
| --- | --- |
| `shared/game/game.odin` | World, initial state, controls, actions, occurrences, step rules, field rules and invariant hooks |
| `shared/game/replay_model.gen.odin` | Generated by the build: validators, held input, content identity and the `model()` table |
| `scripts/starter.odin` | Session lifecycle, input, actions and typed Godot display signals |
| `presentation.gd` | Player nodes, coin visibility and HUD text in the authored Godot scene |
| `scripts/effects.odin` | Typed pickup visual/audio routes, event identity, and checked presentation updates |
| `scripts/pickup_def.odin`, `data/pickup.tres` | Typed authoring Resource and shared checked extraction |
| `scripts/level.odin` | Checked extraction of what the scene authors: the pickup rules and the coin's place, read from the Coin node |
| `entities/pickup.tscn`, `dev/pickup_preview.tscn` | Authored entity and isolated preview |
| `effects/pickup.tscn`, `effects/pickup.wav` | Inspector-assigned flash scene and pickup sound. The flash’s GDScript paints its child. |
| `main.tscn` | Nodes that display the players, coin, and status. The Coin node's position is where the game puts the coin |

The scripts import two framework packages: `r "godot:replay"` for the model's
values, such as seats and frames, and `rgd "godot:replay/godot"` for
everything that touches Godot: the Session, the effect and sound routes, the
checked extraction with its `rgd.Report`, and the Input Map samplers. Other
Replay packages, such as `view` or `net`, are imported under their own names
when a game uses them directly.

Seats count from 0. `step` receives the seats that joined and left as `r.Seats`
sets and `action` receives the acting `r.Seat`, always one of the game's seats,
so both index per-seat arrays directly. The World keeps connected players in an
`r.Seats` set, and the pickup's event source is `r.seat_source(seat)`. The
status label counts players from 1, as people do, with `r.seat_number`; [World
and history](architecture.md#seats) describes the seat types.

Each Replay generic the game uses is named once. The generated
`shared/game/replay_model.gen.odin` declares
`Model :: net.Model(World, Control, Action, Event, SEATS)` and
`Net_Event :: net.Net_Event(Event)` beside the types they combine. Headless
tools and tests import that package without Godot, so the Godot-facing
`Session :: rgd.Session(game.World, game.Control, game.Action, game.Event, game.SEATS)`
lives in `scripts/starter.odin`. Fields and procedures then say `Session`,
`game.Model` or `game.Net_Event`.

In `replay_starter_ready`, the script first reads what the scene authors with
`starter_content` (`scripts/level.odin`): the pickup rules from the coin's
`PickupDef` Resource and the coin's x from the Coin node; see
[Read the level from the scene](#read-the-level-from-the-scene). It reads the
role, port and address with one call, `rgd.settings_options(&self.settings, "REPLAY_STARTER")`, which
starts from `rgd.SESSION_OPTIONS`, takes each launch setting that is set and
falls back to the Session group's `settings` field (an `rgd.Settings` tagged
`` `gd:"prefix=session"` ``; see [godot:launch](../libraries/launch.md)). The next
call, `rgd.settings_link(options, "REPLAY_STARTER")`, adds the link settings
(`--latency`, `--jitter`, `--loss` and `--duplicate`) for trying the game on
a bad connection. It then
sets content identity and calls `rgd.session_open`. Treat a rejected setting or a failed open as a setup error;
do not enter the frame loop.

The starter shows the specific setup problem in its status label and Output.
For your own adapter:

```odin
if error := rgd.session_open(&self.session, initial, model, options); error != .None {
    gd.print(rgd.session_setup_message(&self.session))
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

A WebRTC session (`options.backend = .Rtc`) hears from its signaling server
only after `session_open` returns. When the server refuses the room,
`session_frame` records the refusal in the same report and the client's phase
becomes `.Disconnected`: `session_setup_message` then reads
`options.rtc.room: no room has that code (Transport)` or
`options.rtc.room: the room is full (Transport)`, and `net.setup_message` on
the report gives the words alone, for a lobby to show a player. The transport's
own value is `rgd.session_rtc(&session).error`, `.No_Room` or `.Full`.

`net.config_check` and `rgd.session_options_check` check configuration without
opening a connection. `net.model_check` checks required callbacks and policy
declarations without invoking gameplay. Initialization additionally checks
schemas, ownership, and the authority's initial state/neutral input.

In `_process` the root reads the arrow keys with `rgd.sample_axis("move_left", "move_right")` (-1, 0 or 1 from two Input Map actions) and Space with `gd.is_action_just_pressed("take")`, submits actions and advances the Session. It calls `rgd.presentation_frame` to deliver changes to the visual and sound routes. Each player node takes its position from one observed render sample with `rgd.sample_value`, which blends a seat's position between the sample's two frames while the seat is connected at both; see [Draw the selected frame](presentation.md#draw-the-selected-frame). The coin and both bags come from one `rgd.present_values` call on the prediction clock. Receive-only observers use observed state. At finalization the script closes the Session and destroys its effects.

The three actions are declared in **Project > Project Settings > Input Map**,
which the editor saves in the `[input]` section of `project.godot`: `move_left`
and `move_right` hold the arrow keys, the D-pad and the left stick, and `take`
holds Space and Enter. Rebind a control there; the script reads only the
action names.

<a id="generated-model"></a>

## 4. Let the build write the validators

The first line of `shared/game/game.odin`, `//gd:replay_model`, marks the
package that holds the game's model. Within it, the names `World`, `Control`,
`Action`, `Event`, `SEATS`, `step` and `action` are the model. Every script
build writes `replay_model.gen.odin` into the package from those declarations;
the file imports only engine-free `godot:replay` packages, so headless tools
can still use the package. Rules are declared on the fields:

```odin
World :: struct {
    positions: [SEATS]i32 `replay:"range=40:600"`,
    connected: r.Seats,
    coins:     u8 `replay:"range=0:1"`,
    bags:      [SEATS]u8 `replay:"range=0:1"`,
    pickup:    Pickup_Rules `replay:"content"`,
    level:     Level `replay:"content"`,
}

Control :: struct {
    move: i8 `replay:"range=-1:1"`,
}
```

The generated `control_valid`, `action_valid` and `state_valid` check:

- `replay:"range=min:max"` on an integer or float field, or on every element
  of a fixed array of them, inclusive. A bound is a number or the name of a
  package constant whose value is a number, and a name may be negated, as in
  `replay:"range=-MAX_SPEED:MAX_SPEED"`. A float outside the range or NaN is
  refused.
- every enum field holds a declared member;
- every `r.Seats` field holds no seat at or above `SEATS`, and every `r.Seat`
  field is `r.NO_SEAT` or below `SEATS`;
- every `r.Pool` field is consistent (`r.pool_valid`), and the fields of its
  live values follow these same rules;
- nested structs and fixed arrays are walked, including types from other
  packages; `bool` fields need nothing.

A union, pointer, slice or other type the generator cannot check fails the
build unless its field is tagged `replay:"unchecked"`. A field tagged
`replay:"authority"`, which clients never receive, is not checked either.

A rule that one field cannot state goes in an optional hook with a fixed name:
`world_invariant :: proc(w: World) -> bool`,
`control_invariant :: proc(c: Control) -> bool` or
`action_invariant :: proc(a: Action) -> bool`. The matching validator returns
the hook's result after the field checks. A game with several such rules calls
its own helpers from the one hook. The starter's World hook counts the coin:

```odin
// The one coin is either on the board or in one bag.
world_invariant :: proc(w: World) -> bool {
    total := u32(w.coins)

    for bag in w.bags {
        total += u32(bag)
    }

    return total == 1
}
```

The build also generates `hold` (the last control repeats), `model()` and
`model_callbacks()`, which fill the callback table from the procedures the
package defines: `step` or `step_view`, `action`, `action_admit`,
`event_owner`, `event_policy` and `reset_player`. A package that writes any of
these names keeps its own, and the generated file's header lists it. A game
that sets a policy writes `model` from the table, as Cavecrawl's
`shared/cave/types.odin` does for its authority observation:

```odin
model :: proc() -> Model {
    m := model_callbacks()
    m.authority = {
        id    = 1,
        apply = observe_authority,
    }
    return m
}
```

`replay:"content"` on a World field makes `content(world)` a digest of that
field's value, for `options.network.content`. Peers whose designer-edited rules
or levels differ then refuse each other. Fields are encoded depth-first in declaration
order: integers, enums and bit sets little-endian at their declared width,
floats as their IEEE bits, bools as one byte. The digest's seed is derived from
the package name and the World and content layouts, so another game or a
changed layout gives a different value.

An unknown option, a tag on a type it does not apply to, a range outside the
field type's limits, a hook with another signature or a missing model name
stops the build with the file and line. The package needs no compiler flags,
so `odin test shared/game` compiles it directly; `scriptgen -replay-model
shared/game` rewrites the generated file alone.

<a id="read-the-level-from-the-scene"></a>

## 5. Read the level from the scene

Walls, pickups and spawn points are laid out in the editor, so the scene is
the only place their values are written. The shared game package cannot read
nodes: headless tools and tests import it without Godot. The script therefore
reads the level nodes into plain values before the Session opens, passes them
to `initial`, and the World keeps them in a field tagged `replay:"content"`.
The step reads the values from the World, and peers whose levels differ refuse
each other. The starter's level is the coin's place:

```odin
// shared/game/game.odin
Level :: struct {
    coin: i32 `replay:"range=40:600"`, // the coin's x
}

initial :: proc(level: Level, pickup := DEFAULT_PICKUP) -> World {
    return {positions = {220, 420}, coins = 1, pickup = pickup, level = level}
}

// scripts/level.odin, inside starter_content
ctx: rgd.Bake_Context
at := rgd.bake_point(&ctx, coin.owner, "Coin")
level.coin = rgd.bake_integer(&ctx, i32, i64(math.round(at.position.x)), 40, 600, "Coin.position.x")
```

Move the Coin in `main.tscn` and run again: `action` now accepts a pickup
where the coin stands, with no code edit.

The extraction is checked like the pickup Resource's, and it fills the same
`rgd.Report` with the path of the node it refuses. `godot:replay/godot`
reads level nodes in three ways; each returns `rgd.Level_Node` values that
carry the node's name, `position`, and a rectangle's `min` and `max`, in the
coordinates of the parent of the node passed in:

| Call | Reads | Refuses |
| --- | --- | --- |
| `rgd.bake_point(&ctx, node, path)` | One Node2D's position (a Marker2D, or a scene instance such as the Coin) | A missing node |
| `rgd.bake_points(&ctx, group, out[:], path)` | The group's Node2D children, usually Marker2D nodes, in scene-tree order; returns the count | A child that is not a Node2D, and more children than `out` holds |
| `rgd.bake_rects(&ctx, group, out[:], path)` | The group's CollisionShape2D children holding a RectangleShape2D, or StaticBody2D or Area2D children holding one such shape; returns the count | A child of another type, another shape, a rectangle turned at an angle or with no area, and more children than `out` holds |

`out` is a fixed array the size of the game's capacity, so the World's level
can be a fixed array too. `examples/replay_hello` reads its arena's walls this
way. `walls.tscn` is a StaticBody2D whose CollisionShape2D children are the
walls (the crate's Polygon2D is a child of its shape, so it moves with it), and
both of its scenes instance it as their `Walls` node:

```odin
// shared/hello/game.odin
Level :: struct {
    walls:      [MAX_WALLS]play.Aabb2,
    wall_count: u8 `replay:"range=0:MAX_WALLS"`,
}

// scripts/level.odin
hello_level :: proc(walls: gd.Node2d) -> (game.Level, rgd.Report) {
    ctx: rgd.Bake_Context
    rects: [game.MAX_WALLS]rgd.Level_Node
    count := rgd.bake_rects(&ctx, walls, rects[:], "Walls")
    level := game.Level {
        wall_count = u8(count),
    }

    for rect, i in rects[:count] {
        level.walls[i] = {rect.min, rect.max}
    }

    return level, ctx.report
}
```

A ninth wall stops the game at ready with `Walls/<name>: Walls holds more than
8 rectangles; the game reads at most 8`. Kit games read the same nodes with
`godot:authoring`'s `level_point`, `level_points` and `level_rects`, which
return an `authoring.Report`; see [Level nodes](../kit/boot.md#level-nodes).
`tests/level_data` moves the Coin, the crate and slopball's markers in copies
of their scenes and checks that each game follows.

## Change the game

Change a gameplay predicate or a field rule in `shared/game/game.odin`,
rebuild, and run both roles from the same build. Move the Coin in `main.tscn`
to move the pickup; the next run plays the new place without a rebuild. Keep
scene effects and device access in the script.
Customize the pickup flash and sound using [the presentation guide](presentation.md).

## Next

Use [Networking](networking.md) to choose prediction and transport policies.
Add [Party and Room](recovery.md) when you need invitations, rejoin, or coordinated
authority recovery. A direct Session is sufficient for this starter.

## Try a second mechanic

Use the [shared-key door exercise](https://github.com/wlitwin/odin_godot/blob/main/build/template/replay/dev/locked_door.md)
from the starter. It includes a three-peer acceptance check you can run against your own implementation. The [worked door guide](locked-door.md) shows every change to the model, controls, scene and effect filter.
