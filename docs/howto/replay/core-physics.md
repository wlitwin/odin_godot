<!-- howto: core=examples/replay_box3d_hello -->
# The Replay physics core: bodies that roll, push and fall

In [the Replay core](core.md) the rules move everything with their own
arithmetic, and [a ball that rolls and bounces](ball.md) goes as far as that
is pleasant. This project hands motion to Box3D, a rigid-body physics engine:
two balls, one for each player, and a crate on a floor. Roll into the crate
and it slides; roll off the floor and you fall.

Replay keeps the physics engine's whole state together with the game's own
values. A window can then step ahead on its own input, go back when the host
disagrees and step again, exactly as the starter does with its `World`.

It is `examples/replay_box3d_hello` in the repository, listed here in full.
The arrow keys roll your ball and Space jumps.

## Get it and run it

In a checkout of the repository, inside `nix develop`:

```sh
bash examples/replay_box3d_hello/play.sh
```

The script copies the Box3D addon into the project, builds the Box3D library
the first time (about 15 seconds), builds the game and starts it as a host.
Once that window is open, a second player joins from another terminal:

```sh
"$GODOT" --path examples/replay_box3d_hello -- --role=join
```

`play.sh --editor` opens the project in the editor instead. The role, port,
address and link settings work as on
[the roles page](roles.md), with the prefix `HELLO_PHYSICS`.

For a project of your own, set up Box3D as the
[Box3D tutorial](../../box3d/quickstart.md) does: both addon folders
(`addons/odin_godot` and `addons/box3d_authoring`), the **Box3D Authoring**
plugin enabled, and the Box3D library built once
([Build and export](../../box3d/building.md)). Then add the four files below
and five input actions: `move_left`, `move_right`, `move_up`, `move_down`
and `jump`.

## What changes from the Replay core

| In the Replay core | Here | Why |
| --- | --- | --- |
| Positions are fields of `World` | Positions live in the physics engine; `World` holds a key for each body | The engine also keeps speeds, contacts and what rests on what, and all of it must go back and forward together. |
| `step` adds to a position | `step` pushes a body, then calls `physics.step` | The engine works out where everything ends up. |
| `rgd.session_open` | `physicsgd.authored_open` | It reads the bodies from the scene, builds them in the engine and opens the session around them. |
| The script draws from `World` values | The script asks where each body is at the newest tick | A body's place is the engine's to say. |
| `model()` is generated | `model()` sets `complete_state` on the generated table | It tells Replay that the state includes a physics world. |
| Nothing to ship besides the game | The Box3D library ships with the game | Every player needs the same build of it. |

The game package is still a Replay model package: `Control`, `Action`,
`Event`, `World`, `step` and `action` mean what they mean in the starter, and
the build still generates the validators.

## The physics world

`content/world.tscn` is the physics world as the editor shows it. The root
has the addon's world script, and each child with the body script is one
body. A body's shape comes from a shape resource; its **Visual** child is
only what you see.

| To do this | In the editor |
| --- | --- |
| Add a body | Add a `Box3DBody3D` node under **World**, set **Body Type** and add a shape resource (`Box3DBoxShape3D`, `Box3DSphereShape3D` and others) to **Shapes** |
| Make it visible | Add a `MeshInstance3D` child |
| Name it for the rules | Type the name into **Stable ID** in the body's Inspector |
| Move where it starts | Move the node |
| Change how it feels | **Density**, **Friction** and **Restitution** on the shape; **Linear Damping** and **Angular Damping** on the body |

The rules find a body by its Stable ID. This project gives each body the same
word for its node name and its Stable ID, so one table of names serves the
rules and the script.

**File `content/world.tscn`**

```ini
[gd_scene format=3]

[ext_resource type="Script" path="res://addons/box3d_authoring/world_3d.gd" id="world"]
[ext_resource type="Script" path="res://addons/box3d_authoring/body_3d.gd" id="body"]
[ext_resource type="Script" path="res://addons/box3d_authoring/shape_3d.gd" id="shape"]
[ext_resource type="Script" path="res://addons/box3d_authoring/box_shape_3d.gd" id="box"]
[ext_resource type="Script" path="res://addons/box3d_authoring/sphere_shape_3d.gd" id="sphere"]

[sub_resource type="Resource" id="floor_shape"]
script = ExtResource("box")
stable_key = "floor.shape"
half_extents = Vector3(6, 0.25, 6)

[sub_resource type="Resource" id="ball_shape"]
script = ExtResource("sphere")
stable_key = "ball.shape"
radius = 0.35

[sub_resource type="Resource" id="crate_shape"]
script = ExtResource("box")
stable_key = "crate.shape"
half_extents = Vector3(0.5, 0.5, 0.5)
density = 0.4

[sub_resource type="StandardMaterial3D" id="floor_material"]
albedo_color = Color(0.2, 0.26, 0.34, 1)

[sub_resource type="StandardMaterial3D" id="ball1_material"]
albedo_color = Color(0.25, 0.65, 1, 1)

[sub_resource type="StandardMaterial3D" id="ball2_material"]
albedo_color = Color(1, 0.4, 0.4, 1)

[sub_resource type="StandardMaterial3D" id="crate_material"]
albedo_color = Color(1, 0.6, 0.2, 1)

[sub_resource type="BoxMesh" id="floor_mesh"]
material = SubResource("floor_material")
size = Vector3(12, 0.5, 12)

[sub_resource type="SphereMesh" id="ball1_mesh"]
material = SubResource("ball1_material")
radius = 0.35
height = 0.7

[sub_resource type="SphereMesh" id="ball2_mesh"]
material = SubResource("ball2_material")
radius = 0.35
height = 0.7

[sub_resource type="BoxMesh" id="crate_mesh"]
material = SubResource("crate_material")

[node name="World" type="Node3D"]
script = ExtResource("world")
stable_key = "hello.physics"

[node name="Floor" type="Node3D" parent="."]
position = Vector3(0, -0.25, 0)
script = ExtResource("body")
stable_key = "Floor"
shapes = Array[ExtResource("shape")]([SubResource("floor_shape")])

[node name="Visual" type="MeshInstance3D" parent="Floor"]
mesh = SubResource("floor_mesh")

[node name="Ball1" type="Node3D" parent="."]
position = Vector3(-3, 0.35, 0)
script = ExtResource("body")
stable_key = "Ball1"
body_type = 2
linear_damping = 0.4
angular_damping = 0.4
shapes = Array[ExtResource("shape")]([SubResource("ball_shape")])

[node name="Visual" type="MeshInstance3D" parent="Ball1"]
mesh = SubResource("ball1_mesh")

[node name="Ball2" type="Node3D" parent="."]
position = Vector3(3, 0.35, 0)
script = ExtResource("body")
stable_key = "Ball2"
body_type = 2
linear_damping = 0.4
angular_damping = 0.4
shapes = Array[ExtResource("shape")]([SubResource("ball_shape")])

[node name="Visual" type="MeshInstance3D" parent="Ball2"]
mesh = SubResource("ball2_mesh")

[node name="Crate" type="Node3D" parent="."]
position = Vector3(0, 0.5, 0)
script = ExtResource("body")
stable_key = "Crate"
body_type = 2
linear_damping = 0.2
angular_damping = 0.2
shapes = Array[ExtResource("shape")]([SubResource("crate_shape")])

[node name="Visual" type="MeshInstance3D" parent="Crate"]
mesh = SubResource("crate_mesh")
```

## The rules

The rules never hold a position. They push bodies and ask the engine where a
body is, always through `ctx.execution`, which is the engine's state for the
tick being worked out.

| Call | What it does |
| --- | --- |
| `physics.body_impulse(ctx.execution, key, impulse)` | Pushes a body once |
| `physics.step(ctx.execution)` | Moves the whole physics world one tick; call it once in `step` |
| `physics.body_pose(ctx.execution, key)` | Where a body is and how it is turned |
| `physics.body_pose_set` and `physics.body_velocity` | Put a body somewhere and set its speed |

Each returns an error value. In `step` an error ends the tick with
`r.abort(ctx)`; in `action` it refuses the request.

**File `shared/game/game.odin`**

```odin
//gd:replay_model
package hello_physics

import b "godot:box3d"
import a "godot:box3d/authoring"
import ar "godot:box3d/authoring/runtime"
import bd "godot:box3d/diagnostics"
import r "godot:replay"
import physics "godot:replay/physics"

SEATS :: 2

// The bodies the rules move or read. Each is a node under World in
// content/world.tscn; its name there is also its Stable ID in the Inspector.
Body :: enum {
    Ball_1,
    Ball_2,
    Crate,
}

BODY_NAMES :: [Body]string {
    .Ball_1 = "Ball1",
    .Ball_2 = "Ball2",
    .Crate  = "Crate",
}

// What a player holds down: a direction on the floor.
Control :: struct {
    x, z: i8 `replay:"range=-1:1"`,
}

// What a player asks for once: a jump.
Action :: struct {
    jump: bool,
}

Event :: struct {}

// What the game remembers besides the physics world. Positions, speeds and
// contacts are not here: the solver keeps them, and Replay saves and restores
// them together with this struct. The rules reach a body through its key.
World :: struct {
    bodies:    [Body]b.Body_Key,
    starts:    [Body]b.Pose,
    connected: r.Seats,
    jumps:     [SEATS]u32,
}

PUSH :: 0.05 // the impulse of one tick of holding a direction
JUMP :: 0.8 // the impulse of a jump
BALL_RADIUS :: 0.35
FLOOR_EDGE :: -3 // a body below this height has fallen off the floor

// The world at tick 0: find each body the rules use among the ones the scene
// has, and remember where it starts.
initial :: proc(scene: ^a.Baked_Scene, built: ^ar.Built_Scene) -> (World, bool) {
    world: World

    for name, body in BODY_NAMES {
        for authored in scene.data.bodies {
            if authored.stable_key != name {
                continue
            }

            world.starts[body] = authored.definition.pose

            for mapping in built.bodies {
                if mapping.logical_id == authored.logical_id {
                    world.bodies[body] = mapping.key
                }
            }
        }

        if world.bodies[body] == 0 {
            return {}, false
        }
    }

    return world, true
}

// One tick: push each player's ball the way that player holds, let the solver
// move everything, and put back what fell off the floor.
step :: proc(world: ^World, controls: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    world.connected += joins
    world.connected -= leaves

    for seat in world.connected {
        control := controls[seat]

        if control == {} {
            continue
        }

        push := b.Vec3{f32(control.x) * PUSH, 0, f32(control.z) * PUSH}

        if physics.body_impulse(ctx.execution, world.bodies[ball_of(seat)], push) != .None {
            r.abort(ctx)
            return
        }
    }

    if physics.step(ctx.execution) != .None {
        r.abort(ctx)
        return
    }

    for key, body in world.bodies {
        pose, error := physics.body_pose(ctx.execution, key)

        if error != .None {
            r.abort(ctx)
            return
        }

        if pose.position.y > FLOOR_EDGE {
            continue
        }

        if physics.body_pose_set(ctx.execution, key, world.starts[body]) != .None ||
           physics.body_velocity(ctx.execution, key, {}, {}) != .None {
            r.abort(ctx)
            return
        }
    }
}

// A request: a ball that rests on the floor jumps. Returning false refuses it.
action :: proc(world: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if !value.jump || seat not_in world.connected {
        return false
    }

    ball := world.bodies[ball_of(seat)]
    pose, error := physics.body_pose(ctx.execution, ball)

    if error != .None || pose.position.y > BALL_RADIUS + 0.05 {
        return false
    }

    if physics.body_impulse(ctx.execution, ball, {0, JUMP, 0}) != .None {
        return false
    }

    world.jumps[seat] += 1
    return true
}

ball_of :: proc(seat: r.Seat) -> Body {
    return seat == 0 ? .Ball_1 : .Ball_2
}

// The generated callbacks, and one setting: this game's state includes a
// physics world.
model :: proc() -> Model {
    m := model_callbacks()
    m.complete_state = true
    return m
}

// What must be the same in every window for a session to form: these rules.
rules :: proc() -> bd.Digest {
    return bd.hash_bytes(#load("game.odin"))
}
```

## The script

The script opens the session, feeds it the keys every frame and moves each
body's node to where the engine has that body.

**File `scripts/hello.odin`**

```odin
//gd:extends Node3D
//gd:class HelloPhysics
package scripts

import "core:fmt"
import gd "godot:godot"
import r "godot:replay"
import rgd "godot:replay/godot"
import physicsgd "godot:replay/godot/physics"
import net "godot:replay/net"
import physics "godot:replay/physics"
import view "godot:replay/view"
import game "../shared/game"

// A Replay session that owns a physics world read from the scene.
Session :: physicsgd.Authored_Session(game.World, game.Control, game.Action, game.Event, game.SEATS)

HelloPhysics :: struct {
    owner:    gd.Node3d,
    // The Session group (Role, Port, Address), stored as session_role,
    // session_port and session_address: what pressing Play does when the
    // matching launch setting is unset.
    settings: rgd.Settings `gd:"prefix=session"`,
    world:    gd.Node3d `gd:"onready=World"`,
    status:   gd.Label `gd:"onready=Status"`,
    // The node of each body the rules name. The physics world is built from
    // these nodes once; after that the script moves them to show it.
    nodes:    [game.Body]gd.Node3d,
    session:  Session,
    ready:    bool,
    drive:    game.Control,
    manual:   bool,
}

hello_physics_ready :: proc(self: ^HelloPhysics) {
    for name, body in game.BODY_NAMES {
        self.nodes[body] = gd.get_node_as(self.world, name, gd.Node3d)
    }

    // The role, port and address: the HELLO_PHYSICS_ROLE, _PORT and _ADDRESS
    // environment variables, else `-- --role=host` and the like on the command
    // line, else the Session group in the Inspector. A session with a physics
    // world starts from its own network settings.
    options, problem := rgd.settings_options(&self.settings, "HELLO_PHYSICS", physicsgd.authored_options(.Solo))

    if problem != "" {
        fail(self, fmt.tprintf("Cannot start: %s.", problem))
        return
    }

    // HELLO_PHYSICS_LATENCY or `--latency=60`, and jitter, loss and duplicate:
    // a worse connection to try the game on.
    options = rgd.settings_link(options, "HELLO_PHYSICS")

    // Read the bodies and shapes under World, build them in the solver, and
    // open the session around that world.
    report := physicsgd.authored_open(&self.session, self.world, game.model(), game.initial, game.rules(), options)

    if report.error != .None {
        fail(self, fmt.tprintf("Cannot start: %s", net.setup_describe(&report)))
        return
    }

    self.ready = true
}

hello_physics_process :: proc(self: ^HelloPhysics, dt: f64) {
    if !self.ready {
        return
    }

    session := physicsgd.authored_session(&self.session)
    control := self.drive

    if !self.manual {
        control = {rgd.sample_axis("move_left", "move_right"), rgd.sample_axis("move_up", "move_down")}
    }

    if gd.is_action_just_pressed("jump") {
        hello_physics_jump(self)
    }

    if error := rgd.session_frame(session, dt, control); error != .None {
        fail(self, fmt.tprintf("The session reports %v.", error))
        return
    }

    // Take what the session reports for this frame: the answers to this
    // window's requests, and events once the rules emit some. This game shows
    // nothing for them, but a session waits until they are taken.
    changes: [32]view.Change(game.Net_Event)

    for rgd.session_changes(session, changes[:]) > 0 {
    }

    // The newest tick this window has, its own input included.
    frame, available := rgd.session_values(session)

    if !available {
        show(self, rgd.session_wait_message(session))
        return
    }

    // The solver's state at that tick, to read where the bodies are.
    checkpoint, error := physicsgd.authored_checkpoint(&self.session, frame.tick)

    if error != .None {
        return
    }

    defer physicsgd.authored_checkpoint_release(&self.session)

    for key, body in frame.state.bodies {
        state, state_error := physics.body_state(checkpoint, key)

        if state_error != .None {
            continue
        }

        at := state.pose.position
        turn := state.pose.rotation
        gd.node3d_set_position(self.nodes[body], {at.x, at.y, at.z})
        gd.node3d_set_quaternion(self.nodes[body], quaternion(w = turn.w, x = turn.x, y = turn.y, z = turn.z))
    }

    seat := rgd.session_seat(session)
    show(
        self,
        fmt.tprintf(
            "HELLO PHYSICS · %s · jumps %d / %d\nArrows roll your ball · Space jumps",
            seat == r.NO_SEAT ? "watching" : fmt.tprintf("player %d", r.seat_number(seat)),
            frame.state.jumps[0],
            frame.state.jumps[1],
        ),
    )
}

hello_physics_finalize :: proc(self: ^HelloPhysics) {
    self.ready = false

    if physicsgd.authored_close(&self.session) != .None {
        gd.error("HELLO_PHYSICS_ERROR the session could not close")
    }
}

show :: proc(self: ^HelloPhysics, text: string) {
    gd.set_text(self.status, text)
}

// Show a problem and write it to the log, where a test finds it.
fail :: proc(self: ^HelloPhysics, text: string) {
    show(self, text)
    gd.print(fmt.tprintf("HELLO_PHYSICS_ERROR %s", text))
}

// Ask to jump. A key, a button or a test calls this; the rule in shared/game
// decides.
@(gd_method)
hello_physics_jump :: proc(self: ^HelloPhysics) {
    if self.ready {
        rgd.session_issue(physicsgd.authored_session(&self.session), game.Action{jump = true})
    }
}

// Drive the local ball from a test or a touch control in place of the keys.
@(gd_method)
hello_physics_move :: proc(self: ^HelloPhysics, x, z: gd.Int) {
    self.manual = true
    self.drive = {i8(clamp(x, -1, 1)), i8(clamp(z, -1, 1))}
}

// Observations for automated checks: "ready" is 1 once this window has a
// world, "seat" counts players from 1 (0 for none), "tick" is the newest
// tick, "jumps1" and "jumps2" are the players' jump counts.
@(gd_method)
hello_physics_probe :: proc(self: ^HelloPhysics, key: string) -> gd.Int {
    if !self.ready {
        return key == "ready" ? 0 : -1
    }

    session := physicsgd.authored_session(&self.session)
    frame, available := rgd.session_values(session)

    switch key {
    case "ready":
        return gd.Int(available)
    case "seat":
        return gd.Int(r.seat_number(rgd.session_seat(session)))
    }

    if !available {
        return -1
    }

    switch key {
    case "tick":
        return gd.Int(frame.tick)
    case "jumps1":
        return gd.Int(frame.state.jumps[0])
    case "jumps2":
        return gd.Int(frame.state.jumps[1])
    }

    return -1
}
```

## The scene

`main.tscn` holds the script, the physics world, a camera, a light and the
status label. `session_role = 2` is **Host** in the Session group, so
pressing Play starts a host; a host with no guest plays alone.

**File `main.tscn`**

```ini
[gd_scene format=3]

[ext_resource type="Script" path="res://scripts/hello.odin" id="script"]
[ext_resource type="PackedScene" path="res://content/world.tscn" id="world"]

[sub_resource type="Environment" id="environment"]
background_mode = 1
background_color = Color(0.06, 0.07, 0.09, 1)
ambient_light_source = 2
ambient_light_color = Color(0.7, 0.8, 1, 1)
ambient_light_energy = 0.6

[node name="Hello" type="Node3D"]
script = ExtResource("script")
session_role = 2
session_port = 49490

[node name="World" parent="." instance=ExtResource("world")]

[node name="Camera" type="Camera3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 0.659, 0.753, 0, -0.753, 0.659, 0, 8, 7)

[node name="Sun" type="DirectionalLight3D" parent="."]
transform = Transform3D(0.866, 0.41, -0.287, 0, 0.574, 0.819, 0.5, -0.709, 0.497, 0, 6, 0)
shadow_enabled = true

[node name="Environment" type="WorldEnvironment" parent="."]
environment = SubResource("environment")

[node name="Status" type="Label" parent="."]
offset_left = 16.0
offset_top = 12.0
offset_right = 620.0
offset_bottom = 60.0
text = "Build the Odin scripts to play."
```

## Where to change what

| To change | Edit |
| --- | --- |
| What a body weighs, how it slides or bounces, where it starts | `content/world.tscn`, in the editor |
| What a key does to a body | `step` and `action` in `shared/game/game.odin` |
| What the game counts or remembers | `World` in `shared/game/game.odin` |
| What a player sees | `hello_physics_process` in `scripts/hello.odin`, and the **Visual** nodes |
| Who hosts and who joins | The Session group of the root node, or the launch settings |

## Things to know

- **Every window needs the same build and the same world scene.** A session
  refuses a player whose rules or bodies differ, and that window reads
  `This build does not match the host's game.` Every player also needs the
  same build of the Box3D library.
- **Keep keys, not handles.** `World` stores a `b.Body_Key` for each body.
  Anything else the engine hands out is only good for the tick it came from.
- **What the rules decide must be in `World` or in the engine.** A value kept
  in the script is not set back when a tick is worked out again.
- **The scene is read once.** `authored_open` reads the body nodes where
  they stand, and the script then moves those same nodes. A game that closes
  its session and opens another must read nodes that have not moved, for
  example by reloading the scene first.
- **Bodies are drawn at the newest tick.** The engine runs 60 ticks a second
  and the script does not blend between two of them.
- **Take the session's changes every frame.** `rgd.session_changes` hands out
  the answers to this window's requests and the game's events. A session
  stops with `Presentation` if a frame leaves them. To show something for
  them, see [effects](effects.md).
- **It costs more than the starter.** The saved state is the whole physics
  world, so a session uses more memory and more of the connection than a
  game of a few numbers. [Support](../../box3d/support.md) has the limits:
  1024 bodies in the default build.
- **This page was tested on the desktop.** A browser build of a Box3D game
  needs more setup: see [Build and export](../../box3d/building.md).

## Related

- What Box3D offers besides boxes and spheres (joints, sensors, a character
  that walks): [Box3D](../../box3d/index.md).
- Who may step the physics world, and when:
  [physics ownership](../../box3d/ownership.md).
- A whole game built this way: `examples/replay_dockyard`.
- The sample the framework's own checks run, with a pendulum, a sensor and a
  great deal of self-checking: `examples/replay_box3d_authoring`.
- Motion without a physics engine: [a ball that rolls and bounces](ball.md).
