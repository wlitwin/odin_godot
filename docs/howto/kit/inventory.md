<!-- howto: base=examples/hello_net -->
# Give players an inventory

A chest holds three gems and a key. A player next to it presses a key to
take one item into their bag; every window shows what is in the chest and in
each bag. When two players reach for the last item, one gets it and nothing
is lost or copied.

Starts from [the Kit core](core.md). It uses `kit/items` for the slots and
[a command](commands.md) for the taking.

## The pieces

| Piece | What it is |
| --- | --- |
| An item kind | a number (`GEM`, `KEY`) with a name and a stack size, registered in a table on every window |
| A slot | one kind and a count, four bytes |
| An inventory | a fixed array of slots in a `replicate` field |
| Moving items | `kitems.transfer`, called by the host inside a command's rule |

## 1. Item kinds and the table

**In `scripts/hello.odin`**

```odin
// The kinds of item. The numbers travel in every slot; the names and stack
// sizes do not, so every window registers the same table in _ready.
GEM :: kitems.Item_Id(1)
KEY :: kitems.Item_Id(2)
```

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The chest's scene, registered as network entity type 2.
    chest_scene:   gd.Packed_Scene `gd:"entity=Chest:2"`,
    // The item kinds: name and how many fit in one slot.
    items:         kitems.Table,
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

    kitems.items_register(&self.items, GEM, "gem", 99) // up to 99 gems in a slot
    kitems.items_register(&self.items, KEY, "key", 1) // keys do not stack
}
```

**In `scripts/hello.odin`**

```odin
// Runs when the game node is freed, before Kit cleans up: release what this
// script allocated itself.
hello_net_finalize :: proc(self: ^HelloNet) {
    kitems.table_destroy(&self.items)
}
```

## 2. A bag on the player

**In `scripts/actors/player.odin`**

```odin
Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    list:   gd.Label `gd:"onready=Bag"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
    pid:    u8 `gd:"replicate"`, // the seat this square belongs to (its color)
    // What this player carries: four slots, each one kind of item and a
    // count. The host is the only one who changes it.
    bag:    [4]kitems.Slot `gd:"replicate"`,
}
```

**In `scripts/actors/player.odin`**

```odin
import gd "godot:godot"
import kitems "godot:kit/items"
import knet "godot:kit/net"
```

Add a **Label** named `Bag` under the root of `player.tscn`:

**In `player.tscn`**

```ini
[node name="Bag" type="Label" parent="."]
offset_left = -80.0
offset_top = -34.0
offset_right = 80.0
offset_bottom = -11.0
horizontal_alignment = 1
```

## 3. The chest and the rule for taking

**New file `scripts/chest.odin`**

```odin
//gd:extends Node2D
//gd:class Chest
package hello_net

import gd "godot:godot"
import kitems "godot:kit/items"
import knet "godot:kit/net"

REACH :: f32(40) // how close a square must stand to take from the chest, in pixels

// A chest with four slots that players take items from.
Chest :: struct {
    owner:  gd.Node2d,
    list:   gd.Label `gd:"onready=Contents"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"replicate,position"`,
    slots:  [4]kitems.Slot `gd:"replicate"`,
}

// "One item from this slot, please." The host runs the rule. The transfer
// moves the item into the asker's bag only if it fits there, so an item is
// never lost and never copied; when two players ask for the last item, the
// second finds the slot empty and is refused.
@(gd_command = knet.ACTION_ANY_SEAT)
chest_take :: proc(self: ^Chest, game: ^HelloNet, by: knet.Player_Id, slot: i32) -> bool {
    player, found := player_owned_by(&game.boot, by)

    if !found || slot < 0 || int(slot) >= len(self.slots) {
        return false
    }

    if abs(player.x - self.x) > REACH || abs(player.y - self.y) > REACH {
        return false
    }

    return kitems.transfer(&game.items, self.slots[:], int(slot), player.bag[:], 1) > 0
}

// Runs on every window when the chest's contents change, and when the chest
// first appears there.
@(gd_hook)
chest_slots_edge :: proc(game: ^HelloNet, self: ^Chest, old, new: [4]kitems.Slot) {
    gd.set_text(self.list, slots_text(game, self.slots[:]))
}

@(gd_hook)
chest_born :: proc(game: ^HelloNet, self: ^Chest, id: knet.Net_Id, owner: knet.Player_Id) {
    gd.set_text(self.list, slots_text(game, self.slots[:]))
}
```

**New file `chest.tscn`**

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/chest.odin" id="1_chest"]

[node name="Chest" type="Node2D"]
script = ExtResource("1_chest")

[node name="Skin" type="Polygon2D" parent="."]
color = Color(0.55, 0.38, 0.2, 1)
polygon = PackedVector2Array(-16, -10, 16, -10, 16, 10, -16, 10)

[node name="Contents" type="Label" parent="."]
offset_left = -80.0
offset_top = 12.0
offset_right = 80.0
offset_bottom = 35.0
horizontal_alignment = 1
```

Assign `chest.tscn` to **Chest Scene** on the root node of `hello.tscn`:

**In `hello.tscn`**

```ini
[gd_scene load_steps=3 format=3]
```

**In `hello.tscn`**

```ini
[ext_resource type="PackedScene" path="res://chest.tscn" id="3_chest"]
```

**In `hello.tscn`**

```ini
chest_scene = ExtResource("3_chest")
```

## 4. Fill the chest, ask, and show

Add an input action named `use` in **Project > Project Settings > Input
Map** and give it the E key.

**In `scripts/hello.odin`**

```odin
// The host puts one chest in the middle with three gems and a key.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing || len(chest_all(&self.boot)) > 0 {
        return
    }

    chest, id := chest_spawn(&self.boot)
    chest.x, chest.y = 320, 180
    kitems.add(&self.items, chest.slots[:], GEM, 3)
    kitems.add(&self.items, chest.slots[:], KEY, 1)
    kboot.boot_spawn_send(&self.boot, id)
}
```

**In `scripts/hello.odin`**

```odin
    // Ask for one item from the first slot of the chest that holds something.
    if gd.is_action_just_pressed("use") {
        for chest in chest_all(&self.boot) {
            for slot, index in chest.entity.slots {
                if slot.count > 0 {
                    chest_take_cmd(&self.boot, chest.entity, i32(index))
                    break
                }
            }
        }
    }
}
```

The last brace closes `hello_net_process`.

**In `scripts/hello.odin`**

```odin
// Slots as text for a label: "gem x3, key".
slots_text :: proc(self: ^HelloNet, slots: []kitems.Slot) -> string {
    parts := make([dynamic]string, context.temp_allocator)

    for slot in slots {
        if slot.count == 1 {
            append(&parts, kitems.items_name(&self.items, slot.item))
        } else if slot.count > 1 {
            append(&parts, fmt.tprintf("%s x%d", kitems.items_name(&self.items, slot.item), slot.count))
        }
    }

    return strings.join(parts[:], ", ", context.temp_allocator)
}
```

**In `scripts/hello.odin`**

```odin
// Runs on every window when a player's bag changes.
@(gd_hook)
player_bag_edge :: proc(game: ^HelloNet, self: ^actors.Player, old, new: [4]kitems.Slot) {
    gd.set_text(self.list, slots_text(game, self.bag[:]))
}
```

**In `scripts/hello.odin`**

```odin
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
    gd.set_text(self.list, slots_text(game, self.bag[:]))
}
```

**In `scripts/hello.odin`**

```odin
import "core:fmt"
import "core:strings"
import actors "actors"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import kitems "godot:kit/items"
```

## The operations

| Call | Does | Returns |
| --- | --- | --- |
| `kitems.add(&table, slots, item, count)` | tops up stacks of that kind, then fills empty slots | how many went in |
| `kitems.remove(slots, item, count)` | takes that kind from anywhere | how many came out |
| `kitems.count_of(slots, item)` | counts that kind | the total |
| `kitems.take(slots, index, count)` | takes from one slot | what came out |
| `kitems.put(&table, slots, index, item, count)` | puts into one slot | how many went in |
| `kitems.transfer(&table, from, index, to, count)` | moves from one slot of one inventory into another inventory; what does not fit stays | how many moved |

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `kitems.items_register` | every window | once, at start |
| `chest_take_cmd` | the window that pressed the key | at the key press |
| `chest_take` and `kitems.transfer` | the host | when the request arrives |
| `chest_slots_edge`, `player_bag_edge` | every window | when the slots change |

## Check it

Build and [run two windows](core.md#run-two-windows). Stand both squares at
the chest and press E in both: the chest's list shrinks, the bags grow, and
both windows show the same. Three gems and one key leave the chest, no more.

## Pitfalls

- **Move items with one call on the host.** `transfer` takes from one
  inventory and gives to the other together, and puts back what does not
  fit. Removing in one place and adding in another, in separate steps, is how
  items get lost or copied.
- **The table is not sent.** A slot carries the kind's number. Every build
  must register the same kinds with the same numbers; change them only
  together with the game's version.
- **Free the table.** It owns the names. Release it in `<game>_finalize`.
- **The slot index comes from the asker.** Check that it is in range, as the
  rule does, before using it.
- **Bags have a size.** A full bag takes nothing; `transfer` then returns 0
  and the rule refuses, so the item stays in the chest.

## Related

- Items with a shape that have to fit a grid, and using items in the
  simulation: [`kit/items`](../../kit/items.md).
- A dialog that shows "waiting" until the host has answered:
  [action receipts](../../kit/net.md#action-receipts).
- Items lying in the world: [pickups](pickups.md).
