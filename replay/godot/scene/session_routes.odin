package replay_godot_scene

import "core:math"
import r "godot:replay"
import rgd "godot:replay/godot"
import net "godot:replay/net"
import v "godot:replay/view"

// Borrow initialized routes at stable addresses for the lifetime of a session.
// Native resources remain owned by the individual route owners.
Presentation_Route :: struct($Event: typeid) {
    owner:  rawptr,
    change: proc(_: rawptr, _: v.Change(Event)),
    epoch:  proc(_: rawptr, _: u64) -> bool,
    retire: proc(_: rawptr, _: u64) -> bool,
    frame:  proc(_: rawptr, _: f64) -> bool,
}

Presentation :: struct($Event: typeid, $Count: int) {
    routes:         [Count]Presentation_Route(Event),
    epoch, retired: u64,
    in_frame:       bool,
}

presentation_route :: proc {
    visual_presentation_route,
    sound_presentation_route,
}

@(private)
visual_presentation_route :: proc(p: ^Effect_Route2($E, $V, $Rig)) -> Presentation_Route(E) {
    Route :: Effect_Route2(E, V, Rig)
    return {owner = p, change = proc(raw: rawptr, change: v.Change(E)) {
            effect_route_change(cast(^Route)raw, change)
        }, epoch = proc(raw: rawptr, epoch: u64) -> bool {
            route := cast(^Route)raw
            return route.route.cues.ledger.epoch == epoch || effect_route_epoch(route, epoch, 0)
        }, retire = proc(raw: rawptr, through: u64) -> bool {
            route := cast(^Route)raw
            return through <= route.route.cues.ledger.floor || effect_route_retire(route, through)
        }, frame = proc(raw: rawptr, dt: f64) -> bool {
            return effect_route_frame(cast(^Route)raw, dt) == .None
        }}
}

@(private)
sound_presentation_route :: proc(p: ^Audio_Route($E)) -> Presentation_Route(E) {
    Route :: Audio_Route(E)
    return {owner = p, change = proc(raw: rawptr, change: v.Change(E)) {
            audio_route_change(cast(^Route)raw, change)
        }, epoch = proc(raw: rawptr, epoch: u64) -> bool {
            route := cast(^Route)raw
            return route.ledger.epoch == epoch || audio_route_epoch(route, epoch, 0)
        }, retire = proc(raw: rawptr, through: u64) -> bool {
            route := cast(^Route)raw
            return through <= route.ledger.floor || audio_route_retire(route, through)
        }}
}

@(private)
presentation_epoch :: proc(p: ^Presentation($E, $N), epoch: u64) -> bool {
    if epoch <= p.epoch {
        return true
    }

    for route in p.routes {
        if route.epoch != nil && !route.epoch(route.owner, epoch) {
            return false
        }
    }

    p.epoch, p.retired = epoch, 0
    return true
}

// Sole consumer of delivered Session changes. The caller may include a custom
// route for action results or other events alongside the visual and audio routes.
presentation_frame :: proc(
    p: ^Presentation(net.Net_Event($E), $Count),
    s: ^rgd.Session($S, $C, $A, E, $Seats),
    dt: f64,
) -> bool {
    if Count < 1 ||
       p == nil ||
       p.in_frame ||
       s == nil ||
       !s.ready ||
       s.cleanup ||
       dt < 0 ||
       math.is_nan(dt) ||
       math.is_inf(dt) ||
       r.owner_retains_access(&s.retained, .Execute) != .None {
        return false
    }

    p.in_frame = true
    defer p.in_frame = false

    for route in p.routes {
        if route.change == nil || route.owner == nil {
            return false
        }
    }

    changes: [32]v.Change(net.Net_Event(E))

    // Check route admission before consuming the next epoch. A rejected reset
    // leaves that entire undelivered suffix available for recovery.
    for s.change_count > 0 {
        epoch := s.changes[0].occurrence.id.epoch

        if !presentation_epoch(p, epoch) {
            return false
        }

        n := 1

        for n < min(len(changes), s.change_count) && s.changes[n].occurrence.id.epoch == epoch {
            n += 1
        }

        count := rgd.session_changes(s, changes[:n])

        if count != n {
            return false
        }

        if epoch == 0 || epoch < p.epoch {
            continue
        }

        for change in changes[:count] {
            for route in p.routes {
                route.change(route.owner, change)
            }
        }
    }

    // Delayed resets and watched changes can still deliver an earlier Begin.
    if s.change_count == 0 && s.reset_index >= len(s.reset_changes) {
        epoch, through: u64

        if s.authority {
            epoch, through = s.server.cfg.epoch, s.server.timeline.head
        } else if s.client.has_world && s.client.phase == .Running && s.client.journal.queue_count == 0 {
            epoch = s.client.cfg.epoch
            through = min(s.client.journal.confirmed, s.client.journal.watch_tick)
        }

        if !presentation_epoch(p, epoch) {
            return false
        }

        if epoch == p.epoch && through > p.retired {
            for route in p.routes {
                if route.retire != nil && !route.retire(route.owner, through) {
                    return false
                }
            }

            p.retired = through
        }
    }

    for route in p.routes {
        if route.frame != nil && !route.frame(route.owner, dt) {
            return false
        }
    }

    return true
}

// Bind related discrete values to one chosen frame. Receive-only observers
// draw the observed frame even for a group using local prediction on players.
present_values :: proc(
    s: ^rgd.Session($S, $C, $A, $E, $N),
    clock: rgd.Render_Clock,
    owner: ^$T,
    draw: proc(_: ^T, _: r.Seat, _: S),
) -> bool {
    if s == nil || owner == nil || draw == nil {
        return false
    }

    source := clock

    if source == .Predicted && !s.authority && s.client.spectator {
        source = .Observed
    }

    sample, ok := rgd.session_render_sample(s, source)

    if !ok {
        return false
    }

    frame := sample.alpha >= 1 ? sample.to : sample.from
    draw(owner, sample.scope.seat, frame.state)
    return true
}
