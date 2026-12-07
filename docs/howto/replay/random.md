<!-- howto: base=build/template/replay -->
# Use random numbers

The coin is worth one, two or three, by chance, each time it is taken. Every
window shows the same amounts, a player who joins later carries on with the
same sequence, and a tick that is run again draws the same number again.

Starts from [the Replay core](core.md). Only the rules change.

## The idea

A random generator is a number that changes each time you draw from it. Put
that number in the World and it is treated like every other part of the game:
sent to a player who joins, restored when ticks are run again, and stepped by
the same rules on every machine. `r.Rng` is such a generator.

## 1. Put the generator in the World

**In `shared/game/game.odin`**

```odin
SEATS :: 2
BAG_SIZE :: 9
SEED :: 2026 // the same seed gives the same draws in every game
```

**In `shared/game/game.odin`**

```odin
World :: struct {
    positions: [SEATS]i32 `replay:"range=40:600"`,
    connected: r.Seats,
    coins:     u8 `replay:"range=0:1"`,
    bags:      [SEATS]u8 `replay:"range=0:9"`,
    // The random generator. Its state is part of the World: it is sent to a
    // player who joins, and restored with everything else when ticks are
    // run again, so every machine draws the same numbers in the same order.
    rng:       r.Rng,
    pickup:    Pickup_Rules `replay:"content"`,
    level:     Level `replay:"content"`,
}
```

A bag may now hold up to nine, so its range changes too.

**In `shared/game/game.odin`**

```odin
initial :: proc(level: Level, pickup := DEFAULT_PICKUP) -> World {
    return {positions = {220, 420}, coins = 1, pickup = pickup, level = level, rng = r.rng_make(SEED)}
}
```

## 2. Draw in the rules

**In `shared/game/game.odin`**

```odin
action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if !value.take ||
       seat not_in w.connected ||
       w.bags[seat] >= BAG_SIZE ||
       abs(w.positions[seat] - w.level.coin) > w.pickup.reach {
        return false
    }

    // The coin stays on the board, and each time it is taken it is worth
    // one, two or three: one draw, made after every check that can refuse.
    worth := 1 + u8(r.rng_next(&w.rng) % 3)
    w.bags[seat] = min(w.bags[seat] + worth, BAG_SIZE)
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat})
    return true
}
```

`r.rng_next` returns a `u64` and moves the generator on. `% 3` turns it into
0, 1 or 2.

## 3. Say what must always be true

The starter said the one coin is on the board or in a bag. Here it stays on
the board.

**In `shared/game/game.odin`**

```odin
// The coin never leaves the board.
world_invariant :: proc(w: World) -> bool {
    return w.coins == 1
}
```

## Where randomness may come from

| Source | In the rules (`step`, `action`) | In the script (sparks, a shake, a sound's pitch) |
| --- | --- | --- |
| `r.rng_next` on a generator in the World | yes | no: drawing would change the game |
| `core:math/rand`, Godot's `randf`, the clock | no: every machine would get its own number, and a tick that runs again would get a new one | yes |

## Check it

Rebuild, then run a host and a guest (see [the core](core.md#get-it-and-run-it)).
Stand on the coin in one window and press the take key a few times. The bag
goes up by one, two or three each time, by the same amounts in both windows.
With this seed the first three takes are worth 3, 1 and 1.

## Pitfalls

- **Draw after the last check that can refuse.** A request that is refused
  should leave the World as it was. A draw moves the generator, so make it
  only once the request is certain to go through.
- **Draw the same number of times on every path.** The order of draws is the
  game. A draw inside `if` that depends on something outside the World would
  move one machine's generator and not another's.
- **A fixed seed gives the same game every time.** That is what makes a test
  repeatable. For a game that differs each time, give `initial` a seed
  parameter and pass a new number when the host starts. Every window builds
  an initial World, but a joining window's is replaced by the host's,
  generator included, so only the host's seed matters.
- **Not for secrets.** The sequence can be worked out from the state, which
  every player's machine has. Do not use it for tokens or for anything a
  player must not predict.
- **Every build must agree.** Players with and without this change cannot
  play together; the session refuses the join.

## Related

- A timer in the World, for something that happens later:
  [make something happen after a delay](respawn.md).
- Checking a sequence of draws without windows: build a World with
  `initial`, call `action`, and compare, as in [a rules test](rules-test.md).
- What belongs in the World:
  [World and history](../../replay/architecture.md).
