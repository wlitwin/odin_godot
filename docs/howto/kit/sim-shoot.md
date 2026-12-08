<!-- howto: base=examples/hello_sim -->
# Shoot in a simulation game

A player holds a key and a beam leaves their square the way they last moved,
twice a second. It hits the first other square on its line, and that square's
hit count goes up on every screen. The server decides, against what the
shooter saw.

Starts from [the simulation core](core-sim.md), where the server moves every
square. The same shot with the Kit core, where each window moves its own, is
[shoot with an instant hit](hitscan.md).

## The idea

In the simulation core a key is not a request. It is part of the input the
window sends for each tick, and the tick procedure turns input into state on
the server and, ahead of it, in the player's own window. So firing has three
parts:

| Part | Where | What it may do |
| --- | --- | --- |
| The key | `@(gd_sample)`: this window, once per tick | fill the input |
| The shot leaves | `@(gd_tick)`: the server, and the owner's window as prediction | change simulated fields, and report that it fired |
| The shot hits | `<tick>_then`: the server only, once | decide the hit and change the game |

The tick cannot refuse anything and runs again whenever ticks are replayed,
so it only keeps the reload time and says `fired`. The hit is decided once,
in the hook that runs on the server alone.

The server judges a moment the shooter already saw. Between
`ksim.lane_rewound_begin` and `ksim.lane_rewound_end` every other square
stands where the shooter's window drew it. With 120 ms of latency each way
that is about 65 pixels from where the server has a walking square.

## 1. The key in the input, the reload in the state

**In `scripts/actors/player.odin`**

```odin
@(gd_input)
Player_Input :: struct {
    move: [2]i8 `gd:"range=-1:1"`,
    fire: u8 `gd:"range=0:1"`, // 1 while the fire key is held
}

Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    count:  gd.Label `gd:"onready=Hits"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"predict,interp,position"`,
    // The way this square last moved, and the ticks until it may fire again.
    // Both decide what a tick does, so both are simulated state.
    facing: [2]i8 `gd:"predict"`,
    reload: u8 `gd:"predict"`,
    pid:    u8 `gd:"replicate"`, // delta lane, as in hello_net
    hits:   u8 `gd:"replicate"`, // how often this square has been hit; the server counts
}

STEP :: f32(160.0 / 60.0) // px per tick at the lane's 60 Hz
RELOAD_TICKS :: 30 // half a second between shots
```

`facing` and `reload` are tagged `predict` because the tick reads them: the
owner's window has to arrive at the same values as the server.

**In `scripts/actors/player.odin`**

```odin
// The simulation step. It runs on the authority to decide the real position,
// on the owning window as prediction, and again during every resimulation, so
// it must be pure: it reads the fields and the input and writes only the
// fields. Kit reconciles mispredictions and smooths the correction with no code
// here, and the node shows the smoothed result.
//
// A tick cannot refuse anything. It reports that a shot left this tick, and
// the server decides what the shot hit in player_tick_then.
@(gd_tick)
player_tick :: proc(self: ^Player, input: Player_Input) -> (fired: bool) {
    self.x = clamp(self.x + f32(input.move[0]) * STEP, 8, 632)
    self.y = clamp(self.y + f32(input.move[1]) * STEP, 8, 352)

    if input.move != {} {
        self.facing = input.move
    }

    if self.reload > 0 {
        self.reload -= 1
    }

    if input.fire != 0 && self.reload == 0 && self.facing != {} {
        self.reload = RELOAD_TICKS
        fired = true
    }

    return
}
```

Add an input action named `fire` in **Project > Project Settings > Input
Map** and give it the Space key, then fill the input from it:

**In `scripts/hello.odin`**

```odin
hello_sample :: proc(self: ^HelloSim, tick: u64, input: ^actors.Player_Input) {
    input^ = {}

    if gd.is_action_pressed("move_right") {
        input.move[0] += 1
    }

    if gd.is_action_pressed("move_left") {
        input.move[0] -= 1
    }

    if gd.is_action_pressed("move_down") {
        input.move[1] += 1
    }

    if gd.is_action_pressed("move_up") {
        input.move[1] -= 1
    }

    if gd.is_action_pressed("fire") {
        input.fire = 1
    }
}
```

## 2. Decide the hit on the server

**In `scripts/hello.odin`**

```odin
import actors "actors"
import "core:fmt"
import "core:math/linalg"
import gd "godot:godot"
```

**In `scripts/hello.odin`**

```odin
ENV :: "HELLO" // the launch-setting prefix: HELLO_ROLE or --role, and so on
RANGE :: f32(400) // how far a beam reaches, in pixels
HIT_REACH :: f32(12) // a beam hits a square whose centre is this close to its line
```

**In `scripts/hello.odin`**

```odin
// Runs on the server for a tick in which a square fired, once, and never when
// ticks are run again. The shooter aimed at squares as their window drew
// them, a moment in the past: between the two rewind calls every other
// square stands where that window showed it.
@(gd_hook)
player_tick_then :: proc(game: ^HelloSim, self: ^actors.Player, by: knet.Player_Id, fired: bool) {
    if !fired {
        return
    }

    from := [2]f32{self.x, self.y}
    toward := linalg.normalize([2]f32{f32(self.facing[0]), f32(self.facing[1])})
    hit: ^actors.Player
    hit_at := RANGE

    ksim.lane_rewound_begin(&game.lane, by)

    for player in player_all(&game.boot) {
        target := player.entity

        if target == self {
            continue
        }

        offset := [2]f32{target.x, target.y} - from
        along := linalg.dot(offset, toward)
        beside := abs(offset.x * toward.y - offset.y * toward.x)

        if along < 0 || along > hit_at || beside > HIT_REACH {
            continue
        }

        hit = target
        hit_at = along
    }

    ksim.lane_rewound_end(&game.lane)

    // The squares are back in the present. The count is not simulated state,
    // so it changes here, on the server, and is replicated.
    if hit != nil {
        hit.hits += 1
    }
}
```

The shooter's own square is not rewound and needs no claim from the window:
the server simulated it, so `self.x` and `self.y` are where it stood on the
tick the shot left.

## 3. Show the count

Add a **Label** named `Hits` under the root of both player scenes:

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

**In `player_diamond.tscn`**

```ini
[node name="Hits" type="Label" parent="."]
offset_left = -20.0
offset_top = -34.0
offset_right = 20.0
offset_bottom = -11.0
text = "0"
horizontal_alignment = 1
```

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
player_born :: proc(game: ^HelloSim, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
    // A square that reaches this window with hits already counted.
    gd.set_text(self.count, fmt.tprint(self.hits))
}
```

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `hello_sample` | each window | once per tick, to read the keys |
| `player_tick` | the server; the owner's window as prediction; again when ticks are replayed | every tick |
| `player_tick_then` | the server | once for a tick, never on a replay |
| `player_hits_edge` | every window | when the new count arrives |

## Check it

Build and start two windows with latency:

```sh
$GODOT --path . -- --role=host --latency=120 &
$GODOT --path . -- --role=join --latency=120
```

Walk one square up and down. In the other window, tap toward it so the
square faces it, and hold Space as the moving square crosses your line. The
count above the moving square goes up for each shot that was on target on
your screen.

## Pitfalls

- **Do not decide the hit in the tick.** The tick runs in the owner's window
  as a guess and again on every replay. A hit counted there is counted many
  times, and by the wrong machine.
- **What the tick reads must be simulated state.** A reload time in an
  untagged field would differ between the server and the window that
  predicts, and the two would disagree about when a shot left.
- **Only simulated positions are rewound.** Fields tagged `predict` have a
  history. A `replicate` field such as the hit count is read as it is now,
  which is what you want for health: a square that is already out cannot be
  hit again.
- **The rewind has a limit.** The server goes back as far as the shooter's
  measured connection makes believable, a quarter of a second at most by
  default. A window cannot claim a longer delay to shoot further into the
  past.
- **Change nothing between the two rewind calls.** Read, note the result,
  and apply it after `lane_rewound_end`.
- **Every build must agree.** The input and the simulated fields are part of
  what the players exchange; players with and without this change are
  refused at the join.

## Related

- A shot that flies and can be dodged, shown at once in the shooter's
  window: the section "Predicted spawns" of [`kit/sim`](../../kit/sim.md).
- How far the server rewinds and why: the section "Lag compensation" of
  [`kit/sim`](../../kit/sim.md).
- To draw the beam on every screen: the tick's `_fx` hook, described in
  [`kit/sim`](../../kit/sim.md) under "Defining a sim entity".
