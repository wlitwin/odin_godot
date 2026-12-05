package kit_net

// wire is the byte format: a bounds-checked, little-endian, append-based Writer
// and a cursor Reader. It is deliberately plain: fixed-width fields, u16-length
// strings, and no variable-length integers, because bandwidth is not the
// constraint for the games Kit targets and simplicity and debuggability are.
// All multi-byte values are little-endian on the wire; every supported target
// (desktop and wasm32) is little-endian, so encoding and decoding is a copy.
//
// Error model: a Reader that runs past its data sets `err` and returns zero
// values from then on, so callers check `r.err` once after a decode block
// instead of after each field. A malformed or truncated packet can never read
// out of bounds or panic; remote input is untrusted.

import "base:intrinsics"
import "core:mem"

// The whole codec copies native bytes on the assumption that every target is
// little-endian. The assert makes a big-endian port fail at compile time
// instead of decoding every field wrongly.
#assert(ODIN_ENDIAN == .Little)

// Protocol-wide size limits. They are deliberately below the integer widths
// used by the framing: a u32 length is a representation, not permission to
// allocate gigabytes. Large application assets belong in kit/xfer, whose
// chunks each pass through this packet and field limit.
MAX_PACKET_BYTES :: 1024 * 1024
MAX_FIELD_BYTES :: 64 * 1024 - 1
MAX_CONTAINER_BYTES :: MAX_PACKET_BYTES
MAX_CONTAINER_ITEMS :: 4096

Writer :: struct {
    buf: [dynamic]u8,
}

writer_make :: proc(cap := 256, allocator := context.allocator) -> Writer {
    return Writer{buf = make([dynamic]u8, 0, cap, allocator)}
}

writer_destroy :: proc(w: ^Writer) {
    delete(w.buf)
    w.buf = nil
}

// Reset for reuse without releasing capacity, so the per-tick send path
// allocates nothing in steady state.
writer_reset :: proc(w: ^Writer) {
    clear(&w.buf)
}

writer_bytes :: proc(w: ^Writer) -> []u8 {
    return w.buf[:]
}

// Overwrite a u16 at `at` (an offset a caller noted with len(w.buf) before
// writing a count it did not know yet). This is the write-then-patch idiom for
// [count][entries...] framing, little-endian like everything else on the wire.
writer_patch_u16 :: proc(w: ^Writer, at: int, v: u16) {
    w.buf[at] = u8(v)
    w.buf[at + 1] = u8(v >> 8)
}

@(private = "file")
write_raw :: proc(w: ^Writer, p: rawptr, n: int) {
    old := len(w.buf)
    resize(&w.buf, old + n)
    mem.copy(&w.buf[old], p, n)
}

write_u8 :: proc(w: ^Writer, v: u8) {
    append(&w.buf, v)
}

write_bool :: proc(w: ^Writer, v: bool) {
    append(&w.buf, u8(v ? 1 : 0))
}

write_u16 :: proc(w: ^Writer, v: u16) {
    v := v
    write_raw(w, &v, 2)
}

write_u32 :: proc(w: ^Writer, v: u32) {
    v := v
    write_raw(w, &v, 4)
}

write_u64 :: proc(w: ^Writer, v: u64) {
    v := v
    write_raw(w, &v, 8)
}

write_i8 :: proc(w: ^Writer, v: i8) {
    write_u8(w, transmute(u8)v)
}

write_i16 :: proc(w: ^Writer, v: i16) {
    write_u16(w, transmute(u16)v)
}

write_i32 :: proc(w: ^Writer, v: i32) {
    write_u32(w, transmute(u32)v)
}

write_i64 :: proc(w: ^Writer, v: i64) {
    write_u64(w, transmute(u64)v)
}

write_f32 :: proc(w: ^Writer, v: f32) {
    write_u32(w, transmute(u32)v)
}

write_f64 :: proc(w: ^Writer, v: f64) {
    write_u64(w, transmute(u64)v)
}

write_net_id :: proc(w: ^Writer, v: Net_Id) {
    write_u32(w, u32(v))
}

write_player_id :: proc(w: ^Writer, v: Player_Id) {
    write_u64(w, u64(v))
}

// u16 length prefix: a single wire string is capped at 65535 bytes. Long
// payloads (join snapshots) are chunked above this layer, not sent as strings.
write_string :: proc(w: ^Writer, s: string) {
    n := len(s)
    assert(n <= MAX_FIELD_BYTES, "wire string exceeds MAX_FIELD_BYTES")
    write_u16(w, u16(n))

    if n > 0 {
        write_raw(w, raw_data(s), n)
    }
}

write_bytes :: proc(w: ^Writer, b: []u8) {
    n := len(b)
    assert(n <= MAX_FIELD_BYTES, "wire byte field exceeds MAX_FIELD_BYTES — use chunked kit/xfer for large payloads")
    write_u32(w, u32(n))

    if n > 0 {
        write_raw(w, raw_data(b), n)
    }
}

// ---------------------------------------------------------------------------

Reader :: struct {
    data: []u8,
    off:  int,
    err:  bool, // sticky: set on the first out-of-bounds read, checked once by callers
}

reader_make :: proc(data: []u8) -> Reader {
    return Reader{data = data}
}

// Refuse a packet or field that exceeds the limits before any decoder can loop,
// clone, or allocate from it. This is explicit rather than part of reader_make
// because readers also decode bounded subviews and local persistence records
// that are not transport packets.
reader_admit_packet :: proc(r: ^Reader, max_bytes := MAX_PACKET_BYTES) -> bool {
    if r.err || max_bytes < 0 || r.off < 0 || r.off > len(r.data) || len(r.data) - r.off > max_bytes {
        r.err = true
        return false
    }

    return true
}

@(private = "file")
read_raw :: proc(r: ^Reader, out: rawptr, n: int) -> bool {
    if r.err || n < 0 || r.off < 0 || r.off > len(r.data) || n > len(r.data) - r.off {
        r.err = true
        return false
    }

    mem.copy(out, &r.data[r.off], n)
    r.off += n
    return true
}

read_u8 :: proc(r: ^Reader) -> (v: u8) {
    _ = read_raw(r, &v, 1)
    return
}

read_bool :: proc(r: ^Reader) -> bool {
    return read_u8(r) != 0
}

read_u16 :: proc(r: ^Reader) -> (v: u16) {
    _ = read_raw(r, &v, 2)
    return
}

read_u32 :: proc(r: ^Reader) -> (v: u32) {
    _ = read_raw(r, &v, 4)
    return
}

read_u64 :: proc(r: ^Reader) -> (v: u64) {
    _ = read_raw(r, &v, 8)
    return
}

read_i8 :: proc(r: ^Reader) -> i8 {
    return transmute(i8)read_u8(r)
}

read_i16 :: proc(r: ^Reader) -> i16 {
    return transmute(i16)read_u16(r)
}

read_i32 :: proc(r: ^Reader) -> i32 {
    return transmute(i32)read_u32(r)
}

read_i64 :: proc(r: ^Reader) -> i64 {
    return transmute(i64)read_u64(r)
}

read_f32 :: proc(r: ^Reader) -> f32 {
    return transmute(f32)read_u32(r)
}

read_f64 :: proc(r: ^Reader) -> f64 {
    return transmute(f64)read_u64(r)
}

read_net_id :: proc(r: ^Reader) -> Net_Id {
    return Net_Id(read_u32(r))
}

read_player_id :: proc(r: ^Reader) -> Player_Id {
    return Player_Id(read_u64(r))
}

// Returns a view into the reader's buffer (no copy). Callers that keep the
// string beyond the packet's lifetime must clone it.
read_string_limited :: proc(r: ^Reader, max_bytes: int) -> string {
    n := int(read_u16(r))

    if r.err || max_bytes < 0 || n > max_bytes || r.off > len(r.data) || n > len(r.data) - r.off {
        r.err = true
        return ""
    }

    s := string(r.data[r.off:r.off + n])
    r.off += n
    return s
}

read_string :: proc(r: ^Reader) -> string {
    return read_string_limited(r, MAX_FIELD_BYTES)
}

// A view with no copy, with the same lifetime rule as read_string.
read_bytes_limited :: proc(r: ^Reader, max_bytes: int) -> []u8 {
    n := int(read_u32(r))

    // n < 0: on 32-bit targets (wasm32) a hostile length wraps negative and
    // the off+n bound check would miss it, so the slice below would panic.
    // Malformed input must set err, never crash the reader.
    if r.err || max_bytes < 0 || n < 0 || n > max_bytes || r.off > len(r.data) || n > len(r.data) - r.off {
        r.err = true
        return nil
    }

    b := r.data[r.off:r.off + n]
    r.off += n
    return b
}

read_bytes :: proc(r: ^Reader) -> []u8 {
    return read_bytes_limited(r, MAX_FIELD_BYTES)
}

// The undecoded tail, without copying, for handing a reader's remainder to
// another parser whole (kit/save hands the envelope's tail to
// session_host_resume). It is an accessor so no consumer reaches into data or
// off directly. It is nil once the reader is exhausted or has errored.
reader_remaining :: proc(r: ^Reader) -> []u8 {
    if r.err || r.off >= len(r.data) {
        return nil
    }

    return r.data[r.off:]
}

// A bounds-checked n-byte view into the payload, without copying, advancing
// the reader. It is the [len][bytes] tail every batch row ends with, and it
// owns the sticky-error check so callers cannot forget the `r.err ||` half.
// It returns nil on truncation (r.err set), like every other read past the end.
reader_view :: proc(r: ^Reader, n: int) -> []u8 {
    if r.err || n < 0 || r.off < 0 || r.off > len(r.data) || n > len(r.data) - r.off {
        r.err = true
        return nil
    }

    view := r.data[r.off:r.off + n]
    r.off += n
    return view
}

// Validate a counted container before entering its loop. `min_item_bytes`
// need only be the fixed framing every row must carry; the row decoder checks
// the remaining variable bytes. This bounds work by packet size even for a
// hostile u16 count, and rejects impossible counts before anything is changed.
reader_admit_count :: proc(
    r: ^Reader,
    count, min_item_bytes: int,
    max_items := MAX_CONTAINER_ITEMS,
    max_bytes := MAX_CONTAINER_BYTES,
) -> bool {
    if r.err ||
       count < 0 ||
       min_item_bytes < 0 ||
       max_items < 0 ||
       max_bytes < 0 ||
       count > max_items ||
       r.off < 0 ||
       r.off > len(r.data) {
        r.err = true
        return false
    }

    remaining := len(r.data) - r.off

    if remaining > max_bytes || (min_item_bytes > 0 && count > remaining / min_item_bytes) {
        r.err = true
        return false
    }

    return true
}

// ---------------------------------------------------------------------------
// write_pod / read_pod: a whole plain-data value as its raw little-endian
// bytes. This is the primitive under generated `gd:"backup"` codecs, and the
// standard way to store any fixed-shape state not worth a hand-written field
// list (backup and save blobs). T must be self-contained (no pointers, slices,
// maps, or strings) so its bytes are its value; the `where` guard rejects any
// other T at the call site. Every supported target is little-endian, so this
// is a copy, like the scalar codecs above. Generated network declarations add
// the stronger canonical-layout checks (fixed widths and no implicit padding);
// direct callers remain responsible for those properties.
write_pod :: proc(w: ^Writer, v: $T) where intrinsics.type_is_nearly_simple_compare(T) {
    v := v
    write_raw(w, &v, size_of(T))
}

read_pod :: proc(r: ^Reader, $T: typeid) -> (v: T) where intrinsics.type_is_nearly_simple_compare(T) {
    _ = read_raw(r, &v, size_of(T))
    return
}
