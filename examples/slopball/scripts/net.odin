package slopball

// The lobby handlers: Host, Join, Start and chat, plus the dedicated-server
// start. The four transport forwards are generated from the kboot.Boot field
// on Slopball, and the launch settings SLOP_PORT, SLOP_NAME and SLOP_TOKEN
// (distinct seats for same-machine tests) come from Options.env = "SLOP".

import gd "godot:godot"
import kboot "godot:kit/boot"
import kui "godot:kit/ui"
import "core:fmt"

port :: proc(self: ^Slopball) -> int {
    return kboot.boot_port(&self.boot, DEFAULT_PORT)
}

// ---- lobby handlers ----

@(gd_method)
slopball_on_host :: proc(self: ^Slopball) {
    // Hosting starts only from the menu. boot_phase derives .Menu from the
    // session, so the button works again after a failed join.
    if kboot.boot_phase(&self.boot) != .Menu {
        return
    }

    if !kboot.boot_host(&self.boot, port(self), kboot.boot_name(&self.boot, "kicker")) {
        gd.print("SB_HOST_FAIL")
        return
    }

    kui.lobby_set_status(&self.boot.ui, fmt.tprintf("Hosting on :%d — waiting for kickers", port(self)))
    gd.print("SB_HOSTING")
}

@(gd_method)
slopball_on_join :: proc(self: ^Slopball) {
    if kboot.boot_phase(&self.boot) != .Menu {
        return
    }

    if !kboot.boot_join(
        &self.boot,
        "127.0.0.1",
        port(self),
        kboot.boot_token(&self.boot),
        kboot.boot_name(&self.boot, "kicker"),
        status = "Joining the pitch...",
    ) {
        return
    }

    gd.print("SB_JOINING")
}

// Starts a dedicated server (role `serve`, no button). Kit marks its seat as
// infrastructure: this peer runs the match but has no kicker and no roster
// row, and host succession is disabled.
slopball_on_serve :: proc(self: ^Slopball) {
    if kboot.boot_phase(&self.boot) != .Menu {
        return
    }

    if !kboot.boot_serve(&self.boot, port(self), kboot.boot_name(&self.boot, "kicker")) {
        gd.print("SB_HOST_FAIL")
        return
    }

    gd.print("SB_SERVING")
}

// Host presses Start (or the env role auto-fires it): build the world.
@(gd_method)
slopball_on_start :: proc(self: ^Slopball) {
    // .Playing means the world has already reached this screen. boot_phase
    // changes only on the next pump, which is why spawn_world also checks
    // `self.ball != nil`.
    if !self.ses.is_host || kboot.boot_phase(&self.boot) == .Playing {
        return
    }

    spawn_world(self)
}

@(gd_method)
slopball_on_chat :: proc(self: ^Slopball, text: gd.String) {
    if kboot.boot_phase(&self.boot) == .Menu {
        return
    }

    kboot.boot_chat(&self.boot, text)
}
