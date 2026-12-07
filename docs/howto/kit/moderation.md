<!-- howto: base=examples/hello_net -->
# Limit, lock and remove players

A room for two players: a third is turned away. The host can close the room
to newcomers and remove a player, and each person who is turned away or
removed is told why.

Starts from [the Kit core](core.md).

## 1. A player limit

The limit is one of the network settings, passed as the third argument of the
attach call. Without it a room takes eight players.

**In `scripts/hello.odin`**

```odin
hello_net_ready :: proc(self: ^HelloNet) {
    // Build the lobby, chat and network stack from the Session group's
    // values. `env = "HELLO"` turns on the launch settings, which win over
    // the scene: HELLO_ROLE or --role, HELLO_PORT or --port, and so on.
    // A room for two players. The third argument holds the network settings;
    // start from the profile the game uses and change what you need.
    limits := kboot.network_profile(.Friends_Coop)
    limits.session.max_players = 2

    if !hello_net_attach(self, kboot.Options{env = "HELLO"}, limits) {
        return
    }
}
```

## 2. Lock the room and remove a player

Both are calls on the session that only the host may make. Here they are
methods of the game node, so a button in a scene or a GDScript can call them.

**In `scripts/hello.odin`**

```odin
// Remove a player from the game, and with `ban` keep them out for the rest of
// it. A button or a GDScript calls this as `kick`; only the host's call acts.
@(gd_method)
hello_net_kick :: proc(self: ^HelloNet, seat: gd.Int, ban: bool) {
    if self.ses.is_host {
        ksess.session_kick(&self.ses, knet.Player_Id(seat), ban)
    }
}
```

**In `scripts/hello.odin`**

```odin
// Close the room to new players, or open it again. Players who are already
// in the game can still come back after a disconnect.
@(gd_method)
hello_net_lock :: proc(self: ^HelloNet, locked: bool) {
    if self.ses.is_host {
        ksess.session_set_locked(&self.ses, locked)
    }
}
```

From GDScript: `game.kick(2, false)` and `game.lock(true)`.

## What each call does

| Call (host) | Effect |
| --- | --- |
| `limits.session.max_players = 2` | A join beyond two present players is refused. A player who was already in the game can always take their seat back. Watchers do not count. |
| `ksess.session_set_locked(&self.ses, true)` | New players are refused. Players already in the game can come back after a disconnect. |
| `ksess.session_kick(&self.ses, seat)` | That player's connection is ended. They may join again. |
| `ksess.session_kick(&self.ses, seat, true)` | The same, and their token is refused for the rest of this game. |

## What the other player sees

The core's lobby already shows the reason; no code is needed for these.

| Situation | Status line in their lobby |
| --- | --- |
| The room is full | `The room is full` |
| The room is locked | `The host locked the room` |
| They were banned earlier in this game | `You are not welcome in this room` |
| Their build differs from the host's | `Different build — the host refused the version` |
| The host removed them | `Removed from the room` |

A player who is removed while playing returns to that lobby: Kit ends their
game, removes the squares from their window and shows the Host and Join
buttons again.

To react in code as well, declare `hello_net_join_denied` or
`hello_net_kicked` on the game script with `@(gd_hook)`.

## Check it

Build, start a host and a guest, then start a third window with
`--role=join`: it stays in the lobby with `The room is full`.

## Pitfalls

- **A kick does not remove the square from the other windows.** The seat is
  kept so the player can return; remove the square yourself if you want it
  gone ([players who leave](leaving.md)).
- **A ban lasts for one game.** It is forgotten when the host starts a new
  session. Keep your own list if it should last longer.
- **A ban follows the token, not the person.** A player who deletes their
  saved token is a new player. A real ban needs accounts, for example Steam's.
- **Passing network settings replaces the Inspector's Profile and Tick Rate
  rows.** Set them in the code that builds `limits` instead.

## Related

- Letting players watch a full room: the `watch` role in
  [roles and launch settings](roles.md).
- The rules in full:
  [`kit/session`: roster, moderation, stats](../../kit/session.md#roster-moderation-stats)
  and [network profiles](../../kit/profiles.md).
