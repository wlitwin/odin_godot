<!-- howto: base=examples/hello_net -->
# Play an effect on every screen

A player presses a key and their square bursts into particles in every
window. Nothing about the game changes: it is a moment to show, not a state
to keep.

Starts from [the Kit core](core.md). You add a request, a hook that announces
the moment, and a procedure that shows it.

## State or moment?

| The thing | Use | Because |
| --- | --- | --- |
| Health, score, an open door | a `replicate` field and its edge | A late joiner must see it; it has a current value. |
| A hit spark, a wave, a horn | an event (this page) | It happens once; a late joiner should not see it replayed. |

## 1. The request

A client cannot announce an event; it asks the host with a command. This one
has nothing to check.

**In `scripts/actors/player.odin`**

```odin
// A request to wave. The player who owns a square may ask; the host has
// nothing to check, so the rule always accepts.
@(gd_command)
player_wave :: proc(self: ^Player) -> bool {
    return true
}
```

Add the particles the effect plays, a **CPUParticles2D** named `Burst` under
the root of `player.tscn`, and a reference to it:

**In `player.tscn`**

```ini
[node name="Burst" type="CPUParticles2D" parent="."]
emitting = false
amount = 24
lifetime = 0.6
one_shot = true
explosiveness = 1.0
spread = 180.0
gravity = Vector2(0, 0)
initial_velocity_min = 60.0
initial_velocity_max = 90.0
```

**In `scripts/actors/player.odin`**

```odin
Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    burst:  gd.Cpu_Particles2d `gd:"onready=Burst"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
    pid:    u8 `gd:"replicate"`, // the seat this square belongs to (its color)
}
```

## 2. Ask, announce, show

Add an input action named `wave` in **Project > Project Settings > Input
Map** and give it the Space key.

**In `scripts/hello.odin`**

```odin
    if gd.is_action_just_pressed("wave") {
        actors.player_wave_cmd(&self.boot, player)
    }
}
```

The command lives in the `actors` package with its entity, so its generated
call is `actors.player_wave_cmd`.

**In `scripts/hello.odin`**

```odin
// Runs on the host after it accepted a wave: tell every window to show it.
@(gd_hook)
player_wave_then :: proc(game: ^HelloNet, self: ^actors.Player, by: knet.Player_Id) {
    player_waved(&game.boot, self)
}
```

**In `scripts/hello.odin`**

```odin
// What a wave looks like. The procedure runs once on every window for each
// announcement; `mine` is true on the window that owns the square. It may
// only present: no health, score or other game state changes here.
@(gd_event = "audience=everyone,timing=auto")
player_waved_fx :: proc(game: ^HelloNet, player: ^actors.Player, mine: bool) {
    gd.cpu_particles2d_restart(player.burst, false)
}
```

A procedure marked `@(gd_event)` and named `<something>_fx` is the effect.
The build generates `<something>` (here `player_waved`), which the host calls
to play it everywhere.

| Setting | Values |
| --- | --- |
| `audience` | `everyone`; `owner` (only the window that owns the entity); `observers` (everyone else) |
| `timing` | `immediate`; `anchored` or `auto` (when the square is drawn at the place it had at that moment, so the effect and the movement line up) |

Parameters after `mine` are sent with the announcement, for example a
strength or a colour index.

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `actors.player_wave_cmd` | the window that pressed the key | at the key press |
| `player_wave` | the host | when the request arrives |
| `player_wave_then` | the host | after the rule accepted |
| `player_waved_fx` | every window | when the announcement arrives |

## Check it

Build and [run two windows](core.md#run-two-windows). Press Space in one
window: that player's square bursts in both windows. A window that joins
afterwards shows no burst.

## Pitfalls

- **Only the host announces.** Calling `player_waved` on a client does
  nothing useful; send a command and announce from its `_then` hook or from
  the host step.
- **An effect must not change the game.** It can be skipped (a player who
  joins a second later never sees it), so anything that matters afterwards
  belongs in a replicated field.
- **For an effect that goes with a field change, use the edge.** A hurt flash
  when `hp` falls needs no event: the field's change callback already runs on
  every window.

## Related

- The request itself: [ask the host to do something](commands.md).
- All settings of an event:
  [`kit/net`: reliable presentation events](../../kit/net.md#reliable-presentation-events).
- Screen shake, hit pause and other ready-made effects:
  [`kit/fx`](../../kit/fx.md).
