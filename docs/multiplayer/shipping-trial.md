# Qualify a small multiplayer game

Choose the first supported target in concrete terms. Record the game build and
content version, engine and SDK revisions, minimum hardware, player count, hosting
role, transport, and what happens if the host leaves. Use the same exported build
through a full play session. Keep per-role results so a responsive host cannot
mask a stalled client.

## Set the budget before testing

| Player or developer question | Measure |
| --- | --- |
| Does the game stay responsive during an ordinary round? | Game update time and displayed frame intervals at p50, p95, p99, and the observed maximum. Include the number of frames and the duration. |
| How expensive is a correction? | Time the complete restore and replay. Record its depth, number of samples, local feedback time and any visible position jump. Keep join and steady play separate. |
| Can the typical host afford the upload? | Count delivered bytes per second per recipient during active play and bytes sent during join or resync. Record inclusion of transport headers and retransmissions. |
| Will a returning player fit on the minimum machine? | Measure resident memory through initial seating, accepted checkpoint size, peak simultaneous recovery allocations, time to regain control and subsequent state agreement. |
| Can someone else operate this release? | Have a developer install the packaged SDK, export, join from another machine, collect one report and deploy an update to their own test environment. Record which steps needed maintainer help. |

For Dockyard's published browser build the existing targets include a normal
whole-frame p95 of 4 ms and maximum of 10 ms, and an eight-step correction p95 of
16 ms and maximum of 25 ms. The gate also requires the declared sample population.
Use [the browser contract](https://github.com/wlitwin/odin_godot/blob/main/tests/box3d_web/contract.json)
when interpreting Dockyard results. A different game should set its own limits
from its target frame rate, physics, transport and hosting costs.

### Dockyard on the reference workstation

The exact itch build 2443101 completed ten jobs per arrangement with 17 ms
injected receive delay per peer and an owned TURN relay. Chrome hosting Firefox
passed the original timing and sample-count limits. Firefox hosting Chrome
recorded one 22.54 ms normal update among 36,596 normal host samples. The other
normal updates peaked at 7.24 ms. That update advanced from tick 3330 to 3331,
with zero repair steps. A separate [5,100-tick diagnostic](https://github.com/wlitwin/odin_godot/blob/main/tests/replay_dockyard/qualification/published-2443101-phase.json) used internal phase timers and reached the same tick with a 5.46 ms maximum normal update. The original hitch remains unexplained.

| Client, 610 seconds | Eight-step repairs | p95 | Maximum |
| --- | ---: | ---: | ---: |
| Firefox, Chrome host | 2,996 | 2.240 ms | 7.779 ms |
| Chrome, Firefox host | 3,343 | 2.165 ms | 2.520 ms |

With zero injected delay the two complete runs met the observed time limits and
recorded 93 and 99 exact eight-step repairs, below the required 128. The
[published artifact report](https://github.com/wlitwin/odin_godot/blob/main/tests/replay_dockyard/qualification/published-2443101.json)
keeps each population and verdict separate, including the superseded driver runs.

## Reproduce the native reference measurements

Run from the repository with the pinned development shell.

```sh
nix develop --command python3 tests/quickdraw_capture/budgets.py /absolute/new/budget-output
QUICKDRAW_CAPTURE_OUT=/absolute/new/match-output nix develop --command bash tests/quickdraw_capture/run.sh
```

The first command checks Kit with 100, 500 and 2,000 replicated entities and
eight-tick repairs of 32, 128 and 512 predicted entities. Session allocation peaks
exclude the game's entity allocator. Replay decodes a complete Quickdraw
checkpoint and starts a fresh authority. Timing runs use the ordinary allocator.
A separate tracked run records allocations through the receiver's allocator and checks cleanup. Its peak excludes the source authority, thread stack and renderer.
Both paths check the restored game state. This measures local installation of
already available bytes. A player's reconnect also includes connection, admission,
transfer and presentation.

The second command plays four actual dedicated-server matches. Each player has
a separate raw UDP link. The ten one-second buckets from seconds 10–20 include
delivered ENet payload and retransmissions, excluding IP and UDP headers.
Process RSS is sampled every 250 ms. The launch-to-seated interval includes
process startup. These observations and the engine-free measurements above
describe different costs. See the [shot capture guide](https://github.com/wlitwin/odin_godot/blob/main/tests/quickdraw_capture/README.md)
for a disputed shot.

### Reference measurements on Apple M3

| Operation | Conditions | Observed |
| --- | --- | --- |
| Kit correction | 512 predicted entities, eight replayed ticks, 25 forced corrections | p50 0.2452 ms, p95 0.2460 ms, maximum 0.2462 ms |
| Kit late join | 2,000 replicated props, in-memory transport | 2.260 ms to apply the join, 3.59 MiB peak tracked receiver session allocations |
| Kit cold host resume | Same 2,000 props, 88,097-byte snapshot | 2.255 ms to restore, 3.60 MiB peak tracked receiver session allocations |
| Replay cold authority restore | Two-player Quickdraw state with a live projectile, 5,936-byte checkpoint, 15 timed restores | p50 15.10 ms, maximum 15.58 ms, 8.42 MiB peak receiver heap on the separate allocation run |

The Kit prop fixture and Replay duel have different state and recovery contracts.
Use each reference to spot a regression in that path. The [native budget results](https://github.com/wlitwin/odin_godot/blob/main/tests/quickdraw_capture/macos-budgets.json)
record the compiler, binary hashes, counts and other capacities. The game or
operating system may exceed these sampled costs in a different workload.

## A disputed shot from the reference run

In Kit's cover course, shooter 3's fourth firing sample showed target 2 at
(60.0, 113.461). The authority reconstructed (60.0, 113.675) at tick 341
when adjudicating at tick 360. The ray met cover first. The shooter received
the tracer in the same logged millisecond as input sampling. The target's tracer
callback ran on its own frame 353. This report lets a developer answer the
player without changing rewind limits or guessing from ping.

For this two-player open course, delivered server-to-shooter traffic had a
median one-second rate of 2.92 KiB/s in Kit and 14.25 KiB/s in Replay. The
players used distinct links and both games rendered a tracer for every traced
authority decision. This is a headless Apple M3 reference run with each game's
own replication policy. The [compressed reference capture](https://github.com/wlitwin/odin_godot/blob/main/tests/quickdraw_capture/macos-final-capture.json.gz)
retains every shot and the individual one-second buckets.

To learn the implementation before running a study, follow the [solo shop](solo-shop.md) and its complete [Kit](../kit/contested-shop.md) and [Replay](../replay/predicted-shop.md) conversions. For an unaided study, participants should see the exercise brief before the worked solutions.

## Run an independent trial

| Trial | Who runs it | What to record |
| --- | --- | --- |
| Convert a working solo purchase | One developer tries Kit and Replay on separate fresh copies of the same playable shop. Alternate which framework is first across participants. | Run the [paired conversion trial](https://github.com/wlitwin/odin_godot/tree/main/tests/solo_to_multiplayer). Compare rule rewrites, files changed, networking concepts learned, unaided time, partial transfers and duplicate feedback under contention. |
| Author a second Replay mechanic | Five developers familiar with Godot/Odin who have not maintained Replay. Each starts with a fresh packaged starter. | Start time, first playable round with another person, help needed, failed attempts, and an explanation of a losing prediction. Proposed success criterion is four of five finishing in one afternoon without maintainer guidance. Give participants the [door brief](https://github.com/wlitwin/odin_godot/blob/main/build/template/replay/dev/locked_door.md). |
| Play co-op across two home networks | Two people on different physical networks and machines using the exact release ZIP or verified storefront build. | Time from invite to both players controlling robots, one job completed, how the session presents a disconnect and return, and each player's account of a hitch. Include the target hardware and browser on each end. |
| Play the competitive duel | Two players and a facilitator. The facilitator assigns link conditions without showing them to the players, swaps roles, and alternates the framework order. | One disputed hit and one shot near cover. Record the sample ID, what shooter and target saw, their independent judgment, and the time an unfamiliar developer needed to explain each shot. |
| Ship an update | A game team outside the framework maintainers. The team owns a disposable release target. | Package and build identities, installation and export time, a regression report from a player, a verified fix, deployment result, and an update or explicit compatibility refusal for a returning player. Measure join and recovery on the chosen minimum machine. |

### Measure an independent conversion

Run the trial tools from the SDK checkout in `nix develop`. Give the developer a fresh project for each framework, the same anonymous ID in both arms, and the exercise brief. Assign which framework comes first before they begin. Keep the worked solutions out of an unaided session.

```sh
trial=tests/solo_to_multiplayer/trial.py
python3 "$trial" start kit ../learner-kit --participant learner-a
python3 "$trial" check ../learner-kit
python3 "$trial" begin ../learner-kit
```

`start` supplies a solo game with a Buy button. For an addon-based test append `--sdk /path/to/addons/odin_godot` to each `start` command. The first `check` buys the torch offline. Once the developer has played the game, `begin` records its unchanged baseline and starts the conversion clock. They can now use the Kit API reference to add a host and client. Check the conversion and collect their observations:

```sh
python3 "$trial" check ../learner-kit
python3 "$trial" report ../learner-kit
```

The checker runs solo, a client-only purchase and competing purchases. The client connects to the host through a separate loopback UDP proxy which delays packets in both directions. Both players retry after settlement. The tool prints a fresh check directory even on failure. Edit `.trial/observations.json` in the developer's project to record active minutes, help, networking concepts, rewrites and their explanation of the losing request. Use `null` for an unmeasured observation. Re-run `report` after recording it.

Repeat with `start replay ../learner-replay --participant learner-a`, starting again from the solo project, then run the same `check`, `begin`, conversion and final `check` steps. Produce the side-by-side result with:

```sh
python3 "$trial" compare ../learner-kit ../learner-replay --out ../learner-a.json
```

Read `passed`, `observed_peer_runs`, `partial_frames` and `duplicate_sound_starts` together. Zero observed defects in a failed or unobserved run cannot establish that the mechanic worked. `rule_edited` reports changes to the original rule file. Ask about equivalent logic added elsewhere. `changes` counts authored project edits, including setup and presentation. `wall_seconds_to_first_passing_check` includes checking time and breaks. The participant's active minutes answer the separate question about authoring effort. Editing source after a pass requires a new check for the current revision.

For each run retain the original result, including failed attempts. Use an
anonymous participant ID and a role. A passing automated check, a maintainer
demonstration and an unaided participant result answer different questions.
