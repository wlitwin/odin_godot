package replay_hello

// Read-only methods for the automated checks of the Network scene (network.odin).
// The game never calls them. The GDScript test driver network_test.gd calls them
// by name; network_run.sh in this example and tests/replay_scrubber/network.py
// run that driver. Renaming one breaks those checks.

import gd "godot:godot"
import r "godot:replay"
import net "godot:replay/net"

@(gd_method)
replay_network_probe_running :: proc(self: ^ReplayNetwork) -> bool {
    return self.ready && !self.failed && (self.hosting || self.client.phase == .Running)
}

@(gd_method)
replay_network_probe_players :: proc(self: ^ReplayNetwork) -> gd.Int {
    frame := replay_network_frame(self)
    n := 0

    cursor: r.Pool_Cursor

    for actor in r.pool_each(frame.state.actors, &cursor) {
        if actor.kind == .Player {
            n += 1
        }
    }

    return gd.Int(n)
}

@(gd_method)
replay_network_probe_x :: proc(self: ^ReplayNetwork) -> f64 {
    seat := self.hosting ? net.server_seat(&self.server) : net.client_seat(&self.client)

    if seat == r.NO_SEAT {
        return 0
    }

    frame := replay_network_frame(self)
    actor, ok := r.pool_get(&frame.state.actors, frame.state.players[seat])
    return ok ? f64(actor.body.position[0]) : 0
}

@(gd_method)
replay_network_probe_shots :: proc(self: ^ReplayNetwork) -> gd.Int {
    return gd.Int(replay_network_frame(self).state.shots)
}

@(gd_method)
replay_network_probe_begins :: proc(self: ^ReplayNetwork) -> gd.Int {
    return gd.Int(self.begins)
}

@(gd_method)
replay_network_probe_applied :: proc(self: ^ReplayNetwork) -> gd.Int {
    return gd.Int(self.applied)
}

@(gd_method)
replay_network_probe_rejected :: proc(self: ^ReplayNetwork) -> gd.Int {
    return gd.Int(self.rejected)
}

@(gd_method)
replay_network_probe_corrections :: proc(self: ^ReplayNetwork) -> gd.Int {
    return gd.Int(self.client.stats.corrections)
}

@(gd_method)
replay_network_probe_deltas :: proc(self: ^ReplayNetwork) -> gd.Int {
    return gd.Int(self.hosting ? self.server.stats.delta_snapshots : self.client.stats.delta_snapshots)
}
