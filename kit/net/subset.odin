package kit_net

// subset is a flag-filtered view of an Entity_Desc, built once and shared by
// every caller. It packages the field walk `off := 0; for f in desc.fields {
// if .X not_in f.flags { continue }; ...; off += f.size }`, which would
// otherwise be repeated in kit/net and kit/sim, each copy able to drift in its
// offset bookkeeping. The view precomputes, per (desc, lane subset): which
// fields are members, their packed struct offsets (capture, restore, diff and
// blend blobs), their packed wire offsets (encode and decode payloads; the two
// differ under Wire_Kind.F16 and .Custom), the subset's sizes, and the delta
// mask width.
//
// The lanes partition the fields: .Owner_Stream and .Predicted are mutually
// exclusive, so every field is in exactly one of {Owner, Predicted, Delta},
// and Full is the union. Operations that need per-field metadata (encode,
// decode and blend kinds) reach it through entries[i].field into the view's
// `fields` slice. The view stores the slice, never a ^Entity_Desc: hand-built
// test descs return their wrapper by value (a fresh stack copy per call)
// while the backing array of fields is @(static), so the slice is the stable
// identity and the wrapper's address is not. The cache is keyed the same way.
//
// Cache: it lives for the process and is guarded by a mutex (the kit runtime
// is single-threaded, but `odin test` runs suites in parallel threads, so an
// unguarded global map would race). It uses a persistent allocator so that a
// per-test tracking allocator does not report the intentional process-lifetime
// cache as a leak. Views are heap-boxed so returned pointers survive map
// growth. The backing arrays of every desc, generated ([?] file-static) and
// hand-built (@(static)), outlive the process; a desc built over a freed heap
// slice would alias cache keys, so do not build one. Native builds default to
// the heap; the web host supplies its engine allocator and destroys the cache
// at shutdown.

import "base:runtime"
import "core:mem"
import "core:sync"

// The four subset predicates. Owner, Predicted and Delta partition the
// fields; Full is their union.
Lane_Subset :: enum u8 {
    Full, // every replicated field
    Owner, // .Owner_Stream: the owner-authoritative stream lane
    Predicted, // .Predicted: kit/sim's server-authority lane
    Delta, // neither flag: the authority delta lane
}

// The lanes an apply or restore leaves untouched. Only .Owner and .Predicted
// are meaningful: the receiver owns the stream, or the simulation lane owns
// the prediction, so a delayed echo from the host must not write those fields
// back. .Full and .Delta in the set are ignored.
Subset_Skips :: bit_set[Lane_Subset]

subset_member :: proc "contextless" (flags: Field_Flags, subset: Lane_Subset) -> bool {
    switch subset {
    case .Full:
        return true
    case .Owner:
        return .Owner_Stream in flags
    case .Predicted:
        return .Predicted in flags
    case .Delta:
        return .Owner_Stream not_in flags && .Predicted not_in flags
    }

    return false
}

// One member field: the desc index (the handle for encode and blend metadata
// and the mask bit in the session-replication lane) plus both packed offsets
// and both sizes, cached compactly so the size, capture and diff paths never
// touch the large Field_Desc.
Subset_Entry :: struct {
    field:      u16, // index into fields
    struct_off: u32, // packed offset in struct-layout blobs
    wire_off:   u32, // packed offset in wire-layout payloads
    size:       u32, // f.size
    wire_size:  u32, // field_wire_size(f)
}

Subset_View :: struct {
    fields:       []Field_Desc, // the desc's fields slice (stable backing; see header)
    entries:      []Subset_Entry, // members only, contiguous, desc order
    struct_bytes: int, // packed blob size
    wire_bytes:   int, // packed wire size
    mask_bytes:   int, // ceil(len(entries)/8) — the delta mask width
    has_wire:     bool, // any member re-encodes (wire != .Raw)
}

@(private = "file")
Subset_Key :: struct {
    base:   rawptr, // raw_data(desc.fields), the stable identity
    n:      int,
    subset: Lane_Subset,
}

@(private = "file")
g_views: map[Subset_Key]^Subset_View

@(private = "file")
g_views_mu: sync.Mutex

@(private = "file")
g_views_allocator: mem.Allocator

// Host integration: select persistent storage before the first view is used.
// The allocator must outlive every cached view. Ordinary native users need no
// setup; the Godot Web host installs its allocator automatically. Reconfiguring
// a populated cache would invalidate borrowed views and is refused.
subset_cache_init :: proc(allocator: mem.Allocator) -> bool {
    sync.lock(&g_views_mu)
    defer sync.unlock(&g_views_mu)

    if allocator.procedure == nil || len(g_views) != 0 {
        return false
    }

    g_views_allocator = allocator
    return true
}

// Host shutdown only, after all users have released their borrowed views.
subset_cache_destroy :: proc() {
    sync.lock(&g_views_mu)
    defer sync.unlock(&g_views_mu)

    if g_views_allocator.procedure == nil {
        return
    }

    context.allocator = g_views_allocator

    for _, view in g_views {
        delete(view.entries)
        free(view)
    }

    delete(g_views)
    g_views = nil
    g_views_allocator = {}
}

// The view for (desc, subset), built on first use and cached for the process.
// The returned pointer stays valid for the process lifetime (views are heap-boxed).
subset_view :: proc(desc: ^Entity_Desc, subset: Lane_Subset) -> ^Subset_View {
    key := Subset_Key{raw_data(desc.fields), len(desc.fields), subset}
    sync.lock(&g_views_mu)
    defer sync.unlock(&g_views_mu)

    if v, ok := g_views[key]; ok {
        return v
    }

    if g_views_allocator.procedure == nil {
        when ODIN_OS == .Freestanding {
            panic(
                "kit/net: the freestanding host must install persistent storage with subset_cache_init before using descriptors",
            )
        } else {
            g_views_allocator = runtime.heap_allocator()
        }
    }

    context.allocator = g_views_allocator
    n := 0

    for f in desc.fields {
        if subset_member(f.flags, subset) {
            n += 1
        }
    }

    v := new(Subset_View)
    v.fields = desc.fields
    v.entries = make([]Subset_Entry, n)
    i, soff, woff := 0, 0, 0

    for f, fi in desc.fields {
        if !subset_member(f.flags, subset) {
            continue
        }

        ws := field_wire_size(f)
        v.entries[i] = Subset_Entry{u16(fi), u32(soff), u32(woff), u32(f.size), u32(ws)}

        if f.wire != .Raw {
            v.has_wire = true
        }

        soff += f.size
        woff += ws
        i += 1
    }

    v.struct_bytes = soff
    v.wire_bytes = woff
    v.mask_bytes = (n + 7) / 8

    if g_views == nil {
        g_views = make(map[Subset_Key]^Subset_View)
    }

    g_views[key] = v
    return v
}

@(private = "file")
entry_field_ptr :: proc "contextless" (entity: rawptr, f: Field_Desc) -> [^]u8 {
    return ([^]u8)(rawptr(uintptr(entity) + f.offset))
}

// ---- the generic operations -------------------------------------------------

// Entity to packed blob (capture). dst must be struct_bytes.
subset_capture :: proc(v: ^Subset_View, entity: rawptr, dst: []u8) {
    for e in v.entries {
        mem.copy(&dst[e.struct_off], entry_field_ptr(entity, v.fields[e.field]), int(e.size))
    }
}

// Packed blob to entity (restore).
subset_restore :: proc(v: ^Subset_View, entity: rawptr, src: []u8) {
    for e in v.entries {
        mem.copy(entry_field_ptr(entity, v.fields[e.field]), &src[e.struct_off], int(e.size))
    }
}

// Entity equals packed blob, byte for byte.
subset_equal :: proc(v: ^Subset_View, entity: rawptr, blob: []u8) -> bool {
    for e in v.entries {
        if mem.compare(
               (cast([^]u8)entry_field_ptr(entity, v.fields[e.field]))[:e.size],
               blob[e.struct_off:e.struct_off + e.size],
           ) !=
           0 {
            return false
        }
    }

    return true
}

// Packed blob to wire, every member (full rows, stream snapshots from a ledger).
subset_write_blob :: proc(w: ^Writer, v: ^Subset_View, blob: []u8) {
    for e in v.entries {
        field_encode(w, &blob[e.struct_off], v.fields[e.field])
    }
}

// Entity to wire, every member (owner stream writes).
subset_write_entity :: proc(w: ^Writer, v: ^Subset_View, entity: rawptr) {
    for e in v.entries {
        field_encode(w, entry_field_ptr(entity, v.fields[e.field]), v.fields[e.field])
    }
}

// Wire to packed blob, every member; false = the payload is not exactly one
// full subset (the receiver's length check, as for the simulation lane's full rows).
subset_decode_full :: proc(v: ^Subset_View, dst: []u8, wire: []u8) -> bool {
    if len(wire) != v.wire_bytes {
        return false
    }

    for e in v.entries {
        field_decode(&dst[e.struct_off], ([^]u8)(&wire[e.wire_off]), v.fields[e.field])
    }

    return true
}

// ---- the masked delta codec -------------------------------------------------
//
// [mask bytes, little-endian][dirty members wire-encoded, in subset order].
// Mask bit i is the i-th member (subset ordinal), never a full-desc index. This
// one rule applies to every masked subset on the wire; the baseline is the
// caller's choice (the simulation lane deltas against an acknowledged ledger
// tick; the session-replication lane deltas against its shadow copy and
// commits it afterwards).

// Diff `now` against `base` (both packed blobs), write mask + dirty fields.
// Returns the mask (0 = clean). The caller decides whether a clean row is
// still sent; the simulation batch sends it, an all-zero mask being its cheap heartbeat.
subset_delta_write :: proc(w: ^Writer, v: ^Subset_View, now: []u8, base: []u8) -> (mask: u64) {
    for e, ord in v.entries {
        if mem.compare(now[e.struct_off:e.struct_off + e.size], base[e.struct_off:e.struct_off + e.size]) != 0 {
            mask |= 1 << u64(ord)
        }
    }

    for i in 0 ..< v.mask_bytes {
        write_u8(w, u8(mask >> (u64(i) * 8)))
    }

    for e, ord in v.entries {
        if mask & (1 << u64(ord)) != 0 {
            field_encode(w, &now[e.struct_off], v.fields[e.field])
        }
    }

    return mask
}

// Apply one masked payload onto `dst` (a packed blob pre-seeded with the
// baseline). false = malformed: short mask, truncated field, or trailing
// bytes. The whole row is refused, never half-applied past the check.
subset_delta_apply :: proc(v: ^Subset_View, dst: []u8, payload: []u8) -> bool {
    if len(payload) < v.mask_bytes {
        return false
    }

    mask: u64

    for i in 0 ..< v.mask_bytes {
        mask |= u64(payload[i]) << (u64(i) * 8)
    }

    woff := v.mask_bytes

    for e, ord in v.entries {
        if mask & (1 << u64(ord)) == 0 {
            continue
        }

        n := int(e.wire_size)

        if woff + n > len(payload) {
            return false
        }

        field_decode(&dst[e.struct_off], ([^]u8)(&payload[woff]), v.fields[e.field])
        woff += n
    }

    return woff == len(payload) // trailing garbage is malformed, not ignored
}
