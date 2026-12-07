<!-- howto: base=build/template/replay -->
# Make something happen after a delay

A coin that has been taken comes back three seconds later, so the game never
runs out of coins. The timer is part of the World, so it survives a
correction, reaches a player who joins in the middle, and runs out on the
same tick on every machine.

Starts from [the Replay core](core.md). Only the rules change.

## 1. Put the timer in the World

**In `shared/game/game.odin`**

```odin
SEATS :: 2
REFILL_TICKS :: 180 // a taken coin comes back after three seconds, at 60 ticks a second
BAG_SIZE :: 9
```

**In `shared/game/game.odin`**

```odin
World :: struct {
    positions: [SEATS]i32 `replay:"range=40:600"`,
    connected: r.Seats,
    coins:     u8 `replay:"range=0:1"`,
    bags:      [SEATS]u8 `replay:"range=0:9"`,
    // Ticks until the taken coin comes back; 0 while the coin is on the board.
    refill:    u16 `replay:"range=0:180"`,
    pickup:    Pickup_Rules `replay:"content"`,
    level:     Level `replay:"content"`,
}
```

A bag may now hold up to nine coins, so its range changes too. The build
writes the checks for both fields from the `range` tags.

## 2. Count it down in `step`

**In `shared/game/game.odin`**

```odin
step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)
    }

    // Count the timer down. `step` runs once per tick on every machine that
    // simulates, so the coin comes back on the same tick everywhere.
    if w.refill > 0 {
        w.refill -= 1

        if w.refill == 0 {
            w.coins = 1
        }
    }
}
```

## 3. Start it when the coin is taken

**In `shared/game/game.odin`**

```odin
action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if !value.take ||
       seat not_in w.connected ||
       w.coins == 0 ||
       w.bags[seat] >= BAG_SIZE ||
       abs(w.positions[seat] - w.level.coin) > w.pickup.reach {
        return false
    }

    w.coins -= 1
    w.bags[seat] += 1
    w.refill = REFILL_TICKS
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat})
    return true
}
```

## 4. Say what must always be true

The starter's rule was "there is exactly one coin". The new rule ties the
coin to the timer.

**In `shared/game/game.odin`**

```odin
// The coin is on the board exactly when no refill is counting down.
world_invariant :: proc(w: World) -> bool {
    return (w.coins == 1) == (w.refill == 0)
}
```

Nothing else changes: the script already shows `coins` and the bags, so the
coin disappears and returns on screen by itself.

## Why the timer is a field

| Where the timer could live | What goes wrong |
| --- | --- |
| A variable in the script | Each machine counts its own; a correction that moves the pickup two ticks earlier does not move the timer. |
| A Godot `Timer` node | The same, and a player who joins later has no timer at all. |
| A field in the `World` (this page) | Nothing: it is copied, sent, restored and replayed with everything else. |

Count in ticks. `step` runs 60 times a second, so `REFILL_TICKS :: 180` is
three seconds.

## Check it

Rebuild, then run a host and a guest (see [the core](core.md#get-it-and-run-it)).
Take the coin in one window: it disappears in both, and three seconds later
it is back in both. Take it again: the bag reads 2.

## Pitfalls

- **Change the invariant with the rule.** The starter's `world_invariant`
  said the coins on the board and in the bags add up to one. With a coin that
  comes back, that is false after the second pickup, and the session refuses
  that World as invalid. An invariant is a statement about your game; keep it
  true.
- **Widen a range before the value can exceed it.** A `bags` value of 2 with
  the old `range=0:1` is refused the same way.
- **Do not read the clock in the rules.** `step` may run a tick again, many
  ticks in one frame, or not at all for a frame. Only the tick count is the
  same everywhere.
- **Every build must agree.** Players with and without this change cannot
  play together; the session refuses the join.

## Related

- A countdown the players see: show `refill / 60` from `starter_board`, the
  way the bags are shown.
- Testing this rule without starting the game:
  [test the rules](rules-test.md).
- The checks the build writes:
  [generated validators](../../replay/godot.md#generated-model).
