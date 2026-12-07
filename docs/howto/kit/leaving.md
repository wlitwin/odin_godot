<!-- howto: base=examples/hello_net -->
# Players who leave and come back

A player closes their window. Their square fades on every other screen and
stays for a while; if they come back in time they get it back, at the same
place, as the same player. After that time the host removes the square, and a
player who returns later gets a new one.

Starts from [the Kit core](core.md).

## What the core already does

| Moment | Behaviour without any code |
| --- | --- |
| A player's connection ends | They stay on the roster, marked as not connected. Their square stays where it was. |
| The same player joins again | They get the same seat number, name and square. |
| A different player joins | They get the next seat and a new square. |

"The same player" means the same token. A token is kept in the player's user
folder, so starting the game again on the same machine is the same player. On
one machine, give each test window its own with `--token=anything`.

## 1. Show who is away

Two hooks run on every window. Both do the same thing here: look at the
player's record and fade or restore their square.

**In `scripts/hello.odin`**

```odin
// Runs on every window when a player's connection ends. Their seat, their
// name and their square stay, so that they can come back to them.
@(gd_hook)
hello_net_player_left :: proc(self: ^HelloNet, id: knet.Player_Id) {
    player_show_presence(self, id)
}
```

**In `scripts/hello.odin`**

```odin
// Runs on every window when a player joins. `rejoin` is true for a player who
// was here before and has taken their seat back.
@(gd_hook)
hello_net_player_joined :: proc(self: ^HelloNet, id: knet.Player_Id, rejoin: bool) {
    player_show_presence(self, id)
}
```

**In `scripts/hello.odin`**

```odin
// Fade the square of a player who is away.
player_show_presence :: proc(self: ^HelloNet, id: knet.Player_Id) {
    square, has_square := player_owned_by(&self.boot, id)
    record, known := ksess.session_player(&self.ses, id)

    if has_square && known {
        gd.canvas_item_set_modulate(square.owner, record.connected ? gd.Color{1, 1, 1, 1} : gd.Color{1, 1, 1, 0.35})
    }
}
```

A window that joins while someone is away has to show that too:

**In `scripts/hello.odin`**

```odin
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
    // A window that joins while this square's player is away.
    player_show_presence(game, owner)
}
```

## 2. Remove a square after a while

The host counts, per square, how long its player has been away. The counter
is an untagged field: only the host uses it.

**In `scripts/actors/player.odin`**

```odin
Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
    pid:    u8 `gd:"replicate"`, // the seat this square belongs to (its color)
    // Not replicated: host ticks counted while this square's player is away.
    away:   int,
}
```

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // How long an absent player's square stays, in seconds; set in the Inspector.
    away_seconds:  i32 `gd:"export,range=1:600,default=30"`,
}
```

**In `scripts/hello.odin`**

```odin
// The host's fixed step: remove the square of a player who has been away for
// too long.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    limit := int(self.away_seconds) * ksess.session_tick_hz(&self.ses)

    for row in player_all(&self.boot) {
        record, known := ksess.session_player(&self.ses, row.owner)

        if known && record.connected {
            row.entity.away = 0
            continue
        }

        row.entity.away += 1

        if row.entity.away > limit {
            player_despawn(&self.boot, row.id)
        }
    }
}
```

## 3. Give a returning player a square again

The core gives a square to a new player who joins during play. A player who
returns after their square was removed needs one too, so replace that hook.

**In `scripts/hello.odin`**

```odin
// Runs on the host when a player joins. Writing this hook replaces the
// default, which gives a square to a player who is new. This one also gives a
// square to a returning player; hello_net_spawn_avatar does nothing when the
// player still has theirs.
@(gd_hook)
hello_net_player_joined_then :: proc(self: ^HelloNet, id: knet.Player_Id, rejoin: bool) {
    if rejoin || kboot.boot_late_joiner(&self.boot, id, rejoin) {
        hello_net_spawn_avatar(self, id)
    }
}
```

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `hello_net_player_left` | every window that is still there | when a connection ends |
| `hello_net_player_joined` | every window | when a player joins or returns |
| `hello_net_player_joined_then` | the host | right after `_player_joined` |
| `hello_net_host_step` | the host | every network tick |

## Check it

Build, start a host, and start a guest with a token:

```sh
$GODOT --path . -- --role=host &
$GODOT --path . -- --role=join --token=grace
```

Close the guest's window: its square fades on the host. Start the guest again
with the same command within 30 seconds: the square is solid again and moves.
Set **Away Seconds** on the root node of `hello.tscn` to 3, repeat, and wait:
the square disappears, and the returning guest gets a new one.

## Pitfalls

- **A hook that ends in `_then` runs on the host only**; the one without runs
  everywhere. Put what every screen shows in the first and what changes the
  game in the second.
- **Writing `_player_joined_then` replaces the default.** Keep the
  `boot_late_joiner` test in it, or new players who join during play get no
  square.
- **A player who is away still owns their things.** Their square keeps its
  health, coins and position. Decide for each of your rules whether an absent
  player counts.
- **The host is a player too.** When the host's window closes, the session
  ends for everyone unless another player takes over:
  [when the host leaves](host-leaves.md).

## Related

- Why a connection ended (`Graceful`, `Timeout`, `Kicked`, ...) and the full
  list of session events:
  [`kit/session`: event hooks](../../kit/session.md#event-hooks-and-generated-dispatch).
- Refusing or removing a player (kick, ban, lock the room, a player limit):
  [`kit/session`: roster, moderation, stats](../../kit/session.md#roster-moderation-stats).
