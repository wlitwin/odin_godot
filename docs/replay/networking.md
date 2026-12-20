# Replay networking

Choose who settles gameplay, what the client predicts, and how processes connect.
Use [the Session starter](godot.md) before configuring a custom runner.

## Choose authority and history together

| Game model | Runtime | Consequence |
| --- | --- | --- |
| Authoritative host or dedicated server | Session with Host/Server/Client/Observer roles | Authority validates inputs and settles results; clients predict within the chosen scope |
| Trusted cooperative engine physics | Owner observation policy and Body2/Body3 adapters | Replay records accepted outputs; it does not rewind Godot's contact solver |
| Deterministic fixed-roster peers | P2P runner and admitted peer setup | Peers must reproduce the same model from the same inputs |

Content identity, schema, tick rate, and policy must match before admission.
Player identity comes from the authenticated connection-to-seat mapping; a
payload naming another player cannot establish ownership.

For a complete native host and client using the same model, build [the predicted shop](predicted-shop.md). It includes the model, role setup, seat validation, display and shutdown in one example.

For larger authoritative rooms, see [capacity and custom state serialization](../../replay/net/state_codec.md). It covers the 64-seat build, the public state codec and local prediction on an existing snapshot transport.

## Controls and actions

Continuous controls belong to ticks. The selected policy defines how an absent
sample is held or replaced. A discrete action carries sequence identity and a
settled outcome, so retransmission does not repeat the gameplay operation.

Choose action scheduling deliberately. A shot may need its tick deadline, while
an interaction may be admitted at receipt time. Both still need gameplay
validation and ordering. The [runner reference](https://github.com/wlitwin/odin_godot/blob/main/replay/net/README.md)
documents scheduling, action outcomes, prediction groups, and recipient views.

### Report a rejected purchase

In the [shop controller](predicted-shop.md), the UI can immediately draw the provisional bag and still tell the buyer when the authority declined a request. Keep the sequence returned by `rgd.session_issue` if you want to match one button press. A nonzero sequence with a successful submit can still lead to a rejected gameplay predicate. Read a confirmed `.Action_Result` change for the local seat to learn its actual verdict.

For example, add `last_request: u64` to the shop root and import `v "godot:replay/view"`. In the button handler, replace the existing call to `session_issue` inside `if self.ready` with the following. This dialog tracks one outstanding click.

```odin
if self.last_request != 0 {return}
sequence, err := rgd.session_issue(&self.session, true)
if err == .None {
    self.last_request = sequence
} else {
    gd.print("Purchase could not be queued")
}
```

Increase the shop's `rgd.Presentation(net.Net_Event(r.Seat), 1)` route count to `2`. Initialize the routes with the existing sound and a second consumer for results:

```odin
self.presentation = {
    epoch = options.network.epoch,
    routes = {
        rgd.presentation_route(&self.sale),
        {owner = self, change = shop_result},
    },
}
```

The callback below can live in `scripts/shop_game.odin`. Checking the seat and sequence prevents another buyer's result from changing this buyer's status. Clear the saved sequence after handling the verdict. Refresh it when starting a fresh Session.

```odin
shop_result :: proc(owner: rawptr, change: view.Change(net.Net_Event(r.Seat))) {
    g := cast(^ShopGame)owner
    result := change.occurrence.value
    if result.kind != .Action_Result || result.seat != g.seat ||
       result.sequence == 0 || result.sequence != g.last_request ||
       change.kind == .Cancel || !(change.confirmed || change.kind == .Confirm) {
        return
    }
    g.last_request = 0
    if result.applied {
        gd.print("Purchase accepted")
    } else {
        gd.print("Purchase declined")
    }
}
```

This example accepts another click once the first request has settled. A UI with multiple independent operations can keep a table keyed by sequence for its current Session and seat. Retire that UI state on disconnect or a change of authority and reconcile it with restored authoritative inventory. Continue drawing inventory from the selected World in every case.

## Correction and recovery

An accepted authority checkpoint replaces the corresponding state and occurrence
batch, then stages the predicted suffix before committing. Older settled state
cannot be rewritten by ordinary correction. Missing history, baseline loss, or
a long outage requires the explicit resync/recovery path.

The confirmation frontier marks settled simulation. Presentation can select a
different display time and must consume occurrence changes separately. Read
[Presentation](presentation.md) before adding speculative effects.

A recipient-filtered public snapshot does not contain everything needed to
become authority. Keep complete private backups restricted to trusted successors.
Use [Party and Room recovery](recovery.md) when authority can change.

### When a client stalls

A client stalls when snapshots stop reaching it, or when its own process stops
running for a while. Occurrence batches use the reliable channel and keep
arriving; snapshots are unreliable and only the newest one matters.

- While no new snapshot arrives, the observed view stays on the last authority
  frame it installed and remote objects stop moving. The client keeps predicting
  its own inputs until `Config.max_prediction` ticks past the confirmed frame.
  Then `client_step` returns `Capacity` and `Stats.stalls` counts each refused
  step; the world, journal and queued actions are kept.
- The next snapshot whose occurrence batches are complete is installed at once,
  and the observed view jumps to it. One that is ahead of the client's
  prediction replaces it directly (`Stats.snapshot_catchups`). A gap longer
  than the retained history starts a resync instead.
- After a pause, the fixed-step clock steps at most eight ticks in the first
  frame and drops the rest, so the client's inputs then reach the authority
  late, and the authority plays the held control for those ticks. Each snapshot
  reports the newest input tick received, late or not. The client runs at twice
  the tick rate until it has made up that measured deficit plus a three-tick
  reserve, then returns to normal speed; meanwhile a Session frame can step two
  ticks, each with that frame's control, as any frame longer than a tick does.
  Its inputs are late for about one round trip plus the dropped ticks. A report
  about an input sent before the prediction was rebuilt from a snapshot starts no
  catch-up. See [input timing](https://github.com/wlitwin/odin_godot/blob/main/replay/net/input_timing.md).
- When the client's own unreliable packets are lost instead, the authority plays
  the held control for each tick whose input never arrived. Every input packet
  repeats the last eight ticks, so a short loss costs nothing. A longer one does
  not speed the clock: the client waits for a report about a current input.

## Transports

Native direct sessions use ENet. Browser sessions use WebRTC, with signaling and
relay configuration supplied by the deployment: the signaling server introduces
peers and resolves room codes (the `signaling` launch setting, as in Kit), and
a relay is the TURN server that carries traffic when no direct path works. The
simulated link has the same launch settings and units as Kit's (`latency`,
`jitter`, `loss` and `duplicate`, loss and duplication in percent); see
[godot:launch](../libraries/launch.md#link-simulation). Replay keeps ENet's packet
throttle at its limit on every connection: by default ENet drops unreliable
packets whenever round trips grow, which frame-paced polling and a busy CPU
cause even on an idle link, and it can drop every snapshot that way. Replay's
own per-peer egress budget bounds what it sends. A native ENet peer cannot
directly connect to a browser RTC peer; mixed-platform sessions need a common
backend and a native RTC extension.

Plain ENet is unencrypted. Session tokens and checksums do not provide transport
confidentiality. Use the authenticated/confidential transport configuration
appropriate to the chosen network and trust model.

## Keep work bounded

Use the runner's packet, queue, ingress/egress, history, and prediction limits.
Measure World size and full replay cost on the deployment hardware. Application
queues, asset exchange, and persistence need their own bounds.

See [Support](support.md) for the supported configurations and
[the Godot package map](https://github.com/wlitwin/odin_godot/blob/main/replay/godot/README.md)
for optional transport, input, scene, storage, and diagnostic imports.
