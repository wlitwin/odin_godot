<!-- howto: base=examples/hello_net -->
# Run rounds with a shared clock

A clock at the top of every window counts a round down. When it reaches zero
the round is over, the squares stand still for three seconds, and the next
round begins. A player who joins in the middle sees the current round and
time at once.

Starts from [the Kit core](core.md). The state of the match is one entity that
the host spawns once and changes; every window reads it.

## 1. One entity for the state of the match

Values that describe the whole game (phase, round, time left, a team score)
go on one entity of their own. Grouping them in one struct field gives one
change callback that receives the complete old and new value.

**New file `scripts/match.odin`**

```odin
//gd:extends Label
//gd:class Match
package hello_net

import "core:fmt"
import gd "godot:godot"
import knet "godot:kit/net"

Phase :: enum u8 {
    Playing = 0,
    Over    = 1,
}

// Everything about the round that must change together. One field means one
// change callback with the whole old and new value. A replicated struct may
// not contain hidden padding, so the last byte is spelled out.
Clock :: struct {
    round:    u16,
    seconds:  u16, // left in this phase
    phase:    Phase,
    reserved: u8,
}

// The state of the match: one entity, spawned once by the host. Its scene is
// the label that shows the clock.
Match :: struct {
    owner:  gd.Label,
    net_id: knet.Net_Id,
    clock:  Clock `gd:"replicate"`,
}

// The match, once it has reached this window.
match_now :: proc(game: ^HelloNet) -> (^Match, bool) {
    rows := match_all(&game.boot)

    if len(rows) == 0 {
        return nil, false
    }

    return rows[0].entity, true
}

// Runs on every window when the clock changes.
@(gd_hook)
match_clock_edge :: proc(self: ^Match, old, new: Clock) {
    match_show(self)
}

// Runs on every window when the match first appears there.
@(gd_hook)
match_born :: proc(game: ^HelloNet, self: ^Match, id: knet.Net_Id, owner: knet.Player_Id) {
    match_show(self)
}

match_show :: proc(self: ^Match) {
    clock := self.clock

    if clock.phase == .Playing {
        gd.set_text(self.owner, fmt.tprintf("Round %d   %d", clock.round, clock.seconds))
    } else {
        gd.set_text(self.owner, fmt.tprintf("Round %d is over", clock.round))
    }
}
```

The entity's scene is the label that shows it:

**New file `match.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/match.odin" id="1_match"]

[node name="Match" type="Label"]
offset_left = 220.0
offset_top = 6.0
offset_right = 420.0
offset_bottom = 29.0
horizontal_alignment = 1
script = ExtResource("1_match")
```

## 2. Register it, and let a designer set the round length

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The match's scene, registered as network entity type 2.
    match_scene:   gd.Packed_Scene `gd:"entity=Match:2"`,
    // How long a round lasts, in seconds; set in the Inspector.
    round_seconds: i32 `gd:"export,range=1:600,default=60"`,
    // Network ticks the host has counted in the current second.
    ticks:         int,
}
```

Assign `match.tscn` to **Match Scene** on the root node of `hello.tscn`:

**In `hello.tscn`**

```ini
[gd_scene load_steps=3 format=3]
```

**In `hello.tscn`**

```ini
[ext_resource type="PackedScene" path="res://match.tscn" id="3_match"]
```

**In `hello.tscn`**

```ini
match_scene = ExtResource("3_match")
```

## 3. Count on the host

The host's step runs once per network tick, so it is the clock every window
agrees on. Count ticks; never count frames or add up `delta`.

**In `scripts/hello.odin`**

```odin
SPEED :: f32(160) // pixels per second
BREAK_SECONDS :: 3 // the pause between rounds
```

**In `scripts/hello.odin`**

```odin
// The host's fixed step: start the match, then count it down.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing {
        return
    }

    match, found := match_now(self)

    if !found {
        fresh, id := match_spawn(&self.boot)
        fresh.clock = {
            round   = 1,
            seconds = u16(self.round_seconds),
            phase   = .Playing,
        }
        kboot.boot_spawn_send(&self.boot, id)
        return
    }

    // The step runs once per network tick; one second is session_tick_hz of them.
    self.ticks += 1

    if self.ticks < ksess.session_tick_hz(&self.ses) {
        return
    }

    self.ticks = 0

    if match.clock.seconds > 1 {
        match.clock.seconds -= 1
        return
    }

    // The phase ran out: the round ends, or the next one begins.
    if match.clock.phase == .Playing {
        match.clock.phase = .Over
        match.clock.seconds = BREAK_SECONDS
    } else {
        match.clock = {
            round   = match.clock.round + 1,
            seconds = u16(self.round_seconds),
            phase   = .Playing,
        }
    }
}
```

## 4. Read it everywhere

Any window can read the match. Here each window stops moving its own square
while the round is over.

**In `scripts/hello.odin`**

```odin
    if !mine {
        return
    }

    // Squares stand still between rounds. Every window reads the same phase.
    if match, found := match_now(self); !found || match.clock.phase != .Playing {
        return
    }
```

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `hello_net_host_step` | the host | every network tick |
| `match_clock_edge` | every window | when a changed clock arrives |
| `match_born` | every window | when the match appears there, including for a late joiner |
| the phase test in `hello_net_process` | every window | every frame, for its own square |

## Check it

Build and [run two windows](core.md#run-two-windows). Select the root node of
`hello.tscn` and set **Round Seconds** to 5 to see a round end quickly. Both
windows show the same round and second; when the round is over, neither square
moves until the next round starts. Join with a third window during a round:
its clock starts at the current second.

## Pitfalls

- **Count ticks on the host.** A frame counter differs on every machine and a
  sum of `delta` drifts. `ksess.session_tick_hz` converts ticks to seconds.
- **Spell out padding in a replicated struct.** `Clock` ends in a `reserved`
  byte because the compiler would otherwise add an invisible one, and the
  build refuses a replicated struct with hidden bytes. Give an enum a base
  type and explicit values for the same reason: the bytes go on the wire.
- **An edge reports the net change of a frame.** Two changes inside one frame
  call it once; a change back to the same value does not call it. To report
  that something happened, change a counter such as `round`.
- **The pause is not enforced here.** Each window stops its own square. A
  player with changed code could keep moving, because positions are written
  by their owner. Enforce it on the host when that matters
  ([server authority and prediction](../../kit/quickstart-sim.md)).

## Related

- A shared timer that every window must see run smoothly between seconds:
  show `seconds` and animate locally; do not replicate fractions.
- Rules for struct fields and edges:
  [`kit/net`: field-change edges](../../kit/net.md#field-change-edges).
- Exported fields such as `round_seconds`:
  [authoring reference](../../authoring-guide.md).
