//gd:extends Node2D
//gd:class HelloNet
package hello_net

// Hello, multiplayer: the smallest complete Kit game. Every player moves one
// square with the arrow keys, and every window shows every square.
//
// This file and actors/player.odin are the whole game; docs/kit/quickstart.md
// walks through both. To run two windows on one machine:
//
//   bash build/build_scripts.sh examples/hello_net
//   $GODOT --path examples/hello_net -- --role=host &
//   $GODOT --path examples/hello_net -- --role=join
//
// Without --role, press Host in one window and Join in the other.
//
// Kit's default session flow supplies the rest: the lobby's Host, Join, Start
// and chat handlers, one square for each player when the game starts and for
// each player who joins later, placed at the spawn points in hello.tscn, and
// hiding the lobby once play begins. Any of those handlers can be replaced by
// writing a procedure of the same name.

import "core:fmt"
import "core:math/linalg"
import actors "actors"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"

SPEED :: f32(160) // pixels per second
BULLET_SPEED :: f32(300) // pixels per second
BULLET_SECONDS :: 2.5 // a bullet that has hit nothing by then is removed
HIT_REACH :: f32(11) // a bullet this close to a square's centre hits it, in pixels

HelloNet :: struct {
    owner:         gd.Node2d,
    // The network stack. With exactly one of each, scriptgen generates
    // hello_net_attach, hello_net_frame and the default session flow.
    ses:           ksess.Session, // players, entities and replication
    comms:         kcomms.Comms, // chat
    boot:          kboot.Boot, // lobby, transport and entity creation
    // The Session group in the Inspector: the lobby's title and text, the
    // minimum player count, the port and the other settings a designer
    // tunes. hello.tscn stores their values; hello_net_attach reads them.
    session:       kboot.Settings,
    // The session's lifecycle as Godot signals on this node (seated,
    // player_joined, player_left, started, phase_changed), for a scene or a
    // GDScript to connect to; hello_net_frame emits them.
    using signals: kboot.Session_Signals,
    // The scene a player's square is made from. `entity=actors.Player:1`
    // registers Player as network entity type 1; `avatar` makes it the body
    // the default flow spawns for each player.
    player_scene:  gd.Packed_Scene `gd:"entity=actors.Player:1,avatar"`,
    // Where squares appear: the Marker2D children of the Spawns node in
    // hello.tscn, one per player in seat order.
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The bullet's scene, registered as network entity type 2.
    bullet_scene:  gd.Packed_Scene `gd:"entity=actors.Bullet:2"`,
    // The direction this window's square last moved in: where it fires.
    facing:        [2]f32,
}

hello_net_ready :: proc(self: ^HelloNet) {
    // Build the lobby, chat and network stack from the Session group's
    // values. `env = "HELLO"` turns on the launch settings, which win over
    // the scene: HELLO_ROLE or --role, HELLO_PORT or --port, and so on.
    if !hello_net_attach(self, kboot.Options{env = "HELLO"}) {
        return
    }
}

hello_net_process :: proc(self: ^HelloNet, delta: f64) {
    // Send and receive this frame's network traffic.
    hello_net_frame(self, delta, knet.now_s())

    // Move this window's own square. x and y are owner-streamed fields that
    // the square's node shows, so writing them is all it takes for this
    // window and every other window to see the move.
    player, mine := player_mine(&self.boot)

    if !mine {
        return
    }

    direction := gd.get_vector("move_left", "move_right", "move_up", "move_down")
    move := direction * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632)
    player.y = clamp(player.y + move.y, 8, 352)

    if direction != {} {
        self.facing = {direction.x, direction.y}
    }

    // Ask the host to fire. Nothing appears yet: the bullet is spawned by the
    // host and arrives like any other entity.
    if gd.is_action_just_pressed("fire") {
        actors.player_fire_cmd(&self.boot, player, self.facing.x, self.facing.y)
    }

    // Draw every bullet where the shared clock says it is.
    now := ksess.session_world_time(&self.ses)

    for bullet in bullet_all(&self.boot) {
        at := actors.bullet_at(bullet.entity, now)
        gd.node2d_set_position(bullet.entity.owner, {at.x, at.y})
    }
}

// Runs on the host after it accepted a request to fire: spawn the bullet.
@(gd_hook)
player_fire_then :: proc(game: ^HelloNet, self: ^actors.Player, by: knet.Player_Id, dx, dy: f32) {
    bullet, id := bullet_spawn(&game.boot)
    bullet.from = {self.x, self.y}
    bullet.velocity = linalg.normalize([2]f32{dx, dy}) * BULLET_SPEED
    bullet.fired_at = ksess.session_world_time(&game.ses)
    bullet.shooter = self.pid
    kboot.boot_spawn_send(&game.boot, id)
}

// The host's fixed step: count reload times down, and decide what each bullet
// hits.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    players := player_all(&self.boot)

    for player in players {
        player.entity.reload = max(player.entity.reload - 1, 0)
    }

    now := ksess.session_world_time(&self.ses)

    for bullet in bullet_all(&self.boot) {
        at := actors.bullet_at(bullet.entity, now)
        spent := now - bullet.entity.fired_at > BULLET_SECONDS

        for player in players {
            target := player.entity

            if target.pid == bullet.entity.shooter || linalg.distance(at, [2]f32{target.x, target.y}) > HIT_REACH {
                continue
            }

            target.hits += 1
            spent = true
            break
        }

        if spent {
            bullet_despawn(&self.boot, bullet.id)
        }
    }
}

// Runs on every window when a square's hit count changes.
@(gd_hook)
player_hits_edge :: proc(self: ^actors.Player, old, new: u8) {
    gd.set_text(self.count, fmt.tprint(new))
}

// Runs on the host for each new square, after it is placed at its spawn point
// and before its spawn is sent, so every window receives these values with
// the square. `seat` is the player it belongs to.
@(gd_hook)
player_seated :: proc(game: ^HelloNet, self: ^actors.Player, seat: knet.Player_Id) {
    self.pid = u8(seat)
}

// Runs on every window when a square arrives with its spawn values set, and
// already standing where they say. Color it here so its first frame already
// looks right.
@(gd_hook)
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
    gd.set_text(self.count, fmt.tprint(self.hits))
}
