<!-- howto: base=examples/hello_net -->
# Fire projectiles

A player presses a key and a bullet flies from their square in the direction
they last moved. It hits the first other square in its way, whose hit count
goes up on every screen. The host spawns every bullet and decides every hit.

Starts from [the Kit core](core.md).

## The idea

A bullet moves in a straight line, so its whole flight is known when it is
fired. The host sends each bullet once, as where, when and how fast, and
every window draws it from those values and a clock they all share. Nothing
more is sent until the bullet is removed.

| Step | Where | How |
| --- | --- | --- |
| The player asks to fire | their window | a command with the direction |
| The bullet appears | the host | spawn an entity in the command's `_then` hook |
| The bullet moves | every window | position = start + velocity × time since it was fired |
| The bullet hits | the host | the host step tests the same position against the squares |

## 1. The bullet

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

## 2. The request to fire, and a hit counter

The request belongs to the player's entity. Its rule refuses a shot while the
square is reloading; `reload` has no tag, so only the host keeps it.

**In `scripts/actors/player.odin`**

```odin
Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    count:  gd.Label `gd:"onready=Hits"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
    pid:    u8 `gd:"replicate"`, // the seat this square belongs to (its color)
    hits:   u8 `gd:"replicate"`, // how often this square has been hit; the host counts
    // Not replicated: host ticks until this square may fire again.
    reload: int,
}
```

**In `scripts/actors/player.odin`**

```odin
RELOAD_TICKS :: 8 // at 20 network ticks a second: five shots in two seconds

// A request to fire in a direction. The player who owns the square may ask.
// The host refuses while the square is reloading; the direction travels with
// the request.
@(gd_command)
player_fire :: proc(self: ^Player, dx, dy: f32) -> bool {
    if self.reload > 0 || (dx == 0 && dy == 0) {
        return false
    }

    self.reload = RELOAD_TICKS
    return true
}
```

Add a **Label** named `Hits` under the root of `player.tscn`:

**In `player.tscn`**

```ini
[node name="Hits" type="Label" parent="."]
offset_left = -20.0
offset_top = -34.0
offset_right = 20.0
offset_bottom = -11.0
text = "0"
horizontal_alignment = 1
```

## 3. Register the bullet

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The bullet's scene, registered as network entity type 2.
    bullet_scene:  gd.Packed_Scene `gd:"entity=actors.Bullet:2"`,
    // The direction this window's square last moved in: where it fires.
    facing:        [2]f32,
}
```

Assign `bullet.tscn` to **Bullet Scene** on the root node of `hello.tscn`:

**In `hello.tscn`**

```ini
[gd_scene load_steps=3 format=3]
```

**In `hello.tscn`**

```ini
[ext_resource type="PackedScene" path="res://bullet.tscn" id="3_bullet"]
```

**In `hello.tscn`**

```ini
bullet_scene = ExtResource("3_bullet")
```

## 4. Ask to fire, and draw the bullets

Add an input action named `fire` in **Project > Project Settings > Input
Map** and give it the Space key.

**In `scripts/hello.odin`**

```odin
    direction := gd.get_vector("move_left", "move_right", "move_up", "move_down")
    move := direction * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632)
    player.y = clamp(player.y + move.y, 8, 352)

    if direction != {} {
        self.facing = {direction.x, direction.y}
    }

    // Ask the host to fire. Nothing appears yet: the bullet is spawned by the
    // host and arrives like any other entity.
    if gd.is_action_just_pressed("fire") {
        actors.player_fire_cmd(&self.boot, player, self.facing.x, self.facing.y)
    }

    // Draw every bullet where the shared clock says it is.
    now := ksess.session_world_time(&self.ses)

    for bullet in bullet_all(&self.boot) {
        at := actors.bullet_at(bullet.entity, now)
        gd.node2d_set_position(bullet.entity.owner, {at.x, at.y})
    }
}
```

`ksess.session_world_time` is the host's clock as each window estimates it.
Two windows asked at the same moment answer with nearly the same number.

## 5. Spawn on the host, and decide hits

**In `scripts/hello.odin`**

```odin
import "core:fmt"
import "core:math/linalg"
import actors "actors"
import gd "godot:godot"
```

**In `scripts/hello.odin`**

```odin
SPEED :: f32(160) // pixels per second
BULLET_SPEED :: f32(300) // pixels per second
BULLET_SECONDS :: 2.5 // a bullet that has hit nothing by then is removed
HIT_REACH :: f32(11) // a bullet this close to a square's centre hits it, in pixels
```

**In `scripts/hello.odin`**

```odin
// Runs on the host after it accepted a request to fire: spawn the bullet.
@(gd_hook)
player_fire_then :: proc(game: ^HelloNet, self: ^actors.Player, by: knet.Player_Id, dx, dy: f32) {
    bullet, id := bullet_spawn(&game.boot)
    bullet.from = {self.x, self.y}
    bullet.velocity = linalg.normalize([2]f32{dx, dy}) * BULLET_SPEED
    bullet.fired_at = ksess.session_world_time(&game.ses)
    bullet.shooter = self.pid
    kboot.boot_spawn_send(&game.boot, id)
}
```

**In `scripts/hello.odin`**

```odin
// The host's fixed step: count reload times down, and decide what each bullet
// hits.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    players := player_all(&self.boot)

    for player in players {
        player.entity.reload = max(player.entity.reload - 1, 0)
    }

    now := ksess.session_world_time(&self.ses)

    for bullet in bullet_all(&self.boot) {
        at := actors.bullet_at(bullet.entity, now)
        spent := now - bullet.entity.fired_at > BULLET_SECONDS

        for player in players {
            target := player.entity

            if target.pid == bullet.entity.shooter || linalg.distance(at, [2]f32{target.x, target.y}) > HIT_REACH {
                continue
            }

            target.hits += 1
            spent = true
            break
        }

        if spent {
            bullet_despawn(&self.boot, bullet.id)
        }
    }
}
```

## 6. Show the hits

**In `scripts/hello.odin`**

```odin
// Runs on every window when a square's hit count changes.
@(gd_hook)
player_hits_edge :: proc(self: ^actors.Player, old, new: u8) {
    gd.set_text(self.count, fmt.tprint(new))
}
```

**In `scripts/hello.odin`**

```odin
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
    gd.set_text(self.count, fmt.tprint(self.hits))
}
```

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `actors.player_fire_cmd` | the window that pressed the key | at the key press |
| `player_fire` | the host | when the request arrives |
| `player_fire_then` | the host | after the rule accepted |
| the drawing loop in `hello_net_process` | every window | every frame |
| `hello_net_host_step` | the host | every network tick |
| `player_hits_edge` | every window | when a hit count changes |

## Check it

Build and [run two windows](core.md#run-two-windows). Walk level with the
other square, move toward it and press Space: a bullet leaves your square in
both windows, and the number over the other square goes up when it arrives.

## Pitfalls

- **Send the time of the shot, not only the direction.** A window that
  started moving the bullet when the spawn arrived would show it behind the
  host's by its latency, for the whole flight. With `fired_at` every window
  shows the bullet where the host has it.
- **The shooter sees their bullet one round trip late.** The bullet exists
  only after the host has spawned it. For a shot that must leave the muzzle on
  the frame of the key press, the firing window has to predict it:
  [the simulation core](core-sim.md).
- **Fast bullets can step over a thin target.** The host tests a bullet's
  position 20 times a second. At 300 pixels a second that is 15 pixels a
  step, against a reach of 11 on both sides. For faster bullets, test the
  segment between the last position and this one.
- **A hit is judged where the host has the target.** That is a moment ahead
  of where the shooter saw it. For hits that follow what the shooter saw, see
  [lag compensation](../../kit/session.md#coop-lag-compensation-session_rewound).
- **Never decide a hit on a client.** A window may draw sparks when its own
  bullet sprite overlaps a square, but the count belongs to the host.

## Related

- Hits that take health and end in a respawn: [health](health.md); both
  together in one game: [a shooting duel](duel.md).
- The request itself: [ask the host to do something](commands.md).
- Why the clock is in the spawn:
  [`kit/net`: the two timelines](../../kit/net.md#the-two-timelines-presenting-consequences).
