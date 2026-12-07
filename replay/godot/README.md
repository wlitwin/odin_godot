# Replay Godot integration

Use `Session(State, Control, Action, Event, Seats)` to drive a local or networked
game from Godot. It opens, advances, and closes the engine-free runner, which
schedules simulation steps and manages input and history. The application
supplies a typed model, initial frame, options, sampled controls/actions, and
presentation.

## Choose an import

A Replay game script imports two framework packages: `godot:replay` for the
model's values (seats, frames, buttons) and this package for everything that
touches Godot.

```odin
import r "godot:replay"
import rgd "godot:replay/godot"
```

| Package | Import name | Owns |
| --- | --- | --- |
| `godot:replay/godot` | `rgd` | Session, Party, Room, enrollment, recovery and their checkpoint operations; the Inspector's Session group (`Settings`, `settings_options`); [presentation and authored content](#presentation-and-authored-content); [input](#input) |
| [`godot:replay/godot/storage`](storage/README.md) | `storagegd` | Files, browser stores, persistent profiles, tokens and archive encoding |
| [`godot:replay/godot/transport`](transport/README.md) | `transportgd` | Direct ENet, RTC, Steam and WebSocket adapters |
| [`godot:replay/godot/debug`](debug/README.md) | `debuggd` | Optional overlays, history inspection, recording, playback and telemetry |
| [`godot:replay/godot/physics`](physics/README.md) | `physicsgd` | Copied presentation frames from complete Box3D checkpoints; requires the backend |
| [`godot:replay/godot/shell`](shell/README.md) | `shellgd` | The lobby around a Session or Room: the stock lobby, chat box and scoreboard, launch settings, player profile, invite parties, browser saves and their lobby controls |
| `godot:replay/godot/ui` | `rui` | Replay's views for the shared lobby, chat box and scoreboard ([godot:ui](../../docs/libraries/ui.md#replay-games)) |

The other Replay packages are imported under their own names when a game uses
them directly: `view`, `net`, `play`, `lobby`, `comms`, `schema`,
`definitions`, `transport` and so on. A Session manages its selected transport
internally, so using Session does not require driving a transport adapter.
Storage and transport are independent foundations; debug extends this package.
The internal wire helpers are implementation details shared by this package
and the transport package.

This package and the debug package do not link a Box3D backend. Add the
physics package only when reading complete Box3D checkpoint body state; its
`physics_presentation_frame` reads it.

Session-specific `Browser_Checkpoint` lives in this package rather than in
storage because it checks the live Session's authority, identity and recovery
policy; it uses the storage package for I/O.

## Presentation and authored content

Gameplay values come from Replay; the presentation helpers keep Godot nodes,
Resources, callbacks and visual lifetimes outside the replayable World.
Choose the helper for the scene's lifetime:

- `Script_Binding` borrows an existing authored scene. Use `script_bind`,
  `script_present` and `script_release`; the scene keeps its Godot lifetime.
- `View_Pool2` owns a bounded set of entity scene instances. Use
  `view_pool_load`, `view_pool_present` and `view_pool_destroy` with explicit
  generation handles and view scopes.
- `Script_Archetypes` combines typed scene scripts with retained scenes and
  appearance Resources. Its descriptor has one optional report-returning
  `validate` callback.
- `Bake_Context`, `Resource_Batch` and `Archetype_Assets` validate authored
  Resources and scenes, then publish copied gameplay values or retained local
  presentation assets. A bake fills a `Report`, read with `report_message` and
  `report_path`; `bake_point`, `bake_points` and `bake_rects` read level nodes.
- `Audio_Pool`, effect routes and body adapters provide bounded presentation
  and explicit physics ownership. `session_body*` and `session_tick_phase`
  consume the public Session lifecycle. An effect route's binding projects an
  event to an `Entity_View`.

Keep live owners and borrowed callback configuration at stable addresses.
Destroy them before their parent nodes or compiled script module disappear.
The framework owns pooled root transforms; scene-local scripts own their child
animation. A detached display value can be copied; a live pool or binding cannot.

For definition tables, `godot:authoring` provides `Catalog(Script)` with checked
IDs, duplicate diagnostics and retained Resources. `bake_fields` uses that
package's explicit copy, rename and bounded conversion declarations inside a
`Bake_Context`. Strings, Resource references and semantic rules remain explicit
game code. The shared package also works with Kit; it does not require Replay.
See [Resource mapping](../../docs/authoring-guide.md#baking-resources-into-game-values),
[typed adapters](adapter-bindings.md), [view pools](view-pools.md),
[body contracts](body-bindings.md) and the
[checked recipes](../../examples/replay_recipes/README.md).

For a complete pickup flash and confirmed sound, start with
[`template/replay/scripts/effects.odin`](https://github.com/wlitwin/odin_godot/blob/main/build/template/replay/scripts/effects.odin)
in the installed SDK, or the
[pickup recipe](https://wlitwin.github.io/odin_godot/replay/presentation.html).

## Input

Keep device state, signal connections and pending input outside the
replayable World. Declare a game's actions in its project's Input Map
(**Project > Project Settings > Input Map**), which the editor saves in the
`[input]` section of `project.godot`, so a designer can see and rebind every
control. `sample_axis`, `sample_move`, `sample_button` and `sample_controls`
read Input Map actions by name each render frame: a digital axis or move, one
button into an `r.Buttons`, or several actions into a gated
`r.Control_Capture`.

`Input_Binding(Control)` interns action names once. Initialize it with a typed
mapping callback and neutral control value, then sample once per engine frame,
read the copied controls and consume edges after an actual simulation step uses
them. For a Session, use `session.control_consumed` as that receipt. Destroy the
binding when its owner exits.

`Signal_Action(Action)` captures one copied payload when a no-argument Godot
signal fires. Submit it with `session_bound_action` or `room_bound_action`, then
feed presentation changes to `bound_action_observe`. Its `Action_Intent` retains
submission/result bookkeeping through retry and recovery. Apply explicit input
gates when menus, pause or focus block gameplay.

Live bindings need stable addresses. Signal emitters and borrowed callback users
must outlive their binding; destroy the binding before freeing the emitter.
`bind_key` and `bind_mouse` add InputMap events at run time, for rebinding
and tests, and release their temporary constructor references after InputMap
retains them. See [input and signals](controls.md), [action intents](intents.md)
and the [checked recipes](../../examples/replay_recipes/README.md).

<a id="the-lifecycle"></a>

## Session lifecycle and ownership

Start with a zero-initialized owner and copy `SESSION_OPTIONS` for its settings;
an empty `Session_Options{}` does not contain the network defaults. Keep the live
owner at a stable address, usually a field on the game's Godot script. Call
`session_close` from its `finalize` hook or an explicit run shutdown. Do not copy an open Session or
defer its close in `_ready`, which would close it as soon as `_ready` returns.

| Task | Normal API |
| --- | --- |
| Direct local or authoritative game | `session_open`, `session_frame`, `session_close` |
| Submit a discrete action | `session_issue`; add [input intents](intents.md) when retaining and tracking a pending action |
| Draw interacting objects | Call `session_render_sample` once per draw and use the same bracket for every player, projectile and obstacle |
| Show immediate input feedback | Read local predicted input for a reversible cue. Use `res://addons/replay_presentation/activation_preview.gd` to reconcile target previews with receipts |
| Deliver effects and outcomes | Drain `session_changes` and route each occurrence according to its presentation policy |
| Read presentation identity | `session_presentation` returns seat, admitted epoch/reset, roles and correction serial without copying World frames |
| Read the latest correction | `session_correction` copies before/after frames for an exact nonzero presentation context; reads do not consume it |
| Invitations and durable enrollment | `party_open`, `party_begin`, `party_frame`, `party_room_options`, `party_close` |
| Coordinator-owned recovery | `room_open`, `room_frame`, `room_issue`, `room_close`; read changes/state through `room.session` |

Use one Session or Room owner for a game. Room owns its Session and drives it;
do not call `session_frame` separately on `room.session`. Party remains alive
while Room borrows its authorization. Close Room before Party and its storage.

`Presentation_Context` describes an admitted world, including a retained world
during recovery. It does not expose an unadmitted client's epoch hint and is not
permission to act while fenced. Compare scopes with `presentation_same_scope`;
compare the complete context to track an unseen correction. Keep tracking per
Session and clear it on close/reopen. Corrections are latest-only, not queued,
and complete-physics sessions do not synthesize value-prediction corrections.
For a projectile or contact game, pass a retained `Contact_View` and the
body mapping to the same `session_render_sample` call. Its poses include turns,
both contact participants and the final visible tick. See the [presentation guide](../../docs/replay/presentation.md).

### Setup diagnostics

When `session_open`, `session_open_complete`, or `session_resume` fails, read
`session_setup_message(&session)` for an actionable description, or copy
`session_setup_report(&session)` for structured handling. Schema failures keep
their exact field path and `schema_error`; missing callbacks and configuration
constraints identify the relevant field. Initial-state predicate failures name
`initial.state` and the game's `state_valid` callback.

The report owns bounded inline path/message buffers and needs no destruction.
It survives partial-startup cleanup. A new attempt clears the old report,
including on success; explicit close also clears it. `cleanup_error` indicates
that the owner still needs its normal cleanup/retry contract. The text helper
uses the temporary allocator by default; pass an allocator if retaining its
formatted string. `truncated` explicitly marks an overlong diagnostic.

The same report is available on `room.session` if Room's delegated Session
startup fails. It describes local initialization, not a later remote admission
rejection or runtime correction failure.

Pure `session_options_check`, `net.config_check`, and `net.model_check` are
available before opening a transport. Raw `net.server_init`,
`net.server_init_complete`, `net.client_init`, `net.server_restore`, and
`net.model_contract` accept `setup = &report` while returning their normal error
enum. Report data is copied before temporary schema metadata is destroyed.

[Editor-first authoring](editor-first.md) connects ordinary scene-local scripts to
typed display values. Replay Scrapyard demonstrates this integration with
standalone actor/HUD previews and validated Resource baking.

[Typed view pools](view-pools.md) bind generation-safe entity projections to cached
Godot child references and skip unchanged property writes.

[Definition baking](../definitions/README.md) converts authored Resources and scene
markers to validated immutable values with content identity and retained versions.
Further boundary work is tracked in the [bridge plan](../../docs/replay/support.md).

[Local diagnostic overlay](debug/debug.md) adds optional runtime counters and explicit
recent-history audits without game-specific reporting code.

[Local history inspection](debug/scrubber.md) adds a slider for retained frames,
explicit resume/branch commands, and validated scalar edits to a copied preview.
Replay Hello demonstrates pausing, historical views, suppression of gameplay
input while inspecting, and a new presentation epoch for an alternate local future.

[Portable local recordings](../diagnostic/recording.md) export replayable gameplay
windows from the history dock and verify them in a separate headless process.
[Loaded recording playback](../diagnostic/playback.md) opens those files in Godot,
shows recorded frames and mismatch details, and returns explicit branch commands.

[Explicit body contracts](body-bindings.md) distinguish World-driven bodies from
authority-gated cooperative Godot solver observations.

[Declarative effect routes](effect-routes.md) bind events to typed scene/paint
callbacks or sound cues with bounded lifetime and rollback handling.

[Bounded event audio](audio.md) consumes presentation changes with retained
one-shot IDs and bounded Godot voice pools.

[Steam packet transport](transport/steam.md) adds an explicit Session backend with separate
contract, native-capability and live-account acceptance gates.

[Connection generations](transport/multiplayer-generations.md) distinguish successive
MultiplayerPeer connections and fence queued data when numeric IDs are reused.

[Browser identities and local checkpoints](browser_checkpoint.md) add persistent
credentials, validated archive loading and save completion receipts.

[Browser blob storage](storage/browser_store.md) provides asynchronous commit receipts and
revision-checked IndexedDB writes for local identities, profiles and serialized
data. Storage runs outside the simulation contract.

```odin
options := rgd.SESSION_OPTIONS
options.role = .Host // Solo, Host, Server, Client, Observer
options.network.hz = 20
error := rgd.session_open(&session, initial_frame, model, options)
if error != .None {
	rgd.session_close(&session)
	return error
}

// Each frame: sample devices outside simulation.
error = rgd.session_frame(&session, delta_seconds, controls)
if error != .None {
	return error
}
for {
	count := rgd.session_changes(&session, changes[:])
	if count == 0 {
		break
	}
	for change in changes[:count] {
		present_change(change) // Application presentation callback.
	}
}
sample, valid := rgd.session_render_sample(&session)
if valid {
	draw_world(sample.from, sample.to, sample.alpha) // Interpolate all interacting poses together.
}
```

While `session_render_sample` reports no sample, `session_wait_message(&session)`
gives a line for the player: `Connecting…` during a join, the host's reason
when it refused the join or removed the player, or that the connection ended.

`sample_value(sample, key, read)` gives one value to display from that sample:
blended at the sample's fraction when `read` finds it in both frames, otherwise
taken from the frame the sample selects.

`session_issue` routes a local player's action to the authority or predicting
client. Drain `session_changes` before the next frame to receive gameplay
effects and action verdicts. An authority verdict is a `Confirm`, or a change
whose `confirmed` flag is set. Simulation code must not render or read devices.
The facade drains the lower-level duplicate outcome queue so games using
Session consume results through `session_changes`.

The caller supplies the `changes` scratch array. Drain until zero even when that
array is smaller than the pending batch; leaving changes queued makes the next
`session_frame` return `.Presentation`. The checked
[lifecycle recipes](../../examples/replay_recipes/recipes.odin) show this complete
loop with concrete types.

[Typed InputMap and signal bindings](controls.md) buffer tick edges, apply explicit
pause/focus/menu gates and capture copied UI actions.

[Copied action intents](intents.md) retain a pending payload through submission
failure and track epoch-scoped tickets through confirmation and recovery. They
retain one pending payload and track submitted results without changing gameplay policy.

For mixed local/remote presentation, supply `Model.event_owner` and set
`options.remote_observed=true`. Local effects remain speculative; remote effects
wait for the observed clock. The option survives Room promotion, redirection and
old-host rejoin. Bind aiming input to the displayed remote frames using
[`net.client_present`](../net/view_time.md). This changes presentation policy;
the default runner predicts the complete public world. `Model.group` can opt into
an authored closed group; see [prediction groups](../net/groups.md).

`rgd.Nodes2` maintains bounded scene instances by presentation identity,
retaining ownership of their scenes. `rgd.nodes_get` lets the game customize
child nodes. `rgd.scene_instance` loads and instantiates an authored stage, then
releases the temporary resource reference. A game declares its controls in the
project's Input Map; `rgd.bind_key`/`rgd.bind_mouse` add events at run
time and release constructor references after InputMap retains the events.
`storagegd.session_token` uses random credentials normally; deterministic labels
are for tests. `storagegd.session_profile(path)` creates or reads a
persistent local token. Use a separate profile for each player running on one
machine; malformed existing profiles fail instead of silently changing identity.

`session_save(session, path)` captures and writes a complete authority archive.
`storagegd.checkpoint_read` validates one against the game's model/content, and
`session_resume` opens a fresh authority using explicit newer-epoch/host-seat
options. Host/solo resume verifies that the profile token owns the selected seat.
Writes close a flushed staging file before replacing the destination. Existing
archives survive an interrupted next write; power-loss durability and browser
filesystem persistence have not been verified. One writer may own a path at a time.

The separate Cavecrawl save gate kills its writer and resumes in a fresh process;
the co-op recovery gate replaces both host and guest and checks stable-seat loot
and continued actions. See [recovery](../../docs/replay/recovery.md) for API examples
and the distinction between local recovery and the Room migration driver.

Network sessions share an ENet connection between gameplay and checkpoint
replication through `recovery.Link`. To accept complete authority backups, set
`options.replication.accept_checkpoints=true` before opening a client. On the
authority, `session_backup_seat(session, seat, interval_ticks)` explicitly authorizes
that admitted player as a recipient. `session_frame` handles routing, periodic
capture, chunk repair, validation, and combined traffic budgets. The default interval
is one simulation second. `session_backup_receipt` reports a validated receipt;
`session.link.error` and `model_error` report backup failures without stopping play.

This authorization discloses authority-only state. It does not make the recipient
an elected host. Connection replacement requires explicit authorization of the new
live binding. The Room driver adds coordinator fencing and tested takeover with surviving
clients. Broader milestone M5 cases remain open.

The authority model and permit enforcement are available in `replay/authority`.
For a leased session, set `options.network.require_permit=true` and supply
`options.permit`. `session.fenced` reports an expected pause when it is unavailable;
fixed-step backlog is discarded while fenced. The application must continue its
coordinator/UI loop separately. The authenticated decision service and durable store
are available, along with the Room takeover driver. See the
[service contract](../authority/service.md).

The facade is experimental. It supports full-public and authored group prediction with
the existing ENet/fault adapters. [Room](room.md) adds coordinator-driven planned
and crash migration with surviving-client reconnection in tested Cavecrawl and
Quickdraw combat scenarios.
[Session communications](../comms/README.md) adds optional bounded chat and markers
through an independent application lane. Owner-streamed physics has separate
[2D](body2.md) and [3D](body3.md) adapters. Matchmaking and a complete lobby UI remain
roadmap work; Session does not supply them.


For direct sessions, `Session_Options.discover_epoch=true` enables a small pre-join
query of the selected host. It discovers the current epoch before the strict
Hello/Welcome exchange, so a fresh client can join a manually resumed host. It
must be enabled on both endpoints, defaults off, and is rejected for leased
sessions. It neither elects nor authenticates the host. The [network contract](../net/README.md#opt-in-direct-host-epoch-discovery)
describes challenge matching, timeout and scope restrictions. Room continues to
obtain authority epochs from its coordinator.

`Session_Options.reuse_equal_corrections` opts a client into the core's exact
correction-reuse path. It defaults off and requires stable deterministic step
semantics. `client.stats.reused_correction_ticks` reports retained records while
`replayed_ticks` counts simulated correction steps. It changes local work only,
not snapshot cadence, packet contracts or authoritative validation. Mixed
Scrapyard workloads initially expose few matching records, so the option is
disabled by default. Measure the workload before enabling it.

`Session.control_consumed` reports whether the supplied control was used by an
actual local/authority input step during the last `session_frame` call. It is false
when there was no prepared tick, prediction is blocked, a snapshot merely moves
or bootstraps the timeline, or the role does not consume local controls. Use this
receipt to clear pending device edges; a larger timeline head alone does not prove
input was sampled. The field resets at each Session or Room frame call, including early returns.
It does not report authority acceptance or delivery acknowledgment.

```odin
error = rgd.session_frame(&session, dt, control)
if session.control_consumed {r.buttons_consume(&buttons)}
```

Immutable procedural polygons can use [mesh2_polygon](mesh2.md), with ordinary
Godot node transforms and instance tint for animation.

Room clients can display [recovery-backup status](room_backup.md), including
approval, freshness and uncertainty, without using UI state as authority permission.

For short linear visual motion, `session_tick_phase` feeds a caller-owned
[`view.Tick_Phase`](../view/phase.md) after Session/Room advances. Prediction
stalls and fencing cannot turn a wrapped fixed-clock fraction into backward
render motion. Gameplay membership and collision decisions remain in the model.

[Room moderation](room_moderation.md) queues durable enrolled-member removal and
tracks its result, preserving bans through successor replacement and old-checkpoint
recovery. Direct Session bans retain their checkpoint durability contract.

[Steam Room destinations](steam_room.md) use explicit authenticated endpoint
encoding and fresh peer construction through recovery. Local contract acceptance
is recorded separately from still-pending live multi-account Steam validation.

[Typed archetype registries and scene pools](archetypes.md) connect stable gameplay
IDs and baked definitions to independently authored local scenes and appearances.

[Typed scene adapters and optional view codegen](adapter-bindings.md) provide
owned script/archetype bindings, permanent scene bindings, scope tracking, typed
visitation, contextual errors and checked Resource/bake helpers.
