# Replay Hello and Loot views

Run Hello to see fixed-tick gameplay displayed in Godot, Loot to inspect a
corrected inventory transfer, or Network to connect a host, client and observer.
Hello and Loot are **offline**. Network uses Replay's runner, the runtime that
schedules simulation steps and manages network input and history. The original
`hello_net`, `hello_sim`, Cavecrawl, and Scrapyard projects remain separate.

From the repository root:

```sh
# Interactive Hello: arrows move, Space/Enter fires, Escape restarts.
nix develop --command bash examples/replay_hello/play.sh

# Interactive loot: Space corrects the predicted winner, Escape restarts.
nix develop --command bash examples/replay_hello/play.sh loot

# Builds both scenes and exercises real Godot processes headlessly.
nix develop --command bash examples/replay_hello/run.sh

# Four-process networking gate, including injected 240 ms round-trip latency.
nix develop --command bash examples/replay_hello/network_run.sh

# Interactive network host, then join from another terminal.
nix develop --command bash examples/replay_hello/play.sh network
REPLAY_ROLE=join nix develop --command bash examples/replay_hello/play.sh network
```

The Network scene's role, port and address come from the `role`, `port` and
`address` launch settings: the environment variables `REPLAY_ROLE`, `REPLAY_PORT`
and `REPLAY_ADDRESS`, else `--role=join` and the like after Godot's `--` on the
command line. When a setting is unset, the scene's **Session** group in the
Inspector supplies it; `network.tscn` stores Role Host, port 49421 and
`127.0.0.1`, so pressing Play hosts. The scene plays `host`, `serve`, `join` or
`watch` (the shared role words of [godot:launch](../../docs/libraries/launch.md));
`solo` stops with a message naming those four. `serve` is an avatarless
authority; `host` has a local player; `join` connects as a player and `watch` as
a spectator. Receive-delay `REPLAY_LATENCY` (milliseconds) and `REPLAY_TOKEN`, a
deterministic identity label for tests, are launch settings too; normal clients
generate random credentials.
This Network example does not persist identity across app restarts or perform
host migration.

The fault decorator also accepts `REPLAY_JITTER` in milliseconds and
`REPLAY_LOSS`/`REPLAY_DUPLICATE` in packets per 10,000. Loss/duplication affect
unreliable traffic; reliable ordering/delivery is preserved. For example:

```sh
REPLAY_JITTER=20 REPLAY_LOSS=1000 REPLAY_DUPLICATE=1000 \
  nix develop --command bash examples/replay_hello/network_run.sh
```

The gameplay gate requires acknowledged delta traffic on every participant,
alongside movement, action, state, and effect assertions.

The scripts set the collection root and scripts DLL path for the engine; the
project has its own name and build outputs. `REPLAY_PREBUILT=1` skips compilation
only when running the acceptance gate against already current binaries.

## Hello

The script uses `game.Timeline`, the shared model's name for its Replay timeline
runtime, directly; generated Godot
registration stays separate from the pure model package.

`shared/hello/game.odin` contains the complete simulation, shared with native
tests: frame-owned actors, static kinematic collision, fire cooldowns, and
projectile creation/expiry. The arena's walls come from the scene:
`walls.tscn` is a StaticBody2D whose CollisionShape2D children are the walls,
and `hello.tscn` and `network.tscn` both instance it as their `Walls` node.
`scripts/level.odin` reads the rectangles with `scene.bake_rects` before the
first tick, and the World keeps them in a `replay:"content"` field, so moving
or resizing a wall in the editor changes the game with no code edit and
network peers with different arenas refuse each other. `scripts/hello.odin` samples devices, advances fixed
ticks, settles each one at once with `view.settle_tick`, and presents copies
through `replay/godot`. Read it
top to bottom for the game: the script struct, opening the timeline when the
node is ready, the per-frame flow (sample input, step, present) and teardown.

Two sibling files extend the same script, and the game runs without either.
`scripts/hello_debug.odin` holds the optional [debugging tools](#debugging-tools)
together with the Godot-callable `pause` and `rewind_to` methods.
`scripts/hello_checks.odin` holds the read-only `probe_*` methods that the test
drivers call.

The offline Hello scene's second avatar is a stationary reference. Both avatars
are player-controlled in the separate Network scene.
Short button presses are buffered across render frames that produce no tick.
Ordinary pause discards buffered gameplay edges and fixed-clock remainder. A
control already held when pausing or resuming must be released before it can act
again; presses made entirely while paused do not become deferred gameplay.
Normal local state is immediately confirmed. Explicit playback rewind creates a
fresh epoch from a retained frame; it does not rewrite already committed history
inside the original epoch.

The test walks and fires using Godot's Input API, waits for projectile expiry,
rewinds to a retained live-projectile frame, and verifies that its scene instance
returns without replaying the historical muzzle effect. It also audits the real
gameplay state after presentation.

## Loot

`scripts/loot.odin` imports the loot model from
`godot:examples/replay_loot/game` without changes. This example therefore requires a repository
checkout rather than only a packaged addon. It shows the blue player's predicted
inventory transfer, then lets you correct the action to the orange player.

The complete world is revised; the presentation journal cancels the original
take and begins the replacement while keeping the unchanged projectile effect.
Repeated correction produces no duplicate effects. The fixture intentionally
leaves that interaction unconfirmed and advances by commands for inspection.

## Validation

`run.sh` requires `REPLAY_HELLO_OK` and `REPLAY_LOOT_VIEW_OK` and rejects script
errors, engine errors, and scenario failures. It builds on the engine-free
`tests/replay` and `tests/replay_view` suites, including a WASM type-check of the
instantiated view, clock, adapter, and game code. The broader [input/history/recording tests](../../tests/replay_hello_input/README.md)
also run Chrome workflows. These are technical behavior checks, not a
network comparison or a claim of human play-feel parity. The Hello drivers read
the game through the methods in `scripts/hello_checks.odin`, and the Network
driver through those in `scripts/network_checks.odin`.

## Debugging tools

One [`Debug_Tools`](../../replay/godot/debug/README.md#all-local-tools-as-one-owner)
owns these tools: `scripts/hello_debug.odin` opens it and `scripts/hello.odin`
runs it each frame. The game does not need them. Set the scene’s `debug_enabled`
inspector property or launch with `REPLAY_DEBUG=1`
for the [local diagnostic overlay](../../replay/godot/debug/debug.md). F8 toggles the panel
and F9 explicitly audits recent replayable history. It is disabled by default.

The same option enables the [local history dock](../../replay/godot/debug/scrubber.md).
F10 pauses for inspection; its slider paints retained frames without changing the
live world. Resume keeps the original future, while Branch starts from the selected
frame under a fresh presentation epoch. F8 can hide the audit panel while leaving
the dock visible. Input held during inspection must be released before it controls
the resumed game. This is an offline authoring workflow, independent of the network
scene and the original Hello projects.

With `REPLAY_DEBUG=1`, F10 opens local history inspection. Choose a retained tick
and a field, then Apply to preview. Reset or Resume discards edits; Branch starts
from the edited frame. Game invariants are checked before accepting each edit.
See [ownership, supported values and limits](../../replay/godot/debug/scrubber.md).

The history dock also exports a portable recent recording: `user://hello.rplrec`
on native (override with `REPLAY_RECORDING_PATH`), or a browser download. Export
uses original history; preview edits are recorded after Branch. The separate
[headless verifier](../../replay/diagnostic/recording.md#godot-export-and-hello-verifier)
replays the file with Hello's shared model and reports the first mismatch.

**Open recording** loads a native `.rplrec` file or browser file selection. Play
and the slider inspect recorded frames; Details shows verification results. Return
to game restores the original pause, while Continue from recording starts a new
local branch. Rejected replacements keep the previous loaded recording. See the
[playback ownership and limits](../../replay/diagnostic/playback.md).
