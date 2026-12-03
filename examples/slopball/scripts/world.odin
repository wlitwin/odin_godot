package slopball

// Spawning and the census hooks. The entity factory is generated from the
// `entity=Name:id` tags in slopball.odin; Kit creates and frees the scenes
// under boot.world and tracks which node belongs to which entity. This file
// holds the game's part: the typed *_spawned and *_freed hooks that keep the
// cached pointers, and the host's spawn procedures.

import gd "godot:godot"
import kboot "godot:kit/boot"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import "core:fmt"

// Census hooks. The generated queries (kicker_of, kicker_all, kicker_owned_by)
// find entities; these hooks only maintain the pointers the game caches.
@(gd_hook)
kicker_spawned :: proc(game: ^Slopball, self: ^Kicker, id: knet.Net_Id, owner: knet.Player_Id) {
    // This runs before the received spawn fields are applied. `mine` depends
    // only on the owner, so it is set here. `me_kick`, the pointer
    // drive_my_kicker reads, is set later in slopball_entity_spawned once the
    // body has moved to its spawned x/y, so input never moves an unplaced body.
    if owner != knet.PLAYER_ID_INVALID && owner == game.ses.me {
        self.mine = true
    }
}

@(gd_hook)
kicker_freed :: proc(game: ^Slopball, self: ^Kicker, id: knet.Net_Id) {
    if self == game.me_kick {
        game.me_kick = nil
    }
}

@(gd_hook)
ball_spawned :: proc(game: ^Slopball, self: ^Ball, id: knet.Net_Id, owner: knet.Player_Id) {
    game.ball = self
    game.ball_id = id
}

@(gd_hook)
ball_freed :: proc(game: ^Slopball, self: ^Ball, id: knet.Net_Id) {
    if game.ball_id == id {
        game.ball = nil
        game.ball_id = 0
    }
}

// Host: the pitch fills — one ball (host simulates it first), one kicker per
// seated player, spread along their team's half.
spawn_world :: proc(self: ^Slopball) {
    if self.ball != nil {
        return
    } // boot_phase reports .Playing only from the next pump; this check works at once

    ball, bid := ball_spawn(&self.boot, owner = self.ses.me) // typed spawn generated from the entity tag
    ball.puppet.x = PITCH_W / 2
    ball.puppet.y = PITCH_H / 2
    kboot.boot_spawn_send(&self.boot, bid)
    set_ball_owner(self, self.ses.me)
    self.kickoff_at = now_s() + KICKOFF_HOLD

    for _, p in self.ses.players {
        if !p.connected {
            continue
        }

        if p.dedicated {
            continue
        } // the server referees; it fields no kicker

        spawn_kicker(self, p.id)
    }

    // Start replication: send the full world to every seated client and then
    // send per-tick changes. Later joiners receive the world after their welcome.
    ksess.session_start_replicating(&self.ses)
    gd.print("SB_WORLD_UP")
}

// Host: one avatar for `pid`, placed on its team's side of the center line.
spawn_kicker :: proc(self: ^Slopball, pid: knet.Player_Id) {
    if _, has := kicker_owned_by(&self.boot, pid); has {
        return
    }

    k, kid := kicker_spawn(&self.boot, owner = pid)
    k.pid = u8(pid)
    team := kicker_team(k.pid)
    rank := (int(pid) - int(team)) / 2 // 0,1,2.. within the team
    off := [4]f32{-70, 70, -120, 120}
    k.x = team == 1 ? PITCH_W / 2 - 120 : PITCH_W / 2 + 120
    // Keep the team off the pitch's middle row: a kickoff shot at the goal
    // mouth must not pass through a parked teammate and turn into an own goal.
    k.y = PITCH_H / 2 + off[rank % 4]
    kboot.boot_spawn_send(&self.boot, kid)
    // Print the frame this spawn was sent on. On the host,
    // slopball_entity_spawned runs inside boot_spawn_send above, so its
    // SB_SPAWN line carries the same frame number; native_run.sh checks that.
    gd.print(fmt.tprintf("SB_SENT id=%d frame=%d", u32(kid), gd.engine_get_process_frames(gd.singleton_engine())))
}
