//gd:replay_model
package hello_physics

import b "godot:box3d"
import a "godot:box3d/authoring"
import ar "godot:box3d/authoring/runtime"
import bd "godot:box3d/diagnostics"
import r "godot:replay"
import physics "godot:replay/physics"

SEATS :: 2

// The bodies the rules move or read. Each is a node under World in
// content/world.tscn; its name there is also its Stable ID in the Inspector.
Body :: enum {
    Ball_1,
    Ball_2,
    Crate,
}

BODY_NAMES :: [Body]string {
    .Ball_1 = "Ball1",
    .Ball_2 = "Ball2",
    .Crate  = "Crate",
}

// What a player holds down: a direction on the floor.
Control :: struct {
    x, z: i8 `replay:"range=-1:1"`,
}

// What a player asks for once: a jump.
Action :: struct {
    jump: bool,
}

Event :: struct {}

// What the game remembers besides the physics world. Positions, speeds and
// contacts are not here: the solver keeps them, and Replay saves and restores
// them together with this struct. The rules reach a body through its key.
World :: struct {
    bodies:    [Body]b.Body_Key,
    starts:    [Body]b.Pose,
    connected: r.Seats,
    jumps:     [SEATS]u32,
}

PUSH :: 0.05 // the impulse of one tick of holding a direction
JUMP :: 0.8 // the impulse of a jump
BALL_RADIUS :: 0.35
FLOOR_EDGE :: -3 // a body below this height has fallen off the floor

// The world at tick 0: find each body the rules use among the ones the scene
// has, and remember where it starts.
initial :: proc(scene: ^a.Baked_Scene, built: ^ar.Built_Scene) -> (World, bool) {
    world: World

    for name, body in BODY_NAMES {
        for authored in scene.data.bodies {
            if authored.stable_key != name {
                continue
            }

            world.starts[body] = authored.definition.pose

            for mapping in built.bodies {
                if mapping.logical_id == authored.logical_id {
                    world.bodies[body] = mapping.key
                }
            }
        }

        if world.bodies[body] == 0 {
            return {}, false
        }
    }

    return world, true
}

// One tick: push each player's ball the way that player holds, let the solver
// move everything, and put back what fell off the floor.
step :: proc(world: ^World, controls: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    world.connected += joins
    world.connected -= leaves

    for seat in world.connected {
        control := controls[seat]

        if control == {} {
            continue
        }

        push := b.Vec3{f32(control.x) * PUSH, 0, f32(control.z) * PUSH}

        if physics.body_impulse(ctx.execution, world.bodies[ball_of(seat)], push) != .None {
            r.abort(ctx)
            return
        }
    }

    if physics.step(ctx.execution) != .None {
        r.abort(ctx)
        return
    }

    for key, body in world.bodies {
        pose, error := physics.body_pose(ctx.execution, key)

        if error != .None {
            r.abort(ctx)
            return
        }

        if pose.position.y > FLOOR_EDGE {
            continue
        }

        if physics.body_pose_set(ctx.execution, key, world.starts[body]) != .None ||
           physics.body_velocity(ctx.execution, key, {}, {}) != .None {
            r.abort(ctx)
            return
        }
    }
}

// A request: a ball that rests on the floor jumps. Returning false refuses it.
action :: proc(world: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if !value.jump || seat not_in world.connected {
        return false
    }

    ball := world.bodies[ball_of(seat)]
    pose, error := physics.body_pose(ctx.execution, ball)

    if error != .None || pose.position.y > BALL_RADIUS + 0.05 {
        return false
    }

    if physics.body_impulse(ctx.execution, ball, {0, JUMP, 0}) != .None {
        return false
    }

    world.jumps[seat] += 1
    return true
}

ball_of :: proc(seat: r.Seat) -> Body {
    return seat == 0 ? .Ball_1 : .Ball_2
}

// The generated callbacks, and one setting: this game's state includes a
// physics world.
model :: proc() -> Model {
    m := model_callbacks()
    m.complete_state = true
    return m
}

// What must be the same in every window for a session to form: these rules.
rules :: proc() -> bd.Digest {
    return bd.hash_bytes(#load("game.odin"))
}
