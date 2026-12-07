<!-- howto: base=build/template/replay -->
# Show something when the game changes

A player walks into a wall and every window plays a low thud, once. The
rules say that it happened; the script decides what that sounds like.

Starts from [the Replay core](core.md), which already flashes and plays a
sound for a pickup. This page adds a second kind of event.

## The idea

The rules can run the same tick more than once: a window predicts ahead, and
runs ticks again when the host's result differs. A sound started from inside
the rules would start each time. So the rules only report: `r.emit` records
an event with a source and a key, which identify it when its tick runs again.
The script binds routes, and a route turns each event into a node or a sound
exactly once.

| Step | Where | How |
| --- | --- | --- |
| Something happens | the rules, on every machine | `r.emit` with a source, a key and a value |
| It is recognized as one event | Replay | by source and key, however often the tick runs |
| It is shown or heard | the script, in each window | a route with a test for the events it answers to |

## 1. Report it in the rules

Give the event a kind, so the script can tell a pickup from a bump, and a key
of its own.

**In `shared/game/game.odin`**

```odin
// What an event reports. The script chooses what to show for each kind.
Event_Kind :: enum u8 {
    Pickup,
    Bump,
}

Event :: struct {
    seat: r.Seat,
    kind: Event_Kind,
}

// Event key of a pickup. The taking seat is the event source, and one accepted
// action takes at most one coin.
PICKUP_KEY :: 1
// Event key of a bump. A seat reaches a wall at most once in a tick.
BUMP_KEY :: 2
WALL_LEFT :: 40
WALL_RIGHT :: 600
```

**In `shared/game/game.odin`**

```odin
step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    for seat in w.connected {
        before := w.positions[seat]
        after := clamp(before + i32(inputs[seat].move) * 3, WALL_LEFT, WALL_RIGHT)
        w.positions[seat] = after

        // Report the tick a player reaches a wall, not every tick they lean
        // on it: an event per tick would be sixty sounds a second.
        if after != before && (after == WALL_LEFT || after == WALL_RIGHT) {
            r.emit(ctx, source = r.seat_source(seat), key = BUMP_KEY, value = Event{seat, .Bump})
        }
    }
}
```

The pickup now says what it is:

**In `shared/game/game.odin`**

```odin
action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if !value.take ||
       seat not_in w.connected ||
       w.coins == 0 ||
       abs(w.positions[seat] - w.level.coin) > w.pickup.reach {
        return false
    }

    w.coins -= 1
    w.bags[seat] += 1
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat, .Pickup})
    return true
}
```

## 2. Present it in the script

The starter's effects file gets a third route. The two it had now test the
event's kind, because without that test they answer to every event.

**Replace `scripts/effects.odin`**

```odin
package scripts

import gd "godot:godot"
import r "godot:replay"
import rgd "godot:replay/godot"
import game "../shared/game"

Starter_Effects :: struct {
    flash:        rgd.Effect_Route2(game.Net_Event, r.Seat, gd.Node2d),
    sound:        rgd.Audio_Route(game.Net_Event),
    bump:         rgd.Audio_Route(game.Net_Event),
    presentation: rgd.Presentation(game.Net_Event, 3),
    ready:        bool,
}

effects_open :: proc(
    fx: ^Starter_Effects,
    parent: gd.Node,
    packed: gd.Packed_Scene,
    sound: gd.Audio_Stream,
    seconds: f64,
    epoch: u64,
) -> bool {
    if fx.ready || packed == nil || sound == nil {
        return false
    }

    binding := rgd.Effect_Binding(game.Net_Event, r.Seat, gd.Node2d) {
        project = proc(event: game.Net_Event) -> (rgd.Entity_View(r.Seat), bool) {
            if event.kind != .Gameplay || event.value.kind != .Pickup {
                return {}, false
            }

            return {scale = {1, 1}, color = {1, 1, 1, 1}, value = event.value.seat}, true
        },
        view = {attach = proc(_: rawptr, node: gd.Node2d) -> (gd.Node2d, bool) {
                return node, gd.object_has_method(node, gd.sname("present_pickup"))
            }, paint = proc(_: rawptr, node: ^gd.Node2d, state: rgd.Effect_State(r.Seat)) {
                gd.vcall_void(node^, "present_pickup", int(state.value), state.age / state.seconds)
            }},
    }

    if !rgd.effect_route_init(&fx.flash, parent, packed, epoch, seconds, binding, capacity = 8) {
        effects_close(fx)
        return false
    }

    if !rgd.audio_route_bind(
        &fx.sound,
        parent,
        epoch,
        {stream = sound, pitch = 1, gain_db = -8},
        proc(e: game.Net_Event) -> bool {
            return e.kind == .Gameplay && e.value.kind == .Pickup
        },
        .Confirmed,
    ) {
        effects_close(fx)
        return false
    }

    // A bump is the pickup's sound played lower. One route per sound: each
    // has the cue to play and the events it answers to.
    if !rgd.audio_route_bind(
        &fx.bump,
        parent,
        epoch,
        {stream = sound, pitch = 0.6, gain_db = -12},
        proc(e: game.Net_Event) -> bool {
            return e.kind == .Gameplay && e.value.kind == .Bump
        },
        .Confirmed,
    ) {
        effects_close(fx)
        return false
    }

    fx.presentation = {
        epoch  = epoch,
        routes = {
            rgd.presentation_route(&fx.flash),
            rgd.presentation_route(&fx.sound),
            rgd.presentation_route(&fx.bump),
        },
    }
    fx.ready = true
    return true
}

effects_close :: proc(fx: ^Starter_Effects) {
    rgd.effect_route_destroy(&fx.flash)
    rgd.audio_route_destroy(&fx.sound)
    rgd.audio_route_destroy(&fx.bump)

    fx^ = {}
}
```

What changed:

- `bump` is a second `rgd.Audio_Route`, bound with its own cue (the pickup's
  sound at a lower pitch) and its own test.
- The flash and the pickup sound test `event.value.kind`.
- `rgd.Presentation(game.Net_Event, 3)` holds three routes, and `bump` is in
  its list and is closed with the others.

Nothing else moves: the script already calls `rgd.presentation_frame` every
frame, which feeds every route in the list.

## When a window shows it

| Route | Starts | If the prediction was wrong |
| --- | --- | --- |
| The flash (a node) | as soon as this window predicts the pickup | it is removed |
| The sounds (`.Confirmed`) | when the host's result contains the event | nothing to undo: it never started |

A sound cannot be taken back once it is heard, so it waits for the host. A
visual can start at once, because it can be removed.

## Check it

Rebuild, then run a host and a guest (see [the core](core.md#get-it-and-run-it)).
Walk one player into the left wall: both windows play one low thud. Keep the
key held: it stays silent. Walk away and back: one more. Take the coin: the
flash and the usual sound, as before.

## Pitfalls

- **Report the moment, not the condition.** `step` runs sixty times a
  second. "The player is at the wall" is true on every one of those ticks;
  "the player reached the wall" is true on one. An event for a condition is
  sixty events a second.
- **One key per kind.** A source and a key identify an event within its
  tick. A player can reach the wall and take the coin on the same tick; give
  the two different keys so they are never taken for one event.
- **Test the kind in every route.** `event.kind == .Gameplay` is true for
  every event the rules report. A route without the second test plays for
  all of them.
- **Do not start a sound from the key press or from the rules.** The route
  would then play it a second time, or the rules many times.
- **Count the routes.** The number in `rgd.Presentation(game.Net_Event, 3)`
  is how many routes the list holds. Raise it with each route you add.
- **Every build must agree.** `Event` is part of what the players exchange;
  players with and without this change cannot play together.

## Related

- The flash's scene and the pickup's routes, step by step:
  [present frames and effects](../../replay/presentation.md#add-a-pickup-flash-and-sound).
- A second request with its own rule: [let a player ask for something](second-request.md).
- Random variation in an effect belongs in the script, not the rules:
  [use random numbers](random.md).
