package replay_duel

import "core:fmt"
import gd "godot:godot"
import transport "godot:replay/transport"
import transportgd "godot:replay/godot/transport"

// Fixed loopback test provider: the creator returns at the configured address.
// Closing the old owner retires its receive/delay buffers even though the new
// remote ENet server again has physical ID 1. The player runner is untouched.
duel_native_rejoin_transport :: proc(self: ^ReplayDuel, now: u64) {
    when !gd.IS_WEB {
        if self.listening || self.spectator || (!self.native_rejoining && self.peer.phase != .Disconnected) {
            return
        }

        transport.poll(&self.delay.base)

        if self.native_rejoining &&
           (transport.status(&self.delay.base) != .Disconnected || now < self.native_retry_at) {
            return
        }

        transport.close(&self.wire)

        if !transportgd.enet_join(&self.enet, self.address, self.port) {
            duel_fail(self, "native rejoin connection")
            return
        }

        base := transportgd.enet_transport(&self.enet)

        link := duel_link()

        if !transport.delay_init(&self.delay, base, link.latency_ms) {
            transport.close(&base)
            duel_fail(self, "native rejoin delay")
            return
        }

        transport.delay_faults(&self.delay, link.jitter_ms, link.loss_permyriad, link.duplicate_permyriad, 42)
        transport.delay_time(&self.delay, now)
        self.wire = transport.delay_transport(&self.delay)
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
