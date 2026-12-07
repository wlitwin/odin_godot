<!-- howto: base=examples/hello_net -->
# Complete example: a shooting duel

Players move, fire bullets at each other, lose health, respawn and count
kills on a scoreboard. This page is the whole game, every file in full, with
the explanation in the comments. Use it to see how the pieces fit together or
to find a line you have forgotten.

| Part of the game | Mechanism | Explained in |
| --- | --- | --- |
| Moving your square | `owner` fields | [the core](core.md) |
| Asking to fire | a command and its `_then` hook | [commands](commands.md) |
| Bullets | an entity drawn from its spawn values and a shared clock | [projectiles](projectiles.md) |
| Hits, health, respawn | the host step, `replicate` fields, a teleport | [health](health.md) |
| Kills | a session stat and the stock scoreboard | [scoreboard](scoreboard.md) |

## Set up

Start from [the Kit core project](core.md) and replace its files with the
ones below. In **Project > Project Settings > Input Map**, add the actions
`fire` (Space) and `scores` (Tab) beside the four movement actions.

Arrows move, Space fires in the direction you last moved, Tab shows the
scores.

## The game script

**Replace `scripts/hello.odin`**

```odin
//gd:extends Node2D
//gd:class HelloNet
package hello_net

// A shooting duel. Every player moves a square, fires bullets in the
// direction they last moved, loses health when hit and starts again at their
// spawn point. The scoreboard (hold Tab) counts kills.
//
// Who does what:
//   each window   moves its own square, asks to fire, draws bullets and labels
//   the host      spawns bullets, decides hits, health, respawns and kills

import "core:fmt"
import "core:math/linalg"
import actors "actors"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"

SPEED :: f32(160) // a square's speed, pixels per second
BULLET_SPEED :: f32(300) // pixels per second
BULLET_SECONDS :: 2.5 // a bullet that has hit nothing by then is removed
HIT_REACH :: f32(11) // a bullet this close to a square's centre hits it
DAMAGE :: 25
SAFE_TICKS :: 20 // one second without damage after a respawn

HelloNet :: struct {
    owner:         gd.Node2d,
    // The network stack. One of each makes the build generate
    // hello_net_attach, hello_net_frame and the lobby's Host, Join and Start.
    ses:           ksess.Session,
    comms:         kcomms.Comms,
    boot:          kboot.Boot,
    session:       kboot.Settings, // the Session group in the Inspector
    using signals: kboot.Session_Signals,
    // The two kinds of entity. The number after the colon is the kind's
    // number on the wire; `avatar` gives every player one Player.
    player_scene:  gd.Packed_Scene `gd:"entity=actors.Player:1,avatar"`,
    bullet_scene:  gd.Packed_Scene `gd:"entity=actors.Bullet:2"`,
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // This window only: the direction its square last moved in.
    facing:        [2]f32,
}

hello_net_ready :: proc(self: ^HelloNet) {
    if !hello_net_attach(self, kboot.Options{env = "HELLO"}) {
        return
    }
}

// Every frame, on every window.
hello_net_process :: proc(self: ^HelloNet, delta: f64) {
    hello_net_frame(self, delta, knet.now_s()) // network traffic and all hooks
    kboot.boot_keys_frame(&self.boot, "", "scores") // hold `scores` for the scoreboard

    // Bullets are drawn from their spawn values and the shared clock; no
    // position is ever sent for them.
    now := ksess.session_world_time(&self.ses)

    for bullet in bullet_all(&self.boot) {
        at := actors.bullet_at(bullet.entity, now)
        gd.node2d_set_position(bullet.entity.owner, {at.x, at.y})
    }

    // From here on: this window's own square.
    player, mine := player_mine(&self.boot)

    if !mine {
        return
    }

    direction := gd.get_vector("move_left", "move_right", "move_up", "move_down")
    move := direction * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632) // writing the fields is the whole "send"
    player.y = clamp(player.y + move.y, 8, 352)

    if direction != {} {
        self.facing = {direction.x, direction.y}
    }

    if gd.is_action_just_pressed("fire") {
        // Only a request. The bullet appears when the host has spawned it.
        actors.player_fire_cmd(&self.boot, player, self.facing.x, self.facing.y)
    }
}

// ---- a new square ----------------------------------------------------------

// Host, once per new square, before it is sent to anyone.
@(gd_hook)
player_seated :: proc(game: ^HelloNet, self: ^actors.Player, seat: knet.Player_Id) {
    self.pid = u8(seat)
    self.hp = actors.FULL_HP
}

// Every window, when a square appears there with its values set. A change
// callback does not run for these first values, so show them here too.
@(gd_hook)
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
    gd.set_text(self.health, fmt.tprint(self.hp))
}

// ---- shooting --------------------------------------------------------------

// Host, after player_fire accepted a request: spawn the bullet. Set every
// field between the spawn and the send; the send carries them.
@(gd_hook)
player_fire_then :: proc(game: ^HelloNet, self: ^actors.Player, by: knet.Player_Id, dx, dy: f32) {
    bullet, id := bullet_spawn(&game.boot)
    bullet.from = {self.x, self.y}
    bullet.velocity = linalg.normalize([2]f32{dx, dy}) * BULLET_SPEED
    bullet.fired_at = ksess.session_world_time(&game.ses)
    bullet.shooter = self.pid
    kboot.boot_spawn_send(&game.boot, id)
}

// Host, once per network tick: timers, hits, health, respawns, kills.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    players := player_all(&self.boot)

    for player in players {
        player.entity.reload = max(player.entity.reload - 1, 0)
        player.entity.safe = max(player.entity.safe - 1, 0)
    }

    now := ksess.session_world_time(&self.ses)

    for bullet in bullet_all(&self.boot) {
        at := actors.bullet_at(bullet.entity, now)
        spent := now - bullet.entity.fired_at > BULLET_SECONDS

        for player in players {
            target := player.entity

            if target.pid == bullet.entity.shooter || target.safe > 0 {
                continue
            }

            if linalg.distance(at, [2]f32{target.x, target.y}) > HIT_REACH {
                continue
            }

            spent = true
            target.hp -= DAMAGE

            if target.hp <= 0 {
                // A respawn: full health, a moment of safety, and a signal to
                // the square's owner, who is the only one allowed to move it.
                target.hp = actors.FULL_HP
                target.deaths += 1
                target.safe = SAFE_TICKS
                // A column of the scoreboard, created the first time it is asked for.
                kills := ksess.session_stat_column(&self.ses, "kills")
                ksess.session_stat_add(&self.ses, knet.Player_Id(bullet.entity.shooter), kills, 1)
            }

            break
        }

        if spent {
            bullet_despawn(&self.boot, bullet.id)
        }
    }
}

// ---- what every window shows -----------------------------------------------

// Every window, when a square's health changes.
@(gd_hook)
player_hp_edge :: proc(self: ^actors.Player, old, new: i16) {
    gd.set_text(self.health, fmt.tprint(new))
}

// Every window, when the host has respawned a square. Only the window that
// owns the square acts: it puts the square back on its spawn point and tells
// the others to show that as a jump.
@(gd_hook)
player_deaths_edge :: proc(game: ^HelloNet, self: ^actors.Player, old, new: u8) {
    mine, found := player_mine(&game.boot)

    if !found || mine != self {
        return
    }

    if at, ok := kboot.boot_spawn_point(&game.boot, game.spawns, game.ses.me); ok {
        self.x, self.y = at.x, at.y
        player_teleport(&game.boot, self)
    }
}
```

## The player

**Replace `scripts/actors/player.odin`**

```odin
//gd:extends Node2D
//gd:class Player
package hello_net_entities

import gd "godot:godot"
import knet "godot:kit/net"

// One player's square.
//
//   owner      written by the player who owns the square, shown by everyone
//   replicate  written by the host, sent when it changes, never lost
//   no tag     kept by one machine for itself (here: the host)
Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    health: gd.Label `gd:"onready=Health"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`, // `position`: the node shows them
    pid:    u8 `gd:"replicate"`, // the player's number; picks the color
    hp:     i16 `gd:"replicate"`,
    deaths: u8 `gd:"replicate"`, // goes up at each respawn; the owner reacts to it
    reload: int, // host ticks until the next shot is allowed
    safe:   int, // host ticks without damage after a respawn
}

FULL_HP :: 100
RELOAD_TICKS :: 8 // 20 network ticks a second: a shot every 0.4 seconds

// The request to fire toward (dx, dy). Marked without a policy, so only the
// square's owner may send it. The host runs this rule; returning false
// refuses the shot.
@(gd_command)
player_fire :: proc(self: ^Player, dx, dy: f32) -> bool {
    if self.reload > 0 || (dx == 0 && dy == 0) {
        return false
    }

    self.reload = RELOAD_TICKS
    return true
}
```

## The bullet

**New file `scripts/actors/bullet.odin`**

```odin
//gd:extends Node2D
//gd:class Bullet
package hello_net_entities

import gd "godot:godot"
import knet "godot:kit/net"

// A bullet in flight. Its fields say where and when it was fired and how fast
// it travels. They never change, so nothing is sent after the spawn: every
// window works out where the bullet is from these values and the shared clock.
Bullet :: struct {
    owner:    gd.Node2d,
    net_id:   knet.Net_Id,
    from:     [2]f32 `gd:"replicate"`, // where it left the shooter
    velocity: [2]f32 `gd:"replicate"`, // pixels per second
    fired_at: f64 `gd:"replicate"`, // on the session's shared clock, in seconds
    shooter:  u8 `gd:"replicate"`, // the seat that fired it; a bullet does not hit its shooter
}

// Where the bullet is at `time` on the shared clock.
bullet_at :: proc(self: ^Bullet, time: f64) -> [2]f32 {
    return self.from + self.velocity * f32(time - self.fired_at)
}
```

## The scenes

**Replace `hello.tscn`**

```ini
[gd_scene load_steps=3 format=3]

[ext_resource type="Script" path="res://scripts/hello.odin" id="1_hello"]
[ext_resource type="PackedScene" path="res://player.tscn" id="2_player"]
[ext_resource type="PackedScene" path="res://bullet.tscn" id="3_bullet"]

[node name="HelloNet" type="Node2D"]
script = ExtResource("1_hello")
session_title = "DUEL"
session_status = "Host a room, or join one at localhost"
session_legend = "Arrows move · Space fires · Tab scores"
session_min_players = 1
player_scene = ExtResource("2_player")
bullet_scene = ExtResource("3_bullet")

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

**Replace `player.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/actors/player.odin" id="1_player"]

[node name="Player" type="Node2D"]
script = ExtResource("1_player")

[node name="Skin" type="Polygon2D" parent="."]
color = Color(0.8, 0.8, 0.8, 1)
polygon = PackedVector2Array(-8, -8, 8, -8, 8, 8, -8, 8)

[node name="Health" type="Label" parent="."]
offset_left = -20.0
offset_top = -34.0
offset_right = 20.0
offset_bottom = -11.0
text = "100"
horizontal_alignment = 1
```

**New file `bullet.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/actors/bullet.odin" id="1_bullet"]

[node name="Bullet" type="Node2D"]
script = ExtResource("1_bullet")

[node name="Skin" type="Polygon2D" parent="."]
color = Color(1, 0.95, 0.6, 1)
polygon = PackedVector2Array(-3, -3, 3, -3, 3, 3, -3, 3)
```

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `hello_net_process` | every window | every frame |
| `player_fire` (the rule) | the host | when a request to fire arrives |
| `player_fire_then` | the host | after the rule accepted |
| `hello_net_host_step` | the host | 20 times a second |
| `player_seated` | the host | once per new square |
| `player_born` | every window | when a square appears there |
| `player_hp_edge`, `player_deaths_edge` | every window | when the value changes |

## Check it

Build and [run two windows](core.md#run-two-windows). Four hits bring a
square from 100 to 0: it reappears on its spawn point at 100, and the
shooter's kills go up on both scoreboards.

## Where to take it next

- Bullets that leave the muzzle on the frame of the key press, and hits
  judged where the shooter saw the target: [the simulation core](core-sim.md).
- Rounds and a winner: [rounds](rounds.md). Teams and no damage to team
  mates: [teams](teams.md).
- A flash or a sound on a hit: [effects](effects.md).
