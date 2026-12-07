<!-- howto: base=examples/hello_net -->
# Shoot with an instant hit

A player presses a key and a beam leaves their square in the direction they
last moved. It hits the first other square on its line at once, and that
square's hit count goes up on every screen. The host decides, and it decides
against what the shooter saw.

Starts from [the Kit core](core.md).

## The idea

A window draws the other squares a little in the past: their positions have
to travel to it, and it smooths between the last two it received. A shot
aimed at a square on that screen then has to travel to the host. By the time
the host hears of it, the square it has is further along. At this game's
speed and with 120 ms of latency each way, that is about 50 pixels, three
times the size of a square. A host that tested the beam against the squares
as it has them would count a miss for a shot that was on target.

`ksess.session_rewound` puts the squares back where the shooter's window
showed them, runs your test, and returns them to the present.

| Step | Where | How |
| --- | --- | --- |
| The player asks to fire | their window | a command with the start point and the direction |
| The host accepts or refuses | the host | the command's rule: reload time, a believable start point |
| The beam is tested | the host | inside `session_rewound`, against the squares as the shooter saw them |
| The hit counts | the host, then every window | a `replicate` field changed after the query |

## 1. The request, and a hit counter

The request belongs to the player's entity. `reload` has no tag, so only the
host keeps it.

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
MUZZLE_SLACK :: f32(48) // how far a window's own square may be from where the host has it, in pixels

// A request to fire a beam from (ox, oy) in the direction (dx, dy). The
// window sends where its square stood when the key was pressed: the host's
// copy of that square is a moment behind. The host refuses while the square
// is reloading, and refuses a start point the square cannot have reached.
@(gd_command)
player_zap :: proc(self: ^Player, ox, oy, dx, dy: f32) -> bool {
    if self.reload > 0 || (dx == 0 && dy == 0) {
        return false
    }

    if abs(ox - self.x) > MUZZLE_SLACK || abs(oy - self.y) > MUZZLE_SLACK {
        return false
    }

    self.reload = RELOAD_TICKS
    return true
}
```

The start point travels with the request because the shooter's own square is
not rewound: the host has it where the last received position put it, a
moment behind the shooter's window. The rule limits how far the claim may be
from that.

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

## 2. Ask to fire

Add an input action named `fire` in **Project > Project Settings > Input
Map** and give it the Space key.

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The direction this window's square last moved in: where it fires.
    facing:        [2]f32,
}
```

**In `scripts/hello.odin`**

```odin
    direction := gd.get_vector("move_left", "move_right", "move_up", "move_down")
    move := direction * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632)
    player.y = clamp(player.y + move.y, 8, 352)

    if direction != {} {
        self.facing = {direction.x, direction.y}
    }

    // Ask the host to fire, from where this square stands in this window.
    if gd.is_action_just_pressed("fire") {
        actors.player_zap_cmd(&self.boot, player, player.x, player.y, self.facing.x, self.facing.y)
    }
}
```

## 3. Decide on the host, in the shooter's past

**In `scripts/hello.odin`**

```odin
import actors "actors"
import "core:fmt"
import "core:math/linalg"
import gd "godot:godot"
```

**In `scripts/hello.odin`**

```odin
SPEED :: f32(160) // pixels per second
RANGE :: f32(400) // how far a beam reaches, in pixels
HIT_REACH :: f32(12) // a beam hits a square whose centre is this close to its line
```

**In `scripts/hello.odin`**

```odin
// What one beam looks for, and what it found. session_rewound hands its
// query a single pointer, so everything the query needs is in here.
Beam :: struct {
    game:    ^HelloNet,
    shooter: ^actors.Player,
    from:    [2]f32,
    toward:  [2]f32, // unit length
    hit:     ^actors.Player, // the nearest square on the line, or nil
    hit_at:  f32, // how far along the line it is
}
```

**In `scripts/hello.odin`**

```odin
// Runs on the host after it accepted a request to fire. The shooter aimed at
// squares as their window drew them, which is where those squares were a
// moment ago. session_rewound puts every other player's square back there
// for the length of the query, so the beam is tested against what the
// shooter saw.
@(gd_hook)
player_zap_then :: proc(game: ^HelloNet, self: ^actors.Player, by: knet.Player_Id, ox, oy, dx, dy: f32) {
    beam := Beam {
        game    = game,
        shooter = self,
        from    = {ox, oy},
        toward  = linalg.normalize([2]f32{dx, dy}),
        hit_at  = RANGE,
    }

    ksess.session_rewound(&game.ses, by, &beam, proc(user: rawptr) {
        beam := cast(^Beam)user

        for player in player_all(&beam.game.boot) {
            target := player.entity

            if target == beam.shooter {
                continue
            }

            offset := [2]f32{target.x, target.y} - beam.from
            along := linalg.dot(offset, beam.toward)
            beside := abs(offset.x * beam.toward.y - offset.y * beam.toward.x)

            if along < 0 || along > beam.hit_at || beside > HIT_REACH {
                continue
            }

            beam.hit = target
            beam.hit_at = along
        }
    })

    // The squares are back where they are now. Change the game here, not
    // inside the query.
    if beam.hit != nil {
        beam.hit.hits += 1
    }
}
```

Inside the query, `target.x` and `target.y` read where the shooter saw each
square. The query only reads and notes what it found; the hit is applied
after `session_rewound` returns, when every square is back in the present.

The host's step counts the reload time down:

**In `scripts/hello.odin`**

```odin
// The host's fixed step: count each square's reload time down.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    for player in player_all(&self.boot) {
        player.entity.reload = max(player.entity.reload - 1, 0)
    }
}
```

## 4. Show the count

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
    // A square that reaches this window with hits already counted.
    gd.set_text(self.count, fmt.tprint(self.hits))
}
```

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `actors.player_zap_cmd` | the shooter's window | when the key is pressed |
| `player_zap` (the rule) | the host | when the request arrives |
| `player_zap_then` and the query | the host | right after the rule accepted |
| `player_hits_edge` | every window | when the new count arrives |

## Check it

Build and start two windows with latency, so the effect is large enough to
see:

```sh
$GODOT --path . -- --role=host --latency=120 &
$GODOT --path . -- --role=join --latency=120
```

Walk one square up and down. In the other window, stand to its side, tap
toward it once so the square faces it, and press Space each time the moving
square crosses your line. The count above the moving square goes up for each
shot that was on target on your screen.

## Pitfalls

- **The player who is hit may already be somewhere else.** The host sides
  with the shooter's screen, so a player can be hit a moment after stepping
  out of the line on their own screen. That is the usual trade for shots that
  land where they were aimed; a shorter rewind favours the target instead.
- **Only streamed positions are rewound.** Fields tagged `owner` have a
  history: other players' squares, and entities the host owns and streams.
  A `replicate` field that the host moves has none and is tested where it is
  now.
- **The shooter's own square stays in the present.** Send the start point
  with the request, as this page does, and check it.
- **The host's own shots are tested as things are.** Its screen is the
  present, so `session_rewound` runs the query without moving anything.
- **Change nothing inside the query.** Spawning, removing or writing fields
  in there would act on a world that is about to be put back. Note the
  result and apply it afterwards.
- **The history is short.** Kit keeps 16 positions per square, 0.8 seconds
  at the default rate. A shot that arrives later than that is tested against
  the oldest position kept.

## Related

- A shot that takes time to arrive and can be dodged:
  [fire projectiles](projectiles.md).
- To draw the beam on every screen, announce it as an
  [effect](effects.md) from `player_zap_then`.
- How long the rewind is and where its history comes from: the section
  "Coop lag compensation" of [`kit/session`](../../kit/session.md).
- With [the simulation core](core-sim.md) the host simulates every square
  and rewinds by tick; see the lag compensation part of
  [`kit/sim`](../../kit/sim.md).
