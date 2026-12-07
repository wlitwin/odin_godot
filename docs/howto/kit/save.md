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
| every entity with all its fields, positions included | anything a window keeps outside entity fields |
| the roster: each player's seat, name and identity | who is connected: everyone but the host starts absent |
| the scoreboard | data only the host keeps in plain fields, unless you add it (see the pitfalls) |

The file is written and read with `user://`, the game's own folder, so the
same code works on desktop and in a browser.

## 1. Two keys

Add two input actions in **Project > Project Settings > Input Map**:
`save_game` with the F5 key and `load_game` with the F9 key.

**In `scripts/hello.odin`**

```odin
    hello_net_frame(self, delta, knet.now_s())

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
import knet "godot:kit/net"
import netgd "godot:kit/netgd"
import ksave "godot:kit/save"
import ksess "godot:kit/session"
import gui "godot:ui"
```

**In `scripts/hello.odin`**

```odin
SPEED :: f32(160) // pixels per second
SAVE_PATH :: "user://hello.save" // the game's own folder, on every platform
SAVE_VERSION :: u16(1) // raise it when this build can no longer load an older build's file
```

**In `scripts/hello.odin`**

```odin
// The host writes the whole game to one file: every entity with its fields,
// the roster, the scores. Returns whether a file was written.
@(gd_method)
hello_net_save :: proc(self: ^HelloNet) -> bool {
    if !self.ses.is_host || kboot.boot_phase(&self.boot) != .Playing {
        return false
    }

    file := knet.writer_make()
    defer knet.writer_destroy(&file)
    ksave.save_write(&self.ses, &file, SAVE_VERSION)

    if !ksave.write_file(SAVE_PATH, knet.writer_bytes(&file)) {
        return false
    }

    kcomms.comms_system(&self.comms, "The host saved the game")
    return true
}
```

`@(gd_method)` also makes it callable from a button or a GDScript, as
`game.save()`.

## 3. Load

**In `scripts/hello.odin`**

```odin
// From the lobby: host the saved game instead of a new one. This window
// becomes its host, the squares stand where they stood, and each player who
// joins with the token they had gets their square back.
@(gd_method)
hello_net_load :: proc(self: ^HelloNet) -> bool {
    if kboot.boot_phase(&self.boot) != .Menu {
        return false
    }

    name := kboot.boot_name(&self.boot, kboot.DEFAULT_PLAYER_NAME)
    _, problem := ksave.resume(&self.ses, name, SAVE_PATH, SAVE_VERSION)

    switch problem {
    case .No_File:
        gui.lobby_set_status(&self.boot.ui, "There is no saved game")
        return false
    case .Bad_Envelope, .Wrong_Version:
        gui.lobby_set_status(&self.boot.ui, "The saved game is from another version")
        return false
    case .Corrupt:
        gui.lobby_set_status(&self.boot.ui, "The saved game cannot be read")
        return false
    case .Ok:
    }

    // The session holds the saved game now. Open the socket under it and
    // hand that socket to Kit; the Host button's own path would start a new
    // game and discard what was just loaded.
    if !gd.host(self.owner, kboot.boot_default_port(&self.boot)) ||
       !netgd.transport_adopt_peer(&self.boot.wire, &netgd.ENET) {
        gd.multiplayer_clear_peer(self.owner)
        ksess.session_reset(&self.ses)
        gui.lobby_set_status(&self.boot.ui, "Could not host (port taken?)")
        return false
    }

    gui.lobby_show_menu(&self.boot.ui, false, false)
    gui.chat_show(&self.boot.chat, true)
    return true
}
```

Loading has three steps, in this order:

1. `ksave.resume` reads the file and fills the session: this window is the
   host of the saved game, and the squares are created from the file.
2. `gd.host` opens the socket players connect to.
3. `netgd.transport_adopt_peer` tells Kit that the socket belongs to this
   game, so Kit closes it when the game ends.

From there the core carries on as after **Host**: the lobby hides because the
game is running, and joining players are seated.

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

- **Only the host can save.** `hello_net_save` returns false in any other
  window; the game's state is the host's.
- **Load, do not Host.** The Host button starts a new game. A loaded game is
  hosted by the three steps above.
- **A player without their token is a newcomer.** The seat and the square
  they had are not given to them; that square stays where it is with nobody
  to move it. On one machine, pass the same `--token=` to a window as
  before.
- **A file is tied to a build.** Raise `SAVE_VERSION` when a change to your
  entities makes old files wrong; loading one then reports `The saved game
  is from another version` instead of reading it. Kit's own file layout is
  checked the same way.
- **Data only the host keeps is not saved by itself.** A wave timer in a
  plain field of the game script restarts at zero. Tag such fields
  `gd:"backup"`, pass the bytes `hello_net_backup_write` produces as the
  fourth argument of `ksave.save_write`, and read what `ksave.resume` returns
  with `hello_net_backup_read`
  ([`kit/save`: declaring the game blob](../../kit/save.md#declaring-the-game-blob)).
- **A simulation game restarts its simulation.** With
  [the simulation core](core-sim.md) the file holds the fields the host
  decided; inputs on their way and the history used for corrections are not
  kept.

## Related

- The file's layout, versions and the lower-level calls for save slots:
  [`kit/save`](../../kit/save.md).
- Carrying on at once when the host leaves, without a file:
  [keep the game going when the host leaves](migration.md).
- What happens to a square whose player is away:
  [players who leave](leaving.md).
