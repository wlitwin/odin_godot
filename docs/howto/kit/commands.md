<!-- howto: base=examples/hello_net -->
# Ask the host to do something

A lamp stands in the middle of the floor. A player next to it presses a key
and the lamp switches for everyone. A player who presses the key from across
the room is told they are too far away. The host decides; a client only asks.

Starts from [the Kit core](core.md). You add a lamp entity with a command, a
key, and two procedures that hear the host's answer.

## 1. The entity and its rule

A command is a procedure marked `@(gd_command)` that returns whether it
applied. It lives in the same file as the entity it changes.

**New file `scripts/lamp.odin`**

```odin
//gd:extends Node2D
//gd:class Lamp
package hello_net

import gd "godot:godot"
import knet "godot:kit/net"

REACH :: f32(40) // how close a square must stand to switch the lamp, in pixels

// A lamp any player can switch. The host owns its state.
Lamp :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"replicate,position"`,
    lit:    bool `gd:"replicate"`,
}

// The rule. The host runs it for whoever asked; a client never runs it.
// `by` is the player who asked: the host fills it in from the connection the
// request came on, so a client cannot ask in another player's name.
// Returning false refuses the request and changes nothing.
@(gd_command = knet.ACTION_ANY_SEAT)
lamp_toggle :: proc(self: ^Lamp, game: ^HelloNet, by: knet.Player_Id) -> bool {
    player, found := player_owned_by(&game.boot, by)

    if !found || abs(player.x - self.x) > REACH || abs(player.y - self.y) > REACH {
        return false
    }

    self.lit = !self.lit
    return true
}

// Show the lamp's state: when it changes, and when the lamp first appears in
// a window.
@(gd_hook)
lamp_lit_edge :: proc(self: ^Lamp, old, new: bool) {
    lamp_show(self)
}

@(gd_hook)
lamp_born :: proc(game: ^HelloNet, self: ^Lamp, id: knet.Net_Id, owner: knet.Player_Id) {
    lamp_show(self)
}

lamp_show :: proc(self: ^Lamp) {
    gd.polygon2d_set_color(self.skin, self.lit ? gd.Color{1, 0.9, 0.4, 1} : gd.Color{0.3, 0.3, 0.3, 1})
}
```

The parameters after `self` are filled in for you: `game` is the game script
and `by` is the asking player. Any parameter after those is sent with the
request (a slot number, a direction).

| Marker | Who may ask |
| --- | --- |
| `@(gd_command)` | the player who owns the entity |
| `@(gd_command = knet.ACTION_ANY_SEAT)` | any player |
| `@(gd_command = knet.ACTION_AUTHORITY)` | the host only |

**New file `lamp.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/lamp.odin" id="1_lamp"]

[node name="Lamp" type="Node2D"]
script = ExtResource("1_lamp")

[node name="Skin" type="Polygon2D" parent="."]
color = Color(0.3, 0.3, 0.3, 1)
polygon = PackedVector2Array(-10, -14, 10, -14, 10, 14, -10, 14)
```

## 2. Register the lamp and add a line of text

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The lamp's scene, registered as network entity type 2.
    lamp_scene:    gd.Packed_Scene `gd:"entity=Lamp:2"`,
    // A line of text for this window only.
    hint:          gd.Label `gd:"onready=Hint"`,
}
```

Assign `lamp.tscn` to **Lamp Scene** on the root node of `hello.tscn`, and add
a **Label** named `Hint` under it:

**In `hello.tscn`**

```ini
[gd_scene load_steps=3 format=3]
```

**In `hello.tscn`**

```ini
[ext_resource type="PackedScene" path="res://lamp.tscn" id="3_lamp"]
```

**In `hello.tscn`**

```ini
lamp_scene = ExtResource("3_lamp")
```

**In `hello.tscn`**

```ini
[node name="Hint" type="Label" parent="."]
offset_left = 8.0
offset_top = 332.0
offset_right = 400.0
offset_bottom = 355.0
```

The host spawns the lamp once play has begun:

**In `scripts/hello.odin`**

```odin
// The host puts one lamp in the middle of the floor.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing || len(lamp_all(&self.boot)) > 0 {
        return
    }

    lamp, id := lamp_spawn(&self.boot)
    lamp.x, lamp.y = 320, 180
    kboot.boot_spawn_send(&self.boot, id)
}
```

## 3. Send the request

Add an input action named `use` in **Project > Project Settings > Input Map**
and give it the E key. The build generated `lamp_toggle_cmd` from the rule;
call it when the key goes down.

**In `scripts/hello.odin`**

```odin
    player.x = clamp(player.x + move.x, 8, 632)
    player.y = clamp(player.y + move.y, 8, 352)

    // Ask the host to switch the lamp. On a client the call only sends the
    // request: `lit` changes when the host's answer arrives.
    if gd.is_action_just_pressed("use") {
        for lamp in lamp_all(&self.boot) {
            outcome := lamp_toggle_cmd(&self.boot, lamp.entity)

            // On the host the rule has already run, and this is its answer.
            if outcome.state == .Rejected {
                gd.set_text(self.hint, "Too far from the lamp")
            }
        }
    }
}
```

## 4. Hear the answer

On a client the answer comes later, through two hooks on the game script.

**In `scripts/hello.odin`**

```odin
// The host's answer to a request this window sent, when it refused.
@(gd_hook)
hello_net_command_rejected :: proc(
    self: ^HelloNet,
    seq: knet.Intent_Seq,
    entity: knet.Net_Id,
    cmd: u16,
    reason: knet.Action_Reject_Reason,
    model: knet.Action_Model,
) {
    gd.set_text(self.hint, reason == .Predicate ? "Too far from the lamp" : "The host did not answer")
}

// The host's answer when it accepted.
@(gd_hook)
hello_net_command_confirmed :: proc(
    self: ^HelloNet,
    seq: knet.Intent_Seq,
    entity: knet.Net_Id,
    cmd: u16,
    model: knet.Action_Model,
) {
    gd.set_text(self.hint, "")
}
```

| `reason` | Meaning |
| --- | --- |
| `.Predicate` | The rule returned false. |
| `.Access` | This player may not use that command. |
| `.Rate` | Too many requests at once. |
| `.Stale` | The entity no longer exists. |
| `.Timeout` | No answer arrived. |

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `lamp_toggle_cmd` | the window that pressed the key | at the key press |
| `lamp_toggle` | the host | when the request arrives (at once for the host's own key) |
| `hello_net_command_rejected`, `_confirmed` | the client that asked | when the host's answer arrives |
| `lamp_lit_edge` | every window | when the new `lit` arrives |
| `lamp_born` | every window | when the lamp appears there, including for a late joiner |

## Check it

Build and [run two windows](core.md#run-two-windows). Press E from the spawn
point: the hint says you are too far. Walk to the lamp and press E: it lights
in both windows. Press E in the other window from across the room: only that
window shows the hint, and the lamp does not change.

## Pitfalls

- **Declare a command in the package of its entity.** The lamp is in the game's
  own package here because its rule reads the game (`game: ^HelloNet`). A
  command written in another package than its entity is not picked up, and the
  call to `lamp_toggle_cmd` then fails to compile.
- **The call returns before the host answers.** On a client, read the result
  from the replicated field and the hooks, never from the line after the call.
- **Check everything in the rule.** The request says which lamp and nothing
  else. Distance, cooldowns and whether the player is alive are tested by the
  host, inside the rule, from the host's own values.
- **The rule changes its own entity.** To change another entity as well
  (credit a player, spawn something), do it in the same rule through `game`,
  after every test has passed.

## Related

- A change that should show at once on the asking player's screen and be taken
  back if the host refuses: the predicted policies in
  [`kit/net`: commands](../../kit/net.md#commands).
- Something that happens on touch, with no request: [pickups](pickups.md).
- The full rules: [`kit/net`: commands](../../kit/net.md#commands) and
  [authority decisions](../../kit/net.md#authority-decisions).
