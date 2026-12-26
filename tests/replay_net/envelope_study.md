# Measuring connected Replay message framing

[The probe](envelope_study_test.odin) reads actual protocol-8 messages queued by
the in-memory transport after 300 warmup ticks. It expands each eligible
message with the receiver's session, validates its original checksum and
requires a byte-identical result when shortened again. It checks the packet
count and reconciles the authority's byte and savings counters. The full
column shows the cost of the same records with canonical headers. It holds
the schedule fixed, so it excludes any benefit from avoiding fragmentation.

## Results

Application kbps per client over 1,800 ticks at 60 Hz, excluding transport overhead and retries. The small-game fixture uses two clients and the array fixtures use one. The parts case disables LZ4 to exercise fragmentation. The fault run uses three ticks of one-way latency, 1% loss and 1% reordering with four extra ticks of delay.

| Fixture | Download | Upload | Downstream saving with snapshots alone | Downstream saving with all eligible kinds |
|---|---:|---:|---:|---:|
| Replay Hello | 73.15 → 37.95 | 75.42 → 48.54 | 8.75% | 48.12% |
| Replay Hello with faults | 73.63 → 38.33 | 75.46 → 48.65 | 8.69% | 47.95% |
| Array, fragmented | 2,120.48 → 2,003.80 | 91.79 → 56.54 | 4.18% | 5.50% |
| Array, LZ4 | 112.24 → 64.24 | 101.09 → 61.41 | 17.11% | 42.77% |

Hello sent 6,600 downstream packets in the clean window. Only 1,200 were snapshots. The remaining 5,400 carried facts and redundant facts. Saving 40 bytes on the latter accounted for 216,000 of the 264,000 bytes saved. Large fragmented packets benefit less in percentage terms because they carry more data per envelope.

## Layout and tradeoffs

A one-byte format marker and tick width, one-byte kind, an absolute little-endian tick using the minimum 1–8 bytes, and the original eight-byte checksum replace the 52-byte envelope. This gives 11–18 bytes, including 12 for the tick range in these tests. The transport supplies the record length. The receiver restores the current schema version, epoch, fingerprint and content binding from local session state. No previous packet is needed. The checksum still covers the complete reconstructed header and body. It detects accidental corruption and does not authenticate peers.

The study covers malformed lengths, every truncation of sample packets, modified bytes, unknown contexts, stale epochs, content mismatches, incorrect fingerprints, short outputs, and tick boundaries through the largest u64. Fixtures include a 64-bit target and baseline digest in the existing compact snapshot layout. Their cost is separate from this envelope.

The first prototype measured 2,007.49 → 1,895.23 kbps on the fragmented
fixture. Production selects delivery and applies egress limits using actual
wire sizes. That can change which messages are scheduled. The datagram
boundary test sets the limit to exactly the connected snapshot size, then
reduces it by one byte and requires fragmentation.

Version 8 makes connected headers mandatory for eligible kinds. Earlier
fixtures that edited payloads at offset 52 now expand the received packet
before altering fields. The ENet loss proxies parse whole commands and
validate the checksum with the session supplied by the test client. The
checkpoint probe exposed an unrelated coupling between transport framing and
saved models. Keeping the model version independent lets the original saved
matches pass unchanged. The header savings are independent of custom games
that already use a separate message layout.

Run from the SDK checkout with `nix develop --command bash tests/replay_net/run.sh`.
The study prints `ENVELOPE` rows alongside the network suite.

## Validation notes

The network suite passed 215 tests and its separate large-packet check.
Frozen snapshot and observation runners rejected both mixed pairings.
All 111 Scrapyard model tests and the original diagnostics fixtures passed.
ENet targeted loss passed for snapshot acknowledgements, heartbeats and
actions. The native physics tests originally injected unshortened input and
action envelopes. Encoding those fixture packets before transport restored
the intended checks on conflicts, duplicate actions and historical views.
All 8 generic and 20 native physics network tests passed.

Seven older experimental Box3D suites still fail 11 cases. A control run
against revision `4369c3c5` with the same native library produced the same
assertion messages. These are the action retirement, action scope, fact
batching, facts recovery and spectator recovery experiments in
`tests/box3d_soak/replay`, two recovery flows and the native sampling
control. Several require a periodic driver image or an eight-tick prediction
window to create the fault. The current driver receives signed facts and a
status message, with a default prediction window of 30 ticks. For example,
the scope experiment saw zero periodic images and a head of 9 instead of 3
on both revisions. The original assertions remain in place. These cases
provide no passing evidence for either framing version.
