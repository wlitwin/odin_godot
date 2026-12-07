<!-- howto: core=examples/hello_net -->
# The Kit core project

Every Kit how-to page starts from this project: one square per player, moved
with the arrow keys, visible in every window. It is `examples/hello_net` in the
repository, listed here in full so that a page can say "add this" and mean it.

The [Kit tutorial](../../kit/quickstart.md) explains each line. This page is
the listing and the commands.

## What it gives you

| Part | Where | What it does |
| --- | --- | --- |
| The game script | `scripts/hello.odin` | Holds the network stack, attaches it, runs it every frame and moves this window's square. |
| The player entity | `scripts/actors/player.odin` | One square. `x` and `y` are written by the player who owns it and shown by every window; `pid` is written by the host. |
| The main scene | `hello.tscn` | The game node, the floor, the spawn points and the session settings (title, minimum players). |
| The player scene | `player.tscn` | The square's nodes. |
| The default session flow | generated | The lobby with Host, Join and Start, chat, one square per player at a spawn point, squares for players who join later. |

## The files

Create a Godot project with the addon installed
([Getting started](../../getting-started.md)), then add these four files.

**File `scripts/hello.odin`**

```odin
//gd:extends Node2D
//gd:class HelloNet
package hello_net

// Hello, multiplayer: the smallest complete Kit game. Every player moves one
// square with the arrow keys, and every window shows every square.
//
// This file and actors/player.odin are the whole game; docs/kit/quickstart.md
// walks through both. To run two windows on one machine:
//
//   bash build/build_scripts.sh examples/hello_net
//   $GODOT --path examples/hello_net -- --role=host &
//   $GODOT --path examples/hello_net -- --role=join
//
// Without --role, press Host in one window and Join in the other.
//
// Kit's default session flow supplies the rest: the lobby's Host, Join, Start
// and chat handlers, one square for each player when the game starts and for
// each player who joins later, placed at the spawn points in hello.tscn, and
// hiding the lobby once play begins. Any of those handlers can be replaced by
// writing a procedure of the same name.

import actors "actors"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"

SPEED :: f32(160) // pixels per second

HelloNet :: struct {
    owner:         gd.Node2d,
    // The network stack. With exactly one of each, scriptgen generates
    // hello_net_attach, hello_net_frame and the default session flow.
    ses:           ksess.Session, // players, entities and replication
    comms:         kcomms.Comms, // chat
    boot:          kboot.Boot, // lobby, transport and entity creation
    // The Session group in the Inspector: the lobby's title and text, the
    // minimum player count, the port and the other settings a designer
    // tunes. hello.tscn stores their values; hello_net_attach reads them.
    session:       kboot.Settings,
    // The session's lifecycle as Godot signals on this node (seated,
    // player_joined, player_left, started, phase_changed), for a scene or a
    // GDScript to connect to; hello_net_frame emits them.
    using signals: kboot.Session_Signals,
    // The scene a player's square is made from. `entity=actors.Player:1`
    // registers Player as network entity type 1; `avatar` makes it the body
    // the default flow spawns for each player.
    player_scene:  gd.Packed_Scene `gd:"entity=actors.Player:1,avatar"`,
    // Where squares appear: the Marker2D children of the Spawns node in
    // hello.tscn, one per player in seat order.
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
}

hello_net_ready :: proc(self: ^HelloNet) {
    // Build the lobby, chat and network stack from the Session group's
    // values. `env = "HELLO"` turns on the launch settings, which win over
    // the scene: HELLO_ROLE or --role, HELLO_PORT or --port, and so on.
    if !hello_net_attach(self, kboot.Options{env = "HELLO"}) {
        return
    }
}

hello_net_process :: proc(self: ^HelloNet, delta: f64) {
    // Send and receive this frame's network traffic.
    hello_net_frame(self, delta, knet.now_s())

    // Move this window's own square. x and y are owner-streamed fields that
    // the square's node shows, so writing them is all it takes for this
    // window and every other window to see the move.
    player, mine := player_mine(&self.boot)

    if !mine {
        return
    }

    move := gd.get_vector("move_left", "move_right", "move_up", "move_down") * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632)
    player.y = clamp(player.y + move.y, 8, 352)
}

// Runs on the host for each new square, after it is placed at its spawn point
// and before its spawn is sent, so every window receives these values with
// the square. `seat` is the player it belongs to.
@(gd_hook)
player_seated :: proc(game: ^HelloNet, self: ^actors.Player, seat: knet.Player_Id) {
    self.pid = u8(seat)
}

// Runs on every window when a square arrives with its spawn values set, and
// already standing where they say. Color it here so its first frame already
// looks right.
@(gd_hook)
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
}
```

**File `scripts/actors/player.odin`**

```odin
//gd:extends Node2D
//gd:class Player
package hello_net_entities

// ONE PLAYER'S SQUARE. The struct is the whole netcode: x/y are
// owner-streamed (this peer writes its own; every other screen interpolates
// them), and the host replicates pid on the reliable delta lane. `position`
// makes the node show x/y every frame, so there is no procedure to write.

import gd "godot:godot"
import knet "godot:kit/net"

Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
    pid:    u8 `gd:"replicate"`, // the seat this square belongs to (its color)
}
```

**File `hello.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/hello.odin" id="1_hello"]
[ext_resource type="PackedScene" path="res://player.tscn" id="2_player"]

[node name="HelloNet" type="Node2D"]
script = ExtResource("1_hello")
session_title = "HELLO, MULTIPLAYER"
session_status = "Host a room, or join one at localhost"
session_legend = "Arrows move · Enter chat"
session_min_players = 1
player_scene = ExtResource("2_player")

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

## Project settings

Three settings in **Project > Project Settings** complete the project:

| Setting | Value |
| --- | --- |
| **Application > Run > Main Scene** | `res://hello.tscn` |
| **Display > Window > Size** | 640 by 360 |
| **Input Map** | Four actions, `move_left`, `move_right`, `move_up` and `move_down`, each with its arrow key |

To add an action, type its name in **Add New Action**, press **Add**, press the
**+** at the end of its row and then the key. The script reads the actions by
name, so a player can be given other keys without a code change.

## Run two windows

Build the scripts, then start one host and one guest:

```sh
bash addons/odin_godot/build/build_scripts.sh .
$GODOT --path . -- --role=host &
$GODOT --path . -- --role=join
```

In a checkout of the repository the same project is `examples/hello_net`:

```sh
bash build/build_scripts.sh examples/hello_net
$GODOT --path examples/hello_net -- --role=host &
$GODOT --path examples/hello_net -- --role=join
```

Without `--role`, each window shows the lobby: press **Host** in one and
**Join** in the other. To start both from the editor's Play button, see
[Run two instances from the editor](../../kit/quickstart.md#run-two-instances-from-the-editor).

## The names a recipe uses

The build generates these from the declarations above. Recipes call them
without further introduction.

| Name | Meaning |
| --- | --- |
| `hello_net_attach(self, options)` | Builds the lobby, chat and network stack. Call once from `_ready`. |
| `hello_net_frame(self, delta, now)` | Sends and receives this frame's traffic and calls the hooks. Call once per frame. |
| `player_mine(&self.boot)` | This window's own square, and whether it exists yet. |
| `player_owned_by(&self.boot, seat)` | The square of the player in `seat`. |
| `player_all(&self.boot)` | Every square, as rows with `.entity`, `.id` and `.owner`. |
| `player_spawn(&self.boot, owner)`, `player_despawn(&self.boot, id)` | Create and remove a square. Host only. |
| `player_seated`, `player_born` | Hooks: set a new square's fields on the host; present it on every window. |
| `self.ses.me`, `self.ses.is_host` | This window's player number, and whether it is the host. |
| `kboot.boot_phase(&self.boot)` | `.Menu`, `.Connecting`, `.Lobby` or `.Playing`. |

A second entity declared as `coin_scene: gd.Packed_Scene` with the tag
`entity=actors.Coin:2` gets the same set under its own name: `coin_spawn`,
`coin_all` and so on.

## Three kinds of field

Most recipes come down to choosing one of these for each value.

| Tag | Who writes it | How it travels | Use it for |
| --- | --- | --- | --- |
| `gd:"owner"` | the player who owns the entity | sent often, may skip values, shown smoothly | movement, aim |
| `gd:"replicate"` | the host | sent when it changes, never lost | health, score, inventory, phase |
| no tag | each window for itself | not sent | labels, timers for effects, anything derived |

When the host must not trust a player's movement, the game moves to inputs and
a fixed tick; see [server authority and prediction](../../kit/quickstart-sim.md).
