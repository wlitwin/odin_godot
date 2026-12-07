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
import ksess "godot:kit/session"
import gui "godot:ui"
import "core:fmt"

GAME_VERSION :: u16(11) // stamped into saves; bump when cave content shifts

// Where the save lives; tests point it somewhere disposable via env.
@(private = "file")
save_path :: proc() -> string {
    p := gd.env_string("CAVE_SAVE")

    if p != "" {
        return p
    }

    return "user://cave.save"
}

// Host only; Kit's migration support calls it for every backup. Each backup
// sent to the designated holder carries the same campaign bytes a save file
// does, so a takeover resumes the whole run, not just its entities.
@(gd_hook)
cave_lobby_backup :: proc(self: ^CaveLobby, w: ^knet.Writer) {
    if !self.started {
        return
    }

    // The campaign bytes are declared, not written by hand: the six
    // gd:"backup" fields on CaveLobby (cavecrawl.odin) generate a
    // version-hashed cave_lobby_backup_write/_read pair. Plain-data scalars
    // are written whole, the two maps get a length-prefixed loop, and there
    // is no separate hand-written read list that could fall out of order
    // with the writer.
    cave_lobby_backup_write(self, w)
}

// Host: write the whole run to disk in one call. The gd:"backup" fields go
// into the file with the session: the generated attach registered them with
// Boot.
@(gd_method)
cave_lobby_save_run :: proc(self: ^CaveLobby) {
    if !self.ses.is_host || !self.started {
        return
    }

    ok := kboot.boot_save(&self.boot, save_path(), GAME_VERSION)
    gd.print(fmt.tprintf("CAVE_SAVED ok=%v", ok))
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
// persisted tokens like any reconnect. kboot.boot_open_resume checks the file,
// opens the transport as for any host and loads the saved run into it, the
// gd:"backup" fields included; a file it cannot use leaves the menu as it was.
@(gd_method)
cave_lobby_on_resume :: proc(self: ^CaveLobby) {
    if self.running {
        return
    }

    _, result := kboot.boot_open_resume(
        &self.boot,
        &netgd.ENET,
        {port = port()},
        my_name(self),
        save_path(),
        GAME_VERSION,
        my_token(),
    )

    switch result {
    case .Busy:
        return
    case .No_File:
        gui.lobby_set_status(&self.boot.ui, "No saved run to resume")
        gd.print("CAVE_RESUME_FAIL no-file")
        return
    case .Bad_Envelope, .Wrong_Version:
        gui.lobby_set_status(&self.boot.ui, "That save is from another cave")
        gd.print("CAVE_RESUME_FAIL header")
        return
    case .Corrupt:
        gd.print("CAVE_RESUME_FAIL snapshot")
        return
    case .Not_Hosted:
        gui.lobby_set_status(&self.boot.ui, "Could not host (port taken?)")
        gd.print("CAVE_HOST_FAIL")
        return
    case .Ok:
    }

    // Fingerprint the restored delta lane before the resumed game ticks; it
    // must equal the CAVE_STATE_HASH the save printed. The restore recreated
    // exactly the entities the save wrote, so a match shows nothing was
    // dropped or misread. (The backup fields restored only host-local state,
    // the dwellers' AI state and the director, which is not on the delta lane.)
    gd.print(fmt.tprintf("CAVE_STATE_HASH h=%d", ksess.session_state_hash(&self.ses)))

    self.cols = kcombat.combat_columns(&self.ses) // find, not redeclare
    self.slain_col = ksess.session_stat_column(&self.ses, "slain")

    // The snapshot restored the depth; the resumed AUTHORITY needs the
    // floor's caches (scenery markers, wave plan) before its first tick.
    if self.level != nil {
        cave_cache_floor(self, int(self.level.depth))
    }

    self.running = true
    enter_the_cave(self)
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
@(gd_hook)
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
    gui.lobby_set_status(&self.boot.ui, "You carry the torch now")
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
