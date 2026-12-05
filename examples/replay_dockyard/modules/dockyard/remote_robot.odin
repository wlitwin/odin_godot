package dockyard_duo

import b "godot:box3d"
import rgd "godot:replay/godot"
import physics "godot:replay/physics"
import r "godot:replay"
import view "godot:replay/view"

Remote_Robot_Scope :: struct {
    epoch, reset, generation, serial: u64,
    body:                             b.Body_Key,
    lifetime:                         u32,
    robot:                            int, // index of the remote robot in Game.bodies; 0 when none is tracked
}

Remote_Robot_View :: struct {
    scope:             Remote_Robot_Scope,
    tick, corrections: u64,
    raw:               [3]f32,
    smoother:          view.Smoother3,
}

@(private)
revised_remote_position :: proc(self: ^DockyardDuo, scope: Remote_Robot_Scope, tick: u64) -> ([3]f32, bool) {
    checkpoint, error := rgd.session_checkpoint(self.state.session, tick)

    if error != .None {
        return {}, false
    }

    defer r.complete_checkpoint_destroy(&checkpoint)

    if checkpoint.epoch != scope.epoch ||
       checkpoint.frame.state.lives[scope.robot] != scope.lifetime ||
       checkpoint.frame.state.bodies[scope.robot] != scope.body {
        return {}, false
    }

    body, read_error := physics.body_state(&checkpoint, scope.body)
    p := body.pose.position
    return {p.x, p.y, p.z}, read_error == .None
}

// Only reconcile an already displayed tick. Comparing consecutive ticks would
// smooth ordinary driving and introduce a delay even on a perfect connection.
remote_robot_present :: proc(self: ^DockyardDuo, state: ^Game, epoch, tick: u64, positions: [2][3]f32, dt: f64) {
    track := &self.remote_robot
    s := self.state.session
    local := rgd.session_seat(s)

    if s.authority || s.client.spectator || local == r.NO_SEAT {
        track^ = {}
        return
    }

    seat := 1 - local // the other of the two seats
    robot := robot_body(seat)
    raw := positions[seat]
    scope := Remote_Robot_Scope {
        epoch      = epoch,
        reset      = s.client.view_reset,
        generation = s.client.generation,
        serial     = s.client.serial,
        body       = state.bodies[robot],
        lifetime   = state.lives[robot],
        robot      = robot,
    }
    corrections := s.client.stats.corrections

    if track.scope != scope || tick < track.tick || corrections < track.corrections {
        track.smoother = {}
    } else if corrections != track.corrections {
        revised := raw
        found := true

        if track.tick != tick {
            revised, found = revised_remote_position(self, scope, track.tick)
        }

        view.smooth3_correct(&track.smoother, track.raw, revised, discontinuity = !found)
    }

    view.smooth3_present(&track.smoother, {raw, {0, 0, 0, 1}}, dt)
    track.scope, track.tick, track.corrections, track.raw = scope, tick, corrections, raw
}
