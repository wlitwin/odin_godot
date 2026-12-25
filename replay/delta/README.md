# Canonical snapshot deltas

`replay/delta` provides a sparse XOR codec and a bounded snapshot cache over
canonical bytes from `replay/schema`. Use it to send changes against an acknowledged
snapshot baseline. It never compares compiler-layout padding.

The little-endian delta format contains a u16 run count, then sorted,
non-overlapping `(offset:u16, size:u16, XOR bytes)` runs. Values are at most 65,535
bytes. Encode/decode preflight the complete operation before modifying output and
allocate nothing. Dense changes can produce larger deltas; the sender then uses
a full snapshot.

`Cache` owns fixed-size values keyed by nonzero stream-local snapshot IDs.
`cache_find` returns borrowed bytes. Copy a promoted baseline if it must survive
cache eviction. Clear history when the connection/checkpoint serial changes.

`cache_note_prehashed` avoids repeating a digest calculation. It is a trusted
local optimization: its digest must have been computed over the exact supplied
bytes. It does not validate a wire-provided hash. The networking receiver still
computes and compares the reconstructed target digest before using this path.
The cache owns its byte copy; duplicate IDs require the same digest and bytes.

The network runner promotes only ACKs matching a snapshot actually sent on the
current connection generation and checkpoint serial. Receivers reconstruct into
scratch, validate checksum/schema/game state, then cache and acknowledge. Missing
baselines request a full snapshot without inventing state or resetting the game
when normal simulation history remains available.

```sh
nix develop --command bash tests/replay_delta/run.sh
nix develop --command bash tests/replay_net/run.sh
```

Checksums detect compatibility/corruption issues; they do not authenticate peers
or prove that a client simulated honestly. The session retains that responsibility.

Encoding keeps very short equal prefixes on the byte path, then skips equal
eight-byte regions with explicitly unaligned, bounded loads. A differing word
locates its first changed byte from the appropriate endian-dependent end.
Differing runs keep their original byte boundaries and ordered XOR format. Complete
preflight and failure-without-output-mutation remain in place. Native and executed
WASM corpora compare the resulting bytes with the bytewise reference.

`encode_bounded(base, target, dst, budget)` emits the identical sparse format only
if it fits both the budget and destination. It can stop scanning once the candidate
is too large. Unlike `encode`, failure does not report the required size; output
remains untouched. Output must not overlap either input.

`encode_smallest(base, target, dst, workspace)` chooses the smallest existing sparse
or LZ4 encoding that fits, preferring sparse on a tie. A bounded tiny-sparse trial
can rule out LZ4; otherwise LZ4 stays in its existing scratch stage while bounded
sparse encoding attempts to beat it. A nil workspace selects sparse-only behavior.
Failure leaves output unchanged, and success changes only the returned extent.
Workspace/input/output aliasing is rejected. Selection adds no allocation or
workspace bytes, changes no decoder or wire format, and retains exact chosen bytes.
The network runner bounds the result so that a delta must beat the full snapshot.

## Fixed-width bodies with an outer compressor

For a reliable ordered broadcast with its own framing and compression,
`xor_in_place(base, body)` turns unchanged regions into zeros without
adding a run table. Both arguments must have the same length and occupy
disjoint storage. Failure leaves both unchanged. Keep the original canonical
snapshot for the next baseline, apply the transform to scratch storage, then
compress. The receiver decompresses and applies the same operation to recover
the exact bytes.

The operation alone does not encode a baseline ID or recover lost packets.
Use an explicit tick chain and a full frame at each admission boundary.
An ordered room stream
keeps separate send and receive baselines and sends periodic full frames.
Use acknowledged deltas or independent snapshots on an unordered transport.

## Packing numeric prediction errors

`encode_column(values, dst)` accepts 1–64 signed 32-bit integers. Pass
one prediction error per entity for the same field, such as estimated
position minus actual position. The application chooses the grid, the
predictor and a stable row order. This works for continuous fields on a
fixed-point grid and for integers such as cooldowns. To avoid drift, quantize
absolute values before subtracting the prediction. Both endpoints must
derive their predictions from the same quantized baseline.

A zero byte represents a column of exact predictions. Otherwise the low
seven bits of the header give the width (1–32) of each signed error after
zigzag encoding. Bit 7 selects a changed-row mask in little-endian byte
order. Sparse records omit zeros. Dense records include all rows. Each
record packs the low bits first and ends on a byte boundary.
`decode_column(src, values)` uses the supplied row count, validates lengths
and returns the consumed bytes. Supply disjoint input and output buffers.
Verify the final cursor and the decoded state before promoting a baseline.

A snapshot adapter
uses this codec for soldiers and vehicles on its ordered stream. The
network measurements
include periodic full frames as well as deltas.

## Independent range-coded columns

Use the [range stream](range.odin) and [residual columns](residual.odin) when a game
already predicts numeric fields and many of its signed errors are small. The
schema belongs to the game. Both endpoints must agree on the field order, row
counts, context offsets and frozen model before processing packets.

1. Allocate one `Range_Count` per context. Reserve `RANGE_COLUMN_MODELS` per
   column, `RANGE_BYTE_MODELS` per byte tree and one per individual flag.
   Use disjoint offsets for fields with different distributions.
2. Start each offline example with `range_trainer(counts[:])`. Visit its flags,
   bytes and columns in the same order as the sender. Start each group of
   entities with a zeroed `Range_Rows`. Check `range_finish` for every example.
   Discard the training run on failure. Counts persist across examples.
3. `range_freeze` writes one little-endian u16 per context using integer
   arithmetic. The smoothed probability of zero is
   `(zeroes + 0.5) / (observations + 1)`. `range_load` expands these bytes to
   an immutable starting model of paired fast and slow probabilities.
4. Copy the starting model to reusable scratch before **each** encode and
   decode. Pass the same signed residuals used by `encode_column`. Only the
   application baseline can be shared between packets. Dropping one range
   stream has no effect on later probability estimates.

```odin
// One group of 1–64 entities. Both model arrays have RANGE_COLUMN_MODELS entries.
copy(work[:], frozen[:])
tx := delta.range_encoder(dst, work[:])
rows: delta.Range_Rows
if !delta.range_column(&tx, 0, &rows, residuals) {return false}
size, ok := delta.range_finish(&tx)
if !ok {return false}

copy(work[:], frozen[:])
rx := delta.range_decoder(dst[:size], work[:])
rows = {}
if !delta.range_column(&rx, 0, &rows, recovered) {return false}
_, valid := delta.range_finish(&rx)
return valid
```

The caller supplies disjoint storage for model, stream and columns. Encoding
can stop at a byte budget. On failure discard the scratch output and use an
alternative representation. The decoder checks the full arithmetic endpoint
and exact extent. It never fills a short stream with implicit zeroes. Decode
into scratch and check the packet checksum, field bounds and finish result
before publishing anything. The stream provides no framing, integrity check
or baseline lookup of its own. See [the packet tests](../../tests/replay_delta/residual_test.odin).
