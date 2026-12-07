<!-- howto: base=build/template/replay -->
# Let a player ask for something

The starter has one request: take the coin. This page adds a second: hand a
coin from your bag to the other player when you stand next to them. The
request works for both players, is refused from too far away, and survives a
correction, because the rule lives with the rest of the rules.

Starts from [the Replay core](core.md).

## Held down or asked once?

| Kind | Type | Sent | Use it for |
| --- | --- | --- | --- |
| A control | `Control` | every tick, with its current value | moving, aiming, holding a button |
| A request | `Action` | once, when it happens | taking, giving, buying, opening |

## 1. The request and its rule

**In `shared/game/game.odin`**

```odin
// One request. Exactly one of the fields is set (action_invariant).
Action :: struct {
    take: bool, // take the coin from the board
    give: bool, // hand a coin from my bag to the other player
}
```

**In `shared/game/game.odin`**

```odin
action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if value.give {
        // The other of the two seats.
        other := r.Seat(1) - seat

        if seat not_in w.connected ||
           other not_in w.connected ||
           w.bags[seat] == 0 ||
           abs(w.positions[seat] - w.positions[other]) > w.pickup.reach {
            return false
        }

        w.bags[seat] -= 1
        w.bags[other] += 1
        return true
    }

    if !value.take ||
       seat not_in w.connected ||
       w.coins == 0 ||
       abs(w.positions[seat] - w.level.coin) > w.pickup.reach {
        return false
    }

    w.coins -= 1
    w.bags[seat] += 1
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat})
    return true
}
```

The first block is new; the starter's rule for `take` follows unchanged. A
rule that returns false leaves the World exactly as it was.

`action_invariant` says which requests make sense at all. A request that
breaks it is thrown away before the rule runs.

**In `shared/game/game.odin`**

```odin
// An action is one request: the pickup or the hand-over, never both and
// never neither.
action_invariant :: proc(a: Action) -> bool {
    return a.take != a.give
}
```

## 2. Send it

Add an input action named `give` in **Project > Project Settings > Input
Map** and give it the G key.

**In `scripts/starter.odin`**

```odin
    if gd.is_action_just_pressed("give") {
        replay_starter_give(self)
    }

    if error := rgd.session_frame(&self.session, dt, control); error != .None {
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %v", error))
        return
    }

    if !rgd.presentation_frame(&self.effects.presentation, &self.session, dt) {
        gd.error("REPLAY_STARTER_ERROR effect presentation failed")
        return
    }

    sample, available := rgd.session_render_sample(&self.session)

    if !available {
        replay_starter_emit_status_reported(self, rgd.session_wait_message(&self.session))
        return
    }

    for seat in r.Seat(0) ..< game.SEATS {
        x, connected := rgd.sample_value(sample, seat, seat_position)
        replay_starter_emit_player_presented(self, int(seat), x, connected)
    }

    _ = rgd.present_values(&self.session, .Predicted, self, starter_board)
}
```

**In `scripts/starter.odin`**

```odin
// Ask to hand a coin to the other player. A key, a button or a test calls
// this; the rule in shared/game decides.
@(gd_method)
replay_starter_give :: proc(self: ^ReplayStarter) {
    if self.ready {
        rgd.session_issue(&self.session, game.Action{give = true})
    }
}
```

The `@(gd_method)` makes it callable as `give` from a button, a GDScript or a
test.

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `rgd.session_issue` | the asking window | at the key press |
| `action` | the asking window, at once, as a prediction; the host, as the decision; and again on any machine that replays those ticks | once per request per run of that tick |

The asking window shows the result before the host has answered. When the
host decides otherwise, for instance because the other player had already
walked away, Replay restores the World and the bags go back. No code handles
that.

## Check it

Rebuild and run a host and a guest (see [the core](core.md#get-it-and-run-it)).
Take the coin, press G from where you stand: nothing happens. Walk to the
other player and press G: the coin moves to their bag in both windows.

## Pitfalls

- **Check everything in the rule.** The request says only "give". Whether the
  asker has a coin and stands close enough is tested in `action`, from the
  World of that tick.
- **Return false before changing anything.** A refused rule must leave the
  World untouched; do every test first, then every change.
- **Keep `action_invariant` in step.** With two kinds of request, "one of
  them, not both" is `a.take != a.give`. A third kind needs a new statement.
- **Do not play a sound in the rule.** The rule can run several times for one
  key press. Report what happened with `r.emit` and present it from there
  ([presentation](../../replay/presentation.md)).

## Related

- The same change with an effect and a longer explanation:
  [Add a shared-key door](../../replay/locked-door.md).
- Testing the rule without starting the game: [test the rules](rules-test.md).
