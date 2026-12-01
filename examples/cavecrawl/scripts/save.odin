package cavecrawl_scripts

// Save and resume, plus the backup and takeover parts of host migration. The
// session snapshot carries identity, stats, and every entity; the GAME BLOB
// carries what only this game knows: the wave director mid-campaign, each
// dweller's AI state, the resurrection clocks. Without the blob, a resumed
// run would restart wave 1 on top of the saved dwellers.

import gd "godot:godot"
import kboot "godot:kit/boot"
import kcombat "godot:kit/combat"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import netgd "godot:kit/netgd"
import ksave "godot:kit/save"
import ksess "godot:kit/session"
import kui "godot:kit/ui"
import "core:fmt"

GAME_VERSION :: u16(11) // stamped into saves; bump when cave content shifts

// Where the save lives; tests point it somewhere disposable via env.
@(private = "file")
save_path :: proc() -> string {
    p := gd.env_string("CAVE_SAVE")

    if p != "" {
        return p
    }

    return "user://cave_save.fslp"
}

// Host only; Kit's migration support calls it for every backup. Each backup
// sent to the designated holder carries the same campaign bytes a save file
// does, so a takeover resumes the whole run, not just its entities.
@(gd_half)
cave_lobby_backup :: proc(self: ^CaveLobby, w: ^knet.Writer) {
    if !self.started {
        return
    }

    write_game_blob(self, w)
}

// The campaign bytes are declared, not written by hand: the six gd:"backup"
// fields on CaveLobby (cavecrawl.odin) generate a version-hashed
// cave_lobby_backup_write/_read pair. Plain-data scalars are written whole,
// the two maps get a length-prefixed loop, and there is no separate
// hand-written read list that could fall out of order with the writer. These
// two adapters connect the generated code to the blob call sites (a []u8 in,
// a Writer out).
@(private = "file")
write_game_blob :: proc(self: ^CaveLobby, w: ^knet.Writer) {
    cave_lobby_backup_write(self, w)
}

@(private = "file")
read_game_blob :: proc(self: ^CaveLobby, blob: []u8) -> bool {
    r := knet.reader_make(blob)
    return cave_lobby_backup_read(self, &r)
}

// Host: write the whole run to disk in one call.
@(gd_method)
cave_lobby_save_run :: proc(self: ^CaveLobby) {
    if !self.ses.is_host || !self.started {
        return
    }

    blob := knet.writer_make()
    defer knet.writer_destroy(&blob)
    write_game_blob(self, &blob)
    w := knet.writer_make()
    defer knet.writer_destroy(&w)
    ksave.save_write(&self.ses, &w, GAME_VERSION, knet.writer_bytes(&blob))
    ok := ksave.write_file(save_path(), knet.writer_bytes(&w))
    gd.print(fmt.tprintf("CAVE_SAVED ok=%v bytes=%d", ok, len(knet.writer_bytes(&w))))
    // The replicated-state fingerprint at the moment this snapshot was taken.
    // session_state_hash covers the delta lane only (owner-streamed x/y and
    // interpolation are excluded, so it is stable across the network and
    // across a save). The resume prints the same line and run.sh checks that
    // they match, which shows the save reproduces the live entity state
    // exactly; the seed checksums only cover the generated scenery.
    gd.print(fmt.tprintf("CAVE_STATE_HASH h=%d", ksess.session_state_hash(&self.ses)))
    kcomms.comms_system(&self.comms, "the run is etched in stone")
}

// Host a RESUMED run: the world, the roster (everyone reclaimable), the
// scoreboard, and this game's own campaign state, back from the file. The
// original host returns under its saved identity; friends rejoin with their
// persisted tokens like any reconnect. ksave.resume reads the file and
// restores everything; the transport starts after it (if hosting then fails,
// the restored session is harmless, because the next *_start reinitializes it).
@(gd_method)
cave_lobby_on_resume :: proc(self: ^CaveLobby) {
    if self.running {
        return
    }

    blob, err := ksave.resume(&self.ses, my_name(self), save_path(), GAME_VERSION)

    switch err {
    case .No_File:
        kui.lobby_set_status(&self.boot.ui, "No saved run to resume")
        gd.print("CAVE_RESUME_FAIL no-file")
        return
    case .Bad_Envelope, .Wrong_Version:
        kui.lobby_set_status(&self.boot.ui, "That save is from another cave")
        gd.print("CAVE_RESUME_FAIL header")
        return
    case .Corrupt:
        gd.print("CAVE_RESUME_FAIL snapshot")
        return
    case .Ok:
    }

    if !read_game_blob(self, blob) {
        gd.print("CAVE_RESUME_FAIL blob")
        return
    }

    // Fingerprint the restored delta lane before the resumed game ticks; it
    // must equal the CAVE_STATE_HASH the save printed. ksave.resume restored
    // exactly the entities save_write wrote, so a match shows nothing was
    // dropped or misread. (read_game_blob restored only host-local state, the
    // dwellers' AI state and the director, which is not on the delta lane.)
    gd.print(fmt.tprintf("CAVE_STATE_HASH h=%d", ksess.session_state_hash(&self.ses)))

    if !gd.host(self.owner, port()) {
        gd.print("CAVE_HOST_FAIL")
        return
    }

    // The restored Session must survive this socket install. Hand its peer
    // to Kit explicitly so finalization can close it without starting over.
    if !netgd.transport_adopt_peer(&self.boot.wire, &netgd.ENET) {
        gd.multiplayer_clear_peer(self.owner)
        gd.print("CAVE_HOST_FAIL ownership")
        return
    }

    kboot.boot_succ_config(&self.boot, .Native_Addr, port(), "", my_token(), my_name(self))

    self.cols = kcombat.combat_columns(&self.ses) // find, not redeclare
    self.slain_col = ksess.session_stat_column(&self.ses, "slain")

    // The snapshot restored the depth; the resumed AUTHORITY needs the
    // floor's caches (scenery markers, wave plan) before its first tick.
    if self.level != nil {
        cave_cache_floor(self, int(self.level.depth))
    }

    self.running = true
    enter_the_cave(self)
    kui.chat_show(&self.boot.chat, true)
    kcomms.comms_system(&self.comms, "the cave remembers")
    door_open := false

    for _, d in self.doors {
        door_open = d.open
    }

    gd.print(
        fmt.tprintf(
            "CAVE_RESUMED me=%d players=%d entities=%d reg=%d dwellers=%d gems=%d door=%v",
            u64(self.ses.me),
            // ROSTER size, disconnected rows included: after a resume everyone
            // starts disconnected, so the line counts seats, not presence.
            ksess.session_count(&self.ses, connected_only = false, players_only = false),
            len(self.boot.ent_nodes),
            knet.registry_count(&self.ses.reg),
            len(self.dwellers),
            int(cave_lobby_world_gems(self)),
            door_open,
        ),
    )
    gd.print(
        fmt.tprintf("CAVE_BLOB wave=%d ticks=%d brains=%d", self.director.wave, self.host_ticks, len(self.brains)),
    )
}


// Manual host takeover: the designated backup holder becomes the new host of
// the run they were playing. Kit does the work (clearing the old world,
// starting the transport, resuming, and checking that a takeover is allowed
// now); boot_take_over runs the same steps as automatic migration. This
// method is the manual entry point, for a Resume button.
@(gd_method)
cave_lobby_on_takeover :: proc(self: ^CaveLobby) {
    _ = kboot.boot_take_over(&self.boot)
}

// Runs on the new host after Kit has resumed the run here: read the campaign
// blob back, look up the stat columns again (by name; never declare them
// twice), and announce the new host. Failures are reported through
// cave_lobby_migrating.
@(gd_half)
cave_lobby_took_over :: proc(self: ^CaveLobby, r: ^knet.Reader) {
    if !cave_lobby_backup_read(self, r) {
        gd.print("CAVE_TAKEOVER_FAIL blob")
        return
    }

    self.cols = kcombat.combat_columns(&self.ses)
    self.slain_col = ksess.session_stat_column(&self.ses, "slain")

    if self.level != nil {
        cave_cache_floor(self, int(self.level.depth))
    }

    self.host_gone = false
    kui.lobby_set_status(&self.boot.ui, "You carry the torch now")
    kcomms.comms_system(&self.comms, "the torch passes")
    gd.print(
        fmt.tprintf(
            "CAVE_TAKEOVER me=%d players=%d entities=%d dwellers=%d",
            u64(self.ses.me),
            // Roster rows, as in CAVE_RESUMED: at takeover the other players
            // are still reconnecting, so this counts seats, not who is back.
            ksess.session_count(&self.ses, connected_only = false, players_only = false),
            knet.registry_count(&self.ses.reg),
            len(self.dwellers),
        ),
    )
}
