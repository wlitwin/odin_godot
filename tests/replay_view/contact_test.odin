package replay_view_test

import "core:testing"
import view "godot:replay/view"
import schema "godot:replay/schema"

@(test)
contact_frames_retain_final_pose_and_cut_rounds_in_3d :: proc(t: ^testing.T) {
    a, b: view.Contact_Bodies(3, 2)
    a.group, b.group = 6, 6
    a.bodies[0] = {
        position = {1, 0, 0},
        life     = 8,
        visible  = true,
    }
    b.bodies[0] = {
        position          = {5, 0, 0},
        life              = 8,
        last_visible_tick = 12,
    }
    hit := view.Contact(3) {
        kind    = .Hit,
        group   = 6,
        subject = {0, 8, {4, 2, 0}},
        other   = view.Contact_Point(3){1, 1, {4, 3, 0}},
        retires = true,
    }
    p := view.contact_paths(&a, &b, 10, 14, 12, 0)
    view.contact_apply(&p, 12, hit)
    testing.expect_value(t, view.motion_sample(p.paths[0]).position, [3]f32{4, 2, 0})
    testing.expect_value(t, view.motion_sample(p.paths[1]).position, [3]f32{4, 3, 0})
    p = view.contact_paths(&a, &b, 10, 14, 13, 0)
    view.contact_apply(&p, 12, hit)
    testing.expect(t, !view.motion_sample(p.paths[0]).visible)
    replacement := view.Contact(3) {
        kind    = .Motion,
        group   = 6,
        subject = {0, 9, {8, 0, 0}},
    }
    view.contact_apply(&p, 13, replacement)
    testing.expect_value(t, view.motion_sample(p.paths[0]).life, u64(9))
    testing.expect(t, view.motion_sample(p.paths[0]).visible)
    b.group = 7
    b.bodies[0] = {
        position = {40, 0, 0},
        life     = 1,
        visible  = true,
    }
    p = view.contact_paths(&a, &b, 10, 14, 13, .9)
    view.contact_apply(&p, 12, hit)
    testing.expect_value(t, view.motion_sample(p.paths[0]).position, a.bodies[0].position)
    p = view.contact_paths(&a, &b, 10, 14, 14, 0)
    view.contact_apply(&p, 14, hit)
    testing.expect_value(t, view.motion_sample(p.paths[0]).position, b.bodies[0].position)

    // The same declaration is a portable network event for games that choose it.
    codec: schema.Schema
    layout := schema.init(&codec, view.Contact(3))
    defer schema.destroy(&codec)
    testing.expect_value(t, layout.error, schema.Error.None)
    bytes := make([]u8, codec.wire_size)
    defer delete(bytes)
    decoded: view.Contact(3)
    testing.expect_value(t, schema.encode(&codec, hit, bytes).error, schema.Error.None)
    testing.expect_value(t, schema.decode(&codec, &decoded, bytes).error, schema.Error.None)
    testing.expect_value(t, decoded, hit)
}

@(test)
named_body_families_share_one_id_for_state_and_contact :: proc(t: ^testing.T) {
    Kind :: enum {
        Pilot,
        Disc,
        Wall,
    }

    SIZES :: [Kind]int {
        .Pilot = 2,
        .Disc  = 2,
        .Wall  = 1,
    }
    id := view.body_id(SIZES, Kind.Disc, 1, 7)
    testing.expect_value(t, id, view.Body_Id{3, 7})
    testing.expect_value(t, view.body_id(SIZES, Kind.Wall, 0).slot, i32(4))
    testing.expect_value(t, view.body_id(SIZES, Kind.Pilot, 2).slot, i32(-1))
    testing.expect_value(t, view.body_id(SIZES, Kind.Disc, -1).slot, i32(-1))
    bodies: view.Contact_Bodies(2, 5)
    testing.expect(t, view.contact_body(&bodies, id, [2]f32{10, 20}))
    testing.expect_value(t, bodies.bodies[3], view.Contact_Body(2){{10, 20}, 7, true, 0})
    point := view.contact_point(id, [2]f32{12, 20})
    testing.expect(t, point.life == bodies.bodies[point.slot].life)
    next := view.body_id(SIZES, Kind.Disc, 1, 8)
    testing.expect(t, next.slot == id.slot && next.life != id.life)
    before := bodies
    testing.expect(t, !view.contact_body(&bodies, view.body_id(SIZES, Kind.Pilot, 2), [2]f32{}))
    testing.expect_value(t, bodies, before)
}
