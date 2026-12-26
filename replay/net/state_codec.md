# Larger rooms and custom state serialization

## Choose capacity at build time

The default authoritative runner supports up to eight players and sixteen peer records. Compile the client and authority with the same `-define:REPLAY_NET_SEATS=64` for a larger game. For the SDK build scripts, include that flag in `SCRIPT_BUILD_FLAGS` for both development and export. Set the model’s final type parameter to the number of simulated seats. A smaller room can use a smaller model within the same build.

| Resource | Default | 64-seat profile |
| --- | ---: | ---: |
| Playable seats | 8 | 64 |
| Peer records, including observers | 16 | 64 |
| Gameplay occurrences per tick | 32 | 64 |
| Additional action verdicts per tick | 8 | 64 |
| Pending actions per peer | 16 | 16 |

The compile-time ceiling accepts 8 through 64. It sizes the authority’s peer tables, snapshot caches, event journals and diagnostics. The facts schema participates in the negotiated contract. A mismatched build fails admission. The live handshake also checks the gameplay protocol version. The direct Godot ENet host uses the peer budget. Transport, provisioning, P2P and complete-physics backends can have narrower limits. Budget memory and egress for the actual game. Snapshot history multiplies the encoded size by the peer count and cache depth.

Run `nix develop --command bash tests/replay_net/run.sh` from the repository root. The large fixture joins 64 separate in-memory clients and drives 64 actions and 64 gameplay events on one tick. It checks correction, every action result, the highest seat bit and checkpoint recovery with both standard and custom encoding. This is a correctness check, not a throughput guarantee for an Internet host.

## Choose a serialization boundary

Use the default public schema for portable values and automatic field validation. Use [replication](replication.md) for recipient filtering. If a game already has a compact representation, it can supply a fixed-size state payload on the ordinary value runner.

```odin
model.state_codec = net.State_Codec(World){
    layout = {id = 701, bytes = 12},
    encode = garden_encode,
    decode = garden_decode,
}
```

The [complete example](../../tests/replay_net/state_codec_test.odin) represents a uniform grid with one exceptional tile as three little-endian words. A decoder reconstructs the grid from those words. Use a new nonzero ID for any change in meaning, field order or quantization. Both ID and byte count enter the network contract.

* `encode(value: World, dst: []u8) -> bool` receives the recipient projection and an exact-size zeroed buffer. Write deterministic, portable bytes. Reject values the representation cannot express.
* `decode(src: []u8, dst: ^World) -> bool` receives the exact payload and a zeroed candidate. Check lengths, indices, finite values, enums and ranges. A failed decode cannot publish state or become a delta baseline. Normal model or recipient validation still runs before acceptance.
* Callbacks must be pure. Treat the source as read-only. Preserve every value required for prediction, or supply an explicit prediction group. Do not rely on native struct padding or host byte order.
* A custom codec controls the entire public state. Setup refuses fields tagged `replay:"authority"` because those fields require schema filtering. Managed complete physics retains its own `Complete_Codec` contract.

Replay encodes the Welcome and snapshot metadata, controls, actions and event packets. Snapshots use the same acknowledgment, delta, compression, repair and fragmentation paths. Array shuffling is disabled for opaque custom payloads. The complete encoded packet including headers must fit 65,536 bytes. Snapshot parts split that message for transport. The full authority checkpoint still uses the archive schema. When caching a checkpoint codec, pass `layout = model.state_codec.layout` to `checkpoint_codec_init`.

For a completely custom message layout, `replay/schema.pack_bytes` and `unpack_bytes` handle the envelope. The application supplies its protocol, admission and body validation.

## Predict local controls on an existing transport

Start with [Predictor and the action policies](responsiveness.md) to bind the step once, keep live effects separate from replay and inspect corrections. The primitive below backs that workflow.

`Client_Projection(State, Control, Capacity)` is a bounded value history for games that receive latest-state snapshots with input acknowledgments. The authority may publish a later tick with the same acknowledgment while it holds the last received input. Keep snapshot ordering and sequence ordering distinct.

1. Call `projection_reset` at admission, respawn or a possession change. Validate snapshot scope and ordering in the caller.
2. Call `projection_step` once for each fresh numbered control. On success, present immediate feedback from the projected state. If the window is full, keep sending inputs and wait for an acknowledgment before predicting more.
3. Call `projection_reconcile` with validated authority state and its last consumed sequence. Replay discards acknowledged inputs and reapplies the rest in order. A stale acknowledgment fails without changing the projection. The caller supplies the current read-only boundary, such as observed vehicle hulls. Never play sounds or mutate the scene inside the step callback.

The shooter uses its Predictor wrapper with both ENet and dedicated rooms. The game still owns its compressed broadcast, sparse destruction stream and room handshake. Its native World occupies 261,792 bytes on the tested arm64 build. Its network view starts with 4,800 floats (19,200 bytes) and sends equipment, terrain and effects separately. The game’s event pool allows 2,252 occurrences per tick. A public state codec alone cannot replace that event and recovery design.

## Use the displayed time on a custom transport

For the standard runner, use `client_present` so Replay can verify the snapshot identities on the server. An existing ordered stream may have only a render cursor and its own ping probes. Use `net.bounded_view_age(tick, presented, estimate, slack, limit)` with all arguments in simulation ticks. The authority supplies the evaluation tick, an independent estimate, the allowable deviation, and a hard cap. The client supplies only the fractional cursor. A cursor that just predates the oldest sample can use that sample if the overrun and the correction from the server estimate each fit the supplied slack. A missing, nonfinite, future or outlying cursor receives the capped server estimate. Use a negative cursor for an absent sample. A zero estimate disables compensation.

This helper bounds a hint. It cannot prove receipt of an individual frame. The server remains responsible for ownership, tick ordering, collision, clocks, and rejecting stale identities. Record the accepted timing and observations in Replay state or tick input before applying them. Keep entity and vehicle identity stable across both samples of a `replay/history.bracket` query. Remove history on discontinuities such as a respawn.

The sample collision queries show how to interpolate historical poses without mutating live actors. Each projectile stores its launch delay. The game determines which actions use that delay, how it changes over time, and which world objects must remain live. The dedicated server notes describe these choices and the test cases.
