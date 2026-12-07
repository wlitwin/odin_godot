<!-- howto: base=examples/hello_net -->
# Wait in a lobby until everyone is ready

Players gather in the lobby. Each presses a key to say they are ready; the
player list shows a lamp per player, and the host's Start button appears only
when enough players are there and every one of them is ready.

Starts from [the Kit core](core.md).

## What the core already does

| Setting or part | Behaviour without any code |
| --- | --- |
| **Min Players** in the Session group | The host's Start button appears at that many players. The core sets 1, which starts the game as soon as the host hosts. |
| The lobby | Lists the players; shows Host and Join, then Start for the host. |
| A player who joins after the start | Gets a square and plays. |

This page raises **Min Players** to 2 and adds the ready check.

## 1. A value each player sets for themselves

A profile is a small struct with one copy per player. Each player writes
their own copy; every window receives all of them. It exists from the moment
a player is seated, before any square does.

**In `scripts/hello.odin`**

```odin
// What each player sets for themselves before the game starts. Every window
// receives every player's choice.
Lobby_Choice :: struct {
    ready: bool,
}
```

Tag the session field with the struct's name:

**In `scripts/hello.odin`**

```odin
    ses:           ksess.Session `gd:"profile=Lobby_Choice"`, // players, entities and replication
```

## 2. The ready key, the lamps and the Start button

Add an input action named `ready` in **Project > Project Settings > Input
Map** and give it the R key. Set **Min Players** to 2 on the root node of
`hello.tscn`:

**In `hello.tscn`**

```ini
session_min_players = 2
```

**In `scripts/hello.odin`**

```odin
    hello_net_frame(self, delta, knet.now_s())

    // In the lobby, the `ready` key says "I am ready" or takes it back. The
    // player list shows everyone's choice, and the host's Start button
    // appears only when enough players are there and all of them are ready.
    if kboot.boot_phase(&self.boot) == .Lobby {
        if gd.is_action_just_pressed("ready") {
            choice := ksess.session_profile_mine(&self.ses, Lobby_Choice)
            choice.ready = !choice.ready
        }

        kboot.boot_lobby_refresh(&self.boot, player_is_ready)
        gui.lobby_show_menu(&self.boot.ui, false, everyone_is_ready(self))
    }

    // Move this window's own square. x and y are owner-streamed fields that
```

**In `scripts/hello.odin`**

```odin
import ksess "godot:kit/session"
import gui "godot:ui"
```

**In `scripts/hello.odin`**

```odin
// Whether a player has said they are ready.
player_is_ready :: proc(s: ^ksess.Session, id: knet.Player_Id) -> bool {
    choice, known := ksess.session_profile_of(s, id, Lobby_Choice)
    return known && choice.ready
}
```

**In `scripts/hello.odin`**

```odin
// True on the host when enough players are present and every one is ready.
everyone_is_ready :: proc(self: ^HelloNet) -> bool {
    return ksess.ready_can_start(&self.ses, self.boot.min_players, player_is_ready)
}
```

`ksess.ready_can_start` counts the players who are present and playing;
watchers and a dedicated server do not hold the game up.

## 3. Start only when everyone is ready

The Start button calls `hello_net_on_start`. Writing it yourself replaces the
default; a button can also be pressed by a script, so the check belongs here
and not only in what the button shows.

**In `scripts/hello.odin`**

```odin
// The Start button. This replaces the default, which starts as soon as
// enough players are present.
@(gd_method)
hello_net_on_start :: proc(self: ^HelloNet) {
    if !kboot.boot_can_start(&self.boot) || !everyone_is_ready(self) {
        return
    }

    for seat in kboot.boot_player_seats(&self.boot) {
        hello_net_spawn_avatar(self, seat)
    }

    ksess.session_start_replicating(&self.ses)
}
```

**In `scripts/hello.odin`**

```odin
// With a Start of your own, the build asks what happens to a player who
// joins after the start. This keeps the default: they get a square.
@(gd_hook)
hello_net_player_joined_then :: proc(self: ^HelloNet, id: knet.Player_Id, rejoin: bool) {
    if kboot.boot_late_joiner(&self.boot, id, rejoin) {
        hello_net_spawn_avatar(self, id)
    }
}
```

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| The `ready` key and the lobby refresh | every window | every frame in the lobby |
| `player_is_ready` | any window | when asked |
| `everyone_is_ready` | true only on the host | when asked |
| `hello_net_on_start` | the window whose Start was pressed; it acts on the host | at the press |

## Check it

Build and [run two windows](core.md#run-two-windows) without `--role`: press
**Host** in one and **Join** in the other. The list shows two players with
empty lamps and no Start button. Press R in each window: the lamps fill, and
Start appears for the host.

## Pitfalls

- **A profile is the player's word.** A player sets their own `ready`, colour
  or team wish, and the host must check anything that matters. Values the
  host awards (score, money) belong in a `replicate` field or a
  [stat](scoreboard.md).
- **Check in `on_start`, not only in the button.** Hiding the button is a
  courtesy; the rule is the check.
- **Replacing `on_start` needs `_player_joined_then`.** The build refuses
  until you declare it, so that late joiners are a decision and not an
  accident.
- **Do not start replicating twice.** `kboot.boot_can_start` is true once, on
  the host, before the game has started.

## Related

- More in a profile (a colour, a character, a team wish), and reacting when
  another player changes theirs:
  [player profiles](../../kit/session.md#typed-player-profiles).
- Using a profile value when the square is created: read it in
  `player_seated` ([teams](teams.md)).
- Your own lobby scene: [the shared widgets](../../libraries/ui.md#adopting-your-own-scenes).
