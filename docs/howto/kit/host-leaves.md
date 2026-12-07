<!-- howto: base=examples/hello_net -->
# When the host leaves

The player who hosts closes their window or loses their connection. Every
other player returns to the lobby with a line that says what happened, and
can host or join again.

Starts from [the Kit core](core.md).

## What the core does without this

In a hosted game the host's machine holds the game's state. When it goes, the
other windows stop receiving anything. Without the code on this page they
stay where they are: the squares freeze and nothing tells the player why.

The other windows notice when their connection to the host times out. That
took between 5 and 9 seconds in tests, whether the host's process was ended
normally or killed.

## Return to the lobby

A hook on the game script runs on each remaining window. It only sets a flag;
the next frame ends the session and builds a fresh lobby.

**In `scripts/hello.odin`**

```odin
// Runs on a client when its connection to the host ends. The hook only notes
// it: ending the session from inside the frame that reported the loss would
// pull the session out from under the code that is still running.
@(gd_hook)
hello_net_host_left :: proc(self: ^HelloNet) {
    self.host_gone = true
}
```

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // Set when the connection to the host is lost; acted on in the next frame.
    host_gone:     bool,
}
```

**In `scripts/hello.odin`**

```odin
hello_net_process :: proc(self: ^HelloNet, delta: f64) {
    // The host is gone: end this session and build a fresh lobby, so the
    // player can host or join again.
    if self.host_gone {
        self.host_gone = false
        hello_net_detach(self)

        if hello_net_attach(self, kboot.Options{env = "HELLO"}) {
            gui.lobby_set_status(&self.boot.ui, "The host left the game")
        }

        return
    }

    // Send and receive this frame's network traffic.
    hello_net_frame(self, delta, knet.now_s())
```

**In `scripts/hello.odin`**

```odin
import ksess "godot:kit/session"
import gui "godot:ui"
```

`hello_net_detach` ends the session: it closes the connection and removes the
squares, the lobby and the chat. `hello_net_attach` builds them again in their
starting state, with Host and Join showing.

## Other ways a session ends for one player

Each of these already returns that player to the lobby with a status line; a
hook of the same name lets you add your own reaction.

| Hook on the game script | When |
| --- | --- |
| `hello_net_join_failed` | The host could not be reached. |
| `hello_net_join_denied` | The host refused: the room is full, locked, the player is banned, or the builds differ. |
| `hello_net_kicked` | The host removed this player. |

## Check it

Build, then start a host and join from a second window with the **Join**
button (start it without `--role`). Close the host's window: the second
window shows the lobby again with `The host left the game`. Press **Host** in
it: it starts a new game of its own.

## Pitfalls

- **Do not end the session inside the hook.** The hook runs in the middle of
  `hello_net_frame`. Set a flag and act on it at the top of the next frame.
- **A launch setting applies again.** `hello_net_attach` reads `--role` each
  time. A window started with `--role=join` tries to join again after the
  attach, fails because nobody is hosting, and then shows the lobby. Players
  who use the lobby's buttons are not affected.
- **The game is over, not paused.** Everything the host held is gone: scores,
  positions, the round. To carry on without the host, another player has to
  take over; see below.

## Keeping the game going

Kit can hand a running co-op game to another player when the host leaves:
the host sends that player a copy of the game's state every five seconds, and
when the host disappears they become the host and the others reconnect to
them. This takes four hooks and is described in
[`kit/session`: backup hosting and resume](../../kit/session.md#backup-hosting-and-resume);
`examples/cavecrawl` does it. For a game that must not depend on any player's
machine, run a [dedicated server](roles.md).

## Related

- A player other than the host leaving: [players who leave](leaving.md).
- Saving a game and loading it later: [`kit/save`](../../kit/save.md).
