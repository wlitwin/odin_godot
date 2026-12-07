<!-- howto: base=examples/hello_net -->
# Complete example: one ball, many hands

A ball lies on the floor. A player next to it presses a key to pick it up,
carries it, and presses the key again to put it down; a player next to the
holder can take it away. Holding the ball scores a point a second. When two
players ask for the ball at the same moment, exactly one gets it.

This page is the whole game, every file in full, with the explanation in the
comments.

| Part of the game | Mechanism | Explained in |
| --- | --- | --- |
| Moving your square | `owner` fields | [the core](core.md) |
| Asking for the ball, putting it down | two commands with rules | [commands](commands.md) |
| Who holds the ball | the ball's owner, changed by the host | [handing an object over](carry.md) |
| Carrying it | the holder's window writes the ball's position | [handing an object over](carry.md) |
| Points | a session stat and the stock scoreboard | [scoreboard](scoreboard.md) |
| A holder who leaves | a `_then` hook on the host | [players who leave](leaving.md) |

## Set up

Start from [the Kit core project](core.md), replace `scripts/hello.odin` and
`hello.tscn`, and add the two ball files. The player's script and scene stay
as they are in the core. In **Project > Project Settings > Input Map**, add
the actions `use` (E) and `scores` (Tab) beside the four movement actions.

## The ball and its two rules

**New file `scripts/ball.odin`**

```odin
//gd:extends Node2D
//gd:class Ball
package hello_net

import gd "godot:godot"
import knet "godot:kit/net"
import ksess "godot:kit/session"

REACH :: f32(28) // how close a square must be to pick the ball up, in pixels
HOLD_TICKS :: 10 // after the ball changed hands, nobody can take it for half a second

// The ball. Whoever holds it is its owner, and the owner's window writes its
// position every frame; with no owner it lies where it was left.
Ball :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
}

// "Give me the ball." Any player may ask. The host runs this rule for each
// request in the order they arrive, so when two players ask at once the first
// gets the ball and the second is refused by the hold time.
@(gd_command = knet.ACTION_ANY_SEAT)
ball_grab :: proc(self: ^Ball, game: ^HelloNet, by: knet.Player_Id) -> bool {
    player, found := player_owned_by(&game.boot, by)

    if !found || game.hold > 0 {
        return false
    }

    if abs(player.x - self.x) > REACH || abs(player.y - self.y) > REACH {
        return false
    }

    // From now on the asking player's window writes the ball's position.
    ksess.session_set_owner(&game.ses, self.net_id, by)
    game.hold = HOLD_TICKS
    return true
}

// "Put it down." Marked without a policy, so only the ball's owner, the
// player holding it, may send this.
@(gd_command)
ball_drop :: proc(self: ^Ball, game: ^HelloNet, by: knet.Player_Id) -> bool {
    ksess.session_set_owner(&game.ses, self.net_id, knet.PLAYER_ID_INVALID)
    game.hold = HOLD_TICKS
    return true
}
```

## The game script

**Replace `scripts/hello.odin`**

```odin
//gd:extends Node2D
//gd:class HelloNet
package hello_net

// One ball, any number of players. Stand next to the ball and press E to
// pick it up; press E again to put it down. A player next to the holder can
// take it away. Holding the ball scores a point a second (hold Tab).
//
// Who does what:
//   each window   moves its own square, asks for the ball, carries it
//   the host      decides who holds the ball, and counts the points

import actors "actors"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"

SPEED :: f32(160) // a square's speed, pixels per second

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
    ball_scene:    gd.Packed_Scene `gd:"entity=Ball:2"`,
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // Host only: ticks until the ball can change hands again, and ticks
    // counted in the current second.
    hold:          int,
    ticks:         int,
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

    player, mine := player_mine(&self.boot)

    if !mine {
        return
    }

    move := gd.get_vector("move_left", "move_right", "move_up", "move_down") * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632) // writing the fields is the whole "send"
    player.y = clamp(player.y + move.y, 8, 352)

    for ball in ball_all(&self.boot) {
        holding := ball.owner == self.ses.me

        // The holder's window carries the ball: it writes the position, just
        // above its own square, and every other window shows it there.
        if holding {
            ball.entity.x, ball.entity.y = player.x, player.y - 14
        }

        // One key: put the ball down when holding it, ask for it otherwise.
        // Both are only requests; the ball changes hands when the host says so.
        if gd.is_action_just_pressed("use") {
            if holding {
                ball_drop_cmd(&self.boot, ball.entity)
            } else {
                ball_grab_cmd(&self.boot, ball.entity)
            }
        }
    }
}

// Host, once per new square, before it is sent to anyone.
@(gd_hook)
player_seated :: proc(game: ^HelloNet, self: ^actors.Player, seat: knet.Player_Id) {
    self.pid = u8(seat)
}

// Every window, when a square appears there with its values set.
@(gd_hook)
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
}

// Host, once per network tick: put the ball down once, run the hold time, and
// give the holder a point each second.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing {
        return
    }

    balls := ball_all(&self.boot)

    if len(balls) == 0 {
        // No owner: the ball lies where it is spawned until somebody takes it.
        ball, id := ball_spawn(&self.boot)
        ball.x, ball.y = 320, 180
        kboot.boot_spawn_send(&self.boot, id)
        return
    }

    self.hold = max(self.hold - 1, 0)
    self.ticks += 1

    if self.ticks < ksess.session_tick_hz(&self.ses) {
        return
    }

    self.ticks = 0

    if holder := balls[0].owner; holder != knet.PLAYER_ID_INVALID {
        // A column of the scoreboard, created the first time it is asked for.
        points := ksess.session_stat_column(&self.ses, "points")
        ksess.session_stat_add(&self.ses, holder, points, 1)
    }
}

// Every window, when the ball changes hands: tint it with the holder's color,
// or white when it is free.
@(gd_hook)
hello_net_owner_changed :: proc(self: ^HelloNet, id: knet.Net_Id, owner, prev: knet.Player_Id) {
    ball, is_ball := ball_of(&self.boot, id)

    if !is_ball {
        return
    }

    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    free := owner == knet.PLAYER_ID_INVALID
    gd.polygon2d_set_color(ball.skin, free ? gd.Color{1, 1, 1, 1} : hues[int(owner) % 4])
}

// Host, when a player's connection ends: a holder who left puts the ball down.
@(gd_hook)
hello_net_player_left_then :: proc(self: ^HelloNet, id: knet.Player_Id) {
    for ball in ball_all(&self.boot) {
        if ball.owner == id {
            ksess.session_set_owner(&self.ses, ball.id, knet.PLAYER_ID_INVALID)
        }
    }
}
```

## The scenes

**Replace `hello.tscn`**

```ini
[gd_scene load_steps=3 format=3]

[ext_resource type="Script" path="res://scripts/hello.odin" id="1_hello"]
[ext_resource type="PackedScene" path="res://player.tscn" id="2_player"]
[ext_resource type="PackedScene" path="res://ball.tscn" id="3_ball"]

[node name="HelloNet" type="Node2D"]
script = ExtResource("1_hello")
session_title = "KEEP THE BALL"
session_status = "Host a room, or join one at localhost"
session_legend = "Arrows move · E takes or drops the ball · Tab scores"
session_min_players = 1
player_scene = ExtResource("2_player")
ball_scene = ExtResource("3_ball")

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

**New file `ball.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/ball.odin" id="1_ball"]

[node name="Ball" type="Node2D"]
script = ExtResource("1_ball")

[node name="Skin" type="Polygon2D" parent="."]
color = Color(1, 1, 1, 1)
polygon = PackedVector2Array(0, -5, 4, -3, 5, 0, 4, 3, 0, 5, -4, 3, -5, 0, -4, -3)
```

## Why exactly one player gets the ball

Both windows send a request. Neither changes anything locally. The host runs
`ball_grab` for the first request that arrives: it passes, the ball gets an
owner, and the hold time starts. The second request arrives a moment later
and is refused by the hold time. Every window then hears who the owner is.

No window ever guesses, so there is nothing to take back.

## Where a ball that is put down ends up

The holder's window writes the ball's position every frame, and that position
is sent 20 times a second. When the host takes the owner away it sends the
position it has along with the change, and every window puts the ball there,
the former holder's included, so all windows agree. That position is the last
one the host received. If the holder was still walking, it is up to a
twentieth of a second of movement behind where they pressed the key, a few
pixels at this speed, and the holder sees the ball settle back by that much.

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `hello_net_process` | every window | every frame |
| `ball_grab`, `ball_drop` (the rules) | the host | when a request arrives |
| `hello_net_host_step` | the host | 20 times a second |
| `hello_net_owner_changed` | every window | when the ball changes hands |
| `hello_net_player_left_then` | the host | when a connection ends |

## Check it

Build and [run two windows](core.md#run-two-windows). Stand both squares at
the ball and press E in both windows as close together as you can: the ball
takes one colour, never both. Walk off with it, press E to leave it, and
hold Tab to see the points.

## Where to take it next

- A ball that rolls and bounces between players:
  [`play.Puppet`](../../kit/play.md#owner-simulated-physics-with-playpuppet).
- A game where a client must not be trusted to say where it carries the ball:
  [the simulation core](core-sim.md).
- Goals and rounds: [rounds](rounds.md); two sides: [teams](teams.md).
