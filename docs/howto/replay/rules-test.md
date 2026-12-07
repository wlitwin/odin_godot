<!-- howto: base=build/template/replay -->
# Test the rules without starting the game

Four tests of the starter's rules that run in under a millisecond: two
players asking for the coin on the same tick, a player out of reach, walking
into the edge, and a late input that changes who got the coin. No Godot, no
network, no windows.

Starts from [the Replay core](core.md). You add one file.

## Why this works

The rules in `shared/game` do not use Godot. A test can call them directly,
tick by tick, with whatever inputs it likes, and can also do what the network
does to them: change an input in the past and run the ticks again.

## The test file

**New file `shared/game/rules_test.odin`**

```odin
package starter_game

import "core:testing"
import r "godot:replay"

// What happens in one tick of a test: how each seat moves, and which seats
// ask for the coin.
Tick :: struct {
    controls: [SEATS]Control,
    takers:   r.Seats,
}

// One tick of the game, the way the Session runs it: the step, then each
// request in seat order.
play :: proc(w: ^World, tick: Tick, ctx: ^r.Step(Event)) {
    step(w, tick.controls, {}, {}, ctx)

    for seat in tick.takers {
        action(w, seat, {take = true}, ctx)
    }
}

// A world with both seats connected and standing where the test puts them.
world_with :: proc(positions: [SEATS]i32) -> World {
    world := initial({coin = 320})
    world.connected = {0, 1}
    world.positions = positions
    return world
}

@(test)
two_players_asking_at_once_get_one_coin :: proc(t: ^testing.T) {
    timeline: r.Timeline(World, Tick, Event)
    testing.expect_value(t, r.init(&timeline, r.Frame(World){state = world_with({320, 320})}, play), r.Error.None)
    defer r.destroy(&timeline)

    testing.expect_value(t, r.advance(&timeline, Tick{takers = {0, 1}}).error, r.Error.None)

    frame, _ := r.current(&timeline)
    testing.expect_value(t, frame.state.coins, u8(0))
    testing.expect_value(t, frame.state.bags, [SEATS]u8{1, 0})
    testing.expect(t, state_valid(frame.state))
}

@(test)
a_player_out_of_reach_gets_nothing :: proc(t: ^testing.T) {
    timeline: r.Timeline(World, Tick, Event)
    testing.expect_value(t, r.init(&timeline, r.Frame(World){state = world_with({220, 420})}, play), r.Error.None)
    defer r.destroy(&timeline)

    testing.expect_value(t, r.advance(&timeline, Tick{takers = {0}}).error, r.Error.None)

    frame, _ := r.current(&timeline)
    testing.expect_value(t, frame.state.coins, u8(1))
    testing.expect_value(t, frame.state.bags, [SEATS]u8{0, 0})
}

@(test)
walking_stops_at_the_edge :: proc(t: ^testing.T) {
    timeline: r.Timeline(World, Tick, Event)
    testing.expect_value(t, r.init(&timeline, r.Frame(World){state = world_with({220, 420})}, play), r.Error.None)
    defer r.destroy(&timeline)

    // Five seconds of holding right, at 60 ticks a second.
    for _ in 0 ..< 300 {
        testing.expect_value(t, r.advance(&timeline, Tick{controls = {0 = {move = 1}}}).error, r.Error.None)
    }

    frame, _ := r.current(&timeline)
    testing.expect_value(t, frame.state.positions, [SEATS]i32{600, 420})
    testing.expect(t, state_valid(frame.state))
}

@(test)
a_late_input_changes_who_got_the_coin :: proc(t: ^testing.T) {
    timeline: r.Timeline(World, Tick, Event)
    testing.expect_value(t, r.init(&timeline, r.Frame(World){state = world_with({320, 320})}, play), r.Error.None)
    defer r.destroy(&timeline)

    // This machine believed that only seat 1 asked on tick 1 ...
    testing.expect_value(t, r.advance(&timeline, Tick{takers = {1}}).error, r.Error.None)
    testing.expect_value(t, r.advance(&timeline, Tick{}).error, r.Error.None)
    before, _ := r.current(&timeline)
    testing.expect_value(t, before.state.bags, [SEATS]u8{0, 1})

    // ... and then learns that seat 0 asked on that tick too. Replay runs the
    // ticks again with the corrected input, and seat 0, first in seat order,
    // has the coin.
    testing.expect_value(t, r.revise_input(&timeline, 1, Tick{takers = {0, 1}}).error, r.Error.None)
    after, _ := r.current(&timeline)
    testing.expect_value(t, after.state.bags, [SEATS]u8{1, 0})
    testing.expect_value(t, after.state.coins, u8(0))
}
```

| Name | Meaning |
| --- | --- |
| `r.Timeline(World, Tick, Event)` | The World at each tick, with the inputs that produced it. |
| `r.init(&timeline, first_frame, play)` | Start from a World; `play` runs one tick. |
| `r.advance(&timeline, tick)` | Run the next tick with these inputs. |
| `r.current(&timeline)` | The newest World. |
| `r.revise_input(&timeline, n, tick)` | Replace the inputs of tick `n` and run every tick since then again. |
| `state_valid(world)` | The build's own check: every range and your invariants. |

## Run it

```sh
odin test shared/game -collection:godot=addons/odin_godot
```

In a checkout of the repository, pass the repository's root as the `godot`
collection. The output ends with:

```text
Finished 4 tests in 150µs. All tests were successful.
```

## What to test this way

| Question | Test |
| --- | --- |
| Can two players both get the last item? | Put both in one tick's requests; check the totals. |
| Can a rule be broken by any input? | Feed extreme inputs for many ticks; check `state_valid` at the end. |
| Does a correction leave the game sound? | Play ticks with one set of inputs, `revise_input` an early one, check the result and `state_valid`. |
| Is a timer exactly as long as intended? | Advance that many ticks; check the tick before and the tick after. |

## Pitfalls

- **Keep `play` in step with the session.** The session runs `step` and then
  each seat's request in seat order; a test that runs them in another order
  tests a different game.
- **The test file is part of the package.** It is compiled only by
  `odin test`, because its name ends in `_test.odin`, so it never ships.
- **Test rules here, not presentation.** What a player sees (signals, nodes,
  sounds) is outside `shared/game`; check it by playing, or with a
  [two-window test](../kit/network-conditions.md#in-an-automated-test).

## Related

- The same technique on a longer change:
  [Add a shared-key door](../../replay/locked-door.md).
- The timeline and corrections in full:
  [Correct an inventory transfer](../../replay/quickstart.md).
