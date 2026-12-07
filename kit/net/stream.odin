package kit_net

// stream is owner-authoritative field streaming with delayed, interpolated sampling.
//
// Fields flagged .Owner_Stream (gd:"owner") are authoritative on the peer that
// owns the entity, not on the host. The owner writes them as last-value
// snapshots every network tick on the unreliable-ordered channel: a dropped
// packet is superseded by the next one, so no loss recovery is needed.
// Everyone else (the host included, which is just another remote peer for
// these fields) pushes arriving snapshots into a per-entity Stream_Ring and
// samples the ring at (timeline_now - delay), interpolating .Interp fields
// between the two surrounding samples (Lerp_Kind decides how) and stepping the
// rest. Clamping matches interp.odin: never extrapolate, hold.
//
// Timeline: ring timestamps are whatever the caller stamps pushes with. Two
// models are valid: receiver arrival time (simple: sample at local_now - delay;
// jitter becomes a small velocity wobble that the delay absorbs) or sender
// time (the batch carries the owner's clock; map it through a per-peer
// Clock_Sync for a jitter-corrected timeline). The wire format carries the
// sender stamp either way, so a session can switch models without a format
// change.
//
// These fields never appear in authority delta batches (diff_mask skips
// .Owner_Stream), so streams and deltas are disjoint: full snapshots set the
// initial values and streams own them from then on.

import "core:math"

// Byte size of one stream snapshot in struct layout (just the streamed fields,
// in desc order, tightly packed): the shape ring blobs hold and blending reads.
// 0 = this entity type streams nothing.
stream_data_size :: proc(desc: ^Entity_Desc) -> int {
    return subset_view(desc, .Owner).struct_bytes
}

// Byte size of one stream snapshot on the wire (Wire_Kind encodings applied).
// Packets carry this; the receiver decodes to struct layout as the packet
// arrives (stream_decode) so rings, warps and blending never see wire bytes.
stream_wire_size :: proc(desc: ^Entity_Desc) -> int {
    return subset_view(desc, .Owner).wire_bytes
}

// Decode one wire-encoded stream snapshot into a struct-layout blob (the caller
// sizes `dst` with stream_data_size). This is the packet-arrival half of Wire_Kind.
stream_decode :: proc(dst: []u8, wire: []u8, desc: ^Entity_Desc) {
    _ = subset_decode_full(subset_view(desc, .Owner), dst, wire)
}

@(private = "file")
stream_field_ptr :: proc(entity: rawptr, f: Field_Desc) -> [^]u8 {
    return ([^]u8)(rawptr(uintptr(entity) + f.offset))
}

// Owner side: append the streamed fields' current values, wire-encoded.
stream_write :: proc(w: ^Writer, entity: rawptr, desc: ^Entity_Desc) {
    subset_write_entity(w, subset_view(desc, .Owner), entity)
}

// ---------------------------------------------------------------------------
// Receiver side: a fixed ring of timestamped snapshots per remote-owned entity.

// Samples kept per ring. At the 20 Hz default that is 800 ms of history, wide
// enough that the delayed sample point (about 2 send intervals back) almost
// always finds a surrounding pair even through jitter and a dropped packet or two.
INTERP_CAP :: 16

Stream_Ring :: struct {
    times:  [INTERP_CAP]f64,
    blobs:  [INTERP_CAP][]u8, // each stream_data_size bytes, allocated on first use
    warps:  [INTERP_CAP]u8, // the owner's teleport counter at each sample
    seeded: bool, // slot 0 is a seed sample for an ownership change (see stream_ring_seed), awaiting its first real sample
    head:   int, // oldest sample
    count:  int,
}

stream_ring_destroy :: proc(ring: ^Stream_Ring) {
    for b in ring.blobs {
        delete(b)
    }

    ring^ = {}
}

// Forget every buffered sample but keep the allocations. An ownership transfer
// calls this: the buffered timeline is the old owner's motion, and sampling
// across the change would slide the entity from where the old owner left it to
// wherever the new owner stands, a movement nobody performed.
stream_ring_reset :: proc(ring: ^Stream_Ring) {
    ring.head = 0
    ring.count = 0
    ring.seeded = false
}

// Seed a fresh ring with the entity's current streamed fields as a single
// synthetic sample stamped `t`, to bridge an ownership change. A ring reset at
// an ownership transfer starts empty, and render time (now - interpolation
// delay) then sits before the new owner's first sample for a full interpolation
// window, so every watcher's motion would pause for about a window at each
// transfer. The seed is this peer's freshest knowledge at the transfer;
// interpolation runs from the seed to the first real sample and motion
// continues smoothly.
stream_ring_seed :: proc(
    ring: ^Stream_Ring,
    t: f64,
    entity: rawptr,
    desc: ^Entity_Desc,
    allocator := context.allocator,
) {
    v := subset_view(desc, .Owner)

    if v.struct_bytes == 0 {
        return
    }

    if ring.blobs[0] == nil {
        ring.blobs[0] = make([]u8, v.struct_bytes, allocator)
    }

    subset_capture(v, entity, ring.blobs[0])
    ring.head = 0
    ring.count = 1
    ring.times[0] = t
    ring.warps[0] = 0
    ring.seeded = true
}

// Write the ring's newest sample straight into the entity, with no render delay.
// This is the ownership-transfer snap: the freshest value the old owner sent,
// applied before the ring is reset.
stream_ring_flush_newest :: proc(ring: ^Stream_Ring, entity: rawptr, desc: ^Entity_Desc) {
    // A ring holding only its own seed sample is not received data: an owner's
    // ring gets no pushes, so at demotion it still holds the seed from its own
    // grant. Flushing it would move every watcher back to the pose where the
    // possession started for one interpolation window, then snap forward again
    // as real samples arrived.
    if ring.count == 0 || (ring.seeded && ring.count == 1) {
        return
    }

    newest := (ring.head + ring.count - 1) % INTERP_CAP
    stream_blend(entity, desc, ring.blobs[newest], ring.blobs[newest], 0)
}

// Write one wire-encoded snapshot (stream_write's output) straight into the
// entity's streamed fields: the values an entity released to nobody rests at.
stream_apply_wire :: proc(entity: rawptr, desc: ^Entity_Desc, wire: []u8) {
    values := make([]u8, stream_data_size(desc), context.temp_allocator)
    stream_decode(values, wire, desc)
    stream_blend(entity, desc, values, values, 0)
}

// Push one snapshot (copied). Stale arrivals, at or before the newest sample's
// stamp, are dropped (the unreliable-ordered channel already discards
// reordered packets; this is a second guard).
//
// A newer warp counter flushes the ring. A warp is the owner declaring a cut
// (teleport, respawn, level change), and the buffered pre-warp samples are a
// timeline nobody should keep watching: without the flush, remote screens would
// keep rendering it for a full interpolation delay while the reliable channel's
// deltas have already moved the world on. Flushing shows the cut at delta
// latency; the warp check in stream_ring_sample remains for a ring that mixes
// warps, which should no longer occur.
//
// The warp comparison is u8 serial arithmetic, not inequality, and it runs
// before the stale-stamp check. Both properties are needed:
//   * An ownership transfer bumps the warp and resets rings, but the old
//     owner's in-flight packets (pre-bump warp) can arrive about one round trip
//     after the new owner's first sample. "Different warp means flush" would let
//     each of them wipe the ring and snap every screen backward, once per stale
//     packet. An older serial must be dropped, never blended, as the
//     supersede contract in registry.odin promises.
//   * Two packets pumped in one frame carry equal stamps; if the second one
//     carries the warp bump, a stamp-first check would discard the cut.
stream_ring_push :: proc(ring: ^Stream_Ring, t: f64, data: []u8, warp: u8 = 0, allocator := context.allocator) {
    if ring.seeded && ring.count == 1 {
        // The only sample is the seed: this peer's own fields at the transfer,
        // stamped with no warp. Adopt the first real sample's warp so the blend
        // spans the transfer instead of snapping at a spurious warp change.
        ring.warps[0] = warp
        ring.seeded = false
    }

    if ring.count > 0 {
        newest := (ring.head + ring.count - 1) % INTERP_CAP
        nw := ring.warps[newest]

        if warp != nw {
            if (warp - nw) & 0x80 == 0 {     // strictly newer serial: the cut applies now
                stream_ring_reset(ring)
            } else {     // a straggler from an older timeline: drop, never blend
                return
            }
        } else if t <= ring.times[newest] {
            return // same timeline: drops packets the ordered channel failed to reorder
        }
    }

    slot: int

    if ring.count < INTERP_CAP {
        slot = (ring.head + ring.count) % INTERP_CAP
        ring.count += 1
    } else {
        slot = ring.head
        ring.head = (ring.head + 1) % INTERP_CAP
    }

    if ring.blobs[slot] == nil {
        ring.blobs[slot] = make([]u8, len(data), allocator)
    }

    assert(len(ring.blobs[slot]) == len(data), "stream snapshot size changed mid-session")
    copy(ring.blobs[slot], data)
    ring.times[slot] = t
    ring.warps[slot] = warp
}

// Blend the streamed fields of `lo`/`hi` at `alpha` straight into the entity.
@(private = "file")
stream_blend :: proc(entity: rawptr, desc: ^Entity_Desc, lo, hi: []u8, alpha: f32) {
    v := subset_view(desc, .Owner)

    for e in v.entries {
        f := v.fields[e.field]
        off := int(e.struct_off)
        dst := stream_field_ptr(entity, f)
        lerp := f.lerp if .Interp in f.flags else Lerp_Kind.Snap

        switch lerp {
        case .Snap:
            // Step: hold the older sample until the next stamp, and at the
            // stamp (alpha == 1: t landed exactly on it, the common case when
            // the sample clock ticks in lockstep with the sender's) take the
            // newer one, or a discrete value would land a whole tick behind the
            // interpolated fields beside it.
            src := alpha >= 1 ? hi : lo
            copy(dst[:f.size], src[off:off + f.size])
        case .F32:
            df := ([^]f32)(dst)
            lf := ([^]f32)(&lo[off])
            hf := ([^]f32)(&hi[off])

            for i in 0 ..< f.size / 4 {
                df[i] = lf[i] + (hf[i] - lf[i]) * alpha
            }
        case .F64:
            df := ([^]f64)(dst)
            lf := ([^]f64)(&lo[off])
            hf := ([^]f64)(&hi[off])

            for i in 0 ..< f.size / 8 {
                df[i] = lf[i] + (hf[i] - lf[i]) * f64(alpha)
            }
        case .Quat:
            assert(f.size == 16, ".Quat blends exactly 4 x f32 (xyzw)")
            quat_nlerp(([^]f32)(dst), ([^]f32)(&lo[off]), ([^]f32)(&hi[off]), alpha)
        case .Angle:
            df := ([^]f32)(dst)
            lf := ([^]f32)(&lo[off])
            hf := ([^]f32)(&hi[off])

            for i in 0 ..< f.size / 4 {
                df[i] = angle_lerp(lf[i], hf[i], alpha) // shortest arc, never the long way around
            }
        case .Custom:
            assert(f.blend != nil, "lerp = .Custom needs Field_Desc.blend")
            f.blend(rawptr(dst), rawptr(&lo[off]), rawptr(&hi[off]), alpha)
        }
    }
}

// Normalized lerp with hemisphere agreement: q and -q are the same rotation,
// so blend toward whichever sign of `b` is nearer `a` (a plain componentwise
// lerp across hemispheres collapses through zero and garbles the rotation).
// nlerp is not constant-velocity like slerp, but between stream samples about
// 50 ms apart the difference is invisible, and it is cheap on the render path.
// It is public like angle_lerp: the simulation lane's presenter blends .Quat
// predicted fields with the same rule, so there is one implementation.
quat_nlerp :: proc(dst, a, b: [^]f32, alpha: f32) {
    dot := a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
    sign: f32 = dot < 0 ? -1 : 1
    out: [4]f32
    len2: f32 = 0

    for i in 0 ..< 4 {
        out[i] = a[i] + (b[i] * sign - a[i]) * alpha
        len2 += out[i] * out[i]
    }

    if len2 > 1e-8 {
        inv := 1.0 / math.sqrt(len2)

        for i in 0 ..< 4 {
            out[i] *= inv
        }
    } else {
        out = {a[0], a[1], a[2], a[3]} // exact antipode midpoint: hold the earlier sample
    }

    for i in 0 ..< 4 {
        dst[i] = out[i]
    }
}

// ---- quaternion algebra for the simulation lane's predicted-rotation glide ---
//
// Components are [x, y, z, w] with w the real part (index 3): the layout of
// Odin's quaternion128 and gd.Quaternion, and the one quat_nlerp above already
// blends. These four are the minimum that the predicted-quaternion
// render-error glide needs (present.odin): the correction a client must ease
// across is a rotation, not a componentwise difference, so it is composed and
// decayed as one. dst may alias an input; each procedure reads its operands
// into locals before writing.

// The Hamilton product a ⊗ b (apply b, then a).
quat_mul :: proc(dst, a, b: [^]f32) {
    ax, ay, az, aw := a[0], a[1], a[2], a[3]
    bx, by, bz, bw := b[0], b[1], b[2], b[3]
    dst[0] = aw * bx + ax * bw + ay * bz - az * by
    dst[1] = aw * by - ax * bz + ay * bw + az * bx
    dst[2] = aw * bz + ax * by - ay * bx + az * bw
    dst[3] = aw * bw - ax * bx - ay * by - az * bz
}

// The conjugate (= inverse for a unit quat): the rotation undone.
quat_conj :: proc(dst, q: [^]f32) {
    dst[0] = -q[0]
    dst[1] = -q[1]
    dst[2] = -q[2]
    dst[3] = q[3]
}

// Renormalize in place: a product of two unit quaternions drifts by rounding,
// and the glide multiplies every frame. A degenerate (zero-length) quaternion
// is left as the identity, which is how a snapped or zeroed error reads as
// "no correction".
quat_normalize :: proc(q: [^]f32) {
    len2 := q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]

    if len2 > 1e-12 {
        inv := 1.0 / math.sqrt(len2)
        q[0] *= inv
        q[1] *= inv
        q[2] *= inv
        q[3] *= inv
    } else {
        q[0] = 0
        q[1] = 0
        q[2] = 0
        q[3] = 1
    }
}

// The rotation magnitude in radians (the SHORT arc: q and -q are one rotation,
// so |w|). Used to decide when a predicted-rotation correction is a snap.
quat_angle :: proc(q: [^]f32) -> f32 {
    w := abs(q[3])

    if w > 1 {
        w = 1
    }

    return 2 * math.acos(w)
}

// Sample the ring's timeline at `t` and write the result into the entity's
// streamed fields. ok=false only on an empty ring (the entity keeps its last
// or spawn values). Clamping: before the oldest sample gives the oldest; past
// the newest gives the newest, held (never extrapolate).
stream_ring_sample :: proc(ring: ^Stream_Ring, t: f64, entity: rawptr, desc: ^Entity_Desc) -> bool {
    if ring.count == 0 {
        return false
    }

    oldest := ring.head
    newest := (ring.head + ring.count - 1) % INTERP_CAP

    if t <= ring.times[oldest] {
        stream_blend(entity, desc, ring.blobs[oldest], ring.blobs[oldest], 0)
        return true
    }

    if t >= ring.times[newest] {
        stream_blend(entity, desc, ring.blobs[newest], ring.blobs[newest], 0)
        return true
    }

    for i in 1 ..< ring.count {
        hi := (ring.head + i) % INTERP_CAP

        if t <= ring.times[hi] {
            lo := (ring.head + i - 1) % INTERP_CAP

            // A teleport boundary (the owner bumped its warp counter: respawn,
            // level change, blink): never interpolate across the jump. Snap to
            // the far side; sliding across the map is exactly what the owner
            // asked to skip.
            if ring.warps[lo] != ring.warps[hi] {
                stream_blend(entity, desc, ring.blobs[hi], ring.blobs[hi], 0)
                return true
            }

            span := ring.times[hi] - ring.times[lo]
            alpha := span > 0 ? f32((t - ring.times[lo]) / span) : 1
            stream_blend(entity, desc, ring.blobs[lo], ring.blobs[hi], alpha)
            return true
        }
    }

    stream_blend(entity, desc, ring.blobs[newest], ring.blobs[newest], 0) // unreachable
    return true
}
