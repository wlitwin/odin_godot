<!-- howto: base=examples/hello_net -->
# Keep score and show a scoreboard

A square standing on the hill scores a point a second. Holding Tab shows a
scoreboard with every player's ping and points.

Starts from [the Kit core](core.md). Scores are session stats: named counters
per player that the host changes and every window receives. The stock
scoreboard shows them without further code.

## Stat or field?

| Value | Keep it in | Why |
| --- | --- | --- |
| Points, kills, deaths, wins | a session stat | Belongs to the player, survives their square being removed or their connection dropping, and appears on the scoreboard. |
| Health, ammunition, position | a field on an entity | Belongs to a thing in the world and changes often. |

## 1. Where the hill is

**In `hello.tscn`**

```ini
[node name="Hill" type="Marker2D" parent="."]
position = Vector2(320, 180)

[node name="Look" type="Polygon2D" parent="Hill"]
z_index = -5
color = Color(0.25, 0.45, 0.3, 1)
polygon = PackedVector2Array(-40, -40, 40, -40, 40, 40, -40, 40)
```

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The hill's place: a Marker2D in hello.tscn, read once into `hill_at`.
    hill:          gd.Node2d `gd:"onready=Hill"`,
    hill_at:       [2]f32,
    // Host only: the "points" column of the scoreboard, and the network
    // ticks counted in the current second.
    points:        ksess.Stat_Col,
    ticks:         int,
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

    if hill, report := authoring.level_point(self.hill); report.error == .None {
        self.hill_at = hill.position
    }
}
```

**In `scripts/hello.odin`**

```odin
import actors "actors"
import "godot:authoring"
import gd "godot:godot"
```

## 2. Score on the host

**In `scripts/hello.odin`**

```odin
SPEED :: f32(160) // pixels per second
HILL_REACH :: f32(40) // a square this close to the hill's centre scores, in pixels
```

**In `scripts/hello.odin`**

```odin
// The host's fixed step: once a second, every square on the hill scores a point.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing {
        return
    }

    self.ticks += 1

    if self.ticks < ksess.session_tick_hz(&self.ses) {
        return
    }

    self.ticks = 0
    // Asking for a column by name creates it the first time.
    self.points = ksess.session_stat_column(&self.ses, "points")

    for player in player_all(&self.boot) {
        if abs(player.entity.x - self.hill_at.x) <= HILL_REACH && abs(player.entity.y - self.hill_at.y) <= HILL_REACH {
            ksess.session_stat_add(&self.ses, player.owner, self.points, 1)
        }
    }
}
```

| Call | Use |
| --- | --- |
| `ksess.session_stat_column(&self.ses, "points")` | Host: the column of that name, created the first time. |
| `ksess.session_stat_add(&self.ses, player, column, 1)` | Host: add to a player's counter. |
| `ksess.session_stat_set(&self.ses, player, column, 0)` | Host: set it. |
| `ksess.session_stat_find(&self.ses, "points")` | Any window: the column and whether it exists yet. |
| `ksess.session_stat(&self.ses, player, column)` | Any window: read a counter. |

## 3. Show the scoreboard

Add an input action named `scores` in **Project > Project Settings > Input
Map** and give it the Tab key.

**In `scripts/hello.odin`**

```odin
    hello_net_frame(self, delta, knet.now_s())

    // Holding the `scores` key shows the scoreboard.
    kboot.boot_keys_frame(&self.boot, "", "scores")
```

The first argument of `kboot.boot_keys_frame` is the chat key
([chat](chat.md)); pass both names when you have both.

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `hello_net_host_step` | the host | every network tick |
| `kboot.boot_keys_frame` | every window | every frame |
| reading a stat | any window | any time |

Stats reach the other windows about twice a second, so a scoreboard can be up
to half a second behind.

## Check it

Build and [run two windows](core.md#run-two-windows). Stand on the green
patch for a few seconds, then hold Tab in either window: the board lists both
players with their ping and points.

## Pitfalls

- **Only the host writes stats.** `session_stat_add` on a client stops the
  program with an assertion.
- **A column made on the host is not known by number elsewhere.** On other
  windows, look the column up by name with `session_stat_find` each time you
  read it.
- **Stats are not instant.** For something that must show the same frame it
  changes (a health bar), use a `replicate` field.
- **Column 0 is `ping`.** The session fills it in for every player.

## Related

- Your own scoreboard scene instead of the stock one:
  [the shared widgets](../../libraries/ui.md#adopting-your-own-scenes).
- Stats in full: [`kit/session`: roster, moderation, stats](../../kit/session.md#roster-moderation-stats).
- Values that each player chooses for themselves (a colour, ready or not):
  [player profiles](../../kit/session.md#typed-player-profiles).
