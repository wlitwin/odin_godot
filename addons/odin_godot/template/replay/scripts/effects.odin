package scripts

import gd "godot:godot"
import net "godot:replay/net"
import v "godot:replay/view"
import scene "godot:replay/godot/scene"
import game "../shared/game"

Starter_Effects :: struct {
    flash:        scene.Effect_Route2(net.Net_Event(game.Event), u16, gd.Node2d),
    sound:        scene.Audio_Route(net.Net_Event(game.Event)),
    presentation: scene.Presentation(net.Net_Event(game.Event), 2),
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

    binding := scene.Effect_Binding(net.Net_Event(game.Event), u16, gd.Node2d) {
        project = proc(event: net.Net_Event(game.Event)) -> (v.Entity_View(u16), bool) {
            if event.kind != .Gameplay {
                return {}, false
            }

            return {scale = {1, 1}, color = {1, 1, 1, 1}, value = event.value.seat}, true
        },
        view = {attach = proc(_: rawptr, node: gd.Node2d) -> (gd.Node2d, bool) {
                return node, gd.object_has_method(cast(gd.Object)node, gd.sname("present_pickup"))
            }, paint = proc(_: rawptr, node: ^gd.Node2d, state: scene.Effect_State(u16)) {
                gd.vcall_void(cast(gd.Object)node^, "present_pickup", int(state.value), state.age / state.seconds)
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
        proc(e: net.Net_Event(game.Event)) -> bool {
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
