<!-- howto: base=examples/hello_net -->
# Save the game and load it later

The host presses a key and the whole game is written to a file. On another
day the host presses a key in the lobby and the game is there again: every
square stands where it stood, and each player who joins gets their own square
back.

Starts from [the Kit core](core.md).

## What the file holds

| In the file | Not in the file |
| --- | --- |
| every entity with all its fields, positions included | anything a window other than the host's keeps outside entity fields |
| the roster: each player's seat, name and identity | who is connected: everyone but the host starts absent |
| the scoreboard | plain fields of the game script without the `backup` tag |
| fields of the game script tagged `gd:"backup"` | |

The file is written and read with `user://`, the game's own folder, so the
same code works on desktop and in a browser.

## 1. Two keys

Add two input actions in **Project > Project Settings > Input Map**:
`save_game` with the F5 key and `load_game` with the F9 key.

**In `scripts/hello.odin`**

```odin
    hello_net_frame(self, delta, knet.now_s())

    if self.ses.is_host && kboot.boot_phase(&self.boot) == .Playing {
        self.played += delta
    }

    if gd.is_action_just_pressed("save_game") {
        hello_net_save(self)
    }

    if gd.is_action_just_pressed("load_game") {
        hello_net_load(self)
    }

    // Move this window's own square. x and y are owner-streamed fields that
    // the square's node shows, so writing them is all it takes for this
    // window and every other window to see the move.
    player, mine := player_mine(&self.boot)

    if !mine {
        return
    }

    move := gd.get_vector("move_left", "move_right", "move_up", "move_down") * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632)
    player.y = clamp(player.y + move.y, 8, 352)
}
```

**In `scripts/hello.odin`**

```odin
    if gd.is_action_just_pressed("load_game") {
        hello_net_load(self)
    }

    // Move this window's own square. x and y are owner-streamed fields that
    // the square's node shows, so writing them is all it takes for this
    // window and every other window to see the move.
    player, mine := player_mine(&self.boot)

    if !mine {
        return
    }

    move := gd.get_vector("move_left", "move_right", "move_up", "move_down") * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632)
    player.y = clamp(player.y + move.y, 8, 352)
}
```

Both checks come before the code that moves the square: in the lobby there
is no square yet, and that is where the game is loaded.

## 2. Save

**In `scripts/hello.odin`**

```odin
SPEED :: f32(160) // pixels per second
SAVE_PATH :: "user://hello.save" // the game's own folder, on every platform
SAVE_VERSION :: u16(1) // raise it when this build can no longer load an older build's file
```

**In `scripts/hello.odin`**

```odin
// The host writes the whole game to one file: every entity with its fields,
// the roster, the scores, and the fields tagged `backup`. Returns whether a
// file was written; it is not in any window but the host's.
@(gd_method)
hello_net_save :: proc(self: ^HelloNet) -> bool {
    if !kboot.boot_save(&self.boot, SAVE_PATH, SAVE_VERSION) {
        return false
    }

    kcomms.comms_system(&self.comms, "The host saved the game")
    return true
}
```

`kboot.boot_save` writes the file. It returns false in any window but the
host's, because the game's state is the host's. `@(gd_method)` also makes the
procedure callable from a button or a GDScript, as `game.save()`.

### What only the host knows

An entity's fields are in the file because the host replicates them. A plain
field of the game script is known to nobody else, so it needs a tag to be
saved:

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // How long this game has been played, in seconds. Only the host counts
    // it, in a plain field; `backup` puts it in the save file.
    played:        f64 `gd:"backup"`,
}
```

**In `scripts/hello.odin`**

```odin
    if self.ses.is_host && kboot.boot_phase(&self.boot) == .Playing {
        self.played += delta
    }

    if gd.is_action_just_pressed("save_game") {
        hello_net_save(self)
    }

    if gd.is_action_just_pressed("load_game") {
        hello_net_load(self)
    }

    // Move this window's own square. x and y are owner-streamed fields that
    // the square's node shows, so writing them is all it takes for this
    // window and every other window to see the move.
    player, mine := player_mine(&self.boot)

    if !mine {
        return
    }

    move := gd.get_vector("move_left", "move_right", "move_up", "move_down") * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632)
    player.y = clamp(player.y + move.y, 8, 352)
}
```

**In `scripts/hello.odin`**

```odin
// The seconds this game has been played, for a label or a test.
@(gd_method)
hello_net_played :: proc(self: ^HelloNet) -> int {
    return int(self.played)
}
```

`backup` works for numbers, plain structs, fixed arrays, and maps and dynamic
arrays of those. The same tag carries the field to the new host in a game
that [hands over when its host leaves](migration.md).

## 3. Load

**In `scripts/hello.odin`**

```odin
// From the lobby: host the saved game instead of a new one. This window
// becomes its host, the squares stand where they stood, and each player who
// joins with the token they had gets their square back. When it cannot, the
// lobby's status line says why.
@(gd_method)
hello_net_load :: proc(self: ^HelloNet) -> bool {
    _, result := kboot.boot_default_resume(&self.boot, SAVE_PATH, SAVE_VERSION)
    return result == .Ok
}
```

`kboot.boot_default_resume` does what the Host button does, with the saved
game in place of a new one: it hosts on the same port under the same name,
with a join code when the game has a signaling server. This window is the
host of the saved game, the squares are created from the file, and the lobby
hides because the game is running. Joining players are seated as in any
game.

When it cannot load, the lobby stays and its status line says why. The
second value it returns tells the code:

| Result | Status line | When |
| --- | --- | --- |
| `.Ok` | `Hosting the saved game on :4242` | The game is loaded and hosted. |
| `.No_File` | `There is no saved game` | Nothing was saved at the path. |
| `.Wrong_Version`, `.Bad_Envelope` | `The saved game is from another version` | Another `SAVE_VERSION`, or a file this version of Kit does not read. |
| `.Corrupt` | `The saved game cannot be read` | The file is damaged. |
| `.Not_Hosted` | `Could not host (port taken?)` | The port is in use. |
| `.Busy` | unchanged | A game is already running in this window: load from the lobby. |

The fields tagged `backup` are read back as part of the load. The first
value is for a game that passes bytes of its own to `boot_save`; this page
does not.

## How a player gets their square back

Every player has a token, a number Kit creates once and keeps in
`user://hello_token`. A window sends it when it joins. The saved roster has
each player's token beside their seat, so the host of a loaded game
recognizes a returning player and gives them the seat they had, with the
square that belongs to it.

Two windows on one machine share that file and would send the same token.
Give each window its own with `--token=`, as the check below does.

## Check it

Build, then start a host and a guest with a token each:

```sh
$GODOT --path . -- --role=host --token=ada &
$GODOT --path . -- --role=join --token=lin
```

Move both squares somewhere and press F5 in the host's window: the chat
reads `The host saved the game` in both. Close both windows.

Start the first window again without a role, press F9 in its lobby, then
start the second:

```sh
$GODOT --path . -- --token=ada &
$GODOT --path . -- --role=join --token=lin
```

Both squares appear where they stood, and each answers its own window's
keys.

## Pitfalls

- **Only the host can save.** `kboot.boot_save` returns false in any other
  window.
- **Load, do not Host.** The Host button starts a new game.
  `boot_default_resume` hosts the saved one.
- **A player without their token is a newcomer.** The seat and the square
  they had are not given to them; that square stays where it is with nobody
  to move it. On one machine, pass the same `--token=` to a window as
  before.
- **A file is tied to a build.** Raise `SAVE_VERSION` when a change to your
  entities makes old files wrong; loading one then reports `The saved game
  is from another version` instead of reading it. Kit's own file layout is
  checked the same way.
- **A plain field is not saved without the tag.** A wave timer in an
  untagged field of the game script restarts at zero in a loaded game.
- **Changing the tagged fields makes old files unreadable.** The file
  records which fields it holds. After adding, removing or retyping a
  `backup` field, an older file is refused with `The saved game is from
  another version`; raise `SAVE_VERSION` in the same change.
- **A simulation game restarts its simulation.** With
  [the simulation core](core-sim.md) the file holds the fields the host
  decided; inputs on their way and the history used for corrections are not
  kept.

## Related

- The file's layout, versions and the lower-level calls for save slots:
  [`kit/save`](../../kit/save.md).
- Loading on a port of your choice, or over another transport:
  `kboot.boot_resume` and `kboot.boot_open_resume` in
  [`kit/boot`](../../kit/boot.md#saving-a-run-and-hosting-it-again).
- Carrying on at once when the host leaves, without a file:
  [keep the game going when the host leaves](migration.md).
- What happens to a square whose player is away:
  [players who leave](leaving.md).
