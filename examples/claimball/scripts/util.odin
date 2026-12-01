package claimball

// util: the pitch's shared constants and math. The file has no //gd:class
// line, so scriptgen generates nothing for it. Everything here is pure
// arithmetic, safe to run again during resimulation.

import gd "godot:godot"
import "core:math"

PITCH_W :: f32(640)
PITCH_H :: f32(360)
PITCH_WALL :: f32(12)
KICKER_R :: f32(9)
BALL_R :: f32(8)

RUN_SPEED :: f32(2.2) // px/tick at 60 Hz
RUN_ACCEL :: f32(0.35) // velocity approach per tick. Momentum smooths
// prediction errors: a kicker that cannot stop instantly diverges slowly
// from a prediction made with its previous input, so a corrected stop
// looks like a short delay, not a 20 px pull-back
KICK_REACH :: f32(30)
KICK_POWER :: f32(6.5) // px/tick impulse
KICK_CD :: u16(20)

// The claim, the main point of this example. CLAIM_REACH is the influence
// radius: inside it the ball displays from my predicted timeline (lane_claim).
// It is wider than KICK_REACH so dribbling claims the ball, not only kicking.
// RELEASE_SPEED is where the flight my kick started counts as over: below it the
// predicted and watched timelines have nearly converged, so switching back to
// the watched view is invisible. Releasing on distance instead would pull the
// kicked ball backward mid-flight, because the watched pose trails a fast ball
// by its speed times the difference between the two timelines.
CLAIM_REACH :: f32(38)
RELEASE_SPEED :: f32(0.6) // px/tick (~36 px/s at 60 Hz) — a ball this slow is spent
SPIKE_REACH :: f32(44) // the spike reaches a little past dribbling range
SPIKE_POWER :: f32(5.5) // per spike; the bot's two-spike burst doubles it (BALL_MAX still caps speed)
DRIBBLE_PUSH :: f32(1.1) // contact nudge — a push, not a shot
DRIBBLE_MAX :: f32(3.2) // dribbling never accelerates a ball already at dribble pace
BALL_MAX :: f32(9.0) // px/tick ceiling: without it, a push on every tick of
// contact compounds into a blur ricocheting off the walls, which looks like
// jitter on every screen because the authoritative motion itself is erratic
FRICTION :: f32(0.985) // ball velocity retained per tick
WALL_BOUNCE :: f32(0.55) // restitution — walls eat energy, so a kicked ball
// doesn't ping-pong back at full speed into the foot that sent it
KICKOFF_HOLD :: u16(72) // ~1.2s frozen at center after a goal

GOAL_TOP :: f32(130)
GOAL_BOT :: f32(230)
GOAL_LINE_L :: f32(PITCH_WALL + BALL_R)
GOAL_LINE_R :: f32(PITCH_W - PITCH_WALL - BALL_R)

sqrt_f32 :: proc "contextless" (v: f32) -> f32 {
    return math.sqrt(v)
}

normalized :: proc "contextless" (v: gd.Vector2) -> gd.Vector2 {
    length := math.sqrt(v.x * v.x + v.y * v.y)

    if length <= 0.00001 {
        return gd.Vector2{0, 0}
    }

    return gd.Vector2{v.x / length, v.y / length}
}

peer_color :: proc "contextless" (player_id: int) -> gd.Color {
    switch player_id % 4 {
    case 1:
        return gd.Color{0.35, 0.65, 1.0, 1}
    case 2:
        return gd.Color{1.0, 0.62, 0.2, 1}
    case 3:
        return gd.Color{0.5, 0.9, 0.4, 1}
    case:
        return gd.Color{0.9, 0.45, 0.9, 1}
    }
}

// Team by seat, slopball's rule: odd ids defend the LEFT goal.
team_of :: proc "contextless" (pid: u8) -> u8 {
    return pid % 2 == 1 ? u8(1) : u8(2)
}

SPAWNS := [4][2]f32{{200, 100}, {440, 260}, {200, 260}, {440, 100}}
