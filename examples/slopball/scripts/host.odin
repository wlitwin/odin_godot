package slopball

// The host's authority step: decide who owns the ball (the last player to
// touch it), detect goals from the replicated ball pose, and end the match.
// It reads only streamed state and needs no physics of its own, which is why
// any peer can simulate the ball at any moment.

import gd "godot:godot"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import play "godot:play"
import "core:fmt"
import "core:math"

// The attribute is all the wiring this needs: the generated
// `slopball_step(self, ticks)` runs it on the authority only, once per network
// tick, then runs the host's new edges in the same frame. No is_host check here.
@(gd_step = "authority")
slop_host_tick :: proc(self: ^Slopball) {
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

        for tracked in kicker_all(&self.boot) {
            k := tracked.entity
            pid := knet.Player_Id(k.pid)
            moved := abs(k.x - k.hx) + abs(k.y - k.hy) // distance moved this tick: is this kicker moving?
            k.hx = k.x
            k.hy = k.y

            if p, ok := ksess.session_player(&self.ses, pid); !ok || !p.connected {
                continue
            }

            dx := k.x - b.puppet.x
            dy := k.y - b.puppet.y
            d := dx * dx + dy * dy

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

        // Sticky possession: when two kickers both stand inside TOUCH_R, a
        // plain nearest-wins rule would flip ownership every cooldown and the
        // ball would jump between two delayed views. A challenger must beat
        // the current owner by GRANT_EDGE; an owner who drifts away keeps the
        // ball until another kicker qualifies.
        challenge_at := math.sqrt(cur_d) - GRANT_EDGE
        challenging :=
            best != knet.PLAYER_ID_INVALID &&
            best != cur &&
            (cur_d > TOUCH_R * TOUCH_R || math.sqrt(best_d) < challenge_at)

        if !challenging {
            self.challenger = knet.PLAYER_ID_INVALID
        } else {
            // A moving ball changes owner only after the challenger holds the
            // advantage: a pass rolling by a bystander crosses their radius
            // briefly, and changing owner mid-flight stutters every screen. A
            // resting ball is granted on the first tick so the first touch
            // stays responsive.
            if best != self.challenger {
                self.challenger = best
                self.challenge_since = now_s()
            }

            speed_sq := b.puppet.vx * b.puppet.vx + b.puppet.vy * b.puppet.vy
            // At touching distance the hold is short (a receiver trapping the
            // pass at their feet); further out in TOUCH_R the challenger waits
            // the full hold (a chaser converging on a through-ball).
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
    // means the right team scored, and the reverse. Detection lags a client
    // simulator by about one interpolation delay, which a co-op game accepts.
    if b.puppet.y >= GOAL_MOUTH_TOP && b.puppet.y <= GOAL_MOUTH_BOT {
        scored := u8(0)

        if b.puppet.x < 6 {
            scored = 2
        }

        if b.puppet.x > PITCH_W - 6 {
            scored = 1
        }

        if scored != 0 {
            if scored == 1 {
                b.score.l += 1
            } else {
                b.score.r += 1
            }

            gd.print(fmt.tprintf("SB_GOAL by=%d l=%d r=%d", scored, b.score.l, b.score.r))

            if int(b.score.l) >= self.goals_to || int(b.score.r) >= self.goals_to {
                b.score.won = scored
                return
            }

            reset_kickoff(self)
        }
    }
}

// Kickoff after a goal: the host takes ball ownership back, teleports the ball
// to center (ball_teleport makes every screen cut to it instead of sliding
// across the pitch), and holds it there for KICKOFF_HOLD seconds.
reset_kickoff :: proc(self: ^Slopball) {
    ksess.session_set_owner(&self.ses, self.ball_id, self.ses.me)
    set_ball_owner(self, self.ses.me)
    play.puppet_place(&self.ball.puppet, PITCH_W / 2, PITCH_H / 2)
    _ = ball_teleport(&self.boot, self.ball_id)
    self.kickoff_at = now_s() + KICKOFF_HOLD
}
