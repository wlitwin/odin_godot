<!-- howto: base=examples/hello_net -->
# When the host leaves

The player who hosts closes their window or loses their connection. Every
other player returns to the lobby with a line that says what happened, and
can host or join again. The core does this without any code; this page says
what happens and shows how to put the line in your own words.

Starts from [the Kit core](core.md).

## What the core does

In a hosted game the host's machine holds the game's state. When it goes, the
game is over for everyone else. On each remaining window Kit:

1. sets the lobby's status line to `Lost the connection to the host`;
2. calls `hello_net_host_left`, when the game script has one;
3. in the next frame removes every square, closes the connection and shows
   the lobby with its **Host** and **Join** buttons.

The window stays as it is and nothing restarts: the chat keeps its lines, and
**Host** or **Join** starts a new game from there.

How soon a window notices depends on how the host ended:

| The host | The others notice |
| --- | --- |
| closed the window or quit the game | at once (24 ms in a test on one machine) |
| crashed, was killed, or lost its network | when their connection times out: 6 to 9 seconds in tests |

## Say it in your own words

The hook runs after Kit has set the status line and before the lobby shows,
so a line set here is the one the player reads.

**In `scripts/hello.odin`**

```odin
// Runs on a window that was playing when its connection to the host ends. Kit
// has already set the lobby's status line, and in the next frame it removes
// the squares and shows the lobby again; this replaces the line with the
// game's own words.
@(gd_hook)
hello_net_host_left :: proc(self: ^HelloNet) {
    gui.lobby_set_status(&self.boot.ui, "The host is gone. Host a new game, or join another one.")
}
```

**In `scripts/hello.odin`**

```odin
import ksess "godot:kit/session"
import gui "godot:ui"
```

The squares are still in place while the hook runs, so it is also the last
moment to read anything from the game that ended, such as a final score.

## Other ways a game ends for one player

Each of these already returns that player to the lobby with a status line; a
hook of the same name lets you add your own reaction.

| Hook on the game script | When | Status line |
| --- | --- | --- |
| `hello_net_host_left` | The connection to the host ended. | `Lost the connection to the host` |
| `hello_net_kicked` | The host removed this player. | `Removed from the room` |
| `hello_net_join_failed` | The host could not be reached. | `Could not reach the host` |
| `hello_net_join_denied` | The host refused: the room is full, locked, the player is banned, or the builds differ. | the reason ([list](moderation.md#what-the-other-player-sees)) |

## Check it

Build, then start a host and a guest. Close the host's window: the guest
shows the lobby at once with your line, and its squares are gone. Press
**Host** in it: it starts a new game of its own. To see the slow case, end
the host's process from a terminal with `kill` instead.

## Pitfalls

- **The game is over, not paused.** Everything the host held is gone: scores,
  positions, the round. To carry on without the host, another player has to
  take over; see below.
- **A killed host is noticed late.** For 6 to 9 seconds the other windows
  show a world in which only their own square moves. Nothing in the host can
  shorten that: its process ended without running any code.
- **Some games keep the old world on screen.** Kit returns to the lobby by
  itself for a game on the default session flow, with or without
  [the simulation core](core-sim.md). A game with Host Migration on waits
  for the new host instead ([migration](migration.md)). A game that replaces the
  lobby handlers with its own flow, and a simulation game with a physics
  world attached to its lane, decide for themselves in
  `hello_net_host_left`: set a flag there, and at the top of the next frame
  call the generated detach procedure followed by the attach procedure,
  which builds a fresh lobby. The attach reads `--role` again, so a window
  started with `--role=join` tries once more to join before it shows that
  lobby.

## Keeping the game going

Kit can hand a running co-op game to another player when the host leaves:
the host sends that player a copy of the game's state every five seconds, and
when the host disappears they become the host and the others reconnect to
them. [Keep the game going when the host leaves](migration.md) shows how
to turn that on. For a game that must not depend on any player's machine, run a
[dedicated server](roles.md).

## Related

- A player other than the host leaving: [players who leave](leaving.md).
- Saving a game and loading it later: [`kit/save`](../../kit/save.md).
