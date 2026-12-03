package slopball3d

// Spawning and the census hooks. The entity factory is generated from the
// `entity=Name:id` tags in slopball3d.odin; Kit creates and frees the scenes
// under boot.world and tracks which node belongs to which entity. This file
// holds the game's part: the typed *_spawned and *_freed hooks that keep the
// kicker maps and ball pointer, and the host's spawn procedures.

import gd "godot:godot"
import kboot "godot:kit/boot"
import knet "godot:kit/net"
import ksess "godot:kit/session"

@(gd_hook)
kicker3_spawned :: proc(game: ^Slopball3, self: ^Kicker3, id: knet.Net_Id, owner: knet.Player_Id) {
    game.kickers[id] = self

    if owner != knet.PLAYER_ID_INVALID {
        game.avatar_of[owner] = id

        if owner == game.ses.me {
            // This runs before the received spawn fields are applied. `mine`
            // depends only on the owner, so it is set here. `me_kick` is set
            // later in slopball3_entity_spawned once the body has moved to its
            // spawned pos, so input never moves an unplaced body.
            self.mine = true
        }
    }
}

@(gd_hook)
kicker3_freed :: proc(game: ^Slopball3, self: ^Kicker3, id: knet.Net_Id) {
    if self == game.me_kick {
        game.me_kick = nil
    }

    delete_key(&game.kickers, id)
}

@(gd_hook)
ball3_spawned :: proc(game: ^Slopball3, self: ^Ball3, id: knet.Net_Id, owner: knet.Player_Id) {
    game.ball = self
    game.ball_id = id
}

@(gd_hook)
ball3_freed :: proc(game: ^Slopball3, self: ^Ball3, id: knet.Net_Id) {
    if game.ball_id == id {
        game.ball = nil
        game.ball_id = 0
    }
}

// Host: the pitch fills — one ball (host simulates it first), one kicker per
// seated player, spread along their team's half.
spawn_world :: proc(self: ^Slopball3) {
    if self.ball != nil {
        return
    } // `started` is set by the spawn event handler; this check works as soon as the ball exists

    ball, bid := ball3_spawn(&self.boot, owner = self.ses.me) // typed spawn generated from the entity tag
    ball.puppet.pos = {PITCH_W / 2, BALL_REST_Y, PITCH_D / 2}
    kboot.boot_spawn_send(&self.boot, bid)
    set_ball_owner(self, self.ses.me)
    self.kickoff_at = now_s() + KICKOFF_HOLD

    for _, p in self.ses.players {
        if !p.connected {
            continue
        }

        spawn_kicker(self, p.id)
    }

    // Start replication: send the full world to every seated client and then
    // send per-tick changes. Later joiners receive the world after their welcome.
    ksess.session_start_replicating(&self.ses)
    gd.print("SB3_WORLD_UP")
}

// Host: one avatar for `pid`, placed on its team's side of the center line.
spawn_kicker :: proc(self: ^Slopball3, pid: knet.Player_Id) {
    if _, has := self.avatar_of[pid]; has {
        return
    }

    k, kid := kicker3_spawn(&self.boot, owner = pid)
    k.pid = u8(pid)
    team := kicker3_team(k.pid)
    rank := (int(pid) - int(team)) / 2 // 0,1,2.. within the team
    off := [4]f32{-1.75, 1.75, -3, 3}
    // Keep the team off the pitch's middle row: a kickoff shot at the goal
    // mouth must not pass through a parked teammate and turn into an own goal.
    k.pos = {team == 1 ? PITCH_W / 2 - 3 : PITCH_W / 2 + 3, 0, PITCH_D / 2 + off[rank % 4]}
    kboot.boot_spawn_send(&self.boot, kid)
}
