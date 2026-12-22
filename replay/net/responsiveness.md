# Replay prediction and responsiveness

The goal is immediate, reversible feedback for a local action and a single authority for shared outcomes. The integration test uses a shooter whose room protocol sends compressed snapshots and sparse events on independent channels.

## Roadmap

| Phase | Deliverable | Evidence required |
| --- | --- | --- |
| 1. Replay defaults | Declare action timing, bind one local step for input and reconciliation, select views by owner and reconcile command effects. | Native tests cover missing declarations, duplicate inputs, rejection, timeout, authority arriving first, ownership changes and replay. Compile the public path for WASM. |
| 2. Shooter | Use these APIs for infantry, vehicles, weapons, equipment and pings. Reuse gameplay rules across authority and projection. | Compare predicted motion at the acknowledged command. Check that effects play once and that rejected actions grant no benefits. |
| 3. Workshop | Run a playable local client against the real worker simulation. Control delay, jitter, loss and reordering. Show corrections and feedback diagnostics. | Exercise both the editor controls and the path they launch. Check clean and adverse profiles. |
| 4. Validation | Verify the full workflow and document extension points, limitations and test results. | Exercise rendered clients, headless multiplayer, the Workshop bake and the framework suite. |

## Design boundary

A full Replay session owns its simulation timeline and [tick journal](../view/README.md). Keep using them when the client and authority exchange complete event batches. A custom snapshot consumer can receive an input acknowledgment before a projectile, after it, or without ever seeing it. Advancing the tick journal on that acknowledgment would incorrectly treat missing effects as resolved. The lightweight path needs explicit receipts for sparse events and must preserve the existing event identity and presentation semantics.

The game decides which data is safe to project and what proves a command succeeded. Replay owns replay ordering, bounded history, presentation timing and duplicate suppression. A receipt changes presentation. Damage, actual inventory, seat grants and scores always come from the authority.

## Match presentation to delivery

Feed each accepted, increasing command acknowledgment and the newest submitted command to `net.delivery_observe`. Use `net.delivery_budget` with the local command clock and explicit lower and upper bounds. The estimate includes a decaying high-water mark, outstanding commands, jitter and six ticks of slack. Keep that upper bound shorter than the retained history. Passing it as the optional minimum age to `feedback_advance` allows an already running preview to survive a delay spike. The effect's own deadline still applies. Keep the acknowledgment clock separate from server ticks.

For remote poses call `net.playout_observe` once per complete update cadence. A 60 Hz simulation sending one cohort every other tick uses cadence 2. Multiple chunks from one tick must not be treated as multiple clocks. Give `playout_cursor` the usual delay plus `playout.extra`, limited by the game's view-time and lag-compensation policy. Shooter allows one extra tick. A presentation delay never grants the client control over hit outcomes.

Use the [testing helpers](../testing/README.md) to validate fast and slow delivery, late recovery, rejection, repeated events and synthetic clock jitter.

## Add an action

1. Add one value to your game's action enum. Give it a row built with `net.action_rule`. The helper defaults to `Predict`. An uninitialized row is `Undeclared` and fails validation. Check the plan against the **independently defined** button mask. This catches missing bits, overlapping declarations and accidental use of reserved bits. Axes and outcomes can have zero button bits.
2. Put the shared state transition in the model. Both authority and client call it with the same normalized command. Keep the client's scratch data separate from live collision, health, scores and inventory.
3. Use `net.Predictor` for a bounded sequence of outstanding commands. Bind the step procedure once at reset. A fresh step can present effects. Correction only rebuilds state. Render a projected field through `net.response_source`, which takes the owner from the last accepted state.
4. When an effect needs to survive a correction, start it with a command ID. Register how to remove it. Match the server's response to that ID and update the existing instance. An acknowledgment alone only tells you which controls can be discarded.
5. Exercise the action at normal latency, at high latency, with a refused command, with a duplicate confirmation and across a change of ownership. Verify local response before the first round trip and the final authority state separately.

| Rule | Local behavior | Shooter example |
| --- | --- | --- |
| `Predict` | Run the shared transition for the owner and replay pending controls after correction. | Driving, flight, walking and the weapon clock |
| `Preview` | Start reversible presentation. Keep any real object or grant in authoritative state. | A thrown supply box |
| `Confirm` | Defer the result until a server fact is available. | Hit marker, score and respawn |
| `Watch` | Sample observed state. Deliver a remote event when its displayed cause matures. | Remote actors and vehicles |

The portable API uses the same one-based owner numbers as `view.Entity_View`. Zero has no owner. `response_source` selects prediction only for a matching, available owner. Use the server's occupancy to select a vehicle driver and the weapon operator separately. If the inputs are unavailable, draw the observed pose. The complete runner can continue to use [prediction groups](groups.md), `Model.event_policy` and its tick journal.

### A small projection

```odin
import net "godot:replay/net"
import "core:slice"

Action :: enum {Move, Throw, Award}
rules := [Action]net.Action_Rule{
    .Move  = net.action_rule(1),
    .Throw = net.action_rule(2, .Preview, true),
    .Award = net.action_rule(response = .Confirm),
}
plan, ok := net.action_plan(slice.enumerated_array(&rules), 3)
assert(ok && plan.edges == 2)

// A control moves along a line. The boundary can change between snapshots.
move :: proc(position: ^int, input: int, wall: ^int) {
    position^ = min(position^ + input, wall^)
}
wall := 50
p: net.Predictor(int, int, int, 60)
net.predictor_reset(&p, 0, 0, move)
assert(net.predict(&p, 1, 4, &wall) == .None)
assert(net.predict(&p, 2, 5, &wall) == .None)
assert(p.phase == .Live && p.state == 9)
wall = 6
assert(net.reconcile(&p, 4, 1, &wall) == .None)
assert(p.phase == .Corrected && p.state == 6)
```

Validate authority identity, frame order and acknowledgment before changing the boundary. `predict` rejects a stale sequence or a full history. Keep sending input and wait for a newer acknowledgment on capacity pressure. Use the same projection state at the same command to measure corrections. Difference from the delayed server pose includes normal forward travel. Keep the lower-level [Client_Projection](state_codec.md) for custom composition.

### Sparse effects

```odin
import view "godot:replay/view"

f: net.Feedback(u32, 96)
cancel: [96]view.Change(u32)
_, err := net.feedback_reset(&f, 1, 0, cancel[:])
assert(err == .None)
id := net.feedback_id(&f, 42, u32(Action.Throw))
result, change := net.feedback(&f, rules[.Throw], id, .Start, 17, 87)
assert(result == .Begin && !change.confirmed)
// Server assigns object 209. The renderer adopts its earlier preview 17.
result, change = net.feedback(&f, rules[.Throw], id, .Accept, 209)
assert(result == .Confirm && change.previous == 17)
```

Each feed is scoped to a seat and a monotonically increasing epoch. Use the input sequence as the occurrence tick and a distinct action or part for each independent effect. Keep these changes on their command clock. Feeding them into a world-tick journal would mix two timelines. A complete session already has its own event feed.

- Start only on the live path. Update changes the payload in place. Confirm preserves the age and identity of a running effect. An accepted event without a prior preview produces one confirmed Begin. Repeated starts and duplicate confirmations return `Duplicate`. An acceptance after expiry returns `Late` once so the game can display a surviving object without playing a second one-shot. An explicit rejection is final.
- Reject on an actual refusal. Call `feedback_advance` with the local clock and a safe retirement frontier. The deadline is an absolute command tick. Expiry cancels a temporary visual and does not infer gameplay rejection. The server still supplies real objects and continuing projectile samples. Retain completed IDs through the possible late delivery window.
- Pass enough cancellation storage to advance or reset. Insufficient space fails without partial retirement. Drain the returned cancellations before dismantling the old view. A new epoch invalidates earlier IDs. A full feed returns `Capacity` and counts the overflow. Do not start an untracked effect.
- Keep values detached and bounded. The game owns its meshes, sounds and cancellation callbacks. Review `stats` for duplicate requests, overflows and expired effects. These counters see traffic routed through Replay. They cannot detect arbitrary direct calls to scene or audio APIs.

## Reference implementation

The game’s declarations generate the reliable input mask, local presentation mask and Workshop catalog. The projector uses the same order, weapon, grenade and movement code as the host. Pose selection merges only renderable columns, keeping seat and health fields authoritative. Native receipts carry small payloads to the scene adapter. Direct room traffic, LAN, custom compression and the protocol 65 packet layout are unchanged.

For a new feature, start from [the lifecycle tests](../../tests/replay_net/response_test.odin) and the delayed room example. Use Workshop → Network to compare the same action under different conditions. Measure a real server separately for device limits, Internet congestion and geographic latency.

## Verification record

All four phases were exercised locally on 22 December 2026 with Godot 4.8 on Apple silicon.

| Check | Result |
| --- | --- |
| Replay | 208 networking tests, 37 view tests, 24 transport tests and the 64-seat fixture passed. The WASM fixture compiled. The two developer snippets ran together in an Odin test program. |
| Shooter | `./check.sh` passed 226 model tests, five-map validation and the network suite, including a host with 63 separate ENet clients. A separate local gateway run passed direct WebRTC, ordered delivery, team transfer and fallback. |
| Visual and action tests | Rendered tests covered trigger timing, weapon variants, supply and C4 acceptance/refusal, grenades, doors, vehicle cameras, parachutes, rescue and duplicate suppression. A repeated shot confirmation left the original shot age unchanged. |
| Workshop | The editor dispatched the scripted playtest, displayed its report and completed the five-map editor lifecycle test. The interactive client displayed 29 rounds while the authoritative snapshot still showed 30, then settled at 29. |
| Distribution check | A clean web export entered a 64-slot solo round in local Chrome. Release filtering excludes the native test harness. No service was deployed. |

At 50 ms each way without loss, the largest difference between the displayed vehicle pose and its eventual matching authoritative command on the five scripted routes was 3.21 cm. This compares corresponding commands. The Workshop chart measures a different quantity, the correction applied when the client receives and replays an update. In one editor run with seven bots, 50 ms each way, 0–22 ms of jitter, 1% loss, 5% holds and 0.5% duplicates, the peak raw correction was 18.65 cm. Both tracked effects were confirmed and there were no invalid packets, stalls or overflows. These are individual local runs. Packet scheduling, player collisions and connection conditions affect the results.

A separate diagnostic that quit the editor immediately after opening a main-screen dock logged a Godot `grab_focus` warning. It reproduced with the previous plugin on the Guide tab and with no test launch. The ordinary editor lifecycle and the end-to-end Network button run both passed without that diagnostic.
