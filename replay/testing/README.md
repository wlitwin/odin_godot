# Feature scenarios

Use `replay/testing` to compare a feature's corrected or restored simulation
against an uninterrupted reference. It runs without Godot and owns/destroys its
timelines, checkpoint buffers and temporary servers. Results include before/after
frames and a structured report (`phase`, failing tick where available, timeline/network error, final
canonical state hash). Only `.Complete` is success; a zero-initialized report fails.

```odin
result := scenario.correction(initial, step, predicted[:], actual[:], first_late_tick)
assert(result.report.phase == .Complete)
assert(result.before.state.health == 8 && result.after.state.health == 10)
```

The two input arrays start at `initial.tick + 1`. The harness runs a predicted and
uninterrupted reference timeline, replaces the corrected suffix once the actual
inputs arrive, audits it, and compares every retained frame and event occurrence.
Choose history large enough to retain the entire scripted scenario. An incorrect
prefix outside the corrected suffix is a visible comparison failure.

```odin
drive: proc(^net.Server(World, Control, Action, Event, SEATS), u64) -> net.Error
result := scenario.takeover(initial, model, config, 20, 70, drive)
assert(result.report.phase == .Complete)
```

Takeover runs to step 20, captures/encodes/decodes a network checkpoint, restores a
new authority epoch, and continues through step 70. The uninterrupted reference
receives the same epoch observation. A drive callback may submit scripted inputs
or actions identically to both server runtimes; nil supplies neutral input. Before/after
frames let the feature assert a remaining wind-up, exactly one hit, or other rules.
It compares continuation frames/events and audits the restored timeline.

This helper uses an in-memory server and a fixed local test credential. It does
not emulate leases, transport loss, authentication, browser storage or live host
failure. Keep tests through the real session/recovery stack for those contracts.
Scrapyard's existing recovery tests remain separate.

`tools/wasm_equal.mjs` executes a self-contained WASM export and compares its u64
hash against one native `hash=...` result. A zero result, unexpected import,
missing/multiple native results, trap or mismatch fails. Build/link each game's
corpus normally; Stormcaller uses Emscripten for the same math implementations.

`tools/peers.py` provides `Peer`, `free_port` and `run` for POSIX local integration:
unique logs, required/error markers, one shared deadline, optional final hash
agreement, and process-group termination/kill on failures. All logs survive a
failure. Free-port selection still has the normal bind race; readiness and network
behavior belong to the test protocol. The helper sends no external messages.

Stormcaller's focused tests exercise these helpers:

```sh
nix develop --command odin test tests/replay_scenarios -collection:godot=.
REPLAY_STORM_OUT=/absolute/fresh/results \
  nix develop --command bash tests/replay_stormcaller/run.sh
```

## Local playtesting

These helpers let a game exercise its own simulation, command codec and scene presentation. They have no knowledge of a particular game's entities, assets or engine nodes.

### Two endpoints

Import `lab "godot:replay/testing"` and `tr "godot:replay/transport"` from Odin. Keep the loopback at a stable address for its lifetime. The client is peer 1 and the server is peer 2. The sender and receiver booleans describe the **local endpoint** on each call.

```odin
pair: lab.Loopback
if !lab.loopback_open(&pair, 817) {return}
defer lab.loopback_close(&pair)
// One-way latency, additional jitter, then loss, reorder and duplicate rates per 10,000.
if !lab.loopback_faults(&pair, 50, 22, 100, 500, 50) {return}
if lab.loopback_send(&pair, false, .Unreliable, request) != .Sent {return}
if !tr.memory_advance(&pair.memory, 100) {return}
buffer: [tr.MAX_PACKET_BYTES]u8
message := lab.loopback_receive(&pair, true, buffer[:])
if message.state == .Received {consume(buffer[:message.count])}
```

Advance to an absolute millisecond time. Call receive until the queue is empty before stepping that endpoint. Check send results and `pair.memory.stats`. Unreliable samples can disappear. Ordered traffic retries and can block later packets. Queue capacity, payload size and memory overhead scale with `packets` and `packet_bytes`. The default reserves space for 256 maximum-sized packets. Use one instance per test. A seed fixes fault choices for identical calls and clock values. OS scheduling and game menu input still affect the call sequence.

The game adapter connects Godot to this API. Its local session supplies the same codecs used by joined clients. For a transport operation trace use the [recording and playback transports](../transport/README.md). For a gameplay recording also keep simulation content IDs, input sequence boundaries, decoder anchors and snapshot or event history. The game's local recording illustrates that second layer.

### Seeded simulations and performance budgets

The Python helpers use the standard library. `batch.trials(binary, rows, jobs, timeout)` invokes one isolated process per argument row. Each process writes a JSON document to stdout and exits nonzero on a failed simulation. Results retain input order. `batch.total` adds matching counter trees and rejects changed grid dimensions. Keep identifiers, fixed geometry and random seeds outside the totals. Distinguish time-limited rounds from wins.

For a benchmark, store a report with `version`, `scenario` and `samples`. Use a dictionary of nonnegative measurements for each sample. Include the engine, hardware, roster and workload in the scenario. Pass each metric's allowed fractional increase and minimum absolute change to `regression.compare`. An increase must exceed both to fail. The helper checks the median and rejects missing columns and mismatched scenarios. Save the raw runs alongside the comparison.

From the repository root run `nix develop --command odin test tests/replay_testing -collection:godot=.` and `python3 -B tests/replay_testing/test_tools.py`.
