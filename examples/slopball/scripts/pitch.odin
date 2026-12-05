package slopball

// ----------------------------------------------------------------------------
// The pitch as slopball.tscn lays it out. Every place and area the rules use is
// a node in the scene, and pitch_read copies them into plain values at ready,
// so moving one in the editor changes the game with no code edit:
//
//   Kickoff      a Marker2D: where the ball rests at kickoff and after a goal
//   Goals        an Area2D whose Left and Right CollisionShape2D rectangles are
//                the goal zones: the ball's center inside one is a goal against
//                the team defending it, and a bot aims at the zone's center
//   LeftSpawns   Marker2D children: where the left team's kickers start, in
//   RightSpawns  seat order within the team; keep them off the middle row, so
//                a kickoff shot at the goal mouth cannot pass through a parked
//                teammate and become an own goal
//
// The walls are StaticBody2D nodes the physics engine collides with directly,
// so no code reads them.
// ----------------------------------------------------------------------------

import "core:fmt"
import "godot:authoring"
import gd "godot:godot"

MAX_SPAWNS :: 8

Pitch :: struct {
    kickoff: [2]f32,
    goals:   [2]authoring.Level_Node, // the goal zones: [0] the left goal, [1] the right goal
    spawns:  [2][MAX_SPAWNS][2]f32, // [team - 1][rank]: where each team's kickers start
    counts:  [2]int, // how many spawn points each team has
}

// Read the pitch from the scene into self.pitch. A missing or malformed node
// stops the game at ready, naming the node in Output.
pitch_read :: proc(self: ^Slopball) -> bool {
    pitch, report := pitch_extract(self)

    if report.error != .None {
        gd.error(
            fmt.tprintf("SB_PITCH_FAIL %s: %s", authoring.report_path(&report), authoring.report_message(&report)),
        )
        return false
    }

    self.pitch = pitch
    return true
}

@(private = "file")
pitch_extract :: proc(self: ^Slopball) -> (pitch: Pitch, report: authoring.Report) {
    kickoff: authoring.Level_Node
    kickoff, report = authoring.level_point(self.kickoff, "Kickoff")

    if report.error != .None {
        return
    }

    pitch.kickoff = kickoff.position
    goals: [2]authoring.Level_Node
    count: int
    count, report = authoring.level_rects(self.goals, goals[:], "Goals")

    if report.error != .None {
        return
    }

    for name, i in ([2]string{"Left", "Right"}) {
        found: bool
        pitch.goals[i], found = authoring.level_find(goals[:count], name)

        if !found {
            report = authoring.problem(.Missing, "Goals", fmt.tprintf("Goals needs a CollisionShape2D named %s", name))
            return
        }
    }

    for group, team in ([2]gd.Node2d{self.left_spawns, self.right_spawns}) {
        path := team == 0 ? "LeftSpawns" : "RightSpawns"
        points: [MAX_SPAWNS]authoring.Level_Node
        pitch.counts[team], report = authoring.level_points(group, points[:], path)

        if report.error != .None {
            return
        }

        if pitch.counts[team] == 0 {
            report = authoring.problem(.Missing, path, "each team needs at least one spawn point")
            return
        }

        for point, rank in points[:pitch.counts[team]] {
            pitch.spawns[team][rank] = point.position
        }
    }

    return
}

// Where a kicker of `team` (1 left, 2 right) with `rank` within the team starts.
// More kickers than spawn points share them in turn.
pitch_spawn :: proc(pitch: ^Pitch, team: u8, rank: int) -> [2]f32 {
    side := int(team) - 1
    return pitch.spawns[side][rank % pitch.counts[side]]
}

// The center of the goal a team attacks: team 1 defends the left goal and
// scores in the right one.
pitch_target :: proc(pitch: ^Pitch, team: u8) -> [2]f32 {
    return pitch.goals[team == 1 ? 1 : 0].position
}

// The team that scores when the ball's center is at `at`: 2 inside the left
// goal, 1 inside the right goal, 0 elsewhere.
pitch_scorer :: proc(pitch: ^Pitch, at: [2]f32) -> u8 {
    if authoring.level_contains(pitch.goals[0], at) {
        return 2
    }

    if authoring.level_contains(pitch.goals[1], at) {
        return 1
    }

    return 0
}
