<!-- howto: base=examples/hello_net -->
# Add a creature the host controls

A creature walks toward the nearest square. The host runs its behaviour;
every other window shows it moving smoothly.

Starts from [the Kit core](core.md). You add an entity that the host owns and
a procedure that moves it.

## 1. The creature

Its position uses `owner` fields, like the player's square. The owner of this
entity is the host, so the host writes them and the other windows blend
between the values they receive.

**New file `scripts/actors/chaser.odin`**

```odin
//gd:extends Node2D
//gd:class Chaser
package hello_net_entities

import gd "godot:godot"
import knet "godot:kit/net"

// A creature that walks toward the nearest square. The host owns it and moves
// it; `owner` fields are streamed to the other windows, which show the
// movement smoothly.
Chaser :: struct {
    owner:  gd.Node2d,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
}
```

**New file `chaser.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/actors/chaser.odin" id="1_chaser"]

[node name="Chaser" type="Node2D"]
script = ExtResource("1_chaser")

[node name="Skin" type="Polygon2D" parent="."]
color = Color(0.85, 0.2, 0.3, 1)
polygon = PackedVector2Array(0, -10, 10, 8, -10, 8)
```

## 2. Register and spawn it

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The creature's scene, registered as network entity type 2.
    chaser_scene:  gd.Packed_Scene `gd:"entity=actors.Chaser:2"`,
}
```

Assign `chaser.tscn` to **Chaser Scene** on the root node of `hello.tscn`:

**In `hello.tscn`**

```ini
[gd_scene load_steps=3 format=3]
```

**In `hello.tscn`**

```ini
[ext_resource type="PackedScene" path="res://chaser.tscn" id="3_chaser"]
```

**In `hello.tscn`**

```ini
chaser_scene = ExtResource("3_chaser")
```

The host spawns it with itself as the owner:

**In `scripts/hello.odin`**

```odin
// The host spawns one creature and owns it.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing || len(chaser_all(&self.boot)) > 0 {
        return
    }

    chaser, id := chaser_spawn(&self.boot, owner = self.ses.me)
    chaser.x, chaser.y = 320, 180
    kboot.boot_spawn_send(&self.boot, id)
}
```

## 3. Move it on the host

Movement runs every frame on the host, the same way a player moves their own
square. The decision (whom to chase) can be as slow as you like; the position
should change every frame so that it looks smooth on the host too.

**In `scripts/hello.odin`**

```odin
    hello_net_frame(self, delta, knet.now_s())

    // The host moves the creatures it owns, every frame, like a player moves
    // their own square.
    if self.ses.is_host {
        chasers_move(self, f32(delta))
    }

    // Move this window's own square. x and y are owner-streamed fields that
    // the square's node shows, so writing them is all it takes for this
    // window and every other window to see the move.
    player, mine := player_mine(&self.boot)
```

**In `scripts/hello.odin`**

```odin
import "core:math/linalg"
import actors "actors"
import gd "godot:godot"
```

**In `scripts/hello.odin`**

```odin
SPEED :: f32(160) // pixels per second
CHASER_SPEED :: f32(60) // pixels per second
```

**In `scripts/hello.odin`**

```odin
// Walk each creature toward the nearest square.
chasers_move :: proc(self: ^HelloNet, delta: f32) {
    for row in chaser_all(&self.boot) {
        chaser := row.entity
        at := [2]f32{chaser.x, chaser.y}
        target, nearest := at, max(f32)

        for player in player_all(&self.boot) {
            there := [2]f32{player.entity.x, player.entity.y}

            if distance := linalg.distance(at, there); distance < nearest {
                target, nearest = there, distance
            }
        }

        if nearest > 12 && nearest != max(f32) {
            at += linalg.normalize(target - at) * CHASER_SPEED * delta
            chaser.x, chaser.y = at.x, at.y
        }
    }
}
```

## Which field kind for a creature?

| The creature's value | Tag | Why |
| --- | --- | --- |
| Position, facing | `owner`, with the host as owner | Changes every frame; a lost value is replaced by the next one. |
| Health, state (asleep, angry), target | `replicate` | Must arrive; changes now and then. |
| Path, timers, what it last saw | no tag | Only the host needs them. |

## Check it

Build and [run two windows](core.md#run-two-windows). The red triangle leaves
the middle and follows the nearest square in both windows. Move the squares
apart: it turns toward whichever is closer.

## Pitfalls

- **Run the behaviour on the host only.** `self.ses.is_host` guards it. On a
  client, `x` and `y` of the creature are values to show; writing them there
  is overwritten by the next value from the host.
- **Spawn with `owner = self.ses.me`.** Without an owner, nobody streams the
  `owner` fields and the creature never moves on the other windows.
- **When the host leaves, its creatures need a new owner.** See
  [when the host leaves](host-leaves.md).
- **Many creatures cost bandwidth.** Each streams its position several times
  a second. `wire=f16` halves a position's size; for dozens of creatures see
  [bandwidth](../../multiplayer/concepts/bandwidth-and-relevance.md).

## Related

- Behaviour building blocks (seek, wander, flee, state machines):
  [`kit/ai`](../../kit/ai.md) and [`kit/nav`](../../kit/nav.md).
- Creatures that players can hurt: add [health](health.md).
- A creature whose movement must be decided the same way on every machine:
  [server authority and prediction](../../kit/quickstart-sim.md).
