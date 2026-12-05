package replay_authoring_demo

import "base:runtime"
import "core:fmt"
import "core:strings"
import gd "godot:godot"
import "godot:launch"
import rgd "godot:replay/godot"
import physicsgd "godot:replay/godot/physics"
import net "godot:replay/net"
import transport "godot:replay/transport"

error_set :: proc(self: ^ReplayAuthoringDemo, text: string) {
    if self.error_count == 0 {
        self.error_count = copy(self.error_text[:], transmute([]u8)text)
    }

    self.failed = true
}

startup :: proc(self: ^ReplayAuthoringDemo) -> bool {
    self.owners_before, self.owners_before_observed = owner_count_observe()

    if !self.owners_before_observed {
        error_set(self, "cleanup.owner_baseline unavailable")
        return false
    }

    // The role, port and address: BOX3D_SAMPLE_ROLE, BOX3D_SAMPLE_PORT and
    // BOX3D_SAMPLE_ADDRESS, else --role, --port and --address on the command
    // line, else the Session group in the Inspector (main.tscn hosts on
    // 49742).
    merged, problem := rgd.settings_options(&self.settings, SAMPLE_ENV)

    if problem != "" {
        error_set(self, problem)
        return false
    }

    switch merged.role {
    case .Host:
        self.role = "host"
        self.hosting = true
    case .Client:
        self.role = "client"
    case .Solo, .Observer, .Server:
        error_set(self, "the authored sample plays host or join, not solo, watch or serve")
        return false
    }

    self.scripted = launch.setting_int(SAMPLE_ENV, "scripted", 0) != 0
    ticks := launch.setting_int(SAMPLE_ENV, "ticks", self.scripted ? 120 : 0)

    if ticks < 0 || ticks > 216000 || (self.scripted && ticks == 0) {
        error_set(self, "config.TICKS")
        return false
    }

    self.target = u64(ticks)
    self.frame_budget = 36000

    if self.target > 120 {
        self.frame_budget += 4 * (self.target - 120)
    }

    source := gd.get_node(self.owner, "AuthoredWorld")
    self.output = strings.clone(launch.setting(SAMPLE_ENV, "output"), runtime.heap_allocator())
    options := physicsgd.authored_options(merged.role)
    options.port = merged.port
    options.address = merged.address
    options.network.snapshot_every = 1
    options.replication.transport.egress_per_second = 8 * 1024 * 1024
    options.replication.transport.egress_per_pump = 1024 * 1024
    options.replication.transport.burst_bytes = 1024 * 1024
    // Existing application lane, same sample terminal envelope as replay_box3d.
    // It cannot acknowledge or alter any framework input/physics packet.
    options.replication.application_handles = proc(
        _: rawptr,
        _: transport.Peer_Id,
        _: transport.Channel,
        bytes: []u8,
    ) -> bool {
        return len(bytes) == 512 && string(bytes[:8]) == "RB3TAIL1"
    }
    options.token[0] = self.hosting ? u8(101) : u8(202)
    report := physicsgd.authored_open(
        &self.physics,
        source,
        model(),
        initial_game,
        rules(),
        options,
        profile = PROFILE,
    )

    if report.error != .None {
        error_set(self, net.setup_describe(&report))
        return false
    }

    self.state = physicsgd.authored_data(&self.physics)
    self.content = self.physics.content
    gd.node_queue_free(source) // Runtime retains only detached authored/native values.

    if native_image_count() != 1 {
        error_set(self, "Native.loaded_images must equal1")
        return false
    }

    self.ready = true
    self.go = self.hosting && !self.scripted
    log_json("SAMPLE_READY", struct {
        framework, role, content_sha256, mode: string,
        native_images:                         int,
    }{"Replay", self.role, hash_hex(self.content), self.scripted ? "scripted" : "interactive", native_image_count()})
    return true
}

replay_authoring_demo_ready :: proc(self: ^ReplayAuthoringDemo) {
    temp := runtime.default_temp_allocator_temp_begin()
    defer runtime.default_temp_allocator_temp_end(temp)

    if !startup(self) {
        finish(self)
    }
}
