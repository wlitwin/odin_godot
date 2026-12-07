package scripts

import gd "godot:godot"
import r "godot:replay"
import rgd "godot:replay/godot"
import game "../shared/game"

Starter_Effects :: struct {
    flash:        rgd.Effect_Route2(game.Net_Event, r.Seat, gd.Node2d),
    sound:        rgd.Audio_Route(game.Net_Event),
    bump:         rgd.Audio_Route(game.Net_Event),
    presentation: rgd.Presentation(game.Net_Event, 3),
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

    binding := rgd.Effect_Binding(game.Net_Event, r.Seat, gd.Node2d) {
        project = proc(event: game.Net_Event) -> (rgd.Entity_View(r.Seat), bool) {
            if event.kind != .Gameplay || event.value.kind != .Pickup {
                return {}, false
            }

            return {scale = {1, 1}, color = {1, 1, 1, 1}, value = event.value.seat}, true
        },
        view = {attach = proc(_: rawptr, node: gd.Node2d) -> (gd.Node2d, bool) {
                return node, gd.object_has_method(node, gd.sname("present_pickup"))
            }, paint = proc(_: rawptr, node: ^gd.Node2d, state: rgd.Effect_State(r.Seat)) {
                gd.vcall_void(node^, "present_pickup", int(state.value), state.age / state.seconds)
            }},
    }

    if !rgd.effect_route_init(&fx.flash, parent, packed, epoch, seconds, binding, capacity = 8) {
        effects_close(fx)
        return false
    }

    if !rgd.audio_route_bind(
        &fx.sound,
        parent,
        epoch,
        {stream = sound, pitch = 1, gain_db = -8},
        proc(e: game.Net_Event) -> bool {
            return e.kind == .Gameplay && e.value.kind == .Pickup
        },
        .Confirmed,
    ) {
        effects_close(fx)
        return false
    }

    // A bump is the pickup's sound played lower. One route per sound: each
    // has the cue to play and the events it answers to.
    if !rgd.audio_route_bind(
        &fx.bump,
        parent,
        epoch,
        {stream = sound, pitch = 0.6, gain_db = -12},
        proc(e: game.Net_Event) -> bool {
            return e.kind == .Gameplay && e.value.kind == .Bump
        },
        .Confirmed,
    ) {
        effects_close(fx)
        return false
    }

    fx.presentation = {
        epoch  = epoch,
        routes = {
            rgd.presentation_route(&fx.flash),
            rgd.presentation_route(&fx.sound),
            rgd.presentation_route(&fx.bump),
        },
    }
    fx.ready = true
    return true
}

effects_close :: proc(fx: ^Starter_Effects) {
    rgd.effect_route_destroy(&fx.flash)
    rgd.audio_route_destroy(&fx.sound)
    rgd.audio_route_destroy(&fx.bump)

    fx^ = {}
}
