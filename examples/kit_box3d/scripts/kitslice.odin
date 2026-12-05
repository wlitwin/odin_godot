//gd:extends Node3D
//gd:class KitSlice
package kit_box3d

import "core:fmt"
import gd "godot:godot"
import common "godot:examples/box3d_common"
import k "godot:kit/sim"
import s "godot:kit/session"
import n "godot:kit/net"
import ng "godot:kit/netgd"

// kit_box3d.tscn holds one Bodies/B<n> node, with a Sphere, a Crate and a
// Capsule mesh, for each of the MAX_DYNAMIC bodies. The onready arrays below
// spell that count as a number, which this assert keeps equal to it.
#assert(common.MAX_DYNAMIC == 33)

KitSlice :: struct {
    owner:          gd.Node3d,
    rt:             ^Runtime,
    meshes:         [33]gd.Node3d `gd:"onready=Bodies/B%d"`,
    spheres:        [33]gd.Mesh_Instance3d `gd:"onready=Bodies/B%d/Sphere"`,
    crates:         [33]gd.Mesh_Instance3d `gd:"onready=Bodies/B%d/Crate"`,
    capsules:       [33]gd.Mesh_Instance3d `gd:"onready=Bodies/B%d/Capsule"`,
    label:          gd.Label `gd:"onready=HUD/Status"`,
    generation:     u32,
    rejoined:       bool,
    rejoin_pending: bool,
    rejoin_after:   f64,
    rejoin_guard:   Rejoin_Guard,
    presentation:   Consumer_View,
}

kit_slice_open :: proc(self: ^KitSlice, role: Role, rejoin: Rejoin_Guard = {}) {
    self.rt = runtime_create(self.owner, role, self.generation, rejoin)
}

kit_slice_ready :: proc(self: ^KitSlice) {
    generation := gd.env_int("B3_GENERATION", 1)

    if generation < 1 || generation > int(max(u32)) {
        gd.scene_tree_quit(gd.get_tree(self.owner), 1)
        return
    }

    self.generation = u32(generation)
    // SERVICE_CADENCE49_BEGIN: configured cap only, not measured frame rate.
    requested_cap: i32

    switch gd.env_string("B3_SERVICE_FPS", "60") {
    case "60":
        requested_cap = 60
    case "120":
        requested_cap = 120
    case:
        generation_log(
            self.generation,
            "{\"event\":\"ERROR\",\"framework\":\"kit\",\"where\":\"service_cadence\",\"reason\":\"unsupported_B3_SERVICE_FPS\",\"before_runtime\":true}\n",
        )
        gd.scene_tree_quit(gd.get_tree(self.owner), 1)
        return
    }

    engine := gd.singleton_engine()
    gd.engine_set_max_fps(engine, gd.Int(requested_cap))
    actual_cap := gd.engine_get_max_fps(engine)

    if actual_cap != requested_cap {
        generation_log(
            self.generation,
            "{\"event\":\"ERROR\",\"framework\":\"kit\",\"where\":\"service_cadence\",\"reason\":\"engine_cap_mismatch\",\"requested_cap\":%d,\"actual_cap\":%d,\"before_runtime\":true}\n",
            requested_cap,
            actual_cap,
        )
        gd.scene_tree_quit(gd.get_tree(self.owner), 1)
        return
    }

    cadence_role := gd.env_string("B3_ROLE", "")

    if gd.env_int("B3_SCRIPTED", cadence_role != "" ? 1 : 0) != 0 {
        generation_log(
            self.generation,
            "{\"event\":\"STATUS\",\"stage\":\"service_cadence\",\"framework\":\"kit\",\"role\":\"%s\",\"requested_cap\":%d,\"actual_cap\":%d,\"scope\":\"configured_process_render_cap\",\"measured_fps\":false}\n",
            cadence_role,
            requested_cap,
            actual_cap,
        )
    }

    // SERVICE_CADENCE49_END
    for mesh in self.meshes {
        gd.node3d_set_visible(mesh, false)
    }

    switch gd.env_string("B3_ROLE", "") {
    case "host":
        kit_slice_open(self, .Host)
    case "join":
        kit_slice_open(self, .Client)
    case "watch":
        kit_slice_open(self, .Observer)
    case "serve":
        kit_slice_open(self, .Dedicated)
    }
}

@(gd_method)
kit_slice_on_host :: proc(self: ^KitSlice) {
    if self.rt == nil {
        kit_slice_open(self, .Host)
    }
}

@(gd_method)
kit_slice_on_join :: proc(self: ^KitSlice) {
    if self.rt == nil {
        kit_slice_open(self, .Client)
    }
}

@(gd_method)
kit_slice_on_reconnect :: proc(self: ^KitSlice) {
    if self.rt == nil || self.rejoin_pending {
        return
    }

    old := self.rt

    if old.role != .Client || !old.model_ready || !old.ses.joined || self.generation == max(u32) {
        gd.set_text(
            self.label,
            "Reconnect requires a seated client; immutable authority/observer changes are unsupported",
        )
        return
    }

    self.rejoin_guard = {
        player            = old.ses.me,
        players           = old.players,
        seat              = old.seat,
        epoch             = k.lane_world_epoch(&old.lane),
        token             = old.ses.token,
        source_generation = self.generation,
    }
    self.rt = nil

    if !runtime_destroy(old, false) {
        gd.scene_tree_quit(gd.get_tree(self.owner), 1)
        return
    }

    gd.set_text(self.label, "REJOIN / old context closed; one fresh connection attempt pending")
    // A single bounded lobby delay lets the transport report departure. It is
    // not evidence that the authority saw it: a live-token race fails explicitly.
    self.generation += 1
    self.rejoin_pending = true
    self.rejoin_after = n.now_s() + .5
}

@(gd_method)
kit_slice_on_reset :: proc(self: ^KitSlice) {
    if self.rt == nil || !self.rt.model_ready || self.rt.ses.is_host || self.rt.recovering {
        return
    }

    rt := self.rt
    context.allocator = rt.allocator
    capture_ingress(rt)
    status, _ := request_reset_observed(rt, k.lane_world_status(&rt.lane), "manual_ui")

    if status == .Ok {
        rt.recovering = true
    }
}

@(gd_method)
kit_slice_on_packet :: proc(self: ^KitSlice, id: gd.Int, packet: gd.Packed_Byte_Array) {
    if self.rt == nil {
        return
    }

    context.allocator = self.rt.allocator
    ng.wire_receive(&self.rt.wire, id, packet)
}

@(gd_method)
kit_slice_on_peer_left :: proc(self: ^KitSlice, id: gd.Int) {
    if self.rt == nil {
        return
    }

    context.allocator = self.rt.allocator
    _ = ng.wire_peer_left(&self.rt.wire, s.Peer_Id(id))
    runtime_peer_left(self.rt, s.Peer_Id(id))
    s.session_peer_disconnected(&self.rt.ses, s.Peer_Id(id))
}

@(gd_method)
kit_slice_on_net_up :: proc(self: ^KitSlice) {
    if self.rt == nil {
        return
    }

    context.allocator = self.rt.allocator
    s.session_client_join(&self.rt.ses)
}

@(gd_method)
kit_slice_on_net_down :: proc(self: ^KitSlice) {
    if self.rt != nil {
        if self.rt.model_ready && self.rt.target > 0 && k.lane_world_confirmed(&self.rt.lane) >= self.rt.target {
            self.rt.finished = true
        } else {
            self.rt.failed = true
        }
    }
}

kit_slice_process :: proc(self: ^KitSlice, delta: f64) {
    if self.rejoin_pending && n.now_s() >= self.rejoin_after {
        self.rejoin_pending = false
        generation_log(
            self.generation,
            "{\"event\":\"REJOIN_OPEN\",\"framework\":\"kit\",\"source_generation\":%d,\"new_generation\":%d,\"player\":%d,\"token\":%d,\"old_scope_zero\":true,\"host_left_observed\":false}\n",
            self.rejoin_guard.source_generation,
            self.generation,
            self.rejoin_guard.player,
            self.rejoin_guard.token,
        )
        kit_slice_open(self, .Client, self.rejoin_guard)
    }

    rt := self.rt

    if rt == nil {
        return
    }

    context.allocator = rt.allocator

    if !rt.scripted {
        rt.control = {}

        if gd.is_action_pressed("move_left") {
            rt.control.x -= 100
        }

        if gd.is_action_pressed("move_right") {
            rt.control.x += 100
        }

        if gd.is_action_pressed("move_forward") {
            rt.control.z -= 100
        }

        if gd.is_action_pressed("move_back") {
            rt.control.z += 100
        }

        if gd.is_action_just_pressed("spawn") {
            rt.action = {.Spawn}
        }

        if gd.is_action_just_pressed("remove") {
            rt.action = {.Remove}
        }

        if gd.is_action_just_pressed("motor") {
            rt.action = {.Motor}
        }

        if gd.is_action_just_pressed("sleep") {
            rt.action = {.Sleep}
        }

        if gd.is_action_just_pressed("wake") {
            rt.action = {.Wake}
        }

        if gd.is_action_just_pressed("query") {
            rt.action = {.Query}
        }
    }

    runtime_frame(rt, delta)

    if !rt.failed && rt.exit_at != 0 && rt.model_ready && k.lane_world_confirmed(&rt.lane) >= rt.exit_at {
        tick := k.lane_world_confirmed(&rt.lane)
        write_frame(rt, tick)
        runtime_log(
            rt,
            "{\"event\":\"REJOIN_SOURCE_STOP\",\"framework\":\"kit\",\"epoch\":%d,\"player\":%d,\"token\":%d,\"seat\":%d,\"players\":[%d,%d],\"head\":%d,\"confirmed\":%d}\n",
            k.lane_world_epoch(&rt.lane),
            rt.ses.me,
            rt.ses.token,
            rt.seat,
            rt.players[0],
            rt.players[1],
            rt.lane.ticker.tick,
            tick,
        )
        self.rt = nil
        clean := runtime_destroy(rt, false)
        gd.scene_tree_quit(gd.get_tree(self.owner), clean ? 0 : 1)
        return
    }

    if rt.model_ready {
        consumer_paint(self, rt)
    }

    if rt.failed && !rt.scripted && rt.target == 0 {
        gd.set_text(
            self.label,
            fmt.tprintf(
                "HOLD / %s / error %v wire %v — Reconnect or Reset",
                role_name(rt.role),
                rt.error,
                ng.wire_status(&rt.wire).error,
            ),
        )
        return
    }

    if rt.failed || rt.finished {
        self.rt = nil
        failed := rt.failed
        runtime_destroy(rt)
        gd.scene_tree_quit(gd.get_tree(self.owner), failed ? 1 : 0)
    }
}

kit_slice_exit_tree :: proc(self: ^KitSlice) {
    if self.rt != nil {
        rt := self.rt
        self.rt = nil
        runtime_destroy(rt)
    }
}
