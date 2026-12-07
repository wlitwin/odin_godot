<!-- howto: base=build/template/replay -->
# When a player leaves

A player takes the coin and closes the game. Without this page the coin is
gone with them. With it, the coin returns to the board on the tick they
leave, on every machine, and the others play on.

Starts from [the Replay core](core.md). Only the rules change.

## The rules are told who came and went

`step` receives two sets each tick: the seats that joined on that tick and
the seats that left. They arrive as part of the tick's inputs, so every
machine sees a player leave on the same tick, and a replay of that tick sees
it again.

**In `shared/game/game.odin`**

```odin
step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    // A player who leaves puts their coins back on the board, so the game
    // can go on for the others. `leaves` holds a seat on the one tick its
    // player is gone, on every machine.
    for seat in leaves {
        w.coins += w.bags[seat]
        w.bags[seat] = 0
    }

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)
    }
}
```

The starter already keeps `w.connected` up to date from the two sets; the
added loop is the part that decides what leaving means in this game.

## What to do for a leaving seat

| The seat held | Typical rule |
| --- | --- |
| Items others need | put them back in the world (this page) |
| A turn | pass the turn on |
| A team slot | mark it open, or end the round |
| Nothing shared | nothing; `w.connected` is enough |

## Check it

Rebuild and run a host and a guest (see [the core](core.md#get-it-and-run-it)).
Take the coin with the guest and close the guest's window: the coin
reappears on the host's board, and the host can take it.

## Pitfalls

- **Keep the invariant true through a leave.** The starter says coins on the
  board plus coins in bags is one. Moving the coin back keeps that true;
  emptying the bag alone would break it and the session would refuse the
  World.
- **Do not react to a disconnect outside the rules.** A script that noticed
  the lost connection and changed the World would do so on one machine, at a
  moment the others do not share.
- **A seat that was left is not taken by a newcomer.** The seat stays
  reserved for the player who left. With the starter's direct connection, a
  new window that joins afterwards is refused, and its status line reads
  `The game is full.` (`rgd.session_wait_message` supplies the line).
  Rejoining and invitations are the job of Party and Room
  ([recovery](../../replay/recovery.md)).

## Related

- What `joins` and `leaves` mean and when a seat is reset:
  [World and history: seats](../../replay/architecture.md#seats).
- Testing a leave without two windows: pass a `leaves` set to `step` in a
  [rules test](rules-test.md).
