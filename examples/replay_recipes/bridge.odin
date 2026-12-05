package replay_recipes

import gd "godot:godot"
import r "godot:replay"
import net "godot:replay/net"
import view "godot:replay/view"
import definitions "godot:replay/definitions"
import rgd "godot:replay/godot"
import hello "godot:examples/replay_hello/shared/hello"

// These additional recipes instantiate public convenience paths not exercised
// by the no-network scene fixture. Owners remain stable fields in a real script.
submit_room_button :: proc(room: ^Hello_Room, button: ^rgd.Signal_Action(hello.Action)) -> (u64, net.Error) {
    return rgd.room_bound_action(room, button)
}

observe_room_button :: proc(
    room: ^Hello_Room,
    button: ^rgd.Signal_Action(hello.Action),
    change: view.Change(hello.Net_Event),
) -> bool {
    return rgd.bound_action_observe(button, &room.session, change)
}

Marker_Definition :: struct {
    spawn: [2]f32,
}

bake_marker_scene :: proc(scene: gd.Packed_Scene) -> (value: Marker_Definition, report: definitions.Report) {
    store: definitions.Store(Marker_Definition)
    report = definitions.init(&store, 1)
    defer definitions.destroy(&store)

    if report.error != .None {
        return
    }

    ref: definitions.Ref
    ref, report = rgd.bake(
        &store,
        scene,
        1,
        proc(source: gd.Packed_Scene, ctx: ^rgd.Bake_Context) -> Marker_Definition {
            root := rgd.bake_scene2(ctx, source, "$.scene")
            point, _ := rgd.bake_marker2(ctx, root, "Spawn")
            return {spawn = point}
        },
    )

    if report.error != .None {
        return
    }

    found: bool
    value, found = definitions.get(&store, ref)
    assert(found)
    // Return the copied value; the store-scoped reference expires at destroy.
    return value, report
}

read_actor_display :: proc(timeline: ^hello.Timeline) -> (hello.Actor_Views, r.Error) {
    return r.project(timeline, timeline.head, hello.project_actor_views)
}
