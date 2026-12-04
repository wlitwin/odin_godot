package scripts

import gd "godot:godot"
import r "godot:replay"
import v "godot:replay/view"
import scene "godot:replay/godot/scene"
import game "../shared/game"

Starter_Effects :: struct {
    flash:        scene.Effect_Route2(game.Net_Event, r.Seat, gd.Node2d),
    sound:        scene.Audio_Route(game.Net_Event),
    presentation: scene.Presentation(game.Net_Event, 2),
    ready:        bool,
}

effects_open :: proc(
    fx: ^Starter_Effects,
    parent: gd.Node,
    packed: gd.Packed_Scene,
    sound: gd.Audio_Stream,
    seconds: f64,
    epoch: u64,
) -> bool {
    if fx.ready || packed == nil || sound == nil {
        return false
    }

    binding := scene.Effect_Binding(game.Net_Event, r.Seat, gd.Node2d) {
        project = proc(event: game.Net_Event) -> (v.Entity_View(r.Seat), bool) {
            if event.kind != .Gameplay {
                return {}, false
            }

            return {scale = {1, 1}, color = {1, 1, 1, 1}, value = event.value.seat}, true
        },
        view = {attach = proc(_: rawptr, node: gd.Node2d) -> (gd.Node2d, bool) {
                return node, gd.object_has_method(node, gd.sname("present_pickup"))
            }, paint = proc(_: rawptr, node: ^gd.Node2d, state: scene.Effect_State(r.Seat)) {
                gd.vcall_void(node^, "present_pickup", int(state.value), state.age / state.seconds)
            }},
    }

    if !scene.effect_route_init(&fx.flash, parent, packed, epoch, seconds, binding, capacity = 8) {
        effects_close(fx)
        return false
    }

    if !scene.audio_route_bind(
        &fx.sound,
        parent,
        epoch,
        {stream = sound, pitch = 1, gain_db = -8},
        proc(e: game.Net_Event) -> bool {
            return e.kind == .Gameplay
        },
        .Confirmed,
    ) {
        effects_close(fx)
        return false
    }

    fx.presentation = {
        epoch  = epoch,
        routes = {scene.presentation_route(&fx.flash), scene.presentation_route(&fx.sound)},
    }
    fx.ready = true
    return true
}

effects_close :: proc(fx: ^Starter_Effects) {
    scene.effect_route_destroy(&fx.flash)
    scene.audio_route_destroy(&fx.sound)

    fx^ = {}
}
