package speedball

// Census hooks and spawning. There are no lane calls here: the generated
// factory table carries kicker_sim_set and ball_sim_set (both marked
// contested in speedball), and the factory tracks the entities on the lane.

import "core:fmt"
import gd "godot:godot"
import kboot "godot:kit/boot"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import psim "godot:play/sim"

// Census hooks. The generated queries (kicker_of, kicker_all, kicker_owned_by,
// kboot.boot_entity_owner) find entities; these hooks configure each entity on
// every peer and cache pointers.
@(gd_half)
kicker_spawned :: proc(game: ^Speedball, self: ^Kicker, id: knet.Net_Id, owner: knet.Player_Id) {
    // Configure the mover. Its configuration is never sent, so every peer
    // sets the same values here, before the first tick. mover_arm takes every
    // field by name, so leaving one out fails to compile instead of leaving a
    // zero bound that clamps this peer's movement to the origin.
    psim.mover_arm(
        &self.run,
        accel = RUN_ACCEL,
        min_x = PITCH_WALL + KICKER_R,
        min_y = PITCH_WALL + KICKER_R,
        max_x = PITCH_W - PITCH_WALL - KICKER_R,
        max_y = PITCH_H - PITCH_WALL - KICKER_R,
    )

    if owner != knet.PLAYER_ID_INVALID && owner == game.ses.me {
        self.mine = true
        game.me_kick = self
    }

    gd.print(fmt.tprintf("SPB_SPAWN id=%d mine=%v", u32(id), owner == game.ses.me))
}

@(gd_half)
kicker_freed :: proc(game: ^Speedball, self: ^Kicker, id: knet.Net_Id) {
    if self == game.me_kick {
        game.me_kick = nil
    }
}

@(gd_half)
ball_spawned :: proc(game: ^Speedball, self: ^Ball, id: knet.Net_Id, owner: knet.Player_Id) {
    // Configure the roller (friction, speed cap, restitution, walls) with the
    // same values on every peer, before the first tick.
    psim.roller_arm(
        &self.roll,
        friction = FRICTION,
        max_speed = BALL_MAX,
        bounce = WALL_BOUNCE,
        min_x = GOAL_LINE_L,
        min_y = PITCH_WALL + BALL_R,
        max_x = GOAL_LINE_R,
        max_y = PITCH_H - PITCH_WALL - BALL_R,
    )
    game.ball = self
}

@(gd_half)
ball_freed :: proc(game: ^Speedball, self: ^Ball, id: knet.Net_Id) {
    if game.ball == self {
        game.ball = nil
    }
}

spawn_world :: proc(self: ^Speedball) {
    if self.ball != nil {
        return
    }

    b, bid := ball_spawn(&self.boot) // typed spawn generated from the entity tag
    b.roll.x = PITCH_W / 2
    b.roll.y = PITCH_H / 2
    b.hold = KICKOFF_HOLD
    kboot.boot_spawn_send(&self.boot, bid)

    for _, p in self.ses.players {
        if !p.connected {
            continue
        }

        if p.dedicated {
            continue
        }

        spawn_kicker(self, p.id)
    }

    ksess.session_start_replicating(&self.ses)
    gd.print("SPB_WORLD_UP")
}

spawn_kicker :: proc(self: ^Speedball, pid: knet.Player_Id) {
    if _, has := kicker_owned_by(&self.boot, pid); has {
        return
    }

    k, kid := kicker_spawn(&self.boot, owner = pid)
    k.pid = u8(pid)
    spot := SPAWNS[int(pid) % len(SPAWNS)]
    k.run.x = spot[0]
    k.run.y = spot[1]
    kboot.boot_spawn_send(&self.boot, kid)
}
