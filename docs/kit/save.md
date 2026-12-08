# kit/save — quit and resume a run

Use `kit/save` to save an authority's run to disk and restore it later. It uses
the [session](session.md) backup snapshot and `session_host_resume`, which also
support recovery after host loss. The backup sent every few seconds contains
the session state needed to rehost; `kit/save` stores it in a versioned file
alongside game-specific data. The package also creates persistent player tokens
so returning players can reclaim their identities.

Saving operates at the session level for either replication model. The file
contains delta-lane state and `gd:"backup"` data. It excludes simulation runtime
history and inputs in flight: resuming a simulation save restarts the authority
and initializes a fresh lane from saved authoritative fields. Live host
migration supports only the cooperative lane; see [sim.md](sim.md).

```odin
import ksave "godot:kit/save"
```

<a id="mental-model"></a>

## Save layout and restored identities

The file layout:

```
[magic u32][format u16][game_version u16][saved_by u64][game blob][session snapshot]
```

- `format` is the SDK's file-layout version, currently `FORMAT :: u16(5)`.
  Entity tuples include their scene variant, so a restored world chooses the
  same authored scenes as the original run.
  It changes with the session snapshot layout: version 2 added entity blobs
  and wire codecs; version 3 added the roster's admission state, `locked` and
  `denied`. Files from incompatible SDK versions return `Bad_Envelope` before
  their contents are interpreted.
- `game_version` is the game's content version. The game supplies the value
  and decides which content changes require a new one.
- `saved_by` records the saving host's `Player_Id` so it can resume under the
  same identity. Hosts have no reconnect token because they did not join as
  clients.
- The game blob contains host-local data outside session identity, stats, and
  entities, such as wave directors, AI clocks, and quest flags. The game is
  responsible for saving that state.

Restore seats the caller as host in a lobby with the saved world loaded. Other
players are disconnected but retain reclaimable identities. When they rejoin
with persisted tokens, they recover their ids, stats, and owned entities
through the normal reconnect path.

Envelope encoding and decoding are independent of Godot and can be unit-tested
as bytes. File helpers wrap FileAccess so `user://` paths work on every
platform, including web.

## Declaring the game blob

Save the same host-local fields used for migration; see [session](session.md).
Tag them `gd:"backup"` on the game class. Scriptgen generates
`<class>_backup_write` / `_read` with a field-signature version hash, and the
generated attach registers that pair with Boot, so `kboot.boot_save` writes
the fields into the file and the resume procedures read them back, and host
migration carries them the same way. One generated pair serves both, so the
write and read field lists cannot drift apart:

```odin
CaveLobby :: struct {
	host_ticks: int                           `gd:"backup"`,
	director:   kai.Director                  `gd:"backup"`, // serialize the complete POD struct
	brains:     map[knet.Net_Id]Dweller_Brain `gd:"backup"`, // map[POD]POD: serialize length, then entries
	respawn_at: map[knet.Net_Id]int           `gd:"backup"`,
	// ...
}

// Nothing else to write: Boot puts these fields in every save file and in
// every migration backup, and reads them back on a resume and on a takeover.
// A game without Boot calls the generated pair itself:
cave_lobby_backup_write(self, &w)
if !cave_lobby_backup_read(self, &r) { /* abort restore for incompatible or truncated data */ }
```

Supported fields are plain-data (POD) scalars, structs, fixed arrays,
`map[POD]POD`, and `[dynamic]POD`, including fields reached through `using`
and embeds as with `replicate`. Slices, strings, and non-POD elements produce
build errors. The field-set hash lets a reader reject data from an incompatible
build before interpreting it. For manually serialized fixed-layout state,
`knet.write_pod`/`read_pod` expose the same primitive.

<a id="versioning-what-crosses-time-what-crosses-the-wire"></a>

## Save, schema, and protocol versions

The repository uses separate version checks for different data lifetimes:

- Saved field data, including save files, `gd:"backup"` blobs, and succession
  payloads retained from an older build, uses a generated FNV field hash.
  A reader compares its layout with the writer's because the writer may no
  longer be available for negotiation. Scriptgen's
  `<class>_backup_write`/`_read` pair applies this check;
  `knet.write_pod`/`read_pod` expose it for manually serialized state.
- Network messages use revision constants checked during admission. These
  include `ksess.PROTOCOL_REV`, `knet.WIRE_REV`, and revisions from each
  wire-bearing package, covering `SES_*` messages, the lane wire, and netgd
  frames. They contribute to the `NET_FINGERPRINT` sent in `SES_JOIN`.
  Incompatible peers receive `Ev_Join_Denied{.Version}` before exchanging
  deltas. Change the affected package's revision in the same commit as its
  wire format, and document the change beside the constant.
- `ksave.FORMAT` versions the outer file envelope. It is maintained manually
  because it describes the fixed header and length-prefixed ranges rather
  than a generated field set: magic, format, game version, saving player id,
  game blob, and snapshot. Its format and changelog must remain readable before
  any inner version checks can run.
- Session packet recordings carry their own magic, recording format, wire
  revisions and resolved schema fingerprint. Replay does not perform JOIN, so
  `session_replay` checks this header before applying even WELCOME. It returns
  zero for incompatible or headerless captures. Wire revisions remain checked
  when a game deliberately uses `FINGERPRINT_NONE`.

The [migration wire](session.md#backup-hosting-and-resume) wraps
`session_snapshot` bytes as `[blob_len u32][game blob][snapshot]` without a
second version field. `PROTOCOL_REV` already gates admission, and only admitted
peers receive backups. The same snapshot stored on disk needs the save envelope
because reading a file has no preceding join handshake.

Keep the two file-version errors distinct. `Bad_Envelope` means the SDK cannot
read the `FORMAT` of the file. `Wrong_Version` means the game's `game_version` differs.
A content-version change should not be reported as corrupt file data.

## API by task

Local settings and profile structs can use `record_encode`/`record_decode` or
`record_write`/`record_read`. These POD records require an exact version, payload
size and file length. A version or layout mismatch returns `.Skew`; malformed
framing returns `.Corrupt`. Bump the version for every layout change, including
appended fields, and migrate retained files explicitly before deleting the old
layout. Padding can make different struct layouts the same size, so a size check
does not replace the version gate.

**Save** (host only). From a game that uses [Boot](boot.md),
`kboot.boot_save(&self.boot, "user://run.save", GAME_VERSION)` writes the
session and the `gd:"backup"` fields in one call. Without Boot:

```odin
save_write :: proc(s: ^ksess.Session, w: ^knet.Writer, game_version: u16, game_blob: []u8 = nil)
```

**Resume** from a game that uses [Boot](boot.md): `kboot.boot_resume` (or
`boot_default_resume` with the default session flow) checks the file, opens
the transport and loads the saved run in one call, and sets the lobby's status
line when it cannot. See [hosting a saved run](boot.md#saving-a-run-and-hosting-it-again).

```odin
_, result := kboot.boot_resume(&self.boot, "user://run.save", GAME_VERSION, port, name)
```

Without Boot, `resume` reads the file, validates the envelope and game
version, and restores the run. It returns a temporary game-blob slice; parse
it immediately:

```odin
resume :: proc(s: ^ksess.Session, name: string, path: string, game_version: u16) -> (game_blob: []u8, err: Resume_Error)

Resume_Error :: enum {
	Ok,
	No_File,       // nothing saved at `path`
	Bad_Envelope,  // incompatible magic or envelope format
	Wrong_Version, // a different game (or older content) wrote it
	Corrupt,       // the session snapshot didn't parse
}
```

Handle the error cases separately in player-facing status text; see the excerpt
below. Custom slot UIs and save browsers can use the lower-level operations:

```odin
save_read_header :: proc(r: ^knet.Reader) -> (h: Header, ok: bool)
save_restore :: proc(s: ^ksess.Session, name: string, r: ^knet.Reader, h: Header) -> bool
```

`save_read_header` leaves the reader at the session snapshot for `save_restore`.
It returns ok=false for incompatible magic or format, while the game must
check `game_version`. `save_restore` requires a fresh session with its entity
factory installed.

**Identity** uses a persisted token for reconnects, resumed saves, and entity
reclamation:

```odin
persistent_token :: proc(path: string) -> u64
```

This loads the 8-byte token at `path`, or generates and persists one if needed.
Retain the file and pass the same token to `session_client_start` on each run.
The token is intended to resist guessing among invited friends; it is not a
cryptographic authentication credential.

**Files** (`user://` on every platform):

```odin
write_file :: proc(path: string, bytes: []u8) -> bool
file_exists :: proc(path: string) -> bool
read_file :: proc(path: string, allocator := context.allocator) -> (bytes: []u8, ok: bool)
```

## Worked excerpt (cavecrawl)

Saving is one Boot call; the `gd:"backup"` fields go into the file with the
session:

```odin
ok := kboot.boot_save(&self.boot, save_path(), GAME_VERSION)
```

Resuming is one Boot call too; the result says what to tell the player:

```odin
_, result := kboot.boot_open_resume(
    &self.boot, &netgd.ENET, {port = port()}, my_name(self), save_path(), GAME_VERSION, my_token(),
)
switch result {
case .Busy:
    return
case .No_File:
    gui.lobby_set_status(&self.boot.ui, "No saved run to resume")
    return
case .Bad_Envelope, .Wrong_Version:
    gui.lobby_set_status(&self.boot.ui, "That save is from another cave")
    return
case .Corrupt, .Not_Hosted:
    return
case .Ok:
}
```

Identity gets wired at join time (`net.odin`):

```odin
ksess.session_client_start(&self.ses, my_token(), my_name(self))
// my_token() -> ksave.persistent_token("user://cave_token")
// (tests choose an identity via a CAVE_TOKEN env override instead)
```

<a id="gotchas"></a>

## Restore ordering and data lifetime

- **Transport order is flexible.** `ksave.resume` can run before or after
  transport setup because nothing sends until the session ticks.
  `kboot.boot_resume` opens the transport first and restores into it. If
  transport setup fails after a `ksave.resume` by hand, the restored session
  can be abandoned. The next `session_host_start` / `session_client_start`
  reinitializes it.
- **Save private host state in the blob.** Without it, Cavecrawl restarts
  wave 1 alongside the saved dwellers because the session restores entities
  without restoring the wave director.
- **Parse the temporary blob promptly.** The slice returned by `resume` views
  temporary file bytes and becomes invalid when the temporary allocator resets.
- **Install the factory before restore.** Restore recreates every entity
  through `session_set_factory`; a fresh session needs that factory first.
- `save_write` asserts `is_host`: only the authority saves the run.
- Bump `game_version` when game content changes; Cavecrawl uses
  `GAME_VERSION :: u16(9)`. SDK envelope mismatches return `Bad_Envelope`;
  game-version mismatches return `Wrong_Version`.

Siblings: [session.md](session.md) (snapshot, `session_host_resume`, reconnect tokens) ·
[net.md](net.md) (Writer/Reader for the game blob) · [comms.md](comms.md) (narrate the resume:
`comms_system(&comms, "the cave remembers")`).
