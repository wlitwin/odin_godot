<!-- howto: base=examples/hello_net -->
# Chat and announcements

The core already has a chat box. This page gives it a key, keeps the arrow
keys from moving your square while you type, and has the host announce who
joined and who left.

Starts from [the Kit core](core.md).

## What the core already does

| Part | Behaviour without any code |
| --- | --- |
| The chat box | Shown during play; click it, type, press Enter to send. |
| A sent line | Goes to the host, which sends it to everyone with the speaker's name, so every window shows the lines in the same order. |
| The log | The last 64 lines are kept. |

## 1. A key for chat

Add an input action named `chat` in **Project > Project Settings > Input
Map** and give it the Enter key. One call per frame handles it, and tells you
whether the player is typing.

**In `scripts/hello.odin`**

```odin
    // The chat key opens the chat box and Escape closes it. `typing` is true
    // while the keyboard belongs to the chat box.
    typing := kboot.boot_keys_frame(&self.boot, "chat", "", "ui_cancel")

    player, mine := player_mine(&self.boot)

    if !mine || typing {
        return
    }

    move := gd.get_vector("move_left", "move_right", "move_up", "move_down") * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632)
    player.y = clamp(player.y + move.y, 8, 352)
}
```

`kboot.boot_keys_frame` takes three action names: the key that opens chat, the
key that shows the scoreboard ([scoreboard](scoreboard.md)) and the key that
leaves the chat box. An empty name skips that key. `ui_cancel` is Godot's
built-in Escape action.

## 2. Announce joins and leaves

Only the host writes a system line. `_then` hooks run on the host.

**In `scripts/hello.odin`**

```odin
import "core:fmt"
import actors "actors"
import gd "godot:godot"
```

**In `scripts/hello.odin`**

```odin
// Runs on the host when a player joins.
@(gd_hook)
hello_net_player_joined_then :: proc(self: ^HelloNet, id: knet.Player_Id, rejoin: bool) {
    // Keep what the default does: a square for a player who is new.
    if kboot.boot_late_joiner(&self.boot, id, rejoin) {
        hello_net_spawn_avatar(self, id)
    }

    // Send the newcomer the chat so far, then tell everyone.
    kcomms.comms_catchup(&self.comms, id)

    if player, found := ksess.session_player(&self.ses, id); found {
        kcomms.comms_system(&self.comms, fmt.tprintf("%s %s", player.name, rejoin ? "is back" : "joined"))
    }
}
```

**In `scripts/hello.odin`**

```odin
// Runs on the host when a player's connection ends.
@(gd_hook)
hello_net_player_left_then :: proc(self: ^HelloNet, id: knet.Player_Id) {
    if player, found := ksess.session_player(&self.ses, id); found {
        kcomms.comms_system(&self.comms, fmt.tprintf("%s left", player.name))
    }
}
```

`comms_catchup` sends the lines said so far to one player, so a newcomer does
not start with an empty chat.

## Say something from code

| Call | Who may call it | Shown as |
| --- | --- | --- |
| `kcomms.comms_say(&self.comms, "gg")` | any player | `Name: gg` |
| `kcomms.comms_system(&self.comms, "Round 2")` | the host | `Round 2` |
| `kcomms.comms_ping(&self.comms, kind, {x, y, 0})` | any player | not text: a marker your game draws ([`kit/comms`](../../kit/comms.md)) |

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `kboot.boot_keys_frame` | every window | every frame |
| `hello_net_player_joined_then`, `hello_net_player_left_then` | the host | when a player joins or leaves |
| the chat box's send | the window that typed | on Enter |

## Check it

Start the windows with names:

```sh
$GODOT --path . -- --role=host --name=Ada &
$GODOT --path . -- --role=join --name=Grace
```

Both windows show `Grace joined`. Press Enter in one, type a line, press
Enter: both show it with the name in front. While the chat box has the
keyboard, the arrow keys do not move the square.

## Pitfalls

- **Writing `_player_joined_then` replaces the default.** Keep the
  `boot_late_joiner` lines, or players who join during play get no square.
- **`comms_system` on a client does nothing.** Announce from a `_then` hook,
  the host step, or a command's rule.
- **Chat text comes from other players.** Show it as plain text. A line is cut
  at 240 bytes.
- **Gate your own keys on `typing`.** Any key your game reads directly (a
  `use` key, a fire button) should be skipped while the player types.

## Related

- Your own chat box or lobby scene instead of the stock ones:
  [the shared widgets](../../libraries/ui.md#adopting-your-own-scenes).
- Markers and the full message rules: [`kit/comms`](../../kit/comms.md).
