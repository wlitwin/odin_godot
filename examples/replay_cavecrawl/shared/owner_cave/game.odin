//gd:replay_model
package owner_cave

import "core:reflect"
import r "godot:replay"
import net "godot:replay/net"
import owned "godot:replay/owned"
import play "godot:replay/play"
import base "../cave"
import view "godot:replay/view"

OWNER_MOTION :: true
CONTENT :: u64(0x434156454f574e34)
SEATS :: base.SEATS
BODY_COUNT :: base.BODY_COUNT
body :: base.body
CONTACTS :: view.Contact_Model(World, Event, 2, BODY_COUNT){contact_bodies, base.read_contact}

contact_bodies :: proc(w: ^World, out: ^view.Contact_Bodies(2, BODY_COUNT)) {
    base.contact_bodies(&w.cave, out)
}

HZ :: base.HZ
REACH :: base.REACH
BODY_RADIUS :: base.BODY_RADIUS
WALK_SPEED :: base.WALK_SPEED
MAX_WAVES :: base.MAX_WAVES
GEM :: base.GEM
TORCH :: base.TORCH
Floor :: base.Floor
Event :: base.Event
scatter :: base.scatter
floor_valid :: base.floor_valid

World :: struct {
    using cave: base.World `replay:"unchecked"`,
    epoch:      u64,
    avatars:    [SEATS]owned.State(owned.Pose2),
    prop:       owned.State(owned.Pose2),
}

Control :: struct {
    move:         [2]i8 `replay:"range=-1:1"`,
    avatar, prop: owned.Sample(owned.Pose2),
}

// Cooperative observations are bounded and scoped, not proof of honest motion.
// As in the original Cavecrawl, manual owner movement is not clipped to the viewport
// or rift.
pose_valid :: proc(_: rawptr, value: owned.Pose2) -> bool {
    return owned.pose2_valid(value, {{-65536, -65536}, {65536, 65536}, 256, 0}) && value.rotation == 0
}

rules :: proc() -> owned.Rules(owned.Pose2) {
    return {valid = pose_valid}
}

world_floor :: proc(w: ^World) -> Floor {
    return base.world_floor(&w.cave)
}

world_items :: proc(w: ^World, item: play.Item_Id) -> u32 {
    return base.world_items(&w.cave, item)
}

initial :: proc(
    seed: u32 = 1337,
    floors: [2]Floor = base.FLOORS,
    staging: bool = false,
    dedicated: bool = false,
) -> World {
    w := World {
        cave  = base.initial(seed, floors, staging, dedicated),
        epoch = 1,
    }
    assert(owned.init(&w.prop, {2, 0, 1}, 1, 0, 0, owned.Pose2{position = w.relic.position}, rules()) == .None)
    return w
}

// Owned samples stay within the pose rules.
control_invariant :: proc(c: Control) -> bool {
    return owned.sample_valid(c.avatar, rules()) && owned.sample_valid(c.prop, rules())
}

// The base cave's rules, then the owned prop and avatar streams, which follow
// the relic and the players.
world_invariant :: proc(w: World) -> bool {
    if !base.state_valid(w.cave) ||
       w.epoch == 0 ||
       !owned.valid(w.prop, rules()) ||
       w.prop.epoch != w.epoch ||
       w.prop.key != (owned.Key{2, 0, 1}) ||
       w.prop.owner != owner_id(w.relic.carrier) ||
       w.prop.value.position != w.relic.position {
        return false
    }

    for player, i in w.players {
        body := w.avatars[i]

        if !player.initialized {
            if !reflect.equal(body, owned.State(owned.Pose2){}) {
                return false
            }

            continue
        }

        if !owned.valid(body, rules()) ||
           body.epoch != w.epoch ||
           body.key.kind != 1 ||
           body.key.index != u32(i) ||
           body.owner != owner_id(r.Seat(i)) ||
           body.value.position != player.position {
            return false
        }
    }

    return true
}

// Owner streams identify a producer with a nonzero owner id and use 0 for none.
// A seat's owner id is its player number, so NO_SEAT gives 0.
owner_id :: proc(seat: r.Seat) -> u16 {
    return u16(r.seat_number(seat))
}

// This profile's other Replay instantiation, under the name the shared
// Cavecrawl scripts use for the base game. Model and Net_Event are generated in
// replay_model.gen.odin.
Checkpoint :: net.Checkpoint(World, Control, Action, SEATS)

model :: proc() -> Model {
    m := model_callbacks()
    m.control_timing = .Latest_Observation
    m.action_timing = .Receipt
    m.authority = {
        id    = 1,
        apply = observe_authority,
    }
    return m
}

reset_player :: proc(w: ^World, seat: r.Seat, ctx: ^r.Step(Event)) {
    body := &w.avatars[seat]
    generation := body.key.generation

    if generation == max(u32) || w.relic.carrier == seat && w.relic.version == max(u32) {
        r.abort(ctx)
        return
    }

    base.reset_player(&w.cave, seat, ctx)

    if ctx.error != .None {
        return
    }

    body^ = {}

    if owned.init(
           body,
           {1, u32(seat), generation + 1},
           ctx.epoch,
           ctx.tick,
           owner_id(seat),
           owned.Pose2{position = w.players[seat].position},
           rules(),
       ) !=
       .None {
        r.abort(ctx)
        return
    }

    reconcile(w, ctx, false)
}

observe_authority :: proc(w: ^World, authority: r.Seat, ctx: ^r.Step(Event)) {
    if ctx.epoch < w.epoch {
        r.abort(ctx)
        return
    }

    for &body in w.avatars {
        if body.key.generation != 0 && owned.bind_epoch(&body, ctx.epoch, ctx.tick) != .None {
            r.abort(ctx)
            return
        }
    }

    if owned.bind_epoch(&w.prop, ctx.epoch, ctx.tick) != .None {
        r.abort(ctx)
        return
    }

    w.epoch = ctx.epoch
    base.observe_authority(&w.cave, authority, ctx)
    reconcile(w, ctx, false)
}

// Gameplay teleports and ownership decisions cut observation scopes so an old
// in-flight sample cannot undo a floor transition, respawn, drop or fresh seat.
reconcile :: proc(w: ^World, ctx: ^r.Step(Event), floor_change: bool, revived: r.Seats = {}) {
    if ctx.error != .None {
        return
    }

    for player, i in w.players {
        if !player.initialized {
            continue
        }

        body := &w.avatars[i]

        if body.key.generation == 0 {
            if owned.init(
                   body,
                   {1, u32(i), 1},
                   ctx.epoch,
                   ctx.tick,
                   owner_id(r.Seat(i)),
                   owned.Pose2{position = player.position},
                   rules(),
               ) !=
               .None {
                r.abort(ctx)
                return
            }
        } else if floor_change || r.Seat(i) in revived || body.value.position != player.position {
            if owned.cut(body, owner_id(r.Seat(i)), owned.Pose2{position = player.position}, ctx.tick, rules()) !=
               .None {
                r.abort(ctx)
                return
            }
        }
    }

    if floor_change || w.prop.owner != owner_id(w.relic.carrier) || w.prop.value.position != w.relic.position {
        value := w.prop.value
        value.position = w.relic.position

        if floor_change {
            value.linear = {}
        }

        if owned.cut(&w.prop, owner_id(w.relic.carrier), value, ctx.tick, rules()) != .None {
            r.abort(ctx)
        }
    }
}

step :: proc(w: ^World, controls: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    depth, run, phase := w.depth, w.lobby.run, w.lobby.phase
    dead := dead_seats(w)

    for control, i in controls {
        seat := r.Seat(i)
        player := &w.players[seat]

        if seat in leaves || (!player.connected && seat not_in joins) || w.lobby.phase == .Waiting {
            continue
        }

        // Owners stop their local movement from observed health/stage. Late pose
        // samples still settle, as in the original Cavecrawl's owner stream; life/teleport cuts
        // prevent an earlier lineage from undoing a reset.
        if control.avatar.sequence != 0 {
            accepted := owned.accept(&w.avatars[seat], owner_id(seat), control.avatar, ctx.tick, rules())

            if accepted.applied {
                player.position = w.avatars[seat].value.position
            }
        }

        if control.prop.sequence != 0 {
            accepted := owned.accept(&w.prop, owner_id(seat), control.prop, ctx.tick, rules())

            if accepted.applied {
                w.relic.position = w.prop.value.position
            }
        }
    }

    base.step_motion(&w.cave, [SEATS]base.Control{}, joins, leaves, ctx, false)
    reconcile(w, ctx, w.depth != depth || w.lobby.run != run || w.lobby.phase != phase, dead - dead_seats(w))
}

action :: proc(w: ^World, seat: r.Seat, a: Action, ctx: ^r.Step(Event)) -> bool {
    depth, run, phase := w.depth, w.lobby.run, w.lobby.phase
    dead := dead_seats(w)

    if (a.verb == .Carry || a.verb == .Set_Down || a.verb == .Lobby) && w.relic.version == max(u32) {
        r.abort(ctx)
        return false
    }

    origin := w.players[seat].position

    if a.origin_kind == .Owner_Pose {
        value, error := owned.read_context(&w.avatars[seat], owner_id(seat), a.origin, ctx.tick, rules())

        if error != .None {
            return false
        }

        origin = value.position

        if a.verb == .Throw {
            origin = cast_origin(origin, w.players[seat].position)
        }
    }

    applied := base.act_at(&w.cave, seat, command(a), origin, ctx)

    if applied {
        reconcile(w, ctx, w.depth != depth || w.lobby.run != run || w.lobby.phase != phase, dead - dead_seats(w))
    }

    return applied
}

// A new life invalidates samples even when respawn/revive leaves the position
// unchanged. The owner may still hold a delayed pre-death local pose.
dead_seats :: proc(w: ^World) -> (dead: r.Seats) {
    for player, i in w.players {
        if player.initialized && player.hp == 0 {
            dead += {r.Seat(i)}
        }
    }

    return
}
