<!-- howto: base=examples/hello_net -->
# Show player names

Each square carries its player's name. The name comes from the session, so it
is the one shown in the lobby and the chat.

Starts from [the Kit core](core.md). You add a label and three lines.

## 1. A label on the square

**In `scripts/actors/player.odin`**

```odin
Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    tag:    gd.Label `gd:"onready=Tag"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
    pid:    u8 `gd:"replicate"`, // the seat this square belongs to (its color)
}
```

Add a **Label** named `Tag` under the root of `player.tscn`:

**In `player.tscn`**

```ini
[node name="Tag" type="Label" parent="."]
offset_left = -60.0
offset_top = -34.0
offset_right = 60.0
offset_bottom = -11.0
horizontal_alignment = 1
```

## 2. Fill it in when the square appears

`player_born` receives the square's owner. `ksess.session_player` returns
that player's record.

**In `scripts/hello.odin`**

```odin
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])

    // `owner` is the player this square belongs to; the session knows their name.
    if player, found := ksess.session_player(&game.ses, owner); found {
        gd.set_text(self.tag, player.name)
    }
}
```

| Field of the record | Meaning |
| --- | --- |
| `name` | The player's name. |
| `id` | The player's number, `1` for the first player. |
| `connected` | False while the player is away and their seat is kept. |
| `spectator` | True for a player who only watches. |

`ksess.session_roster(&self.ses)` returns every player's record, for a list.

## Where a name comes from

| Source | Example |
| --- | --- |
| The `name` launch setting on the command line | `-- --role=join --name=Grace` |
| The same setting as an environment variable | `HELLO_NAME=Grace` |
| In a browser, the page address | `?name=Grace` |
| None of these | `player` |

The prefix `HELLO` is the `env` given to `hello_net_attach`. To use a name
from your own menu or a saved profile, write the Host and Join handlers
yourself and pass the name to `kboot.boot_host` and `kboot.boot_join`
([starting connections](../../kit/boot.md#starting-connections); for a
lobby in which players get ready, see [the lobby page](lobby.md)).

## Check it

Start the two windows with names:

```sh
$GODOT --path . -- --role=host --name=Ada &
$GODOT --path . -- --role=join --name=Grace
```

Both windows show `Ada` over the first square and `Grace` over the second.

## Pitfalls

- **Read the name in `player_born`, not in `_ready`.** When the node's
  `_ready` runs, the square does not know its owner yet.
- **A name is text from another player.** Show it as plain text. Do not use it
  as a file name, a node path or formatted markup.
- **Names are fixed for the session.** A player's name is taken when they
  join. Values a player changes during play (a colour, a loadout, ready or
  not) belong in a [player profile](../../kit/session.md#typed-player-profiles).

## Related

- The stock lobby and scoreboard already list names:
  [the shared widgets](../../libraries/ui.md).
- The roster as Godot data, for a scene or a GDScript:
  [session signals](../../kit/boot.md#session-signals).
