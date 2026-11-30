//gd:extends Node
//gd:class GodotLifetimesProbe
package godot_lifetimes_probe

import "core:fmt"
import gd "godot:godot"
import "godot:gdext"
import ng "godot:kit/netgd"
import ks "godot:kit/session"
import save "godot:kit/save"
import fx "godot:kit/fx"

GodotLifetimesProbe :: struct {
    owner:  gd.Node,
    sprite: gd.Node2d,
    stage:  int,
    before: f64,
    until:  u64,
}

release :: proc(object: gd.Ref_Counted) {
    if object != nil && gd.ref_counted_unreference(object) {
        gdext.object_destroy(object)
    }
}

// gd.cast_class asks the engine for the object's class: a downcast to the object's class
// or one of its bases returns the same handle and true, a downcast to another class
// returns (nil, false), and a nil handle returns (nil, false).
cast_class_checks :: proc() -> bool {
    sprite := gd.new_sprite2d()
    defer gdext.object_destroy(sprite)
    node: gd.Node = sprite
    as_node2d, node2d_ok := gd.cast_class(node, gd.Node2d)
    as_sprite, sprite_ok := gd.cast_class(node, gd.Sprite2d)
    as_label, label_ok := gd.cast_class(node, gd.Label)
    as_control, control_ok := gd.cast_class(node, gd.Control)
    up, up_ok := gd.cast_class(sprite, gd.Node)
    nil_node: gd.Node
    from_nil, nil_ok := gd.cast_class(nil_node, gd.Node2d)

    texture := gd.new_image_texture()
    gd.ref_counted_init_ref(texture)
    defer release(texture)
    resource: gd.Resource = texture
    as_texture, texture_ok := gd.cast_class(resource, gd.Texture2d)
    as_mesh, mesh_ok := gd.cast_class(resource, gd.Mesh)

    object := gd.new_object()
    defer gdext.object_destroy(object)
    as_ref, ref_ok := gd.cast_class(object, gd.Ref_Counted)
    as_object, object_ok := gd.cast_class(object, gd.Object)

    nodes_ok := node2d_ok && as_node2d == sprite && sprite_ok && as_sprite == sprite && up_ok && up == sprite
    wrong_ok := !label_ok && as_label == nil && !control_ok && as_control == nil && !nil_ok && from_nil == nil
    resources_ok := texture_ok && as_texture == texture && !mesh_ok && as_mesh == nil
    objects_ok := !ref_ok && as_ref == nil && object_ok && as_object == object
    gd.print_str(
        fmt.tprintf(
            "GODOT_LIFETIMES cast_class nodes=%v wrong=%v resources=%v objects=%v",
            nodes_ok,
            wrong_ok,
            resources_ok,
            objects_ok,
        ),
    )
    return nodes_ok && wrong_ok && resources_ok && objects_ok
}

// gd.vcall passes a class handle argument of any class as an Object Variant: a Sprite2D
// held as a gd.Node and an ImageTexture round-trip through set_meta/get_meta.
vcall_handle_checks :: proc() -> bool {
    holder := gd.new_object()
    sprite := gd.new_sprite2d()
    texture := gd.new_image_texture()
    gd.ref_counted_init_ref(texture)
    node: gd.Node = sprite
    gd.vcall_void(holder, "set_meta", "node", node)
    gd.vcall_void(holder, "set_meta", "texture", texture)
    node_value := gd.vcall(holder, "get_meta", "node")
    texture_value := gd.vcall(holder, "get_meta", "texture")
    got_node := gd.variant_to_object(&node_value)
    got_texture := gd.variant_to_object(&texture_value)
    gd.variant_destroy(&node_value)
    gd.variant_destroy(&texture_value)
    ok := got_node == sprite && got_texture == texture
    gdext.object_destroy(holder)
    gdext.object_destroy(sprite)
    release(texture)
    gd.print_str(fmt.tprintf("GODOT_LIFETIMES vcall_handles=%v", ok))
    return ok
}

godot_lifetimes_probe_ready :: proc(self: ^GodotLifetimesProbe) {
    if !cast_class_checks() || !vcall_handle_checks() {
        gd.scene_tree_quit(gd.get_tree(self.owner), 1)
        return
    }

    performance := gd.singleton_performance()
    before := gd.performance_get_monitor(performance, .Object_Count)

    for _ in 0 ..< 128 {
        gd.action_add_key("lifetime_key", i64(gd.Key.Space))
        gd.action_add_mouse_button("lifetime_mouse", i64(gd.Mouse_Button.Left))
        gd.erase_action("lifetime_key")
        gd.erase_action("lifetime_mouse")
    }

    input_growth := gd.performance_get_monitor(performance, .Object_Count) - before
    mp := gd.node_get_multiplayer(self.owner)
    defer release(mp)
    peer := gd.multiplayer_api_get_multiplayer_peer(mp)
    defer release(peer)
    mp_before := gd.ref_counted_get_reference_count(mp)
    peer_before := gd.ref_counted_get_reference_count(peer)

    for _ in 0 ..< 128 {
        ng.peer_address(self.owner, 2)
        gd.my_peer_id(self.owner)
        gd.is_server(self.owner)
        gd.connected_peers(self.owner)
        gd.rpc_sender_id(self.owner)
    }

    mp_growth := gd.ref_counted_get_reference_count(mp) - mp_before
    peer_growth := gd.ref_counted_get_reference_count(peer) - peer_before
    gd.print_str(
        fmt.tprintf(
            "GODOT_LIFETIMES input_growth=%.0f multiplayer_growth=%d peer_growth=%d",
            input_growth,
            mp_growth,
            peer_growth,
        ),
    )

    if input_growth != 0 || mp_growth != 0 || peer_growth != 0 {
        gd.scene_tree_quit(gd.get_tree(self.owner), 1)
        return
    }

    if !webrtc_helper_lifetimes(self.owner) {
        gd.scene_tree_quit(gd.get_tree(self.owner), 1)
        return
    }

    // Each offline installation replaces the previous peer. Only the API's
    // reference and this query's reference may remain after the helper returns.
    session: ks.Session
    defer ks.session_destroy(&session)
    wire: ng.Session_Wire
    ng.wire_attach(&wire, self.owner, &session, 1)
    defer ng.wire_detach(&wire)

    for _ in 0 ..< 8 {
        if !ng.transport_host(&wire, &ng.OFFLINE, {}, "lifetime", 55) {
            gd.scene_tree_quit(gd.get_tree(self.owner), 1)
            return
        }

        current := gd.multiplayer_api_get_multiplayer_peer(mp)
        refs := gd.ref_counted_get_reference_count(current)
        release(current)

        if refs != 2 {
            gd.print_str(fmt.tprintf("GODOT_LIFETIMES offline_refs=%d", refs))
            gd.scene_tree_quit(gd.get_tree(self.owner), 1)
            return
        }
    }

    gd.multiplayer_clear_peer(self.owner)

    if gd.my_peer_id(self.owner) != 0 || gd.is_server(self.owner) || len(gd.connected_peers(self.owner)) != 0 {
        gd.scene_tree_quit(gd.get_tree(self.owner), 1)
        return
    }

    packet := [1]u8{1}

    if ng.send_reliable(self.owner, 1, packet[:]) != .Err_Unavailable {
        gd.scene_tree_quit(gd.get_tree(self.owner), 1)
        return
    }

    file_before := gd.performance_get_monitor(performance, .Object_Count)

    for _ in 0 ..< 64 {
        data := [4]u8{1, 2, 3, 4}

        if !save.write_file("user://lifetime.bin", data[:]) {
            gd.scene_tree_quit(gd.get_tree(self.owner), 1)
            return
        }

        bytes, ok := save.read_file("user://lifetime.bin")
        defer delete(bytes)

        if !ok || len(bytes) != 4 || bytes[3] != 4 {
            gd.scene_tree_quit(gd.get_tree(self.owner), 1)
            return
        }
    }

    growth := gd.performance_get_monitor(performance, .Object_Count) - file_before
    gd.print_str(fmt.tprintf("GODOT_LIFETIMES file_growth=%.0f", growth))

    if growth != 0 {
        gd.scene_tree_quit(gd.get_tree(self.owner), 1)
        return
    }

    self.sprite = gd.new_node2d()
    gd.add_child(self.owner, self.sprite)
    self.stage = 1
}

godot_lifetimes_probe_process :: proc(self: ^GodotLifetimesProbe, dt: f64) {
    if self.stage == 1 {
        self.before = gd.performance_get_monitor(gd.singleton_performance(), .Object_Count)

        for _ in 0 ..< 64 {
            fx.flash(self.sprite, {1, 0, 0, 1})
        }

        self.until = gd.time_get_ticks_msec(gd.singleton_time()) + 600
        self.stage = 2
    } else if self.stage == 2 && gd.time_get_ticks_msec(gd.singleton_time()) >= self.until {
        growth := gd.performance_get_monitor(gd.singleton_performance(), .Object_Count) - self.before
        gd.print_str(fmt.tprintf("GODOT_LIFETIMES tween_growth=%.0f", growth))
        self.stage = 3

        if growth != 0 {
            gd.scene_tree_quit(gd.get_tree(self.owner), 1)
            return
        }

        gd.print_str("GODOT_LIFETIMES_OK")
        gd.scene_tree_quit(gd.get_tree(self.owner), 0)
    }
}
