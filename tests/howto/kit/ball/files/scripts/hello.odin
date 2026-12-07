//gd:extends Node2D
//gd:class HelloNet
package hello_net

// One ball, any number of players. Stand next to the ball and press E to
// pick it up; press E again to put it down. A player next to the holder can
// take it away. Holding the ball scores a point a second (hold Tab).
//
// Who does what:
//   each window   moves its own square, asks for the ball, carries it
//   the host      decides who holds the ball, and counts the points

import actors "actors"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"

SPEED :: f32(160) // a square's speed, pixels per second

HelloNet :: struct {
    owner:         gd.Node2d,
    // The network stack. One of each makes the build generate
    // hello_net_attach, hello_net_frame and the lobby's Host, Join and Start.
    ses:           ksess.Session,
    comms:         kcomms.Comms,
    boot:          kboot.Boot,
    session:       kboot.Settings, // the Session group in the Inspector
    using signals: kboot.Session_Signals,
    // The two kinds of entity. The number after the colon is the kind's
    // number on the wire; `avatar` gives every player one Player.
    player_scene:  gd.Packed_Scene `gd:"entity=actors.Player:1,avatar"`,
    ball_scene:    gd.Packed_Scene `gd:"entity=Ball:2"`,
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // Host only: ticks until the ball can change hands again, and ticks
    // counted in the current second.
    hold:          int,
    ticks:         int,
}

hello_net_ready :: proc(self: ^HelloNet) {
    if !hello_net_attach(self, kboot.Options{env = "HELLO"}) {
        return
    }
}

// Every frame, on every window.
hello_net_process :: proc(self: ^HelloNet, delta: f64) {
    hello_net_frame(self, delta, knet.now_s()) // network traffic and all hooks
    kboot.boot_keys_frame(&self.boot, "", "scores") // hold `scores` for the scoreboard

    player, mine := player_mine(&self.boot)

    if !mine {
        return
    }

    move := gd.get_vector("move_left", "move_right", "move_up", "move_down") * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632) // writing the fields is the whole "send"
    player.y = clamp(player.y + move.y, 8, 352)

    for ball in ball_all(&self.boot) {
        holding := ball.owner == self.ses.me

        // The holder's window carries the ball: it writes the position, just
        // above its own square, and every other window shows it there.
        if holding {
            ball.entity.x, ball.entity.y = player.x, player.y - 14
        }

        // One key: put the ball down when holding it, ask for it otherwise.
        // Both are only requests; the ball changes hands when the host says so.
        if gd.is_action_just_pressed("use") {
            if holding {
                ball_drop_cmd(&self.boot, ball.entity)
            } else {
                ball_grab_cmd(&self.boot, ball.entity)
            }
        }
    }
}

// Host, once per new square, before it is sent to anyone.
@(gd_hook)
player_seated :: proc(game: ^HelloNet, self: ^actors.Player, seat: knet.Player_Id) {
    self.pid = u8(seat)
}

// Every window, when a square appears there with its values set.
@(gd_hook)
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
}

// Host, once per network tick: put the ball down once, run the hold time, and
// give the holder a point each second.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing {
        return
    }

    balls := ball_all(&self.boot)

    if len(balls) == 0 {
        // No owner: the ball lies where it is spawned until somebody takes it.
        ball, id := ball_spawn(&self.boot)
        ball.x, ball.y = 320, 180
        kboot.boot_spawn_send(&self.boot, id)
        return
    }

    self.hold = max(self.hold - 1, 0)
    self.ticks += 1

    if self.ticks < ksess.session_tick_hz(&self.ses) {
        return
    }

    self.ticks = 0

    if holder := balls[0].owner; holder != knet.PLAYER_ID_INVALID {
        // A column of the scoreboard, created the first time it is asked for.
        points := ksess.session_stat_column(&self.ses, "points")
        ksess.session_stat_add(&self.ses, holder, points, 1)
    }
}

// Every window, when the ball changes hands: tint it with the holder's color,
// or white when it is free.
@(gd_hook)
hello_net_owner_changed :: proc(self: ^HelloNet, id: knet.Net_Id, owner, prev: knet.Player_Id) {
    ball, is_ball := ball_of(&self.boot, id)

    if !is_ball {
        return
    }

    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    free := owner == knet.PLAYER_ID_INVALID
    gd.polygon2d_set_color(ball.skin, free ? gd.Color{1, 1, 1, 1} : hues[int(owner) % 4])
}

// Host, when a player's connection ends: a holder who left puts the ball down.
@(gd_hook)
hello_net_player_left_then :: proc(self: ^HelloNet, id: knet.Player_Id) {
    for ball in ball_all(&self.boot) {
        if ball.owner == id {
            ksess.session_set_owner(&self.ses, ball.id, knet.PLAYER_ID_INVALID)
        }
    }
}
