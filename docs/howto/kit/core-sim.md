<!-- howto: core=examples/hello_sim -->
# The Kit simulation core: the host moves everyone

In [the Kit core](core.md) each player's window writes its own position, which
suits friends and is unsafe against cheating. In this project a player sends
only what keys are down. The host moves every square, and each window still
moves its own square at once and corrects it if the host disagrees.

It is `examples/hello_sim` in the repository: the same game as the core, with
the changes listed below. The
[simulation tutorial](../../kit/quickstart-sim.md) explains each line.

## What changes from the core

| In the core | Here | Why |
| --- | --- | --- |
| `x, y` tagged `owner` | `x, y` tagged `predict,interp` | The host's simulation writes them; a window predicts its own square and blends the others. |
| Movement in `_process`, scaled by `delta` | Movement in `player_tick`, marked `@(gd_tick)`, a fixed amount per tick | The same procedure must give the same result on the host and on the predicting window. |
| Keys read where they are used | Keys read into a `Player_Input` in a `@(gd_sample)` procedure | The input is what travels; the host applies it. |
| No lane | A `lane: ksim.Lane` field | Runs the ticks, the prediction and the correction. |

## The files

**File `scripts/actors/player.odin`**

```odin
//gd:extends Node2D
//gd:class Player
package hello_sim_entities

// hello_net's Player on the server-authority sim lane. What differs from the
// cooperative file is the promotion checklist (sim.md) in miniature:
//   step 2 — the lane: x/y are `predict,interp` instead of `owner` (the
//            server's simulation writes them, this window predicts its own,
//            and every window interpolates the others);
//   step 3 — the movement is a pure fixed-rate step, @(gd_tick):
//            (predicted fields, input) -> predicted fields;
//   step 4 — what the frame loop read off the devices is the Player_Input
//            struct (sampled and validated in hello.odin's @(gd_sample)).
// Everything else is the same as in hello_net: the player_born hook that colors
// the square, the scene, and `position`, which makes the node show x/y every
// frame.

import gd "godot:godot"
import knet "godot:kit/net"

@(gd_input)
Player_Input :: struct {
    move: [2]i8 `gd:"range=-1:1"`,
}

Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"predict,interp,position"`,
    pid:    u8 `gd:"replicate"`, // delta lane, as in hello_net
}

STEP :: f32(160.0 / 60.0) // px per tick at the lane's 60 Hz

// The simulation step. It runs on the authority to decide the real position,
// on the owning window as prediction, and again during every resimulation, so
// it must be pure: it reads the fields and the input and writes only the
// fields. Kit reconciles mispredictions and smooths the correction with no code
// here, and the node shows the smoothed result.
@(gd_tick)
player_tick :: proc(self: ^Player, input: Player_Input) {
    self.x = clamp(self.x + f32(input.move[0]) * STEP, 8, 632)
    self.y = clamp(self.y + f32(input.move[1]) * STEP, 8, 352)
}
```

**File `scripts/hello.odin`**

```odin
//gd:extends Node2D
//gd:class HelloSim
package hello_sim

// Hello, server authority: examples/hello_net moved to Kit's simulation lane,
// following the promotion checklist in docs/kit/sim.md. The server decides
// where every square is; each client still moves its own square the moment a
// key goes down (prediction), and draws the other squares slightly in the
// past, between server snapshots (interpolation).
//
// Compared with hello_net, the changes are: the `predict` tags and the
// @(gd_tick) in actors/player.odin, the @(gd_sample) below, a `lane` field,
// a choice of network profile, and a second scene for even-numbered players.
// The lobby handlers, the per-player spawn and late joins are the same
// default session flow, and the Session group in the Inspector holds the
// lobby text, the minimum player count and the profile. To run it:
//
//   bash build/build_scripts.sh examples/hello_sim
//   $GODOT --path examples/hello_sim -- --role=host &
//   $GODOT --path examples/hello_sim -- --role=join --latency=120
//
// `--role=serve` runs a dedicated authority with no square of its own:
//
//   $GODOT --headless --path examples/hello_sim -- --role=serve
//
// `--role=watch` joins as a spectator with no square, and `--role=solo` plays
// alone with no network.

import actors "actors"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import ksim "godot:kit/sim"

ENV :: "HELLO" // the launch-setting prefix: HELLO_ROLE or --role, and so on

HelloSim :: struct {
    owner:         gd.Node2d,
    ses:           ksess.Session,
    comms:         kcomms.Comms,
    boot:          kboot.Boot,
    lane:          ksim.Lane, // fixed ticks, prediction and correction
    // The Session group in the Inspector, saved in hello.tscn: the lobby
    // text, the minimum player count and the Listen-server action profile.
    session:       kboot.Settings,
    // One gameplay type, two scenes: Player is entity type 1 and each
    // player's avatar, and the Diamond variant is a second scene for it.
    player_scene:  gd.Packed_Scene `gd:"entity=actors.Player:1,avatar"`,
    diamond_scene: gd.Packed_Scene `gd:"entity=actors.Player:1,variant=Diamond"`,
    // Where squares appear: the Marker2D children of Spawns in hello.tscn.
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
}

hello_sim_ready :: proc(self: ^HelloSim) {
    // A dedicated authority (`--role=serve`, or Serve as the Inspector's
    // role) runs the stricter competitive profile. Every other role runs the
    // scene's profile, the listen-server one. The simulation code is the same
    // for both.
    net_cfg: kboot.Network_Config

    if kboot.settings_role(&self.session, ENV) == .Serve {
        net_cfg = kboot.network_profile(.Dedicated_Competitive)
    }

    if !hello_sim_net_attach(self, kboot.Options{env = ENV}, net_cfg) {
        return
    }
}

hello_sim_process :: proc(self: ^HelloSim, delta: f64) {
    // Network traffic, input sampling, simulation ticks and correction all
    // happen in here; player_tick moves the squares.
    hello_sim_net_frame(self, delta, knet.now_s())
}

// Fill this window's input for one tick from the move_* actions in the
// project's Input Map (the arrow keys). The lane sends it to the server,
// which simulates it, while this window predicts it at once. The field rules
// on Player_Input (`range=-1:1`) are enforced on both sides.
@(gd_sample)
hello_sample :: proc(self: ^HelloSim, tick: u64, input: ^actors.Player_Input) {
    input^ = {}

    if gd.is_action_pressed("move_right") {
        input.move[0] += 1
    }

    if gd.is_action_pressed("move_left") {
        input.move[0] -= 1
    }

    if gd.is_action_pressed("move_down") {
        input.move[1] += 1
    }

    if gd.is_action_pressed("move_up") {
        input.move[1] -= 1
    }
}

// Runs on the server before each player's square is created: even-numbered
// players get the diamond scene.
@(gd_hook)
player_variant :: proc(game: ^HelloSim, seat: knet.Player_Id) -> Player_Variant {
    return u64(seat) % 2 == 0 ? .Diamond : .Default
}

// Runs on the server for each new square, after it is placed at its spawn
// point and before its spawn is sent.
@(gd_hook)
player_seated :: proc(game: ^HelloSim, self: ^actors.Player, seat: knet.Player_Id) {
    self.pid = u8(seat)
}

// Runs on every window when a square arrives with its spawn values set, and
// already standing where they say.
@(gd_hook)
player_born :: proc(game: ^HelloSim, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
}
```

**File `hello.tscn`**

```ini
[gd_scene load_steps=4 format=3]

[ext_resource type="Script" path="res://scripts/hello.odin" id="1_hello"]
[ext_resource type="PackedScene" path="res://player.tscn" id="2_player"]
[ext_resource type="PackedScene" path="res://player_diamond.tscn" id="3_diamond"]

[node name="HelloNet" type="Node2D"]
script = ExtResource("1_hello")
session_title = "HELLO, SERVER AUTHORITY"
session_status = "Host a room, or join one at localhost"
session_legend = "Arrows move · Enter chat"
session_min_players = 1
session_profile = 1
player_scene = ExtResource("2_player")
diamond_scene = ExtResource("3_diamond")

[node name="Floor" type="Polygon2D" parent="."]
z_index = -10
color = Color(0.12, 0.13, 0.16, 1)
polygon = PackedVector2Array(0, 0, 640, 0, 640, 360, 0, 360)

[node name="Spawns" type="Node2D" parent="."]

[node name="Spawn1" type="Marker2D" parent="Spawns"]
position = Vector2(160, 120)

[node name="Spawn2" type="Marker2D" parent="Spawns"]
position = Vector2(480, 240)

[node name="Spawn3" type="Marker2D" parent="Spawns"]
position = Vector2(480, 120)

[node name="Spawn4" type="Marker2D" parent="Spawns"]
position = Vector2(160, 240)
```

**File `player.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/actors/player.odin" id="1_player"]

[node name="Player" type="Node2D"]
script = ExtResource("1_player")

[node name="Skin" type="Polygon2D" parent="."]
color = Color(0.8, 0.8, 0.8, 1)
polygon = PackedVector2Array(-8, -8, 8, -8, 8, 8, -8, 8)
```

**File `player_diamond.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/actors/player.odin" id="1_player"]

[node name="Player" type="Node2D"]
script = ExtResource("1_player")

[node name="Skin" type="Polygon2D" parent="."]
color = Color(0.8, 0.8, 0.8, 1)
polygon = PackedVector2Array(0, -11, 11, 0, 0, 11, -11, 0)
```

The project settings are those of [the core](core.md#project-settings).

## Run it

```sh
bash addons/odin_godot/build/build_scripts.sh .
$GODOT --path . -- --role=host &
$GODOT --path . -- --role=join --latency=120
```

With 120 ms of latency the joining window's own square still answers the keys
at once. Without prediction it would move only after the host's answer came
back.

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `hello_sample` | each window, for its own player | once per tick, 60 times a second |
| `player_tick` | the host, for every square | once per tick: this is the real position |
| `player_tick` | each window, for its own square | once per tick as a prediction, and again for every tick it replays after a correction |
| `player_seated`, `player_variant` | the host | when a square is created |
| `player_born` | every window | when a square appears there |

## Rules for a tick procedure

- **It reads its fields and its input, and writes its fields.** No clock, no
  random numbers, no other entity, no nodes. It runs again during a
  correction, so anything else it touched would happen twice.
- **It moves by a fixed amount per tick.** There is no `delta`.
- **The input is checked for you.** `` `gd:"range=-1:1"` `` on `Player_Input`
  is enforced where the input is sampled and again on the host.

## What carries over from the other pages

| Page | Here |
| --- | --- |
| [Pickups](pickups.md), [rounds](rounds.md), [health](health.md): `replicate` fields, change callbacks, the host step | The same code. The host step now sees positions it computed itself, so the touch test and the lava no longer trust a client. |
| [Health](health.md): respawn | Different: the host owns the position, so the respawn belongs in the host's simulation, not in the owner's window ([`kit/sim`](../../kit/sim.md)). |
| [Names](names.md), [chat](chat.md), [scoreboard](scoreboard.md), [roles](roles.md), [moderation](moderation.md) | Unchanged. |
| [Carry](carry.md) | The carried object's position should be simulated too; see [predicting contested objects](../../kit/sim.md#predicting-contested-objects). |
| [When the host leaves](host-leaves.md) | Different: Kit does not return a simulation game to the lobby by itself, so the squares stay on screen. Declare `hello_sim_host_left`, set a flag in it, and at the top of the next frame call `hello_sim_net_detach(self)` and then attach again the way `hello_sim_ready` does. Handing a running game to another player is not available with a simulation lane. |

## Related

- Shooting with the host deciding hits, with compensation for latency:
  [`kit/sim`: lag compensation](../../kit/sim.md#lag-compensation).
- A projectile the firing player sees at once: the section "Predicted spawns"
  of [`kit/sim`](../../kit/sim.md).
- Choosing between the two cores:
  [choosing an authority model](../../kit/timelines.md) and
  [network profiles](../../kit/profiles.md).
