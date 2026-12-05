package replay_view_wasm

import r "godot:replay"
import view "godot:replay/view"
import engine "godot:godot"
import game "../../../examples/replay_hello/shared/hello"
import rgd "godot:replay/godot"

@(require) instantiate :: proc() {
    projection: view.Projection(game.Actor, u8)
    view.projection_init(&projection, game.CAPACITY)
    world := game.initial({})
    view.project_pool(
        &projection,
        world.actors,
        {1, 0},
        0,
        .Predicted,
        proc(actor: game.Actor) -> (view.Entity_View(u8), bool) {
            return {
                    pose = {position = actor.body.position},
                    scale = {1, 1},
                    color = {1, 1, 1, 1},
                    value = actor.owner,
                },
                true
        },
    )
    typed: rgd.View_Pool2(game.Actor, u8, u32)
    rgd.view_pool_load(&typed, nil, "", game.CAPACITY, rgd.View_Binding(u8, u32) {
        attach = proc(_: rawptr, node: engine.Node2d) -> (u32, bool) {
            return 0, true
        },
        paint = proc(_: rawptr, rig: ^u32, value: u8) {},
    })
    rgd.view_pool_present(&typed, projection.scope, view.projection_values(&projection))
    rgd.view_pool_invalidate(&typed)
    rgd.view_pool_destroy(&typed)
    view.projection_destroy(&projection)
    phase: view.Tick_Phase
    view.tick_phase(&phase, 1, 0, 1, .5, .025, 20)
    view.linear_preview2({1, 2}, {12, 0}, phase.fraction)
    cues: view.Cues([2]f32)
    view.cues_init(&cues, 1)
    view.cues_change(&cues, view.Change([2]f32){kind = .Begin, occurrence = {id = {1, 1, 1, 1}, value = {1, 2}}}, .4)
    view.cues_advance(&cues, .1)
    view.cues_epoch(&cues, 2, 1)
    view.cues_destroy(&cues)
    tl: game.Timeline
    r.init(&tl, r.Frame(game.World){state = game.initial({})}, game.timeline_step)
    r.advance(&tl, game.Input{})
    r.confirm_through(&tl, 1)
    r.audit(&tl, 1)
    view.frames_at(&tl, 0, 0.5)
    r.destroy(&tl)
    j: view.Journal(game.Event)
    view.journal_init(&j)
    batch := [1]r.Occurrence(game.Event){{id = {epoch = 1, tick = 1}}}
    view.sync_tick(&j, 1, batch[:])
    view.advance_time(&j, 1, 1)
    out: [4]view.Change(game.Event)
    view.drain(&j, out[:])
    view.journal_rebase_check(&j, 2)
    view.journal_rebase(&j, 2)
    view.journal_destroy(&j)
    c: r.Clock
    r.clock_init(&c)
    r.clock_add(&c, 1.0 / 60)
    r.clock_consume(&c)
    s: view.Smoother2
    view.smooth_rebase(&s, {})
    view.smooth_present(&s, {}, 0.01)
    view.pose_blend({}, {}, 0.5)
    nodes: rgd.Nodes2
    rgd.nodes_load(&nodes, nil, "", 32)
    rgd.nodes_present(&nodes, nil)
    rgd.nodes_destroy(&nodes)
}
