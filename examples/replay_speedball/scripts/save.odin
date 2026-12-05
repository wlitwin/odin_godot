package replay_speedball

import "core:fmt"
import "core:reflect"
import gd "godot:godot"
import "godot:launch"
import r "godot:replay"
import net "godot:replay/net"
import rgd "godot:replay/godot"
import game "../shared/pitch"
import shellgd "godot:replay/godot/shell"
import storagegd "godot:replay/godot/storage"

// Party Rooms and browser builds save through the session shell; a native
// direct session saves to the file the save field names.
@(gd_method)
replay_speedball_on_save :: proc(self: ^ReplaySpeedball) -> bool {
    if !self.ready || !self.session.ready || !self.session.authority || self.session.fenced {
        return false
    }

    if self.room.ready || gd.IS_WEB {
        return shellgd.save(&self.shell, self.session, &self.room)
    }

    result := rgd.session_save(self.session, shellgd.save_path(&self.shell))

    if result.error != .None {
        gd.set_text(self.shell.ui.save_notice, "Could not save. Check the file path and write access.")
        return false
    }

    frame, _ := rgd.session_authority_state(self.session)
    self.shell.saved_tick = frame.tick
    self.shell.saved_hash = u64(replay_speedball_world_hash(self, gd.Int(frame.tick)))
    gd.set_text(
        self.shell.ui.save_notice,
        fmt.tprintf(
            "Saved match %d · LEFT %d — %d RIGHT",
            frame.state.round,
            frame.state.score.left,
            frame.state.score.right,
        ),
    )
    gd.print(fmt.tprintf("RSB_SAVED tick=%d hash=%d", self.shell.saved_tick, self.shell.saved_hash))
    return true
}

@(gd_method)
replay_speedball_on_resume_solo :: proc(self: ^ReplaySpeedball) {
    connect_pitch(self, {role = .Solo, resume = true})
}

@(gd_method)
replay_speedball_on_resume_host :: proc(self: ^ReplaySpeedball) {
    connect_pitch(self, {role = .Host, resume = true})
}

resume_pitch :: proc(self: ^ReplaySpeedball, opts: rgd.Session_Options) -> net.Error {
    if self.room.ready || launch.setting_int(SHELL.env, "coord_port", 0) != 0 {
        ui_notice(self, "File resume is available for direct sessions.")
        return .Wrong_Phase
    }

    if opts.role != .Solo && opts.role != .Host && opts.role != .Server {
        ui_notice(self, "Choose Resume solo or Resume host.")
        return .Wrong_Phase
    }

    when gd.IS_WEB {
        cp, ok := shellgd.saved_checkpoint(&self.shell, opts.role)

        if !ok {
            ui_notice(self, "No readable saved match is available in this slot.")
            return .Invalid_Checkpoint
        }

        return restore_pitch(self, cp, opts)
    } else {
        cp: game.Checkpoint
        defer net.checkpoint_destroy(&cp)
        result := storagegd.checkpoint_read(&cp, game.model(), shellgd.save_path(&self.shell), game.CONTENT)

        if result.error != .None {
            ui_notice(
                self,
                result.error == .Open ? "Could not open the saved match. Check the file path." : "The saved match is damaged or from a different version.",
            )
            return result.network != .None ? result.network : net.Error.Invalid_Checkpoint
        }

        return restore_pitch(self, &cp, opts)
    }
}

restore_pitch :: proc(self: ^ReplaySpeedball, cp: ^game.Checkpoint, opts: rgd.Session_Options) -> net.Error {
    if cp.settings.require_permit || cp.header.policy_id != 0 {
        ui_notice(self, "This match requires its room recovery service.")
        return .Checkpoint_Policy
    }

    if cp.header.epoch == max(u64) {
        ui_notice(self, "The saved match cannot begin another session.")
        return .Invalid_Checkpoint
    }

    resume := net.Resume_Options {
        epoch = cp.header.epoch + 1,
    }

    // The checkpoint header numbers the saving host's seat from 1, 0 for a
    // dedicated server.
    if opts.role == .Server {
        if cp.header.local_seat != 0 {
            ui_notice(self, "This match was saved by a player host.")
            return .Invalid_Input
        }
    } else {
        seat, found := net.checkpoint_seat(cp, opts.token)

        if !found || r.seat_number(seat) != int(cp.header.local_seat) {
            ui_notice(self, "Use the host profile that saved this match.")
            return .Invalid_Input
        }

        resume.host_seat = seat
    }

    self.session = &self.standalone
    // File resume retires accepted-but-unexecuted commands and disconnected peers.
    // Room migration has its own coordinator-controlled preservation policy.
    err := rgd.session_resume(self.session, cp, game.model(), opts, resume)

    if err != .None {
        ui_notice(self, "Could not start the saved match. Check the host port.")
        return err
    }

    frame, ok := r.current(&self.session.server.timeline)
    self.restored_exact = ok && reflect.equal(frame, cp.frame)
    self.restored_tick = cp.frame.tick
    self.restored_hash = u64(replay_speedball_world_hash(self, gd.Int(cp.frame.tick)))
    self.ui.started_seen = cp.frame.state.started
    self.ui.score_seen = cp.frame.state.score
    self.ui.round_seen = cp.frame.state.round
    gd.set_text(
        self.shell.ui.save_notice,
        opts.role == .Solo ? "Saved pitch restored for solo play." : "Saved pitch restored — friends can rejoin.",
    )
    gd.print(
        fmt.tprintf(
            "RSB_RESTORED tick=%d hash=%d exact=%v epoch=%d",
            self.restored_tick,
            self.restored_hash,
            self.restored_exact,
            self.session.server.cfg.epoch,
        ),
    )
    return .None
}

@(gd_method)
replay_speedball_save_probe :: proc(self: ^ReplaySpeedball, key: string) -> gd.Int {
    switch key {
    case "saved_tick":
        return gd.Int(self.shell.saved_tick)
    case "saved_hash":
        return gd.Int(self.shell.saved_hash)
    case "restored_tick":
        return gd.Int(self.restored_tick)
    case "restored_hash":
        return gd.Int(self.restored_hash)
    case "exact":
        return gd.Int(self.restored_exact)
    case "hold":
        frame, ok := rgd.session_authority_state(self.session)
        return ok ? gd.Int(frame.state.ball.hold) : -1
    case "moving":
        frame, ok := rgd.session_authority_state(self.session)
        return gd.Int(ok && moving_pitch(frame.state))
    }

    return -1
}

@(gd_method)
replay_speedball_browser_save_probe :: proc(self: ^ReplaySpeedball, key: string) -> gd.Int {
    return shellgd.browser_save_probe(&self.shell, key)
}

@(gd_method)
replay_speedball_profile_hash :: proc(self: ^ReplaySpeedball) -> gd.String {
    return shellgd.profile_hash(&self.shell)
}
