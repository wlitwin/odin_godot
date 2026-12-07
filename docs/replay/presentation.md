# Present frames and effects

Read copied simulation frames to place Godot nodes, and consume occurrence
changes to manage effects. Keep both operations outside the replayed step.
This guide assumes the [Session starter](godot.md).

## Bind a group of discrete values

In the packaged starter, the pickup and both inventories describe one transaction. Show them together. The controller that owns the Session reaches the presentation helpers through its `rgd "godot:replay/godot"` import. The following binding runs after a successful session and presentation frame:

```odin
_ = rgd.present_values(&self.session, .Predicted, self, starter_board)

starter_board :: proc(self: ^ReplayStarter, seat: r.Seat, world: game.World) {
    replay_starter_emit_board_presented(
        self, r.seat_number(seat), world.bags[0], world.bags[1], world.coins != 0,
    )
}
```

The draw procedure receives the local seat (`r.NO_SEAT` for an observer) and one copied World. The starter's label counts players from 1, as people do, so it passes `r.seat_number(seat)`: 1 for seat 0, and 0 while watching. A `false` return means it received no frame. Show a connecting or recovering state until a frame is available. Keep decisions about animation and labels in the view. Updating a field of this copied World cannot update the game.

| Display decision | Read | Consequence |
| --- | --- | --- |
| Show the local buyer's provisional result immediately | `rgd.present_values(session, .Predicted, owner, draw)` | On a player client the stock and bag can both change again during correction. Receive-only observers fall back to observed state. |
| Wait for the shared observed result | Use `.Observed` for that entire group | Stock and bag change together as the observation clock reaches them. A host can draw its authority state directly. |
| Move a body continuously between discrete ticks | `rgd.session_render_sample(session)`, then `rgd.sample_value` per body | Blends positions between the two endpoints at the sample's fraction. Keep contacting bodies on the same bracket. |
| Decide whether an irreversible reward was earned | Read accepted authority state or the action's confirmed outcome | A pending or predicted UI state can give immediate feedback while the final decision is in flight. |

For the complete controller, input action, model, signals or read methods, and shutdown code in a playable game, follow [Implement a predicted purchase](predicted-shop.md).

## Draw the selected frame

Call `session_frame`, drain the change journal, and call
`session_render_sample(&session)` once for everything that can make contact.
The default returns two received authority frames and an interpolation fraction
on clients, or the authority's current frame on a host. All players, projectiles,
and moving obstacles in that interaction use this sample. Ownership of a projectile
does not give it a separate display time. A guest drawing its own boomerang from
prediction while an opponent is drawn from past snapshots can see it pass straight
through a live opponent. A guest drawing its body ahead of an incoming boomerang
can see itself eliminated before the ring arrives.

```odin
sample, ready := rgd.session_render_sample(&session)
if ready {
    // Blend continuous poses at sample.alpha. Select discrete state from the
    // lower endpoint until the upper tick, respecting spawn/lifetime boundaries.
    draw_world(sample.from, sample.to, sample.alpha)
}
```

While there is no sample, `rgd.session_wait_message(&session)` gives a line
for the player: `Connecting…` while a client's join is in flight, the host's
reason when it refused the join or removed the player (`The game is full.`,
`The host locked the game.`), and one line when the connection ended. The
starter shows it on its status label.

For one value per thing, `rgd.sample_value(sample, key, read)` does that
selection. `read` returns the value for `key` in one World and whether it is
present there. The starter draws each seat this way:

```odin
for seat in r.Seat(0) ..< game.SEATS {
    x, connected := rgd.sample_value(sample, seat, seat_position)
    replay_starter_emit_player_presented(self, int(seat), x, connected)
}

// A seat's position, present while that seat is connected.
seat_position :: proc(world: game.World, seat: r.Seat) -> (f32, bool) {
    return f32(world.positions[seat]), seat in world.connected
}
```

A value present at both ends is blended at the sample's fraction. Otherwise
the result is the value at the end the sample selects, with whether it is
present there, so a player who joins or leaves does not slide in from the
previous position. The value can be a float or a fixed array of floats such as
a position, scale or color. Do not blend discrete state such as counts, flags
or ownership; read it from the selected frame. Do not blend values that wrap:
an angle crosses the wrap the long way round, and a quaternion leaves the unit
sphere. Use `view.pose_blend` or `view.quat_blend` on the two frames instead.

`session_state` and `session_values` remain simulation-head reads. Use that head
for local hand readiness, a reticle or wind-up, and reversible input feedback.
An immediate local cue can respond directly to the input edge. For an explicitly
predicted whole-scene presentation use `session_render_sample(&session, .Predicted)`.
Its contacts can change during repair. An observed render sample also binds its
quantized viewing bracket to the next control for games that judge historical aim.
Keep the bracket used at the input edge until Session consumes that control.

### Draw projectiles and their contacts

Emit the positions your collision check already computed. A game can use
`view.Contact(2)` or `view.Contact(3)` as its event, or embed one with `using`
in its own event type. Each point identifies a zero-based body slot, its current
lifetime and the body's center at contact. A 3D event for a boomerang striking
a player carries both centers in this example.

```odin
Hit :: struct {
    using contact: view.Contact(3),
    damage: u8,
}
// Inside the simulation, once the game accepts the hit:
hit := Hit{damage = 1}
hit.contact = {
    kind    = .Hit,
    subject = {peel_slot, flight_id, peel_center},
    other   = view.Contact_Point(3){player_slot, player_life, player_center},
}
r.emit(step, source = event_id, key = event_kind, value = hit)
```

Keep a `rgd.Contact_View(3, BODY_COUNT)` in the game's view. Map each existing
body's position, visibility and lifetime to the same slots once in a callback.
Reuse a slot with a new lifetime when the next projectile spawns. Read those poses in the draw callback.

```odin
sample, ready := rgd.session_render_sample(&session, &contacts, read_bodies)
if ready {
    for pose, slot in contacts.poses {
        draw_body(slot, pose.position, pose.visible)
    }
}
```

Replay samples the shared clock and inserts the two accepted contact positions
between the received snapshots. A `.Hit` gets a draw update when its tick would
otherwise be skipped within retained history. Use `.Motion` for a launch or
change of direction. A retiring subject sets `retires = true` and stays visible
through its final tick. A snapshot can also provide a body's
`last_visible_tick` when it retains the terminal position. Set the same
`group` on the snapshot and event for cuts such as a new round. Its default
value is zero. Read `contacts.changed_scope` to clear a game's clip or FX cache
after a session epoch/reset.

Games with an existing event schema can declare a
`view.Contact_Model(World, Event, 2, BODY_COUNT){read_bodies, describe_contact}`
once and pass it as the third argument. Second Helping maps a tag to the peel
and food, a block to the peel and lid, and a catch to the outgoing flight's end.
This path consumes its existing receipts. The low-level render cursor,
`session_render_events` and motion paths remain available for custom views.

The render history bounds catch-up after a stall. A fresh baseline or a gap in
retained history can skip a contact. Several impacts on one body in a single
tick share one displayed pose. Sounds and single-use effects consume the event
journal. Scores and eliminations use the game's accepted rules.

### Hand the sampled view to a Godot scene

An Odin controller can emit an ordinary typed Godot signal after sampling.

```odin
// Field on the Odin script struct
player_presented: gd.Signal3(int, f32, bool) `gd:"args=index,x,connected"`,

// Once the session has a display sample
replay_starter_emit_player_presented(self, index, x, connected)
```

A GDScript scene connects with `session.player_presented.connect(present_player)`
in `_ready()`. It sets the player node’s position and visibility. In the
packaged starter, `presentation.gd` owns the HUD and player nodes. The root’s
**Pickup Flash** and **Pickup Sound** Inspector fields select the effects.
The flash scene controls its own tint, rise, scale and fade.

For several families of interacting bodies, declare their sizes in an
enum-indexed array. Use one reference for the snapshot and its contact point.

```odin
Kind :: enum {Player, Peel}
SIZES :: [Kind]int{.Player = 8, .Peel = 8}
id := view.body_id(SIZES, Kind.Peel, player_index, throw_number)
view.contact_body(snapshot, id, position, visible = flying)
hit.subject = view.contact_point(id, impact_position)
```

Reuse the same zero-based index and lifetime at both call sites. A new throw
gets a new lifetime. Invalid indices produce an unbound reference. Rendering
still uses the model’s fixed-capacity store. A round or map cut belongs in
`group`. Keep colors, model heights, trail lengths and spin in the scene.
Second Helping’s peel scene uses this pattern for both live matches and clip playback.

### A local action that hides a shared target

For a pickup or switch, the game can often project a locally predicted value
directly and let rollback revise it. When the input must react in the same render
frame, `res://addons/replay_presentation/activation_preview.gd` provides a per-stream tracker for Godot
views. Call `begin(sequence, now_us, actor, observed_life)` at the input edge.
Use `active(actor, observed_life)` while painting the target. On the local
receipt, `settle(sequence, accepted_actor)` returns the ticket once. A matching
preview survives until the observed activation retires, and a denial releases
only the originating preview. Use `expire(now_us, timeout_us)` for unanswered
inputs. Give a newly opened Session or changed epoch/reset a fresh tracker.
Keep score, payouts and final victory cues on the confirmed result. The starter
shows the state-based pickup case; Parallax uses the tracker for its range targets.

## Give gameplay results identities

A step emits an occurrence for a semantic event such as a shot or pickup. Its
identity must let presentation recognize the same event after replay. Use stable
entity/generation and action identity; avoid native pointers or a fresh random
ID on each execution.

The Loot model uses player identity and the control sequence to identify its
pickup and fire events. See the complete
[step procedure](https://github.com/wlitwin/odin_godot/blob/main/examples/replay_loot/game/game.odin).

## Handle changes

| Change | Presentation action |
| --- | --- |
| Begin | Create an effect and retain its handle under the occurrence ID |
| Update | Revise that effect's payload, location, or timing |
| Confirm | Settle an effect whose result is now accepted |
| Cancel | Stop or remove an effect that disappeared during correction |

An unchanged occurrence should keep its existing effect. Playing a new sound
every time a tick is replayed produces duplicates. Once heard, a sound cannot
be removed from the listener's past; decide whether a particular effect can
play speculatively or should wait for confirmation.

## Add a pickup flash and sound

Start from [the Godot Session starter](godot.md). Its pickup action emits a `game.Event` carrying the buyer's seat after moving the coin. The visual should begin as soon as the player predicts the pickup and disappear if it is canceled. Audio should start once the pickup is confirmed. Both consume the same occurrence ID.

### Author the visual

The scene below defines one flash. Its root must implement `present_pickup(seat, progress)`, where `seat` is the buyer's seat counted from 0. The adapter calls that method with normalized age on each presentation frame. Changing the spark's rotation, tint or size belongs here.

**File `effects/pickup.gd`**

```gdscript
extends Node2D

@export var first_color := Color(0.25, 0.75, 1.0)
@export var second_color := Color(1.0, 0.5, 0.25)
@export var rise := 20.0
@export var final_scale := 3.0

func present_pickup(seat: int, progress: float) -> void:
	var t := clampf(progress, 0.0, 1.0)
	var tint := first_color if seat == 0 else second_color
	tint.a *= 1.0 - t
	$Spark.position.y = -rise * t
	$Spark.scale = Vector2.ONE * lerpf(1.0, final_scale, t)
	$Spark.modulate = tint
```

**File `effects/pickup.tscn`**

```ini
[gd_scene format=3]

[ext_resource type="Script" path="res://effects/pickup.gd" id="view"]

[node name="PickupFlash" type="Node2D"]
z_index = 5
script = ExtResource("view")

[node name="Spark" type="Polygon2D" parent="."]
polygon = PackedVector2Array(0,-18,5,-5,18,0,5,5,0,18,-5,5,-18,0,-5,-5)
color = Color(1,1,1,1)
```

### Bind the routes

Place a `Node2D` named `Effects` under the starter root. A `RemoteTransform2D` child of the Coin (`FlashHere` in `main.tscn`) keeps it at the coin's position, so the flash appears where the coin is wherever the scene places it. Assign the packed flash scene and the sound stream to **Pickup Flash** and **Pickup Sound** on that root. The controller holds `effect_anchor: gd.Node2d` with the tag `gd:"onready=Effects"`. These references let setup diagnose a missing resource before the first pickup.

**File `scripts/effects.odin`**

```odin
package scripts

import gd "godot:godot"
import r "godot:replay"
import rgd "godot:replay/godot"
import game "../shared/game"

Starter_Effects :: struct {
    flash:        rgd.Effect_Route2(game.Net_Event, r.Seat, gd.Node2d),
    sound:        rgd.Audio_Route(game.Net_Event),
    presentation: rgd.Presentation(game.Net_Event, 2),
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
            if event.kind != .Gameplay {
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
            return e.kind == .Gameplay
        },
        .Confirmed,
    ) {
        effects_close(fx)
        return false
    }

    fx.presentation = {
        epoch  = epoch,
        routes = {rgd.presentation_route(&fx.flash), rgd.presentation_route(&fx.sound)},
    }
    fx.ready = true
    return true
}

effects_close :: proc(fx: ^Starter_Effects) {
    rgd.effect_route_destroy(&fx.flash)
    rgd.audio_route_destroy(&fx.sound)

    fx^ = {}
}
```

`game.Net_Event` is the starter's name for `net.Net_Event(game.Event)`, declared once beside the game's other Replay instantiations in `shared/game/game.odin`. The visual projector selects gameplay events and hands their buyer seat to the scene. `attach` checks the authored scene has the required method. `paint` advances its appearance. The default visual policy is `.Journal`, so a speculative start, update or cancel follows the original occurrence. The fixed sound route uses `.Confirmed`. It retains the stream passed in its cue and allocates two screen voices by default. For spatial audio, supply a spatial cue, a world-space position and at least one world voice. For a moving pickup, include its position at the time of the event in the payload and project that position into the effect.

### Drive the presenter

Keep `Starter_Effects` as a field of the controller. After opening the Session, call `effects_open(&self.effects, self.effect_anchor, self.pickup_flash, self.pickup_sound, self.flash_seconds, options.network.epoch)`. Check the boolean. On failure, report the configuration error and close the just-opened Session. The example closes any partially initialized routes before returning.

Call `rgd.session_frame(&self.session, dt, control)` in the frame loop. After it succeeds, call `rgd.presentation_frame(&self.effects.presentation, &self.session, dt)` once, check the boolean, and then draw the world. A Room owner advances its Room once and drives presentation from its owned Session. Keep a single consumer of the Session's changes. To observe action results as well as visual and audio events, register an additional `Presentation_Route` in the same presenter or own the full drain using the lower-level API.

At close, stop driving frames, run the Session's checked close path and call `effects_close(&self.effects)` from the owning script's finalizer. The presenter borrows its route pointers. Keep those fields at stable addresses from bind through the final frame. A new session gets a new presenter and route lifetimes.

| What you observe | What to check |
| --- | --- |
| A flash is missing | Check the `Effect_Binding.project` predicate, the packed scene's method name, the assigned parent position, and the return from `effect_route_init`. A rejected/canceled pickup can legitimately remove the flash. |
| A flash restarts when the result is confirmed | Forward the original change and its identity. A matching confirmation should preserve the current visual and its age. |
| Both the button and the route play the sale sound | Let the confirmed route own that sound. A direct audio call on prediction can play once more when confirmation arrives. |
| Sound plays for one event kind but also for another | `event.kind == .Gameplay` admits every gameplay event. Test the payload's own kind in the predicate when the game has several sounds. |
| `presentation_frame` returns `false` | Check for an unopened or closing Session, reentrant calls, negative or nonfinite `dt`, an unbound route, or a failing route callback. `present_values` has a different boolean for display-frame availability. |
| A late effect disappears at resync | The standard adapter waits for delivered, reset and journal queues before retiring consumed IDs. A custom action-result consumer needs its own retention policy. Keep consumed IDs through same-epoch correction. |

To observe the result, run the starter in two windows, walk a player to the coin, and press Space. The coin and bags should show a coherent transfer. On confirmation both peers hear one pickup sound. In a contention test a losing prediction can cancel its flash. The [solo-to-multiplayer shop](predicted-shop.md) uses the same adapter for a different gameplay rule.

## Reset presentation with the simulation

Use `session_presentation` for the current seat, admitted epoch, reset identity,
authority/observer role and latest correction serial. It returns no context for
an unopened/closed Session or a client that has not received its first World.
During recovery it describes the retained World, rather than the next epoch
hint. A fenced Session can still have a displayable World; this context does
not grant authority to issue gameplay or publish state.

```odin
scope, available := rgd.session_presentation(&session)
if !available {return}
if !rgd.presentation_same_scope(scope, previous) {
    smoothing = {} // the game's chosen reset policy
}
if scope.correction_serial != 0 && scope != previous {
    correction: net.State_Correction(World)
    if rgd.session_correction(&session, scope, &correction) {
        // Compare correction.before/after at the same prediction tick.
        // Keep entity-generation, teleport and camera policies here.
    }
}
previous = scope
```

Store `previous` per Session and clear it when closing/reopening that Session.
Corrections are identified by their complete context, including epoch, reset
and serial. Zero serial means none. A stale context cannot retrieve a newer
correction. Reading does not consume it, so independent camera and actor views
can each track their own last-seen context. The API exposes the latest
value-prediction correction, not a queue of every correction in a pump.
Complete-physics sessions do not synthesize an ordinary `State_Correction`.

The context is small and copies no World frames. Only `session_correction`
copies the requested before/after frames. Use `scope.epoch` and `scope.reset`
with `Scope_Tracker`, but pass the tick of the frame you actually selected for
display. A presentation reset is also distinct from a connection generation:
ordinary catch-up should not reset unrelated menu/admission choices.

A recovery or epoch change can invalidate retained effect identities and
historical views. Rebase or clear presentation under the chosen runtime's reset
contract. The starter forwards a strictly newer occurrence epoch to both routes,
which clears the old effects and consumed IDs. Clearing live effects within the
same epoch preserves consumed IDs. A fresh epoch scopes occurrences; it does not
authorize a new host.

## Next

Read [Recovery](recovery.md) for authority changes, or study the
[Godot Loot view](https://github.com/wlitwin/odin_godot/blob/main/examples/replay_hello/README.md)
for a visible input revision and effect cancellation.
