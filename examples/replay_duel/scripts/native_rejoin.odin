package replay_duel

import "core:fmt"
import gd "godot:godot"
import "godot:launch"
import tr "godot:replay/transport"
import transportgd "godot:replay/godot/transport"

// Fixed loopback test provider: the creator returns at the configured address.
// Closing the old owner retires its receive/delay buffers even though the new
// remote ENet server again has physical ID 1. The player runner is untouched.
duel_native_rejoin_transport :: proc(self: ^ReplayDuel, now: u64) {
    when !gd.IS_WEB {
        if self.listening || self.spectator || (!self.native_rejoining && self.peer.phase != .Disconnected) {
            return
        }

        tr.poll(&self.delay.base)

        if self.native_rejoining && (tr.status(&self.delay.base) != .Disconnected || now < self.native_retry_at) {
            return
        }

        tr.close(&self.wire)

        if !transportgd.enet_join(&self.enet, self.address, self.port) {
            duel_fail(self, "native rejoin connection")
            return
        }

        base := transportgd.enet_transport(&self.enet)

        if !tr.delay_init(&self.delay, base, u32(launch.setting_int(DUEL_ENV, "latency", 0))) {
            tr.close(&base)
            duel_fail(self, "native rejoin delay")
            return
        }

        tr.delay_faults(
            &self.delay,
            u32(launch.setting_int(DUEL_ENV, "jitter", 0)),
            u32(launch.setting_int(DUEL_ENV, "loss", 0)),
            u32(launch.setting_int(DUEL_ENV, "duplicate", 0)),
            42,
        )
        tr.delay_time(&self.delay, now)
        self.wire = tr.delay_transport(&self.delay)
        self.native_rejoining = true
        self.native_retry_at = now + 1000
        self.native_rejoin_attempts += 1
        gd.print(
            fmt.tprintf(
                "RDP_NATIVE_TRANSPORT_REOPEN attempt=%d head=%d confirmed=%d",
                self.native_rejoin_attempts,
                self.peer.timeline.head,
                self.peer.timeline.confirmed,
            ),
        )
    }
}
