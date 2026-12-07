<!-- howto: base=examples/hello_net -->
# Health, damage and respawn

A patch of lava burns any square standing in it. Each square shows its
health; at zero it starts again on its spawn point with full health. The host
counts the damage and decides the respawn; the window that owns the square
moves it.

Starts from [the Kit core](core.md). You add two replicated fields, one host
step and two change callbacks.

## 1. Health on the player

`hp` and `deaths` are host-written `replicate` fields. `safe` has no tag, so
it is not sent: only the host uses it.

**In `scripts/actors/player.odin`**

```odin
Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    health: gd.Label `gd:"onready=Health"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
    pid:    u8 `gd:"replicate"`, // the seat this square belongs to (its color)
    hp:     i16 `gd:"replicate"`, // the host is the only one who changes it
    deaths: u8 `gd:"replicate"`, // goes up by one each time the host respawns this square
    // Not replicated: host ticks during which this square takes no damage.
    safe:   int,
}
```

Add a **Label** named `Health` under the root of `player.tscn`:

**In `player.tscn`**

```ini
[node name="Health" type="Label" parent="."]
offset_left = -20.0
offset_top = -34.0
offset_right = 20.0
offset_bottom = -11.0
text = "100"
horizontal_alignment = 1
```

A new square starts with full health, and shows it when it appears:

**In `scripts/hello.odin`**

```odin
player_seated :: proc(game: ^HelloNet, self: ^actors.Player, seat: knet.Player_Id) {
    self.pid = u8(seat)
    self.hp = FULL_HP
}
```

**In `scripts/hello.odin`**

```odin
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
    gd.set_text(self.health, fmt.tprint(self.hp))
}
```

## 2. Where the lava is

The lava's place is a node in the scene, so a designer moves it in the
editor. The script reads the position once.

**In `hello.tscn`**

```ini
[node name="Lava" type="Marker2D" parent="."]
position = Vector2(320, 180)

[node name="Look" type="Polygon2D" parent="Lava"]
z_index = -5
color = Color(0.8, 0.25, 0.1, 1)
polygon = PackedVector2Array(-40, -40, 40, -40, 40, 40, -40, 40)
```

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The lava's place: a Marker2D in hello.tscn. `lava_at` is its position,
    // read once when the scene is ready.
    lava:          gd.Node2d `gd:"onready=Lava"`,
    lava_at:       [2]f32,
}
```

**In `scripts/hello.odin`**

```odin
hello_net_ready :: proc(self: ^HelloNet) {
    // Build the lobby, chat and network stack from the Session group's
    // values. `env = "HELLO"` turns on the launch settings, which win over
    // the scene: HELLO_ROLE or --role, HELLO_PORT or --port, and so on.
    if !hello_net_attach(self, kboot.Options{env = "HELLO"}) {
        return
    }

    if lava, report := authoring.level_point(self.lava); report.error == .None {
        self.lava_at = lava.position
    }
}
```

The last block needs two imports:

**In `scripts/hello.odin`**

```odin
import "core:fmt"
import actors "actors"
import "godot:authoring"
import gd "godot:godot"
```

## 3. Damage on the host

**In `scripts/hello.odin`**

```odin
SPEED :: f32(160) // pixels per second
FULL_HP :: 100
LAVA_REACH :: f32(40) // standing this close to the lava's centre burns, in pixels
LAVA_DAMAGE :: 2 // per network tick, so 40 a second
SAFE_TICKS :: 20 // one second without damage after a respawn
```

**In `scripts/hello.odin`**

```odin
// The host's fixed step: lava burns the squares standing in it, and a square
// with no health left starts again.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    for row in player_all(&self.boot) {
        player := row.entity

        if player.safe > 0 {
            player.safe -= 1
            continue
        }

        if abs(player.x - self.lava_at.x) > LAVA_REACH || abs(player.y - self.lava_at.y) > LAVA_REACH {
            continue
        }

        player.hp -= LAVA_DAMAGE

        if player.hp <= 0 {
            player.hp = FULL_HP
            player.deaths += 1
            // The square is still in the lava on the host until its owner has
            // moved it and that move has arrived here.
            player.safe = SAFE_TICKS
        }
    }
}
```

## 4. Show health, and respawn

`x` and `y` belong to the player who owns the square, so the host cannot move
it. The host raises `deaths`; every window hears the change, and the owning
window moves its own square.

**In `scripts/hello.odin`**

```odin
// Runs on every window when a square's health changes.
@(gd_hook)
player_hp_edge :: proc(self: ^actors.Player, old, new: i16) {
    gd.set_text(self.health, fmt.tprint(new))
}
```

**In `scripts/hello.odin`**

```odin
// Runs on every window when the host has respawned a square. Only the window
// that owns the square may move it, so that window puts it back on its spawn
// point. `player_teleport` tells the other windows to show the jump as a jump
// and not as a slide across the floor.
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

A change callback may take the game as its first parameter, as
`player_deaths_edge` does, when it needs more than the entity.

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `hello_net_host_step` | the host | every network tick |
| `player_hp_edge` | every window | when a changed `hp` arrives |
| `player_deaths_edge` | every window; it acts only on the owner's | when `deaths` goes up |
| `player_teleport` | the owner's window | at the respawn |

## Check it

Build and [run two windows](core.md#run-two-windows). Walk a square into the
red patch: its number falls in both windows. At zero the square is back on its
spawn point in both windows, without sliding across the floor, and the number
reads 100 again.

## Pitfalls

- **The host cannot move a player's square.** Owner fields are written by
  their owner only. To place a square, change a replicated field that its
  owner reacts to, as `deaths` does here.
- **Give a respawned square a moment of safety.** For a short time after the
  respawn the host still has the square's old position, because the owner's
  move has to travel back. Without `safe` the lava would keep burning it.
- **Call the teleport when a position jumps.** Without `player_teleport` the
  other windows blend from the old position to the new one and show the square
  sliding through everything in between.
- **A callback does not run for a first value.** `player_born` shows the
  health a square arrives with; the edge only reports later changes.
- **Damage here trusts the reported position.** The host tests where each
  player says their square is. When that must not be trusted, move to
  [server authority and prediction](../../kit/quickstart-sim.md).

## Related

- Damage that a player causes (a shot, a hit): the same fields, changed from a
  [command](commands.md)'s rule instead of from the host step.
- Health, armour and timed states as ready-made parts:
  [`godot:play`](../../kit/play.md) and [`kit/combat`](../../kit/combat.md).
- Reading places and areas from the scene:
  [level nodes](../../kit/boot.md#level-nodes).
