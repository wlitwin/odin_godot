package claimball

// The lobby handlers: Host, Join, Start and chat, plus the dedicated-server
// start. The four transport forwards are generated from the kboot.Boot field
// on Claimball, and the launch settings CLB_PORT, CLB_NAME and CLB_TOKEN
// (distinct seats for same-machine tests) come from Options.env = "CLB".

import "core:fmt"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kui "godot:kit/ui"

port :: proc(self: ^Claimball) -> int {
    return kboot.boot_port(&self.boot, DEFAULT_PORT)
}

// ---- lobby handlers ----

@(gd_method)
claimball_on_host :: proc(self: ^Claimball) {
    if self.running {
        return
    }

    if !kboot.boot_host(&self.boot, port(self), kboot.boot_name(&self.boot, "kicker")) {
        gd.print("CLB_HOST_FAIL")
        return
    }

    self.running = true
    kui.lobby_set_status(&self.boot.ui, fmt.tprintf("Hosting on :%d — waiting for kickers", port(self)))
    gd.print("CLB_HOSTING")
}

@(gd_method)
claimball_on_join :: proc(self: ^Claimball) {
    if self.running {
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

    self.running = true
    gd.print("CLB_JOINING")
}

// Starts a dedicated server (role `serve`, no button): the server runs and
// simulates the match but has no kicker. A dedicated authority is the
// simulation lane's natural setup.
claimball_on_serve :: proc(self: ^Claimball) {
    if self.running {
        return
    }

    if !kboot.boot_serve(&self.boot, port(self), kboot.boot_name(&self.boot, "kicker")) {
        gd.print("CLB_HOST_FAIL")
        return
    }

    self.running = true
    gd.print("CLB_SERVING")
}

@(gd_method)
claimball_on_start :: proc(self: ^Claimball) {
    if !self.ses.is_host || self.started {
        return
    }

    spawn_world(self)
}

@(gd_method)
claimball_on_chat :: proc(self: ^Claimball, text: gd.String) {
    if !self.running {
        return
    }

    kboot.boot_chat(&self.boot, text)
}
