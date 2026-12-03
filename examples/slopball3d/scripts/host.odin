package slopball3d

// The host's authority step: decide who owns the ball (the last player to
// touch it), detect goals from the replicated ball pose, and end the match.
// It reads only streamed state and needs no physics of its own, which is why
// any peer can simulate the ball at any moment. The ownership rules are the
// same as in the 2D slopball, with distances measured in the ground plane (XZ).

import gd "godot:godot"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import play "godot:play"
import "core:fmt"
import "core:math"

// The attribute is all the wiring this needs: the generated
// `slopball3_step(self, ticks)` runs it on the authority only, once per network
// tick, then runs the host's new edges in the same frame. No is_host check here.
@(gd_step = "authority")
slop3_host_tick :: proc(self: ^Slopball3) {
    b := self.ball

    if b == nil || b.score.won != 0 {
        return
    }

    // Kickoff hold: the ball rests at center, owned by the host, until the
    // hold ends. reset_kickoff teleported it there, so every screen cut to it.
    if self.kickoff_at != 0 {
        if now_s() < self.kickoff_at {
            return
        }

        self.kickoff_at = 0
    }

    // Ball ownership: the nearest kicker inside TOUCH_R takes over the
    // simulation. It is granted before contact, so the touch itself runs on
    // the toucher's own physics solver and kicks feel immediate.
    if now_s() >= self.grant_at {
        cur := ksess.session_owner_of(&self.ses, self.ball_id)
        best: knet.Player_Id = knet.PLAYER_ID_INVALID
        best_d := TOUCH_R * TOUCH_R
        cur_d := f32(1e9) // the current owner's distance (possession is sticky)

        for _, k in self.kickers {
            pid := knet.Player_Id(k.pid)
            moved := abs(k.pos.x - k.hx) + abs(k.pos.z - k.hz) // distance moved this tick: is this kicker moving?
            k.hx = k.pos.x
            k.hz = k.pos.z

            if p, ok := ksess.session_player(&self.ses, pid); !ok || !p.connected {
                continue
            }

            dx := k.pos.x - b.puppet.pos.x
            dz := k.pos.z - b.puppet.pos.z
            d := dx * dx + dz * dz

            if pid == cur {
                cur_d = d
            }

            if moved < INTENT_SPEED && pid != cur {
                continue
            } // a kicker standing still never takes the ball

            if d < best_d {
                best_d = d
                best = pid
            }
        }

        // Sticky possession and held challenges, exactly as in the 2D game
        // (slopball's host.odin explains each rule).
        challenge_at := math.sqrt(cur_d) - GRANT_EDGE
        challenging :=
            best != knet.PLAYER_ID_INVALID &&
            best != cur &&
            (cur_d > TOUCH_R * TOUCH_R || math.sqrt(best_d) < challenge_at)

        if !challenging {
            self.challenger = knet.PLAYER_ID_INVALID
        } else {
            if best != self.challenger {
                self.challenger = best
                self.challenge_since = now_s()
            }

            speed_sq := b.puppet.vel.x * b.puppet.vel.x + b.puppet.vel.z * b.puppet.vel.z
            hold := best_d <= CONTACT_R * CONTACT_R ? CHALLENGE_HOLD / 3 : CHALLENGE_HOLD
            held := now_s() - self.challenge_since >= hold

            if speed_sq <= BALL_SLOW * BALL_SLOW || held {
                ksess.session_set_owner(&self.ses, self.ball_id, best)
                self.grant_at = now_s() + GRANT_COOL
                self.challenger = knet.PLAYER_ID_INVALID
            }
        }
    }

    // Goals, from the streamed pose: past the left line inside the goal mouth
    // means the right team scored, and the reverse. The mouth is a z range on
    // the goal line; height is not checked because the backstop walls act as
    // the crossbar.
    if b.puppet.pos.z >= GOAL_MOUTH_NEAR && b.puppet.pos.z <= GOAL_MOUTH_FAR {
        scored := u8(0)

        if b.puppet.pos.x < 0.15 {
            scored = 2
        }

        if b.puppet.pos.x > PITCH_W - 0.15 {
            scored = 1
        }

        if scored != 0 {
            if scored == 1 {
                b.score.l += 1
            } else {
                b.score.r += 1
            }

            gd.print(fmt.tprintf("SB3_GOAL by=%d l=%d r=%d", scored, b.score.l, b.score.r))

            if int(b.score.l) >= self.goals_to || int(b.score.r) >= self.goals_to {
                b.score.won = scored
                return
            }

            reset_kickoff(self)
        }
    }
}

// Kickoff after a goal: the host takes ball ownership back, teleports the ball
// to center (ball3_teleport makes every screen cut to it instead of sliding
// across the pitch), and holds it there for KICKOFF_HOLD seconds.
reset_kickoff :: proc(self: ^Slopball3) {
    ksess.session_set_owner(&self.ses, self.ball_id, self.ses.me)
    set_ball_owner(self, self.ses.me)
    play.puppet3_place(&self.ball.puppet, {PITCH_W / 2, BALL_REST_Y, PITCH_D / 2})
    _ = ball3_teleport(&self.boot, self.ball_id)
    self.kickoff_at = now_s() + KICKOFF_HOLD
}
