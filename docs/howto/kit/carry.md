<!-- howto: base=examples/hello_net -->
# Hand an object from player to player

A ball lies in the middle. The first square to touch it carries it, and
another square that touches the ball takes it over. The ball moves as
smoothly as the square that carries it, because the carrier's own window
writes its position.

Starts from [the Kit core](core.md). The host decides who holds the ball by
changing the ball's owner.

## The idea

An entity's owner is the one player whose window writes its `owner` fields.
For the player's square that never changes. For the ball it changes at each
hand-over:

| Ball's owner | Who writes the ball's position |
| --- | --- |
| nobody (as spawned) | nobody; it stays where the host put it |
| a player | that player's window, every frame |

## 1. The ball

**New file `scripts/actors/ball.odin`**

```odin
//gd:extends Node2D
//gd:class Ball
package hello_net_entities

import gd "godot:godot"
import knet "godot:kit/net"

// A ball one player carries at a time. Whoever owns it writes its position.
Ball :: struct {
    owner:  gd.Node2d,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
}
```

**New file `ball.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/actors/ball.odin" id="1_ball"]

[node name="Ball" type="Node2D"]
script = ExtResource("1_ball")

[node name="Skin" type="Polygon2D" parent="."]
color = Color(1, 1, 1, 1)
polygon = PackedVector2Array(0, -5, 4, -3, 5, 0, 4, 3, 0, 5, -4, 3, -5, 0, -4, -3)
```

## 2. Register it

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The ball's scene, registered as network entity type 2.
    ball_scene:    gd.Packed_Scene `gd:"entity=actors.Ball:2"`,
    // Host only: network ticks until the ball can change hands again.
    hold:          int,
}
```

Assign `ball.tscn` to **Ball Scene** on the root node of `hello.tscn`:

**In `hello.tscn`**

```ini
[gd_scene load_steps=3 format=3]
```

**In `hello.tscn`**

```ini
[ext_resource type="PackedScene" path="res://ball.tscn" id="3_ball"]
```

**In `hello.tscn`**

```ini
ball_scene = ExtResource("3_ball")
```

## 3. The host hands it over

**In `scripts/hello.odin`**

```odin
SPEED :: f32(160) // pixels per second
TOUCH :: f32(14) // a square takes the ball when its centre is this close, in pixels
HOLD_TICKS :: 20 // after a hand-over nobody can take the ball for this many network ticks
```

**In `scripts/hello.odin`**

```odin
// The host's fixed step: put the ball down once, then give it to whichever
// square touches it.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing {
        return
    }

    balls := ball_all(&self.boot)

    if len(balls) == 0 {
        // No owner yet: the ball lies where it was spawned.
        ball, id := ball_spawn(&self.boot)
        ball.x, ball.y = 320, 180
        kboot.boot_spawn_send(&self.boot, id)
        return
    }

    if self.hold > 0 {
        self.hold -= 1
        return
    }

    ball := balls[0]

    for player in player_all(&self.boot) {
        if player.owner == ball.owner {
            continue
        }

        if abs(player.entity.x - ball.entity.x) > TOUCH || abs(player.entity.y - ball.entity.y) > TOUCH {
            continue
        }

        // From now on this player's window writes the ball's position.
        ksess.session_set_owner(&self.ses, ball.id, player.owner)
        self.hold = HOLD_TICKS
        break
    }
}
```

`ksess.session_set_owner` takes the ball's id and the new owner. Pass
`knet.PLAYER_ID_INVALID` to make the ball nobody's again, for example when
the carrier drops it.

## 4. The owner carries it

Every window runs the same lines; they act only in the window that owns the
ball.

**In `scripts/hello.odin`**

```odin
    // The window that owns the ball carries it: it writes the ball's position
    // every frame, just above its own square.
    for ball in ball_all(&self.boot) {
        if ball.owner == self.ses.me {
            ball.entity.x, ball.entity.y = player.x, player.y - 14
        }
    }
}
```

The last brace closes `hello_net_process`.

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `hello_net_host_step` | the host | every network tick |
| `ksess.session_set_owner` | the host | at a hand-over |
| the carry lines in `hello_net_process` | every window; they act in the owner's | every frame |

To react to a hand-over (a sound, a highlight), declare
`hello_net_owner_changed :: proc(self: ^HelloNet, id: knet.Net_Id, owner, prev: knet.Player_Id)`
with `@(gd_hook)`; it runs on every window.

## Check it

Build and [run two windows](core.md#run-two-windows). Walk onto the ball: it
rides above your square in both windows. Walk the other square into it: the
ball changes hands, once, and follows the new carrier.

## Pitfalls

- **Only the host changes an owner.** A client that wants the ball asks with a
  [command](commands.md), or, as here, simply touches it and lets the host
  notice.
- **Wait after a hand-over.** For a moment the host still sees the ball at the
  previous carrier, right next to the new one. Without `hold` it would hand
  the ball straight back.
- **The carrier writes the position; the host does not.** Do not also move
  the ball in the host step. Two writers make it jitter.
- **An object with no owner rests where the host last saw it.** Positions
  are sent 20 times a second, and the host sends the one it has with the
  release, so every window puts the object in the same place. An object
  released while its carrier is moving comes to rest up to one such step
  behind the carrier, who sees it settle back. Release after stopping when
  the exact place matters.
- **A carrier who leaves keeps the ball.** Give it to nobody in
  `hello_net_player_left_then` if your game needs that
  ([players who leave](leaving.md)).

## Related

- The rule in full:
  [`kit/session`: ownership transfer](../../kit/session.md#ownership-transfer).
- A physics body that several players push:
  [`play.Puppet`](../../kit/play.md#owner-simulated-physics-with-playpuppet).
- A contested object whose movement the host decides:
  [the simulation core](core-sim.md).
