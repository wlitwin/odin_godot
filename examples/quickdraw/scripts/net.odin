package quickdraw

// The lobby handlers: Host, Join, Start and chat, plus the dedicated-server
// start. The four transport forwards (on_packet, on_peer_left, on_net_up,
// on_net_down) are generated from the kboot.Boot field on Quickdraw, and the
// launch settings QD_PORT, QD_NAME and QD_TOKEN (distinct seats for
// same-machine tests) come from Options.env = "QD".

import "core:fmt"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kui "godot:kit/ui"

port :: proc(self: ^Quickdraw) -> int {
    return kboot.boot_port(&self.boot, DEFAULT_PORT)
}

// ---- lobby handlers ----

@(gd_method)
quickdraw_on_host :: proc(self: ^Quickdraw) {
    if self.running {
        return
    }

    if !kboot.boot_host(&self.boot, port(self), kboot.boot_name(&self.boot, "gunslinger")) {
        gd.print("QD_HOST_FAIL")
        return
    }

    self.running = true
    kui.lobby_set_status(&self.boot.ui, fmt.tprintf("Hosting on :%d — waiting for gunslingers", port(self)))
    gd.print("QD_HOSTING")
}

@(gd_method)
quickdraw_on_join :: proc(self: ^Quickdraw) {
    if self.running {
        return
    }

    if !kboot.boot_join(
        &self.boot,
        "127.0.0.1",
        port(self),
        kboot.boot_token(&self.boot),
        kboot.boot_name(&self.boot, "gunslinger"),
        status = "Riding into town...",
    ) {
        return
    }

    self.running = true
    gd.print("QD_JOINING")
}

// Starts a dedicated server (role `serve`, no button): the server runs and
// simulates the duel and rewinds for lag compensation, but has no gunner. A
// dedicated authority is the simulation lane's natural setup.
quickdraw_on_serve :: proc(self: ^Quickdraw) {
    if self.running {
        return
    }

    if !kboot.boot_serve(&self.boot, port(self), kboot.boot_name(&self.boot, "gunslinger")) {
        gd.print("QD_HOST_FAIL")
        return
    }

    self.running = true
    gd.print("QD_SERVING")
}

@(gd_method)
quickdraw_on_start :: proc(self: ^Quickdraw) {
    if !self.ses.is_host || self.started {
        return
    }

    spawn_world(self)
}

@(gd_method)
quickdraw_on_chat :: proc(self: ^Quickdraw, text: gd.String) {
    if !self.running {
        return
    }

    kboot.boot_chat(&self.boot, text)
}
