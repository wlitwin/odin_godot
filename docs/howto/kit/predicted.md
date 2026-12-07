<!-- howto: base=examples/hello_net -->
# Make an action feel instant

A flag stands in the middle. The first player to press a key holds it. The
pressing player sees the flag take their colour on that frame, with no wait
for the host; if another player was faster, the flag switches to that
player's colour a moment later and a line says why.

Starts from [the Kit core](core.md). It is [a command](commands.md) with one
word added.

## Waiting and predicting

| | Plain command | Predicted command (this page) |
| --- | --- | --- |
| The asking window shows the result | after the host's answer, one round trip later | at the key press |
| If the host refuses | nothing ever changed | the change is taken back |
| The rule may read | its entity, the game, anything on the host | its own entity and the values sent with the request |
| Choose it for | things that need the host's knowledge: reach, another player's state | things the asking window can judge from the entity itself |

## 1. The entity and its predicted rule

**New file `scripts/flag.odin`**

```odin
//gd:extends Node2D
//gd:class Flag
package hello_net

import gd "godot:godot"
import knet "godot:kit/net"

// A flag the first player to ask for it holds.
Flag :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"replicate,position"`,
    holder: u8 `gd:"replicate"`, // the number of the player who holds it; 0 while it is free
}

// "The flag is mine." Predicted: the asking window runs this rule itself at
// the key press and shows the result at once, while the request travels to
// the host. The host runs the same rule on its own values. If it refuses,
// the asking window gets the host's values back.
//
// A predicted rule may read and change only its own entity and the values
// passed to it, because that is all that can be put back.
@(gd_command = knet.ACTION_ANY_SEAT_PREDICTED)
flag_claim :: proc(self: ^Flag, by: knet.Player_Id) -> bool {
    if self.holder != 0 {
        return false
    }

    self.holder = u8(by)
    return true
}

// Runs on every window when the holder changes, including a change this
// window predicted and a change back when the host refused it.
@(gd_hook)
flag_holder_edge :: proc(self: ^Flag, old, new: u8) {
    flag_show(self)
}

@(gd_hook)
flag_born :: proc(game: ^HelloNet, self: ^Flag, id: knet.Net_Id, owner: knet.Player_Id) {
    flag_show(self)
}

flag_show :: proc(self: ^Flag) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, self.holder == 0 ? gd.Color{1, 1, 1, 1} : hues[int(self.holder) % 4])
}
```

| Marker | Who may ask | Asking window |
| --- | --- | --- |
| `@(gd_command)` | the entity's owner | waits |
| `@(gd_command = knet.ACTION_OWNER_PREDICTED)` | the entity's owner | predicts |
| `@(gd_command = knet.ACTION_ANY_SEAT)` | any player | waits |
| `@(gd_command = knet.ACTION_ANY_SEAT_PREDICTED)` | any player | predicts |

**New file `flag.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/flag.odin" id="1_flag"]

[node name="Flag" type="Node2D"]
script = ExtResource("1_flag")

[node name="Skin" type="Polygon2D" parent="."]
color = Color(1, 1, 1, 1)
polygon = PackedVector2Array(-2, 14, -2, -14, 16, -7, 2, 0, 2, 14)
```

## 2. Register it, ask, and hear a refusal

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The flag's scene, registered as network entity type 2.
    flag_scene:    gd.Packed_Scene `gd:"entity=Flag:2"`,
    // A line of text for this window only.
    hint:          gd.Label `gd:"onready=Hint"`,
}
```

Assign `flag.tscn` to **Flag Scene** on the root node of `hello.tscn`, and
add a **Label** named `Hint`:

**In `hello.tscn`**

```ini
[gd_scene load_steps=3 format=3]
```

**In `hello.tscn`**

```ini
[ext_resource type="PackedScene" path="res://flag.tscn" id="3_flag"]
```

**In `hello.tscn`**

```ini
flag_scene = ExtResource("3_flag")
```

**In `hello.tscn`**

```ini
[node name="Hint" type="Label" parent="."]
offset_left = 8.0
offset_top = 332.0
offset_right = 400.0
offset_bottom = 355.0
```

Add an input action named `use` in **Project > Project Settings > Input
Map** and give it the E key.

**In `scripts/hello.odin`**

```odin
    // Ask for the flag. This window's flag changes color during this call;
    // the host's answer arrives later and either agrees or takes it back.
    if gd.is_action_just_pressed("use") {
        for flag in flag_all(&self.boot) {
            flag_claim_cmd(&self.boot, flag.entity)
        }
    }
}
```

The last brace closes `hello_net_process`.

**In `scripts/hello.odin`**

```odin
// The host puts one flag in the middle of the floor.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing || len(flag_all(&self.boot)) > 0 {
        return
    }

    flag, id := flag_spawn(&self.boot)
    flag.x, flag.y = 320, 180
    kboot.boot_spawn_send(&self.boot, id)
}
```

**In `scripts/hello.odin`**

```odin
// The host refused a request this window sent. The flag has already been
// put back to the host's values; say why.
@(gd_hook)
hello_net_command_rejected :: proc(
    self: ^HelloNet,
    seq: knet.Intent_Seq,
    entity: knet.Net_Id,
    cmd: u16,
    reason: knet.Action_Reject_Reason,
    model: knet.Action_Model,
) {
    gd.set_text(self.hint, "Someone else was faster")
}
```

## What happens when two players press together

| Moment | The slower player's window | The host |
| --- | --- | --- |
| Key press | runs `flag_claim`: the flag is theirs, in their colour | |
| The faster request arrives | | runs `flag_claim`: accepted |
| The slower request arrives | | runs `flag_claim`: `holder` is taken, refused |
| The answer arrives | `holder` is set to the host's value; `flag_holder_edge` shows the other colour; `hello_net_command_rejected` runs | |

## Check it

Build, then start both windows with a slow connection so the wait is visible:

```sh
$GODOT --path . -- --role=host --latency=150 &
$GODOT --path . -- --role=join --latency=150
```

Press E in the joining window: the flag changes colour at once, although the
answer takes a third of a second.

## Pitfalls

- **A predicted rule cannot look at the game.** The build refuses a `game`
  parameter on it: the asking window runs the rule too, and only the entity's
  own fields can be put back. A check that needs another entity (is the player close enough?)
  belongs in a plain command.
- **Keep the rule free of side effects.** No sounds, no spawns, no other
  entity. It runs on the asking window, again on the host, and again when a
  prediction is replayed. Put what follows an accepted request in the
  `<command>_then` hook, which runs once, on the host.
- **Present from the field, not from the key press.** Colour the flag in the
  change callback. Then the prediction, the confirmation and a correction all
  look right without special cases.
- **A correction is visible.** For a moment the slower player saw something
  that did not happen. Predict where a wrong guess is rare and cheap; let
  purchases and anything irreversible wait for the host.

## Related

- The waiting form and its hooks: [ask the host to do something](commands.md).
- Predicting movement, where the host moves everyone:
  [the simulation core](core-sim.md).
- The rules in full: [`kit/net`: commands](../../kit/net.md#commands).
