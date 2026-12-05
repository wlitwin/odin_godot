package kit_save

// kit/save quits and resumes a run. It is small on purpose: the session snapshot
// that the host sends to the backup host every few seconds is already a complete
// world that another host can take over, and session_host_resume already rebuilds
// one. Saving is that same snapshot written to a file and wrapped in a versioned
// envelope:
//
//   [magic u32][format u16][game_version u16][saved_by u64][game blob][session snapshot]
//
//   * `format` is the toolkit's layout version. A save with a different format is
//     refused instead of being read as garbage.
//   * `game_version` is the game's own stamp (pass what you like and check what you
//     get). Detecting content changes is the game's job.
//   * `saved_by` answers "who am I" on restore: the host that saved resumes under
//     its own old Player_Id (hosts have no reconnect token because they never
//     joined, so the file remembers it for them).
//   * The game blob carries host-side state the session cannot know about: wave
//     directors, AI clocks, quest flags. The session snapshot covers identity,
//     stats and entities; anything else the game owns, the game saves.
//
// Restore into the lobby: save_restore seats the caller as host of the restored
// world with every other player disconnected but able to reclaim their place.
// Friends rejoin with their stored tokens and get their ids, stats and owned
// entities back, exactly like any reconnect.
//
// The envelope is engine-free (bytes in, bytes out, so it can be unit-tested
// without Godot). write_file and read_file are thin FileAccess helpers so user://
// paths work on every platform, web included.

import gd "godot:godot"
import "godot:gdext"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import "core:mem"
import "base:intrinsics"

MAGIC :: u32(0x46534C50) // "FSLP"
// FORMAT is bumped by hand, and it is the one place in the kit where that is still
// right (see save.md, "what crosses time, what crosses the wire"). Bytes that cross
// time use the generated field hash (gd:"backup" blobs, write_pod); bytes that cross
// the wire use a revision checked when a peer joins (ksess.PROTOCOL_REV,
// knet.WIRE_REV, and each wire package's own). FORMAT is neither: it versions the
// envelope (magic, stamps, two length-prefixed ranges), which has no field set to
// hash and must be readable by a reader that has not agreed to anything yet. The
// changelog below is the contract; bump it whenever the snapshot layout changes.
FORMAT :: u16(5) // 5: immutable scene variant in each entity tuple

Header :: struct {
    game_version: u16,
    saved_by:     knet.Player_Id, // the host that wrote it
    game_blob:    []u8, // view into the reader's buffer
}

// Host: write a complete save into `w`.
save_write :: proc(s: ^ksess.Session, w: ^knet.Writer, game_version: u16, game_blob: []u8 = nil) {
    assert(s.is_host, "the authority saves the run")
    knet.write_u32(w, MAGIC)
    knet.write_u16(w, FORMAT)
    knet.write_u16(w, game_version)
    knet.write_u64(w, u64(s.me))
    knet.write_bytes(w, game_blob)
    ksess.session_snapshot(s, w)
}

// Parse and validate the envelope; the reader is left positioned at the session
// snapshot (pass it to save_restore). ok=false on a wrong magic number or a format
// from a different toolkit version, never merely because game_version differs
// (that decision belongs to the game).
save_read_header :: proc(r: ^knet.Reader) -> (h: Header, ok: bool) {
    if knet.read_u32(r) != MAGIC || knet.read_u16(r) != FORMAT {
        return {}, false
    }

    h.game_version = knet.read_u16(r)
    h.saved_by = knet.read_player_id(r)
    h.game_blob = knet.read_bytes(r)
    return h, !r.err
}

// Become the host of the saved run, under the identity that saved it. Call it on a
// fresh session with the factory installed (entities are recreated through it);
// returns false on a corrupt snapshot.
save_restore :: proc(s: ^ksess.Session, name: string, r: ^knet.Reader, h: Header) -> bool {
    return ksess.session_host_resume(s, h.saved_by, name, knet.reader_remaining(r))
}

// Why a resume was refused. Each case needs a different message for the player.
Resume_Error :: enum {
    Ok,
    No_File, // nothing saved at `path`
    Bad_Envelope, // wrong magic or format: not a file this toolkit wrote
    Wrong_Version, // a different game (or older content) wrote it
    Corrupt, // the session snapshot did not parse
}

// The whole "Resume" button in one call: read the file, validate the envelope, check
// the game's version stamp and restore the run (the caller is seated as host; friends
// rejoin with their tokens like any reconnect). It returns the game blob, allocated
// from the temp allocator (parse it immediately), which holds the campaign state
// that the session cannot know about.
//
// The factory must be installed (entities are recreated through it). The order of
// bringing up the transport is flexible: nothing is sent until the session ticks, so
// the wire can come up before or after, and a resume that succeeds before a
// transport that fails is safe to abandon, because the next *_start initializes
// again.
resume :: proc(
    s: ^ksess.Session,
    name: string,
    path: string,
    game_version: u16,
) -> (
    game_blob: []u8,
    err: Resume_Error,
) {
    bytes, read_ok := read_file(path, context.temp_allocator)

    if !read_ok {
        return nil, .No_File
    }

    r := knet.reader_make(bytes)
    h, hok := save_read_header(&r)

    if !hok {
        return nil, .Bad_Envelope
    }

    if h.game_version != game_version {
        return nil, .Wrong_Version
    }

    if !save_restore(s, name, &r, h) {
        return nil, .Corrupt
    }

    return h.game_blob, .Ok
}

// ---- file helpers (FileAccess: user:// works everywhere, web included) ---------

write_file :: proc(path: string, bytes: []u8) -> bool {
    gpath := gd.new_string_odin(path) // caller-owned engine String, freed below
    defer gd.free_string(gpath)
    f := gd.file_access_open(gpath, .Write)
    defer gd.release_ref(f)

    if cast(rawptr)f == nil {
        return false
    }

    pba := gd.new_packed_byte_array()
    defer gd.free_packed_byte_array(pba)

    if len(bytes) > 0 {
        gd.packed_byte_array_resize(&pba, gd.Int(len(bytes)))
        dst := gdext.packed_byte_array_operator_index(cast(gdext.TypePtr)&pba, 0)
        mem.copy(dst, raw_data(bytes), len(bytes))
    }

    gd.file_access_store_buffer(f, pba)
    gd.file_access_close(f)
    return true
}

file_exists :: proc(path: string) -> bool {
    gpath := gd.new_string_odin(path)
    defer gd.free_string(gpath)
    return bool(gd.file_access_file_exists(gpath))
}

// The whole file; the caller owns the slice. ok=false when absent or unreadable.
read_file :: proc(path: string, allocator := context.allocator) -> (bytes: []u8, ok: bool) {
    gpath := gd.new_string_odin(path)
    defer gd.free_string(gpath)

    if !gd.file_access_file_exists(gpath) {
        return nil, false
    }

    f := gd.file_access_open(gpath, .Read)
    defer gd.release_ref(f)

    if cast(rawptr)f == nil {
        return nil, false
    }

    n := int(gd.file_access_get_length(f))
    pba := gd.file_access_get_buffer(f, gd.Int(n))
    defer gd.free_packed_byte_array(pba) // engine-owned buffer, copied out below
    gd.file_access_close(f)
    view := gd.packed_byte_array_view(&pba)
    bytes = make([]u8, len(view), allocator)
    copy(bytes, view)
    return bytes, true
}

// Versioned local plain-data records.
//
// A profile, a settings blob or unlocked cosmetics are state that lives on one
// machine, not in the session snapshot. Games would otherwise each write the same
// shape: a u16 version, then field-by-field write_u32 and read_u8 pairs, then a
// fresh start on a version or length mismatch. record_* provides that shape once: the
// gd:"backup" plain-data rule applied to a file.
//
// The value is its bytes (plain data only: the #assert below refuses a pointer or a
// slice, which a raw copy would serialize as a dangling address). A record must
// match this build's version and exact payload size. Bump the version for every
// layout change, including appended fields: padding can hide a changed layout
// behind an unchanged size. Migrate owned files explicitly before retiring an old
// layout; the runtime never guesses by truncating or zero-filling bytes.
// The bytes are for the same machine: padding and endianness are stable within a
// version, which is the scope of a local record.
RECORD_MAGIC :: u32(0x5245_4344) // "RECD"

Record_Result :: enum u8 {
    Ok, // decoded into `value`
    Missing, // no file yet: a fresh start, silently
    Skew, // a different version or payload size: an incompatible layout
    Corrupt, // wrong magic, truncated or garbled; start fresh and say so
}

// Frame a plain-data value into bytes: [MAGIC][version u16][size u32][raw bytes].
// This is the pure half of record_write, so a game can send the record somewhere
// other than a file (and so it can be tested without the engine's FileAccess).
record_encode :: proc(value: $T, version: u16, allocator := context.allocator) -> []u8 {
    #assert(
        intrinsics.type_is_nearly_simple_compare(T) &&
        !intrinsics.type_is_pointer(T) &&
        !intrinsics.type_is_multi_pointer(T),
        "ksave.record: T must be POD (ints/floats/bools/enums/vectors/fixed arrays — no strings, slices, maps, or pointers; a raw copy would serialize a dangling address)",
    )
    v := value
    w := knet.writer_make(allocator = allocator)
    knet.write_u32(&w, RECORD_MAGIC)
    knet.write_u16(&w, version)
    knet.write_u32(&w, u32(size_of(T)))
    append(&w.buf, ..(cast([^]u8)&v)[:size_of(T)])
    return knet.writer_bytes(&w)
}

// Parse exactly one current-layout record. The pure half of record_read.
record_decode :: proc($T: typeid, bytes: []u8, version: u16) -> (value: T, result: Record_Result) {
    #assert(
        intrinsics.type_is_nearly_simple_compare(T) &&
        !intrinsics.type_is_pointer(T) &&
        !intrinsics.type_is_multi_pointer(T),
        "ksave.record: T must be POD (ints/floats/bools/enums/vectors/fixed arrays — no strings, slices, maps, or pointers)",
    )
    r := knet.reader_make(bytes)

    magic := knet.read_u32(&r)
    stored_version := knet.read_u16(&r)
    size := int(knet.read_u32(&r))

    if r.err || magic != RECORD_MAGIC || size != len(knet.reader_remaining(&r)) {
        return {}, .Corrupt
    }

    if stored_version != version || size != size_of(T) {
        return {}, .Skew
    }

    if size > 0 {
        mem.copy(&value, &bytes[r.off], size)
    }

    return value, .Ok
}

// Save a plain-data record to `path` (a user:// file). false means the disk refused.
record_write :: proc(value: $T, path: string, version: u16) -> bool {
    bytes := record_encode(value, version, context.temp_allocator)
    return write_file(path, bytes)
}

// Load a plain-data record from `path`. .Missing means no file yet (a fresh start);
// .Skew or .Corrupt means there was a file but this build cannot use it (start
// fresh, and say so: a silently dropped save is a worse bug than a loud one).
record_read :: proc($T: typeid, path: string, version: u16) -> (value: T, result: Record_Result) {
    bytes, ok := read_file(path, context.temp_allocator)

    if !ok {
        return {}, .Missing
    }

    return record_decode(T, bytes, version)
}
