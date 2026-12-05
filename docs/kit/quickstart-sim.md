# Server authority and client prediction

The [session-replication quickstart](quickstart.md) lets each client write its
own position. This guide moves that position to Kit’s simulation lane, which
retains fixed-tick input and state history. The authority derives movement from
validated inputs; the owning client runs the same tick code locally before the
authority replies.

The completed example is `examples/hello_sim`. Its session, lobby, entity
factory, chat, and reconnect setup follow `examples/hello_net`, including the
[default session flow](boot.md#the-default-session-flow): the game writes no
Host, Join, Start, or chat handler, players appear at the spawn points placed
in `hello.tscn`, and its `player_seated` and `player_born` procedures are the
same as hello_net's. The steps below change movement state and its input path.

## What changes

The conversion has five parts:

1. mark contested fields as predicted;
2. move their mutation to a fixed-tick proc;
3. sample and validate player input;
4. attach a `ksim.Lane`; and
5. remove the old frame-rate mutation.

## 1. Change the field's replication lane

In `Player`, replace the owner-stream tags on position:

```odin
// Session replication: the entity owner writes position.
x, y: f32 `gd:"owner,wire=f16,position"` // owner float fields interpolate by default

// Simulation lane: the authority writes position and the owner predicts it.
x, y: f32 `gd:"predict,interp,position"`
```

`interp` still controls presentation. For the local player, it smooths
reconciliation error after authoritative snapshots arrive. For remote players,
it interpolates between authoritative snapshots on the watched timeline.
`position` is unchanged: the node shows whatever the lane leaves in `x` and
`y` for the frame, the predicted and smoothed value for the local player and
the interpolated one for the others.

Fields that do not need rollback can remain on the reliable delta lane. The
example's `pid` field is unchanged:

```odin
pid: u8 `gd:"replicate"`
```

## 2. Move movement to a fixed tick

Declare the input that drives a player and the deterministic step that updates
predicted state:

```odin
@(gd_input)
Player_Input :: struct {
	move: [2]i8 `gd:"range=-1:1"`,
}

STEP :: f32(160.0 / 60.0)

@(gd_tick)
player_tick :: proc(self: ^Player, input: Player_Input) {
	self.x = clamp(self.x + f32(input.move[0]) * STEP, 8, 632)
	self.y = clamp(self.y + f32(input.move[1]) * STEP, 8, 352)
}
```

The authority runs this proc to advance accepted state. The owning client runs it for
prediction and may run it again during reconciliation. A tick proc therefore
must use predicted fields, its input, and values derived from the tick. Do not
read wall-clock time, input devices, scene-node transforms, or untracked random
state from it.

This example assumes the default 60 Hz simulation rate. If the lane's `hz`
changes, derive movement constants from the same configured rate.

## 3. Sample input

Device access belongs in one `@(gd_sample)` proc on the game script:

```odin
import actors "actors"

@(gd_sample)
hello_sample :: proc(self: ^HelloSim, tick: u64, input: ^actors.Player_Input) {
	_ = tick
	input^ = {}
	if gd.is_action_pressed("move_right") {input.move[0] += 1}
	if gd.is_action_pressed("move_left")  {input.move[0] -= 1}
	if gd.is_action_pressed("move_down")  {input.move[1] += 1}
	if gd.is_action_pressed("move_up")    {input.move[1] -= 1}
}
```

The four actions are hello_net's, declared the same way in hello_sim's
**Project > Project Settings > Input Map**; see
[Declare the controls in the Input Map](quickstart.md#declare-the-controls-in-the-input-map).

`@(gd_input)` turns the struct's field tags into the validator. Kit clamps the
axis after local sampling and applies the same sanitizer to every received input
before changing the authority's de-jitter buffer. The tick therefore sees the
same legal values on both sides.

Available rules are `range=min:max`, `finite`, `unit` (a `[2]..[4]f32/f64`
vector whose magnitude is clamped to one), `enum`, and `mask=bits`. Rules are
part of the generated network fingerprint, so peers with different input
languages refuse the join instead of disagreeing during play.

For a predicate involving several fields or game state, keep the generated
rules and add `@(gd_sample = "validate")` plus
`<sample>_validate(self, input) -> bool`. The generated sanitizer runs first;
returning `false` then rejects the complete multi-class packet. Use
`validate=my_validator` to name the hook explicitly.

## 4. Attach the simulation lane

Add a lane beside the existing session components:

```odin
HelloSim :: struct {
	owner:   gd.Node2d,
	ses:     ksess.Session,
	comms:   kcomms.Comms,
	boot:    kboot.Boot,
	lane:    ksim.Lane,
	session: kboot.Settings,

	player_scene: gd.Packed_Scene `gd:"entity=actors.Player:1,avatar"`,
	spawns:       gd.Node2d `gd:"onready=Spawns,spawn_points"`,
}
```

These fields let script generation identify the session, Boot, and simulation
lane. `session` is the Inspector's **Session** group, as in hello_net. Select
the root node of `hello.tscn` and set **Profile** to *Listen-server action*:
the server simulates movement from the inputs players send, and the host is a
player. The example's scene also sets **Title** to `HELLO, SERVER AUTHORITY`
and **Min Players** to 1. With the declarations in place, call the generated
attach procedure from `_ready` to install the entity factory and initialize the
lane through Boot:

```odin
if !hello_sim_net_attach(self, kboot.Options{env = "HELLO"}) {
	return
}
```

Under that call, `hello_sim_lane_init` is generated from the `@(gd_tick)` and
`@(gd_sample)` declarations. It registers the input type, validator, tick
wrappers, entity descriptors, and optional world passes. `boot_lane` makes the network
pump drive simulation and presentation each frame.

The optional third argument configures the session and lane together. A
`Network_Config` passed there replaces the scene's **Profile** and
**Tick Rate**. To tune a profile, change fields on the value returned by
`network_profile`:

```odin
if !hello_sim_net_attach(
	self,
	kboot.Options{/* ... */},
	config,
) {return}
```

Prepare `config` before the attach call:

```odin
config := kboot.network_profile(.Listen_Server_Action)
config.lane.smooth_cut = 48
config.lane.rewind_max = 30
```

The generated attach validates the full pair before starting. Start with a
named profile and tune from measurements; see [Network profiles](profiles.md)
and [Simulation tuning](sim.md#tuning).

## 5. Remove frame-rate movement

Delete the code that wrote the local player's position from `_process`.
The generated network frame samples inputs, advances fixed ticks, reconciles
snapshots, writes presentation values, and forwards declared events before the
entity's generated `_process` shows them on its node:

```odin
hello_sim_process :: proc(self: ^HelloSim, delta: f64) {
	hello_sim_net_frame(self, delta, knet.now_s())
}
```

Spawning and reliable state do not require a second code path. The default
session flow spawns each player's avatar as in hello_net, and the generated
factory tracks `Player` entities on the lane because their descriptor contains
`predict` fields.

## Choose a scene per player

The complete example also shows [scene variants](boot.md#scene-variants): the
default square and a diamond share the same `actors.Player` gameplay type. A
second scene field declares the variant:

```odin
diamond_scene: gd.Packed_Scene `gd:"entity=actors.Player:1,variant=Diamond"`,
```

The default flow's avatar spawn asks `player_variant` which scene each player
gets. It runs on the authority before the avatar is created:

```odin
@(gd_hook)
player_variant :: proc(game: ^HelloSim, seat: knet.Player_Id) -> Player_Variant {
	return u64(seat) % 2 == 0 ? .Diamond : .Default
}
```

Without `player_variant`, every avatar uses the default scene.

## Run the example

Build the scripts and open the project in the editor:

```sh
bash build/build_scripts.sh examples/hello_sim
"$GODOT" --editor --path examples/hello_sim
```

Run two instances from the editor, as in the
[session-replication quickstart](quickstart.md#run-two-instances-from-the-editor):

1. Choose **Debug > Customize Run Instances...**.
2. Check **Enable Multiple Instances** and set the instance count beside it
   to `2`.
3. Set the first row's **Launch Arguments** to `-- --role=host` and the second
   row's to `-- --role=join --latency=120`.
4. Close the dialog and press **Run Project**.

The `--` ends Godot's own options and passes the rest to the game. `--role`
makes the instance host or join as the default session flow's Host and Join
buttons would, and `--latency=120` gives the joining instance 120 ms of
injected one-way latency through Kit's [launch settings](boot.md#launch-settings).

Alternatively, let the editor finish its initial import, close it, and start the
two game processes from a terminal:

```sh
$GODOT --path examples/hello_sim -- --role=host &
$GODOT --path examples/hello_sim -- --role=join --latency=120
```

Without `--role`, press **Host** in the first window and **Join** in the
second. In the joined window:

- the local square should respond immediately because it is predicted; and
- the host's square should move smoothly on the delayed watched timeline.

The automated two-process test checks both behaviors under injected latency:

```sh
bash examples/hello_sim/run.sh
```

The generated stack automatically destroys the lane before its Session when
the script instance is finished. Use `hello_sim_net_detach(self)` for an
explicit reset; use `hello_sim_finalize(self)` only for game-owned additions.
Temporary reparenting preserves the existing stack.

## Run a dedicated authority

The default session flow also has a headless server role:

```sh
$GODOT --headless --path examples/hello_sim -- --role=serve
```

`HELLO_ROLE=serve` selects the same role from the environment.

The `serve` role starts a dedicated infrastructure seat through `boot_serve`
and starts the game at once. The seat does not receive a player entity and
does not participate in host succession; players get their avatars as they
join. The example runs a stricter network profile for this role, so it reads
the role before attaching and passes that profile in code, which replaces the
scene's:

```odin
net_cfg: kboot.Network_Config

if kboot.settings_role(&self.session, ENV) == .Serve {
	net_cfg = kboot.network_profile(.Dedicated_Competitive)
}

if !hello_sim_net_attach(self, kboot.Options{env = ENV}, net_cfg) {
	return
}
```

`settings_role` answers the `role` launch setting, else the **Role** chosen in
the Inspector, so a scene whose Role is Serve also runs the dedicated profile.
`ENV` is the example's `"HELLO"` launch-setting prefix, the same value it
passes as `Options.env`. The dedicated profile also verifies that every input
class has generated value constraints or an authored validator. The example's
automated test runs this role with two players. A production server still needs
deployment, discovery, monitoring, restart, and abuse-control infrastructure;
Kit does not provide a server fleet or matchmaking service.

A listen server uses the same simulation code, but the hosting player controls
the authority process. Use it for a trust model that permits that player to judge
results. A dedicated competitive session needs separately trusted infrastructure.

## What the simulation lane does not solve

- Native ENet join codes provide discovery and limited UDP hole punching.
  They do not relay UDP through symmetric NAT. Use a reachable host or another
  configured transport, such as WebRTC with TURN or Steam, for that deployment.
- Prediction hides input latency; it does not make the authority's verdict
  instantaneous. Rejected or divergent actions still reconcile.
- Godot rigid-body physics cannot be replayed by Kit. Predicted physics must use
  query-based, tick-driven integration over data stored in the simulation.
- Public servers need an encrypted transport, semantic input validation,
  application-specific rate policy, and operational controls. See
  [Session trust and admission](session.md#trust-and-admission).

Continue with [kit/sim](sim.md) for discrete commands, predicted spawns,
contested objects, world passes, presentation events, lag compensation, and reconciliation
tuning.
