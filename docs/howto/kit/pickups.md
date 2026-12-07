<!-- howto: base=examples/hello_net -->
# Put pickups in the world

Three coins lie on the floor. A square that touches a coin takes it, every
window shows each square's count, and a new coin appears somewhere else. The
host decides who took what; the other windows show the result.

Starts from [the Kit core](core.md). You add one entity, one replicated field,
one procedure that only the host runs, and two places that update a label.

## 1. Make the coin an entity

A coin is a scene with a script, like the player's square. Its position is
written by the host, so the fields are `replicate`; `position` makes the node
show them.

**New file `scripts/actors/coin.odin`**

```odin
//gd:extends Node2D
//gd:class Coin
package hello_net_entities

import gd "godot:godot"
import knet "godot:kit/net"

// A coin on the floor. The host spawns it, places it and removes it; every
// window shows it where the host put it.
Coin :: struct {
    owner:  gd.Node2d,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"replicate,position"`,
}
```

In the editor, create a scene with a **Node2D** root named `Coin`, attach
`scripts/actors/coin.odin` to it, add a **Polygon2D** child for the look, and
save it as `coin.tscn`. Or paste the file:

**New file `coin.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/actors/coin.odin" id="1_coin"]

[node name="Coin" type="Node2D"]
script = ExtResource("1_coin")

[node name="Skin" type="Polygon2D" parent="."]
color = Color(0.95, 0.8, 0.2, 1)
polygon = PackedVector2Array(0, -6, 6, 0, 0, 6, -6, 0)
```

## 2. Give the player a count

The count is shared state that only the host changes, so it is a `replicate`
field. The label that shows it is an ordinary node reference.

**In `scripts/actors/player.odin`**

```odin
Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    count:  gd.Label `gd:"onready=Count"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
    pid:    u8 `gd:"replicate"`, // the seat this square belongs to (its color)
    coins:  u8 `gd:"replicate"`, // how many coins this player has taken; the host counts
}
```

Add a **Label** named `Count` under the root of `player.tscn`:

**In `player.tscn`**

```ini
[node name="Count" type="Label" parent="."]
offset_left = -20.0
offset_top = -34.0
offset_right = 20.0
offset_bottom = -11.0
text = "0"
horizontal_alignment = 1
```

## 3. Register the coin with the game

One exported scene field with an `entity=` tag registers the coin. Type `2` is
its number on the wire; the player is type `1`.

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The scene a coin is made from, registered as network entity type 2.
    coin_scene:    gd.Packed_Scene `gd:"entity=actors.Coin:2"`,
}
```

Select the root node of `hello.tscn` and assign `coin.tscn` to **Coin Scene**
in the Inspector. In the scene file that is three lines:

**In `hello.tscn`**

```ini
[gd_scene load_steps=3 format=3]
```

**In `hello.tscn`**

```ini
[ext_resource type="PackedScene" path="res://coin.tscn" id="3_coin"]
```

**In `hello.tscn`**

```ini
coin_scene = ExtResource("3_coin")
```

The tag generates `coin_spawn`, `coin_despawn`, `coin_all` and the other typed
helpers the player already has.

## 4. Decide on the host

`@(gd_step = "authority")` marks a procedure that runs on the host only, once
per network tick (20 times a second by default). It spawns coins, tests who
touches one, credits the player and removes the coin.

**In `scripts/hello.odin`**

```odin
import "core:fmt"
import "core:math/rand"
import actors "actors"
```

**In `scripts/hello.odin`**

```odin
SPEED :: f32(160) // pixels per second
COINS :: 3 // how many coins lie on the floor
REACH :: f32(16) // a square takes a coin whose centre is this close, in pixels
```

**In `scripts/hello.odin`**

```odin
// The host's fixed step. It keeps COINS coins on the floor and gives each coin
// to the first square that touches it. Only the host runs this; the other
// windows receive the results as spawns, despawns and field changes.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing {
        return
    }

    coins := coin_all(&self.boot)

    for _ in len(coins) ..< COINS {
        coin, id := coin_spawn(&self.boot)
        coin.x = rand.float32_range(40, 600)
        coin.y = rand.float32_range(40, 320)
        kboot.boot_spawn_send(&self.boot, id)
    }

    for coin in coins {
        for player in player_all(&self.boot) {
            if abs(player.entity.x - coin.entity.x) > REACH || abs(player.entity.y - coin.entity.y) > REACH {
                continue
            }

            player.entity.coins += 1
            coin_despawn(&self.boot, coin.id)
            break
        }
    }
}
```

A spawn has two steps: `coin_spawn` creates the coin on the host, and
`kboot.boot_spawn_send` announces it with the field values it has at that
moment. Set every field a new coin needs between the two calls.

## 5. Show the count

A change to a `replicate` field calls the procedure named
`<entity>_<field>_edge` on every window, the host included.

**In `scripts/hello.odin`**

```odin
// Runs on every window when a player's coin count changes, with the old and
// the new value. A square's first values arrive with its spawn and do not
// count as a change, which is why player_born sets the label too.
@(gd_hook)
player_coins_edge :: proc(self: ^actors.Player, old, new: u8) {
    gd.set_text(self.count, fmt.tprint(new))
}
```

**In `scripts/hello.odin`**

```odin
@(gd_hook)
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
    // A square that reaches this window with coins already taken.
    gd.set_text(self.count, fmt.tprint(self.coins))
}
```

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `hello_net_host_step` | the host | every network tick |
| `coin_spawn`, `coin_despawn`, writing `coins` | the host | inside the host step |
| `player_coins_edge` | every window | when the new count arrives |
| `player_born` | every window | when a square appears there, including for a player who joins late |

A client never asks for a coin. Its square's position reaches the host as
owner-streamed `x` and `y`, and the host tests that position.

## Check it

Build and [run two windows](core.md#run-two-windows). Walk a square onto a
coin in either window. Both windows show the count above that square go up,
the coin disappear and a new one appear. Start a third window with
`--role=join` after taking a few coins: it shows the current counts at once.

## Pitfalls

- **The first value is not a change.** A player who joins later receives each
  square with its current `coins`, and no edge runs for it. Set anything that
  shows a field in `<entity>_born` as well as in the edge.
- **Only the host spawns and despawns.** `coin_spawn` stops the program with an
  assertion on a client. Keep such calls inside an authority step or behind
  `self.ses.is_host`.
- **Random choices belong to the host.** The coin's place is picked once on the
  host and sent as field values. A client that picked its own place would show
  a different world.
- **A touch test on streamed positions trusts the client.** The host uses the
  position the player's window reports. That suits friends playing together;
  when the host must not trust a client's position, simulate the movement on
  the host ([server authority and prediction](../../kit/quickstart-sim.md)).

## Related

- To take something on a key press instead of on touch, see
  [ask the host to do something](commands.md).
- For the rules a `replicate` field follows, see
  [`kit/net`: delta replication](../../kit/net.md#delta-replication) and
  [field-change edges](../../kit/net.md#field-change-edges).
- For `coin_spawn`, `boot_spawn_send` and the other spawn calls, see
  [`kit/session`: the replicated world](../../kit/session.md#the-replicated-world).
