//gd:extends Node2D
//gd:class HelloNet
package hello_net

// A shooting duel. Every player moves a square, fires bullets in the
// direction they last moved, loses health when hit and starts again at their
// spawn point. The scoreboard (hold Tab) counts kills.
//
// Who does what:
//   each window   moves its own square, asks to fire, draws bullets and labels
//   the host      spawns bullets, decides hits, health, respawns and kills

import "core:fmt"
import "core:math/linalg"
import actors "actors"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"

SPEED :: f32(160) // a square's speed, pixels per second
BULLET_SPEED :: f32(300) // pixels per second
BULLET_SECONDS :: 2.5 // a bullet that has hit nothing by then is removed
HIT_REACH :: f32(11) // a bullet this close to a square's centre hits it
DAMAGE :: 25
SAFE_TICKS :: 20 // one second without damage after a respawn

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
    bullet_scene:  gd.Packed_Scene `gd:"entity=actors.Bullet:2"`,
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // This window only: the direction its square last moved in.
    facing:        [2]f32,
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

    // Bullets are drawn from their spawn values and the shared clock; no
    // position is ever sent for them.
    now := ksess.session_world_time(&self.ses)

    for bullet in bullet_all(&self.boot) {
        at := actors.bullet_at(bullet.entity, now)
        gd.node2d_set_position(bullet.entity.owner, {at.x, at.y})
    }

    // From here on: this window's own square.
    player, mine := player_mine(&self.boot)

    if !mine {
        return
    }

    direction := gd.get_vector("move_left", "move_right", "move_up", "move_down")
    move := direction * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632) // writing the fields is the whole "send"
    player.y = clamp(player.y + move.y, 8, 352)

    if direction != {} {
        self.facing = {direction.x, direction.y}
    }

    if gd.is_action_just_pressed("fire") {
        // Only a request. The bullet appears when the host has spawned it.
        actors.player_fire_cmd(&self.boot, player, self.facing.x, self.facing.y)
    }
}

// ---- a new square ----------------------------------------------------------

// Host, once per new square, before it is sent to anyone.
@(gd_hook)
player_seated :: proc(game: ^HelloNet, self: ^actors.Player, seat: knet.Player_Id) {
    self.pid = u8(seat)
    self.hp = actors.FULL_HP
}

// Every window, when a square appears there with its values set. A change
// callback does not run for these first values, so show them here too.
@(gd_hook)
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
    gd.set_text(self.health, fmt.tprint(self.hp))
}

// ---- shooting --------------------------------------------------------------

// Host, after player_fire accepted a request: spawn the bullet. Set every
// field between the spawn and the send; the send carries them.
@(gd_hook)
player_fire_then :: proc(game: ^HelloNet, self: ^actors.Player, by: knet.Player_Id, dx, dy: f32) {
    bullet, id := bullet_spawn(&game.boot)
    bullet.from = {self.x, self.y}
    bullet.velocity = linalg.normalize([2]f32{dx, dy}) * BULLET_SPEED
    bullet.fired_at = ksess.session_world_time(&game.ses)
    bullet.shooter = self.pid
    kboot.boot_spawn_send(&game.boot, id)
}

// Host, once per network tick: timers, hits, health, respawns, kills.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    players := player_all(&self.boot)

    for player in players {
        player.entity.reload = max(player.entity.reload - 1, 0)
        player.entity.safe = max(player.entity.safe - 1, 0)
    }

    now := ksess.session_world_time(&self.ses)

    for bullet in bullet_all(&self.boot) {
        at := actors.bullet_at(bullet.entity, now)
        spent := now - bullet.entity.fired_at > BULLET_SECONDS

        for player in players {
            target := player.entity

            if target.pid == bullet.entity.shooter || target.safe > 0 {
                continue
            }

            if linalg.distance(at, [2]f32{target.x, target.y}) > HIT_REACH {
                continue
            }

            spent = true
            target.hp -= DAMAGE

            if target.hp <= 0 {
                // A respawn: full health, a moment of safety, and a signal to
                // the square's owner, who is the only one allowed to move it.
                target.hp = actors.FULL_HP
                target.deaths += 1
                target.safe = SAFE_TICKS
                // A column of the scoreboard, created the first time it is asked for.
                kills := ksess.session_stat_column(&self.ses, "kills")
                ksess.session_stat_add(&self.ses, knet.Player_Id(bullet.entity.shooter), kills, 1)
            }

            break
        }

        if spent {
            bullet_despawn(&self.boot, bullet.id)
        }
    }
}

// ---- what every window shows -----------------------------------------------

// Every window, when a square's health changes.
@(gd_hook)
player_hp_edge :: proc(self: ^actors.Player, old, new: i16) {
    gd.set_text(self.health, fmt.tprint(new))
}

// Every window, when the host has respawned a square. Only the window that
// owns the square acts: it puts the square back on its spawn point and tells
// the others to show that as a jump.
@(gd_hook)
player_deaths_edge :: proc(game: ^HelloNet, self: ^actors.Player, old, new: u8) {
    mine, found := player_mine(&game.boot)

    if !found || mine != self {
        return
    }

    if at, ok := kboot.boot_spawn_point(&game.boot, game.spawns, game.ses.me); ok {
        self.x, self.y = at.x, at.y
        player_teleport(&game.boot, self)
    }
}
